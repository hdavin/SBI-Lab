function out = apt_community(action,varargin)
% Payoff-based community inference and snapshot attack simulation.
% Original payoff distance, cluster refinement, objectives, and growth are retained.
% Changes: one final IDS draw; independent historical size sample; small-alarm cases.
switch lower(action)
    case 'prepare'
        A=varargin{1}; phi=varargin{2}(:); psi=varargin{3}(:); cfg=varargin{4};
        A=spones(sparse(A)); A=spones(A+A'); N=size(A,1);
        A=A-spdiags(diag(A),0,N,N); G=graph(A);
        assert(all(conncomp(G)==1),'APT:Disconnected','The admissible graph must be connected.');
        assert(numel(phi)==N && numel(psi)==N,'Attribute lengths must equal N.');
        assert(all(isfinite(phi)&phi>=0) && all(isfinite(psi)&psi>=0&psi<=1), ...
            'phi must be nonnegative and psi must be in [0,1].');
        % 不再预先生成N×N距离矩阵。推断时仅计算网络到报警节点的距离。
        neighbors=cell(N,1);
        for i=1:N, neighbors{i}=find(A(:,i))'; end
        sim=struct('nodesPerCampaign',max(5,round(.05*N)), ...
            'minimumSourceSeparationHops',cfg.SourceSeparation,'maximumSourceAttempts',100, ...
            'growthRandomness',.20,'frontierCandidateLimit',50,'depthPenalty',.03, ...
            'competitionPenalty',.20,'nonRationalProbability',0);
        model = struct;

% Candidate community set {1,...,7}.
model.Kmin = 1;
model.Kmax = 7;

% Localized payoff affinity.
model.maximumLocalHops = 5;
model.payoffDistanceScale = 2.5;
model.minimumLocalAffinity = 0.20;
model.distantAffinityFactor = 0.05;
model.distanceWinsorQuantile = 0.95;

% Payoff-topology refinement.
model.maximumRefinementIterations = 30;
model.numberOfRestarts = 10;
model.improvementTolerance = 1e-8;

% Topology-based latent source.
model.sourceCandidateRadius = 3;
model.sourceDistanceScale = model.maximumLocalHops;
model.maximumSourceCost = 10;

% Assignment weights.
model.lambdaAssignmentPair = 0.65;
model.lambdaAssignmentSource = 0.70;

% Community-size prior.
model.lambdaSize = 0.50;
model.minimumPriorStd = 2.0;

% Total observation-count consistency penalty.
model.lambdaCount = 0.50;

% Complexity penalty.
model.lambdaK = 1.00;

% Prefer the smaller K when scores are nearly identical.
model.relativeScoreTolerance = 0.01;

model.baseRandomSeed = 5000;


        if isfield(cfg,'Restarts'), model.numberOfRestarts=cfg.Restarts; end
        out=struct('A',A,'G',G,'N',N,'phi',phi,'psi',psi, ...
            'Neighbors',{neighbors},'Sim',sim,'Model',model, ...
            'Utility',normalizeVector(log1p(phi).*sqrt(psi)));
    case 'simulate'
        E=varargin{1}; K=varargin{2}; seed=varargin{3}; rng(seed,'twister');
        if ~isfield(E.Sim,'nonRationalProbability')
            E.Sim.nonRationalProbability=0;
        end
        validateattributes(E.Sim.nonRationalProbability,{'numeric'}, ...
            {'scalar','real','finite','>=',0,'<=',1},mfilename,'nonRationalProbability');
        assert(K*E.Sim.nodesPerCampaign<=E.N,'Insufficient nodes for disjoint campaigns.');
        ok=false;
        for attempt=1:100
            [sources,found]=selectSources(E.G,ones(E.N,1),E.N,1,K,E.Sim);
            if ~found, error('APT:Sources','Cannot find %d sources separated by %d hops.',K,E.Sim.minimumSourceSeparationHops); end
            [campaigns,ok]=growMultipleTrees(E.Neighbors,(1:E.N)',sources, ...
                E.phi,E.psi,E.Sim.nodesPerCampaign,E.Sim);
            if ok, break; end
        end
        assert(ok,'APT:Growth','Cannot generate the requested disjoint connected scopes.');
        labels=zeros(E.N,1);randomMoveFlags=false(E.N,1);
        for k=1:K, labels(campaigns{k}.Nodes)=k; end
        for k=1:K
            if isfield(campaigns{k},'RandomMoveFlags')
                randomMoveFlags(campaigns{k}.Nodes(2:end))=campaigns{k}.RandomMoveFlags;
            end
        end
        out=struct('Campaigns',{campaigns},'TruthLabels',labels,'TrueMask',labels>0, ...
            'TrueK',K,'AlarmUniform',rand(E.N,1),'Seed',seed, ...
            'RandomMoveFlags',randomMoveFlags);
    case 'observe'
        S=varargin{1}; theta=varargin{2};
        nodes=find(S.TrueMask & S.AlarmUniform<theta);
        out=struct('ObservedNodes',nodes,'TrueLabels',S.TruthLabels(nodes), ...
            'ObservedCommunitySizes',accumarray(S.TruthLabels(nodes),1,[S.TrueK,1]));
    case 'prepare-inference'
        out=prepareInference(varargin{1},varargin{2}(:));
    case 'infer'
        E=varargin{1}; alarms=varargin{2}(:); historical=varargin{3}; seed=varargin{4};
        if numel(alarms)<=1
            out=struct('EstimatedK',numel(alarms),'EstimatedLabels',ones(numel(alarms),1), ...
                'InferenceTime',0); return;
        end
        out=inferOneTrial(seed,alarms,E,historical,E.Model);
    otherwise, error('Unknown action: %s',action);
end
end

function [sources,success] = selectSources( ...
    G,componentID,componentSizes,eligibleComponents,K,sim)

sources = [];
success = false;

for attempt = 1:sim.maximumSourceAttempts

    component = eligibleComponents( ...
        randi(length(eligibleComponents)));

    if componentSizes(component) < K*sim.nodesPerCampaign
        continue;
    end

    candidates = find(componentID == component);
    candidates = candidates(randperm(length(candidates)));

    selected = [];

    for i = 1:length(candidates)

        candidate = candidates(i);

        if isempty(selected) || ...
                all(distances(G,candidate,selected) >= ...
                sim.minimumSourceSeparationHops)

            selected(end+1,1) = candidate; %#ok<AGROW>
        end

        if length(selected) == K
            sources = selected(randperm(K));
            success = true;
            return;
        end
    end
end

end

%% ========================================================================
% Simultaneously grow disjoint attack trees
%% ========================================================================
function [Campaigns,success] = growMultipleTrees( ...
    NeighborList,componentNodes,sources, ...
    phi,psi,targetSize,sim)

N = length(NeighborList);
K = length(sources);

Campaigns = cell(K,1);
success = false;

componentMask = false(N,1);
componentMask(componentNodes) = true;

owner = zeros(N,1);
reservedSource = zeros(N,1);

utility = normalizeVector( ...
    log1p(phi).*sqrt(max(psi,0)));

treeNodes = cell(K,1);
treeEdges = cell(K,1);
treeRandomMoveFlags = cell(K,1);
treeParent = cell(K,1);
treeDepth = cell(K,1);

for k = 1:K

    reservedSource(sources(k)) = k;
    owner(sources(k)) = k;

    treeNodes{k} = sources(k);
    treeEdges{k} = zeros(0,2);
    treeRandomMoveFlags{k} = false(0,1);
    treeParent{k} = zeros(N,1);
    treeDepth{k} = inf(N,1);
    treeDepth{k}(sources(k)) = 0;
end

for roundIndex = 1:targetSize*K*5

    sizes = cellfun(@length,treeNodes);

    if all(sizes >= targetSize)
        break;
    end

    unfinished = find(sizes < targetSize);
    unfinished = unfinished(randperm(length(unfinished)));

    expanded = false;

    for q = 1:length(unfinished)

        k = unfinished(q);

        [node,parent,found,usedRandomMove] = selectGrowthNode( ...
            k,treeNodes,treeDepth,owner,reservedSource, ...
            componentMask,NeighborList,utility,sim);

        if ~found
            continue;
        end

        owner(node) = k;
        treeNodes{k}(end+1,1) = node; %#ok<AGROW>
        treeEdges{k}(end+1,:) = [parent,node]; %#ok<AGROW>
        treeRandomMoveFlags{k}(end+1,1) = usedRandomMove; %#ok<AGROW>
        treeParent{k}(node) = parent;
        treeDepth{k}(node) = treeDepth{k}(parent)+1;

        expanded = true;
    end

    if ~expanded
        return;
    end
end

if any(cellfun(@length,treeNodes) < targetSize)
    return;
end

for k = 1:K

    Campaigns{k} = struct( ...
        'Success',true, ...
        'Source',sources(k), ...
        'Nodes',treeNodes{k}(:), ...
        'Edges',treeEdges{k}, ...
        'RandomMoveFlags',treeRandomMoveFlags{k}, ...
        'Parent',treeParent{k}, ...
        'Depth',treeDepth{k});
end

allNodes = vertcat(treeNodes{:});
success = length(unique(allNodes)) == length(allNodes);

end

%% ========================================================================
% Select one growth node
%% ========================================================================
function [selectedNode,selectedParent,success,usedRandomMove] = ...
    selectGrowthNode( ...
    k,treeNodes,treeDepth,owner,reservedSource, ...
    componentMask,NeighborList,utility,sim)

selectedNode = nan;
selectedParent = nan;
success = false;
usedRandomMove = false;

candidateNodes = [];
candidateParents = [];
candidateScores = [];

for p = 1:length(treeNodes{k})

    parent = treeNodes{k}(p);
    neighbors = NeighborList{parent};

    valid = neighbors( ...
        componentMask(neighbors) & owner(neighbors) == 0);

    reservedByOther = ...
        reservedSource(valid) ~= 0 & reservedSource(valid) ~= k;

    valid(reservedByOther) = [];

    for j = 1:length(valid)
        node = valid(j);
        candidateNodes(end+1,1) = node; %#ok<AGROW>
        candidateParents(end+1,1) = parent; %#ok<AGROW>
    end
end

if isempty(candidateNodes)
    return;
end

% With probability p, choose a distinct available neighboring device
% uniformly. If several infected parents can reach it, choose one uniformly.
if sim.nonRationalProbability>0 && rand<sim.nonRationalProbability
    uniqueNodes=unique(candidateNodes);
    selectedNode=uniqueNodes(randi(numel(uniqueNodes)));
    parentOptions=candidateParents(candidateNodes==selectedNode);
    selectedParent=parentOptions(randi(numel(parentOptions)));
    success=true;
    usedRandomMove=true;
    return;
end

% Keep the original score and random perturbation for rational movement.
for j=1:numel(candidateNodes)
    node=candidateNodes(j);parent=candidateParents(j);
    nodeNeighbors=NeighborList{node};
    freeCount=sum(componentMask(nodeNeighbors)&owner(nodeNeighbors)==0);
    otherOwners=owner(nodeNeighbors);
    competitionCount=sum(otherOwners~=0&otherOwners~=k);
    score=utility(node)-sim.depthPenalty*treeDepth{k}(parent) ...
        +0.03*log1p(freeCount)-sim.competitionPenalty*competitionCount ...
        +sim.growthRandomness*randn;
    candidateScores(end+1,1)=score; %#ok<AGROW>
end

[uniqueNodes,~,group]=unique(candidateNodes);
bestScores=accumarray(group,candidateScores,[],@max);
positions=find(candidateScores==bestScores(group));
first=accumarray(group(positions),positions,[numel(uniqueNodes),1],@min);
bestParents=candidateParents(first);

[~,order] = sort(bestScores,'descend');
order = order(1:min(sim.frontierCandidateLimit,length(order)));

scores = bestScores(order);
scores = scores-max(scores);

probability = exp(scores);
probability = probability/sum(probability);

q = find(cumsum(probability) >= rand,1);

if isempty(q)
    q = length(order);
end

index = order(q);

selectedNode = uniqueNodes(index);
selectedParent = bestParents(index);
success = true;

end

%% ========================================================================
% Infer one trial
%% ========================================================================
function output = inferOneTrial( ...
    trial,observedNodes,E,priorSample,model)

timer = tic;

observedNodes=observedNodes(:);n=numel(observedNodes);
% D(v,j)对应v到第j个报警节点的跳数；原N×N矩阵缩减为N×n。
if isfield(E,'InferenceContext')
    C=E.InferenceContext;[present,columns]=ismember(observedNodes,C.AlarmNodes);
else,present=false;columns=[];end
if all(present) && issorted(columns)
    D=C.Distance(:,columns);Dpay=C.RawPayoff(columns,columns);
else
    C=prepareInference(E,observedNodes);D=C.Distance;Dpay=C.RawPayoff;
end
% Winsor截断值和归一化尺度必须按当前报警子集重新计算，不能沿用最大覆盖率。
values=Dpay(isfinite(Dpay)&Dpay>0);
if ~isempty(values)
 upper=empiricalQuantile(values,model.distanceWinsorQuantile);
 finiteMask=isfinite(Dpay);Dpay(finiteMask)=min(Dpay(finiteMask),upper);
end
Dpay = medianNormalize(Dpay);
Dpay(1:n+1:end) = 0;

[priorMean,priorStd] = estimateSizePrior( ...
    priorSample,model);

candidateK = model.Kmin:min(model.Kmax,n); % Allow all-singleton partitions.

candidateScores = inf(length(candidateK),1);
candidateLabels = cell(length(candidateK),1);
candidateModels = cell(length(candidateK),1);

candidateFitCosts = inf(length(candidateK),1);
candidateSizePenalties = inf(length(candidateK),1);
candidateCountPenalties = inf(length(candidateK),1);
candidateComplexityPenalties = inf(length(candidateK),1);

for candidateIndex = 1:length(candidateK)

    K = candidateK(candidateIndex);

    bestFixedObjective = inf;
    bestLabels = [];
    bestClusterModel = [];
    bestFitCost = inf;
    bestSizePenalty = inf;

    for restart = 1:model.numberOfRestarts

        randomSeed = model.baseRandomSeed ...
            +100000*trial+1000*K+restart;

        labels0 = initializePayoffMedoids( ...
            Dpay,K,randomSeed);

        [labels,clusterModel,fitCost] = ...
            refinePartition( ...
            labels0,K,observedNodes,D,Dpay,model);

        sizes = accumarray(labels,1,[K,1]);

        sizePenalty = sum( ...
            ((sizes-priorMean)/priorStd).^2);

        normalizedFitCost = fitCost/max(n,1);
        normalizedSizePenalty = sizePenalty/max(K,1);

        fixedObjective = ...
            normalizedFitCost ...
            +model.lambdaSize*normalizedSizePenalty;

        if fixedObjective < bestFixedObjective

            bestFixedObjective = fixedObjective;
            bestLabels = labels;
            bestClusterModel = clusterModel;
            bestFitCost = fitCost;
            bestSizePenalty = sizePenalty;
        end
    end

    % New total-count consistency penalty.
    countPenalty = ...
        (n-K*priorMean)^2 ...
        /(K*priorStd^2+eps);

    % Scale-normalized complexity penalty.
    complexityPenalty = ...
        model.lambdaK*K*log(max(n,2))/max(n,1);

    candidateScores(candidateIndex) = ...
        bestFixedObjective ...
        +model.lambdaCount*countPenalty ...
        +complexityPenalty;

    candidateLabels{candidateIndex} = bestLabels;
    candidateModels{candidateIndex} = bestClusterModel;

    candidateFitCosts(candidateIndex) = bestFitCost;
    candidateSizePenalties(candidateIndex) = bestSizePenalty;
    candidateCountPenalties(candidateIndex) = countPenalty;
    candidateComplexityPenalties(candidateIndex) = ...
        complexityPenalty;
end

% Near-tie rule: choose the smallest admissible K.
minimumScore = min(candidateScores);

scoreTolerance = model.relativeScoreTolerance ...
    *max(abs(minimumScore),1);

eligibleIndices = find( ...
    candidateScores <= minimumScore+scoreTolerance);

selectedIndex = eligibleIndices(1);

estimatedK = candidateK(selectedIndex);
estimatedLabels = candidateLabels{selectedIndex};

output = struct;

output.EstimatedK = estimatedK;
output.EstimatedLabels = estimatedLabels;

output.CandidateK = candidateK(:);
output.CandidateScores = candidateScores;
output.CandidateFitCosts = candidateFitCosts;
output.CandidateSizePenalties = candidateSizePenalties;
output.CandidateCountPenalties = candidateCountPenalties;
output.CandidateComplexityPenalties = ...
    candidateComplexityPenalties;

output.PriorMean = priorMean;
output.PriorStd = priorStd;

output.ClusterModel = candidateModels{selectedIndex};
output.InferenceTime = toc(timer);

end

%% ========================================================================
% Build payoff distance
%% ========================================================================
function C=prepareInference(E,alarms)
% 同一攻击的嵌套覆盖集合可共享距离及未经归一化的路径效用。
% 缓存只在本次攻击内使用，不读取上次运行的任何攻击或推断结果。
n=numel(alarms);D=zeros(E.N,n,'single');
for first=1:128:n
 cols=first:min(n,first+127);D(:,cols)=single(distances(E.G,alarms(cols))');
end
raw=buildPayoffDistance(E.Neighbors,E.Utility,double(D(alarms,:)),alarms,E.Model);
C=struct('AlarmNodes',alarms,'Distance',D,'RawPayoff',raw);
end

function Dpay = buildPayoffDistance( ...
    nb,utility,H,observedNodes,model)

n = length(observedNodes);

affinity = zeros(n);

for i = 1:n

    affinity(i,i) = 1;
    pathSums=localPathUtility(nb,utility,observedNodes(i),model.maximumLocalHops);

    for j = i+1:n

        h = H(i,j);

        if ~isfinite(h)

            affinityValue = realmin;

        elseif h <= model.maximumLocalHops

            pathUtility=pathSums(observedNodes(j))/(h+1);
            affinityValue=exp(-h/model.payoffDistanceScale) ...
                *(model.minimumLocalAffinity+(1-model.minimumLocalAffinity)*pathUtility);

        else
            % Continue distance decay instead of assigning every
            % nonlocal pair exactly the same affinity.
            affinityValue = ...
                model.distantAffinityFactor ...
                *exp(-h/model.payoffDistanceScale);
        end

        affinityValue = ...
            min(max(affinityValue,realmin),1);

        affinity(i,j) = affinityValue;
        affinity(j,i) = affinityValue;
    end
end

Dpay = -log(max(affinity,realmin));
Dpay(1:n+1:end) = 0;


end

%% ========================================================================
% Initialize payoff medoids
%% ========================================================================
function labels = initializePayoffMedoids( ...
    Dpay,K,randomSeed)

stream = RandStream('mt19937ar','Seed',mod(randomSeed,2^32));

n = size(Dpay,1);
medoids = zeros(K,1);

medoids(1) = randi(stream,n);

for k = 2:K

    minDistance = inf(n,1);

    for q = 1:k-1
        minDistance = min( ...
            minDistance,Dpay(:,medoids(q)));
    end

    minDistance(medoids(1:k-1)) = 0;

    probability = minDistance.^2;
    probability(~isfinite(probability)) = 0;

    available = setdiff((1:n)',medoids(1:k-1));

    if sum(probability) <= eps

        q = randi(stream,length(available));
        medoids(k) = available(q);

    else
        probability = probability/sum(probability);

        q = find(cumsum(probability) >= rand(stream),1);

        if isempty(q) || any(medoids(1:k-1) == q)
            q = available(randi(stream,length(available)));
        end

        medoids(k) = q;
    end
end

[~,labels] = min(Dpay(:,medoids),[],2);

for k = 1:K
    labels(medoids(k)) = k;
end

labels = repairEmptyClusters(labels,K,Dpay);

end

%% ========================================================================
% Refine payoff-topology partition
%% ========================================================================
function [labels,clusterModel,totalFit] = refinePartition( ...
    labels,K,observedNodes,D,Dpay,model)

n = length(labels);
previousObjective = inf;

for iteration = 1:model.maximumRefinementIterations

    clusterModel = fitClusterModels( ...
        labels,K,observedNodes,D,Dpay,model);

    assignmentCost = calculateAssignmentCosts( ...
        labels,K,observedNodes,D,Dpay,clusterModel,model);

    [~,newLabels] = min(assignmentCost,[],2);

    newLabels = repairEmptyClusters( ...
        newLabels,K,assignmentCost);

    currentObjective = 0;

    for i = 1:n
        currentObjective = currentObjective ...
            +assignmentCost(i,newLabels(i));
    end

    if isequal(newLabels,labels) || ...
            abs(previousObjective-currentObjective) <= ...
            model.improvementTolerance

        labels = newLabels;
        break;
    end

    labels = newLabels;
    previousObjective = currentObjective;
end

clusterModel = fitClusterModels( ...
    labels,K,observedNodes,D,Dpay,model);

assignmentCost = calculateAssignmentCosts( ...
    labels,K,observedNodes,D,Dpay,clusterModel,model);

totalFit = 0;

for i = 1:n
    totalFit = totalFit+assignmentCost(i,labels(i));
end

end

%% ========================================================================
% Fit medoids and topology-based latent sources
%% ========================================================================
function clusterModel = fitClusterModels( ...
    labels,K,observedNodes,D,Dpay,model)

template = struct( ...
    'SourceNode',nan, ...
    'MedoidIndex',nan, ...
    'MedoidNode',nan, ...
    'SourceTopologyCost',inf);

clusterModel = repmat(template,K,1);

for k = 1:K

    members = find(labels == k);

    if isempty(members)
        continue;
    end

    withinCost = sum(Dpay(members,members),2);

    [~,q] = min(withinCost);
    medoidIndex = members(q);

    % 距离阈值的并集恰好等于原逐层邻域搜索得到的候选集。
    % find按节点ID排序，min在并列时仍选最小ID，保持原选择规则。
    candidates=find(any(D(:,members)<=model.sourceCandidateRadius,2));
    costs=sum(double(D(candidates,members)),2);
    [bestCost,q]=min(costs);bestSource=candidates(q);

    clusterModel(k).SourceNode = bestSource;
    clusterModel(k).MedoidIndex = medoidIndex;
    clusterModel(k).MedoidNode = observedNodes(medoidIndex);
    clusterModel(k).SourceTopologyCost = bestCost;
end

end

%% ========================================================================
% Assignment costs
%% ========================================================================
function cost = calculateAssignmentCosts( ...
    labels,K,observedNodes,D,Dpay,clusterModel,model)

n = length(labels);
cost = inf(n,K);

for k = 1:K

    members = find(labels == k);

    if isempty(members)
        continue;
    end

    medoid = clusterModel(k).MedoidIndex;
    source = clusterModel(k).SourceNode;

    pairCost=mean(Dpay(:,members),2);
    medoidCost=Dpay(:,medoid);
    sourceHops=double(D(source,:))';
    sourceCost=sourceHops/max(model.sourceDistanceScale,1);
    sourceCost(~isfinite(sourceHops))=model.maximumSourceCost;
    cost(:,k)=model.lambdaAssignmentPair*(.5*pairCost+.5*medoidCost) ...
        +model.lambdaAssignmentSource*sourceCost;
end

end

%% ========================================================================
% Repair empty clusters
%% ========================================================================
function labels = repairEmptyClusters(labels,K,cost)

labels = labels(:);
n = length(labels);

for emptyLabel = 1:K

    if any(labels == emptyLabel)
        continue;
    end

    sizes = accumarray(labels,1,[K,1]);
    [~,largest] = max(sizes);

    members = find(labels == largest);

    if isempty(members)
        labels(1) = emptyLabel;
        continue;
    end

    if size(cost,1) == n && size(cost,2) == K

        currentCost = cost(members,largest);

    elseif size(cost,1) == n && size(cost,2) == n

        currentCost = zeros(length(members),1);

        for q = 1:length(members)
            currentCost(q) = ...
                mean(cost(members(q),members));
        end

    else
        currentCost = (1:length(members))';
    end

    currentCost(~isfinite(currentCost)) = realmax;

    [~,q] = max(currentCost);
    labels(members(q)) = emptyLabel;
end

end

%% ========================================================================
% Estimate robust size prior
%% ========================================================================
function [priorMean,priorStd] = estimateSizePrior(sample,model)

sample = sample(isfinite(sample) & sample > 0);

if isempty(sample)
    priorMean = 10;
    priorStd = 5;
    return;
end

priorMean = median(sample);

robustStd = 1.4826*median(abs(sample-priorMean));

if ~isfinite(robustStd) || robustStd <= eps
    robustStd = std(sample);
end

if ~isfinite(robustStd) || robustStd <= eps
    robustStd = model.minimumPriorStd;
end

priorStd = max(robustStd,model.minimumPriorStd);

end

%% ========================================================================
% Normalize distance matrix
%% ========================================================================
function X = medianNormalize(X)

values = X(isfinite(X) & X > 0);

if isempty(values)
    return;
end

scale = median(values);

if ~isfinite(scale) || scale <= eps
    scale = 1;
end

finiteMask = isfinite(X);
X(finiteMask) = X(finiteMask)/scale;

end

%% ========================================================================
% Normalize vector
%% ========================================================================
function y = normalizeVector(x)

x = double(x(:));

minimumValue = min(x);
maximumValue = max(x);

if maximumValue-minimumValue <= eps
    y = 0.5*ones(size(x));
else
    y = (x-minimumValue) ...
        /(maximumValue-minimumValue);
end

end

%% ========================================================================
% Empirical quantile
%% ========================================================================
function value = empiricalQuantile(x,q)

x = sort(x(:));
q = min(max(q,0),1);

position = 1+(length(x)-1)*q;
lower = floor(position);
upper = ceil(position);

if lower == upper
    value = x(lower);
else
    weight = position-lower;
    value = (1-weight)*x(lower)+weight*x(upper);
end

end

function sums=localPathUtility(nb,u,root,maxHops)
% BFS spans shortest paths; it does not alter the graph used for core/scope inference.
N=numel(nb); depth=-ones(N,1); sums=zeros(N,1); queue=zeros(N,1);
depth(root)=0; sums(root)=u(root); queue(1)=root; first=1; last=1;
while first<=last
    v=queue(first); first=first+1;
    if depth(v)>=maxHops, continue; end
    next=nb{v}; next=next(depth(next)<0);
    depth(next)=depth(v)+1; sums(next)=sums(v)+u(next);
    queue(last+(1:numel(next)))=next; last=last+numel(next);
end
end
