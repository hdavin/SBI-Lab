clc;
clear;

%% Generate APT event datasets for the six APT_IEEE_Main_Compare networks.
% No IDS sampling or APT inference is performed.
dataRoot = '/Users/devin/Desktop/APT_IEEE_Main_Compare';
datasetNames = {'LIoT','Flex','UOS','Inspector','Synthetic','GHOST'};
outputRoot = fullfile(dataRoot, ...
    ['APT_data_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
if ~isfolder(outputRoot), mkdir(outputRoot); end

%% User settings shared by all six networks
activityCount = 3;
totalCompromisedFraction = 0.15;
sourceSeparation = 4;
startTime = datetime(2025,1,1,0,0,0);
meanDelaySeconds = [3000;1800;2400;2400;4800;3600];
growthRandomness = 0.20;
frontierCandidateLimit = 50;
depthPenalty = 0.03;
competitionPenalty = 0.20;

for datasetIndex = 1:numel(datasetNames)
datasetName = datasetNames{datasetIndex};
datasetDir = fullfile(dataRoot,datasetName);

%% Load the network and its APT_IEEE_Main_Compare node attributes
adjacencyFile = fullfile(datasetDir,[datasetName '_A.mat']);
if ~isfile(adjacencyFile), error('Network file not found: %s',adjacencyFile); end
loaded = load(adjacencyFile,'A');
if ~isfield(loaded,'A'), error('%s must contain matrix A.',adjacencyFile); end
A = loaded.A;
validateattributes(A,{'numeric','logical'}, ...
    {'2d','square','nonempty','real'});
if any(~isfinite(nonzeros(A))), error('A contains NaN or Inf: %s',adjacencyFile); end
A = spones(sparse(double(A)));
A = spones(A+A');
A = A-spdiags(diag(A),0,size(A,1),size(A,1));
G = graph(A);
N = numnodes(G);
if max(conncomp(G)) ~= 1
    error('%s must be connected, matching the main APT simulator.',datasetName);
end
phi = loadNodeVector(fullfile(datasetDir,[datasetName '_phi.mat']),'phi',N);
psi = loadNodeVector(fullfile(datasetDir,[datasetName '_psi.mat']),'psi',N);
if any(phi<0) || any(psi<0 | psi>1)
    error('%s attributes require phi>=0 and psi in [0,1].',datasetName);
end
neighborsByNode = cell(N,1);
for v = 1:N, neighborsByNode{v} = find(A(:,v))'; end

if activityCount<1 || mod(activityCount,1)~=0 || ...
        totalCompromisedFraction<=0 || totalCompromisedFraction>1
    error('Invalid activity count or total attack fraction.');
end
nodesPerActivity = max(2,round(totalCompromisedFraction*N/activityCount));
if nodesPerActivity*activityCount>N
    error('%s is too small for the requested disjoint activity sizes.',datasetName);
end
lateralBudgets = repmat(nodesPerActivity-1,activityCount,1);
sourceNodes = selectSeparatedSources(G,activityCount,sourceSeparation);
outputDir = fullfile(outputRoot,datasetName);
if ~isfolder(outputDir), mkdir(outputDir); end
outputFile = fullfile(outputDir,'APT_Attack_Dataset.csv');

% The main project uses normalized log-asset/vulnerability utility.
rawUtility = log1p(phi).*sqrt(max(psi,0));
lo = min(rawUtility); hi = max(rawUtility);
if hi-lo<=eps, utility=0.5*ones(N,1);
else, utility=(rawUtility-lo)/(hi-lo); end

%% Grow disjoint trees using APT_IEEE_Main_Compare's growth rule
owner = zeros(N,1);
reservedSource = zeros(N,1);
treeNodes = cell(activityCount,1);
treeEdges = cell(activityCount,1);
treeParent = cell(activityCount,1);
treeDepth = cell(activityCount,1);
for c = 1:activityCount
    seed = sourceNodes(c);
    owner(seed)=c; reservedSource(seed)=c;
    treeNodes{c}=seed;
    treeEdges{c}=zeros(0,2);
    treeParent{c}=zeros(N,1);
    treeDepth{c}=inf(N,1); treeDepth{c}(seed)=0;
end

targetSizes = lateralBudgets(:)+1;
for roundIndex = 1:max(targetSizes)*activityCount*5 %#ok<NASGU>
    sizes = cellfun(@numel,treeNodes);
    if all(sizes>=targetSizes), break; end
    unfinished = find(sizes<targetSizes);
    unfinished = unfinished(randperm(numel(unfinished)));
    expanded = false;
    for q = 1:numel(unfinished)
        c = unfinished(q);
        [node,parent,found] = selectGrowthNode(c,treeNodes,treeDepth, ...
            owner,reservedSource,neighborsByNode,utility, ...
            growthRandomness,frontierCandidateLimit,depthPenalty, ...
            competitionPenalty);
        if ~found, continue; end
        owner(node)=c;
        treeNodes{c}(end+1,1)=node;
        treeEdges{c}(end+1,:)=[parent,node];
        treeParent{c}(node)=parent;
        treeDepth{c}(node)=treeDepth{c}(parent)+1;
        expanded=true;
    end
    if ~expanded
        error('Cannot grow all requested trees; reduce budgets or change sources.');
    end
end
if any(cellfun(@numel,treeNodes)<targetSizes)
    error('Tree growth stopped before reaching requested sizes.');
end

%% Event labels and dataset rows
behaviors={'Reconnaissance';'Execution';'Persistence'; ...
    'Privilege Escalation';'Lateral Movement';'Impact'};
techniqueIDs={'T1595';'T1059';'T1547';'T1068';'T1021';'T1485'};
techniqueNames={'Active Scanning';'Command and Scripting Interpreter'; ...
    'Boot or Logon Autostart Execution'; ...
    'Exploitation for Privilege Escalation';'Remote Services'; ...
    'Data Destruction'};
rows=cell(0,20);
% Each activity advances on its own random clock from the same start time.
% Activities overlap in time; behavior dependencies within each remain ordered.
eventID=0;
for c=1:activityCount
    activityTime=0;
    seed=sourceNodes(c); nodes=treeNodes{c};
    parent=treeParent{c}; depth=treeDepth{c};
    lateralNodes=nodes(nodes~=seed);
    paths=cell(N,1); paths{seed}=seed;
    for j=1:numel(lateralNodes)
        v=lateralNodes(j); paths{v}=[paths{parent(v)},v];
    end
    nodeRisk=zeros(N,1);
    for j=1:numel(lateralNodes)
        v=lateralNodes(j);
        nodeRisk(v)=sum(phi(paths{v}))*prod(psi(paths{v}));
    end
    treeObjective=sum(nodeRisk(lateralNodes));

    % Initial access stages on the activity source.
    for behaviorID=1:4
        activityTime=activityTime+exponentialDelay(meanDelaySeconds(behaviorID));
        eventID=eventID+1;
        rows(end+1,:)=makeEventRow(eventID,startTime,activityTime,c,seed, ...
            seed,seed,behaviorID,behaviors,techniqueIDs,techniqueNames, ...
            0,0,true,false,phi,psi,nodeRisk,treeObjective,paths{seed}); %#ok<AGROW>
    end

    [~,order]=sort(depth(lateralNodes),'ascend');
    lateralNodes=lateralNodes(order);
    for j=1:numel(lateralNodes)
        v=lateralNodes(j); p=parent(v);
        activityTime=activityTime+exponentialDelay(meanDelaySeconds(5));
        eventID=eventID+1;
        rows(end+1,:)=makeEventRow(eventID,startTime,activityTime,c,seed, ...
            p,v,5,behaviors,techniqueIDs,techniqueNames,p,depth(v), ...
            false,true,phi,psi,nodeRisk,treeObjective,paths{v}); %#ok<AGROW>
        for behaviorID=1:4
            activityTime=activityTime+exponentialDelay(meanDelaySeconds(behaviorID));
            eventID=eventID+1;
            rows(end+1,:)=makeEventRow(eventID,startTime,activityTime,c,seed, ...
                v,v,behaviorID,behaviors,techniqueIDs,techniqueNames, ...
                parent(v),depth(v),false,true,phi,psi,nodeRisk, ...
                treeObjective,paths{v}); %#ok<AGROW>
        end
    end

    controlled=[seed;lateralNodes(:)];
    [~,order]=sort(depth(controlled),'descend');
    for j=1:numel(controlled)
        v=controlled(order(j)); isSeed=(v==seed);
        activityTime=activityTime+exponentialDelay(meanDelaySeconds(6));
        eventID=eventID+1;
        rows(end+1,:)=makeEventRow(eventID,startTime,activityTime,c,seed, ...
            v,v,6,behaviors,techniqueIDs,techniqueNames,parent(v), ...
            depth(v),isSeed,~isSeed,phi,psi,nodeRisk,treeObjective, ...
            paths{v}); %#ok<AGROW>
    end
end

T=cell2table(rows,'VariableNames',{ ...
    'EventID','Timestamp','TimeSeconds','ActivityID', ...
    'ActivitySourceNode','SourceNode','TargetNode','BehaviorID', ...
    'Behavior','TechniqueID','TechniqueName','ParentNode','Depth', ...
    'IsSeedNode','IsInSki','AssetValue_phi','Vulnerability_psi', ...
    'PathRisk_rij','TreeObjective','AttackPath'});
% Present activity groups in ActivityID order, then by time within each group.
% Independent activity timelines are retained; CSV row order is not global time order.
T=sortrows(T,{'ActivityID','TimeSeconds','EventID'});
T.EventID=(1:height(T))';
writetable(T,outputFile);
fprintf('Generated %d events for %d APT activities:\n%s\n', ...
    height(T),activityCount,outputFile);
fprintf('Dataset: %s, nodes: %d, source nodes: %s\n', ...
    datasetName,N,mat2str(sourceNodes));
end

fprintf('All six datasets saved under:\n%s\n',outputRoot);

function value=loadNodeVector(file,preferred,N)
if ~isfile(file), error('Attribute file not found: %s',file); end
info=whos('-file',file);
index=find(strcmpi({info.name},preferred));
if numel(index)~=1
    error('Expected variable %s in %s.',preferred,file);
end
loaded=load(file,info(index).name);
value=loaded.(info(index).name);
if ~isnumeric(value) || ~isreal(value) || ~isvector(value) || ...
        numel(value)~=N || any(~isfinite(value(:)))
    error('%s in %s must be a finite vector with %d values.', ...
        preferred,file,N);
end
value=double(value(:));
end

function sources=selectSeparatedSources(G,count,minHops)
N=numnodes(G);
for attempt=1:100
    candidates=randperm(N);
    sources=zeros(0,1);
    for i=1:N
        candidate=candidates(i);
        if isempty(sources) || all(distances(G,candidate,sources)>=minHops)
            sources(end+1,1)=candidate; %#ok<AGROW>
        end
        if numel(sources)==count, return; end
    end
end
error('Cannot select %d sources separated by at least %d hops.',count,minHops);
end

function [selectedNode,selectedParent,success]=selectGrowthNode( ...
    c,treeNodes,treeDepth,owner,reservedSource,neighborsByNode,utility, ...
    randomness,candidateLimit,depthPenalty,competitionPenalty)
selectedNode=nan; selectedParent=nan; success=false;
candidateNodes=[]; candidateParents=[]; candidateScores=[];
for i=1:numel(treeNodes{c})
    p=treeNodes{c}(i); adjacent=neighborsByNode{p};
    valid=adjacent(owner(adjacent)==0);
    valid(reservedSource(valid)~=0 & reservedSource(valid)~=c)=[];
    for j=1:numel(valid)
        v=valid(j); nb=neighborsByNode{v};
        freeCount=sum(owner(nb)==0);
        competitionCount=sum(owner(nb)~=0 & owner(nb)~=c);
        score=utility(v)-depthPenalty*treeDepth{c}(p) ...
            +0.03*log1p(freeCount)-competitionPenalty*competitionCount ...
            +randomness*randn;
        candidateNodes(end+1,1)=v; %#ok<AGROW>
        candidateParents(end+1,1)=p; %#ok<AGROW>
        candidateScores(end+1,1)=score; %#ok<AGROW>
    end
end
if isempty(candidateNodes), return; end
[uniqueNodes,~,group]=unique(candidateNodes);
bestScores=accumarray(group,candidateScores,[],@max);
positions=find(candidateScores==bestScores(group));
first=accumarray(group(positions),positions,[numel(uniqueNodes),1],@min);
bestParents=candidateParents(first);
[~,order]=sort(bestScores,'descend');
order=order(1:min(candidateLimit,numel(order)));
probability=exp(bestScores(order)-max(bestScores(order)));
probability=probability/sum(probability);
choice=find(cumsum(probability)>=rand,1);
if isempty(choice), choice=numel(order); end
selectedNode=uniqueNodes(order(choice));
selectedParent=bestParents(order(choice));
success=true;
end

function row=makeEventRow(id,startTime,timeSeconds,c,activitySource, ...
    source,target,behaviorID,behaviors,techniqueIDs,techniqueNames, ...
    parent,depth,isSeed,isInSki,phi,psi,nodeRisk,objective,path)
row={id,startTime+seconds(timeSeconds),timeSeconds,c,activitySource, ...
    source,target,behaviorID,behaviors{behaviorID},techniqueIDs{behaviorID}, ...
    techniqueNames{behaviorID},parent,depth,isSeed,isInSki,phi(target), ...
    psi(target),nodeRisk(target),objective,strjoin(string(path),'->')};
end

function delay=exponentialDelay(mu)
delay=-mu*log(max(rand,eps));
end
