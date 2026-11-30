function Results = validate_Proposed( ...
    A,phi,psi,IDS_theta,community_num,numberOfTrials,parallelConfig)
% VALIDATE_Proposed
% ========================================================================
% Parallel validation of proposed latent-source community
% decomposition with count-consistency regularization.
%
% Usage:
%   Results = validate_Proposed( ...
%       A,phi,psi,IDS_theta,community_num,numberOfTrials);
% ========================================================================

%% 1. Input validation

if nargin < 6
    error(['Six inputs are required: A, phi, psi, IDS_theta, ', ...
        'community_num, and numberOfTrials.']);
end

if ~ismatrix(A) || size(A,1) ~= size(A,2)
    error('A must be a square adjacency matrix.');
end

A = spones(sparse(A));
A = spones(A+A');
A = A-spdiags(diag(A),0,size(A,1),size(A,1));

G = graph(A);
N = numnodes(G);

phi = double(phi(:));
psi = double(psi(:));

if length(phi) ~= N || length(psi) ~= N
    error('The lengths of phi and psi must equal size(A,1).');
end

if any(~isfinite(phi)) || any(phi < 0)
    error('phi must contain finite and nonnegative values.');
end

if any(~isfinite(psi))
    error('psi contains NaN or Inf.');
end

if any(psi < 0 | psi > 1)
    warning('psi is truncated to [0,1].');
    psi = min(max(psi,0),1);
end

if ~isnumeric(IDS_theta) || ~isreal(IDS_theta) || ...
        ~isvector(IDS_theta) || numel(IDS_theta) ~= N
    error('IDS_theta must be a real N-element numeric vector.');
end
IDS_theta = double(IDS_theta(:));
if any(~isfinite(IDS_theta)) || any(IDS_theta < 0 | IDS_theta > 1)
    error('Every IDS_theta(i) must belong to [0,1].');
end

community_num = round(community_num);
numberOfTrials = round(numberOfTrials);

if community_num < 1 || numberOfTrials < 1
    error('community_num and numberOfTrials must be positive.');
end

NeighborList = cell(N,1);

for i = 1:N
    NeighborList{i} = find(A(i,:));
end

%% 2. Shortest paths

fprintf('Computing all-pairs shortest-path distances...\n');

timer = tic;
D = distances(G);

fprintf('Distance matrix completed in %.3f seconds.\n',toc(timer));

finiteDistances = D(isfinite(D));

if isempty(finiteDistances) || max(finiteDistances) < 1
    error('The network contains no valid inter-node paths.');
end

%% 3. Simulation parameters

sim = struct;

sim.theta = IDS_theta;
sim.meanTheta = mean(IDS_theta);

% Each APT compromises approximately 5% of network devices.
sim.nodesPerCampaign = max(5,round(0.05*N));

% Nominal observed-count target using the network-wide mean probability.
sim.targetObservedCount = round( ...
    sim.nodesPerCampaign*sim.meanTheta*community_num);

% Allow Bernoulli observation fluctuations.
sim.observedCountTolerance = max(2,round( ...
    0.10*sim.targetObservedCount));

sim.minimumSourceSeparationHops = 4;
sim.minimumObservedPerCampaign = 3;
sim.requireDisjointCampaigns = true;

% Retry limits.
sim.maximumTrialAttempts = 200;
sim.maximumSourceAttempts = 1000;
sim.maximumJointGrowthAttempts = 20;
sim.maximumObservationAttempts = 100;
sim.maximumOuterRetries = 5;

% Payoff-guided stochastic growth.
sim.growthRandomness = 0.20;
sim.frontierCandidateLimit = 50;
sim.depthPenalty = 0.03;
sim.competitionPenalty = 0.20;

sim.baseRandomSeed = 2025;

%% 4. Inference parameters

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

%% 5. Parallel configuration

if nargin<7||isempty(parallelConfig)
    parallelConfig=struct('enable',true,'maximumWorkers',4);
end

%% 6. Feasibility check

componentID = conncomp(G)';
componentSizes = accumarray(componentID,1);

requiredNodes = community_num*sim.nodesPerCampaign;
largestComponentSize = max(componentSizes);

fprintf('\n========================================================\n');
fprintf('Proposed configuration\n');
fprintf('========================================================\n');
fprintf('Network size             : %d\n',N);
fprintf('Mean IDS probability     : %.4f\n',sim.meanTheta);
fprintf('True community number    : %d\n',community_num);
fprintf('Attacked nodes/campaign  : %d\n',sim.nodesPerCampaign);
fprintf('Required attacked nodes  : %d\n',requiredNodes);
fprintf('Largest component size   : %d\n',largestComponentSize);
fprintf('Target observed count    : %d +/- %d\n', ...
    sim.targetObservedCount,sim.observedCountTolerance);
fprintf('Candidate K              : {%d,...,%d}\n', ...
    model.Kmin,model.Kmax);
fprintf('========================================================\n');

if largestComponentSize < requiredNodes
    error(['The largest connected component contains %d nodes, ', ...
        'but %d nodes are required for %d disjoint campaigns.'], ...
        largestComponentSize,requiredNodes,community_num);
end

%% 7. Initialize parallel pool

[workers,~]=exp_parallel_workers(parallelConfig,numberOfTrials);
useParallel=workers>0;
numberOfWorkers=max(1,workers);
fprintf('Proposed worker limit: %d (0 means serial).\n',workers);

%% 8. Simulate multi-APT observations

Simulation = cell(numberOfTrials,1);
SimulationErrors = cell(numberOfTrials,1);

fprintf('\nSimulating %d trials...\n',numberOfTrials);

simulationTimer = tic;

if useParallel

    constantData = parallel.pool.Constant(@() struct( ...
        'G',G, ...
        'NeighborList',{NeighborList}, ...
        'D',D, ...
        'phi',phi, ...
        'psi',psi));

    parfor (trial = 1:numberOfTrials,workers)

        localData = constantData.Value;

        [Simulation{trial},SimulationErrors{trial}] = ...
            runSimulationSafely( ...
            trial,localData.G,localData.NeighborList, ...
            localData.D,localData.phi,localData.psi, ...
            community_num,sim);
    end

    delete(constantData);

else
    for trial = 1:numberOfTrials

        [Simulation{trial},SimulationErrors{trial}] = ...
            runSimulationSafely( ...
            trial,G,NeighborList,D,phi,psi, ...
            community_num,sim);

        if mod(trial,max(1,round(numberOfTrials/10))) == 0
            fprintf('Simulation progress: %d/%d\n', ...
                trial,numberOfTrials);
        end
    end
end

totalSimulationTime = toc(simulationTimer);

failedTrials = find(cellfun(@(x) ~isempty(x), ...
    SimulationErrors));

if ~isempty(failedTrials)
    firstFailure = failedTrials(1);

    error('Simulation trial %d failed:\n%s', ...
        firstFailure,SimulationErrors{firstFailure});
end

fprintf('Simulation completed in %.3f seconds.\n', ...
    totalSimulationTime);

%% 9. Leave-one-trial-out size prior

totalSizeRecords = numberOfTrials*community_num;

historicalSizes = zeros(totalSizeRecords,1);
historicalOwners = zeros(totalSizeRecords,1);

recordStart = 1;

for trial = 1:numberOfTrials

    currentSizes = ...
        Simulation{trial}.ObservedCommunitySizes(:);

    currentCount = length(currentSizes);
    recordEnd = recordStart+currentCount-1;

    historicalSizes(recordStart:recordEnd) = currentSizes;
    historicalOwners(recordStart:recordEnd) = trial;

    recordStart = recordEnd+1;
end

historicalSizes = historicalSizes(1:recordStart-1);
historicalOwners = historicalOwners(1:recordStart-1);

%% 10. Run Proposed inference

Inference = cell(numberOfTrials,1);
InferenceErrors = cell(numberOfTrials,1);

fprintf('\nRunning Proposed inference...\n');

inferenceTimer = tic;

if useParallel

    constantData = parallel.pool.Constant(@() struct( ...
        'G',G,'D',D,'phi',phi,'psi',psi));

    parfor (trial = 1:numberOfTrials,workers)

        localData = constantData.Value;

        priorSample = historicalSizes( ...
            historicalOwners ~= trial);

        [Inference{trial},InferenceErrors{trial}] = ...
            runInferenceSafely( ...
            trial,Simulation{trial}, ...
            localData.G,localData.D, ...
            localData.phi,localData.psi, ...
            priorSample,model);
    end

    delete(constantData);

else
    for trial = 1:numberOfTrials

        priorSample = historicalSizes( ...
            historicalOwners ~= trial);

        [Inference{trial},InferenceErrors{trial}] = ...
            runInferenceSafely( ...
            trial,Simulation{trial}, ...
            G,D,phi,psi,priorSample,model);

        if mod(trial,max(1,round(numberOfTrials/10))) == 0
            fprintf('Inference progress: %d/%d\n', ...
                trial,numberOfTrials);
        end
    end
end

totalInferenceTime = toc(inferenceTimer);

failedTrials = find(cellfun(@(x) ~isempty(x), ...
    InferenceErrors));

if ~isempty(failedTrials)
    firstFailure = failedTrials(1);

    error('Inference trial %d failed:\n%s', ...
        firstFailure,InferenceErrors{firstFailure});
end

fprintf('Inference completed in %.3f seconds.\n', ...
    totalInferenceTime);

%% 11. Collect trial-level results

TrialID = (1:numberOfTrials)';
Method = repmat("Proposed",numberOfTrials,1);

% IDSTheta now stores the mean; the full vector is retained in sim.theta.
IDSTheta = sim.meanTheta*ones(numberOfTrials,1);
TrueK = community_num*ones(numberOfTrials,1);

EstimatedK = zeros(numberOfTrials,1);
KCorrect = false(numberOfTrials,1);
KError = zeros(numberOfTrials,1);

ObservedCount = zeros(numberOfTrials,1);

ARI = zeros(numberOfTrials,1);
NMI = zeros(numberOfTrials,1);
PairwiseF1 = zeros(numberOfTrials,1);

SimulationTime = zeros(numberOfTrials,1);
InferenceTime = zeros(numberOfTrials,1);

for trial = 1:numberOfTrials

    EstimatedK(trial) = Inference{trial}.EstimatedK;
    KCorrect(trial) = EstimatedK(trial) == community_num;
    KError(trial) = EstimatedK(trial)-community_num;

    ObservedCount(trial) = ...
        length(Simulation{trial}.ObservedNodes);

    ARI(trial) = Inference{trial}.ARI;
    NMI(trial) = Inference{trial}.NMI;
    PairwiseF1(trial) = Inference{trial}.PairwiseF1;

    SimulationTime(trial) = ...
        Simulation{trial}.SimulationTime;

    InferenceTime(trial) = ...
        Inference{trial}.InferenceTime;
end

TrialTable = table( ...
    TrialID,Method,IDSTheta,TrueK,EstimatedK, ...
    KCorrect,KError,ObservedCount, ...
    ARI,NMI,PairwiseF1,SimulationTime,InferenceTime);

%% 12. Summary

Summary = table( ...
    "Proposed", ...
    sim.meanTheta, ...
    community_num, ...
    numberOfTrials, ...
    useParallel, ...
    numberOfWorkers, ...
    mean(KCorrect), ...
    max(abs(KError)), ...
    mean(KError), ...
    mean(ARI), ...
    std(ARI), ...
    mean(NMI), ...
    mean(PairwiseF1), ...
    mean(ObservedCount), ...
    mean(SimulationTime), ...
    mean(InferenceTime), ...
    totalSimulationTime, ...
    totalInferenceTime, ...
    'VariableNames',{ ...
    'Method', ...
    'IDSTheta', ...
    'TrueCommunityCount', ...
    'NumberOfTrials', ...
    'UseParallel', ...
    'NumberOfWorkers', ...
    'KAccuracy', ...
    'K_MAE', ...
    'K_Bias', ...
    'MeanARI', ...
    'StdARI', ...
    'MeanNMI', ...
    'MeanPairwiseF1', ...
    'MeanObservedCount', ...
    'MeanSimulationTime', ...
    'MeanInferenceTime', ...
    'TotalSimulationTime', ...
    'TotalInferenceTime'});

fprintf('\n========================================================\n');
fprintf('Proposed validation results\n');
fprintf('========================================================\n');
fprintf('True K               : %d\n',community_num);
fprintf('K accuracy           : %.4f\n',mean(KCorrect));
fprintf('K MAE                : %.4f\n',mean(abs(KError)));
fprintf('K bias               : %.4f\n',mean(KError));
fprintf('Mean ARI             : %.4f\n',mean(ARI));
fprintf('Mean NMI             : %.4f\n',mean(NMI));
fprintf('Mean pairwise F1     : %.4f\n',mean(PairwiseF1));
fprintf('Mean observed count  : %.2f\n',mean(ObservedCount));
fprintf('========================================================\n');

disp(Summary);

%% 13. Save results

prefix = sprintf( ...
    'Proposed_thetaMean_%0.2f_K_%d', ...
    sim.meanTheta,community_num);

writetable(TrialTable,[prefix '_trials.csv']);
writetable(Summary,[prefix '_summary.csv']);

save([prefix '_results.mat'], ...
    'Simulation','Inference','TrialTable','Summary', ...
    'sim','model','parallelConfig','-v7.3');

%% 14. Return

Results = struct;

Results.Summary = Summary;
Results.TrialTable = TrialTable;
Results.Simulation = Simulation;
Results.Inference = Inference;

Results.Parameters.Simulation = sim;
Results.Parameters.Model = model;
Results.Parameters.Parallel = parallelConfig;
Results.Parameters.NodeDetectionProbability = sim.theta;

Results.Execution.UseParallel = useParallel;
Results.Execution.NumberOfWorkers = numberOfWorkers;
Results.Execution.TotalSimulationTime = totalSimulationTime;
Results.Execution.TotalInferenceTime = totalInferenceTime;

end

%% ========================================================================
% Safe simulation wrapper
%% ========================================================================
function [result,errorMessage] = runSimulationSafely( ...
    trial,G,NeighborList,D,phi,psi,trueK,sim)

result = struct;
errorMessage = '';

try
    success = false;
    lastReason = "";

    for outerRetry = 1:sim.maximumOuterRetries

        rng(sim.baseRandomSeed ...
            +trial+100000*outerRetry,'twister');

        current = simulateOneTrial( ...
            trial,G,NeighborList,D,phi,psi,trueK,sim);

        if current.Success
            result = current;
            success = true;
            break;
        end

        lastReason = current.FailureReason;
    end

    if ~success
        error('Trial %d failed: %s',trial,char(lastReason));
    end

catch ME
    result = struct('Success',false);
    errorMessage = getReport(ME,'basic','hyperlinks','off');
end

end

%% ========================================================================
% Simulate one multi-APT trial
%% ========================================================================
function result = simulateOneTrial( ...
    trial,G,NeighborList,D,phi,psi,trueK,sim)

timer = tic;

result = struct( ...
    'Success',false, ...
    'FailureReason',"", ...
    'SimulationTime',nan);

componentID = conncomp(G)';
componentSizes = accumarray(componentID,1);

requiredNodes = trueK*sim.nodesPerCampaign;

eligibleComponents = find( ...
    componentSizes >= requiredNodes);

if isempty(eligibleComponents)
    result.FailureReason = "No sufficiently large component.";
    result.SimulationTime = toc(timer);
    return;
end

for attempt = 1:sim.maximumTrialAttempts

    [sources,sourceSuccess] = selectSources( ...
        D,componentID,componentSizes, ...
        eligibleComponents,trueK,sim);

    if ~sourceSuccess
        continue;
    end

    selectedComponent = componentID(sources(1));
    componentNodes = find(componentID == selectedComponent);

    growthSuccess = false;

    for growthAttempt = 1:sim.maximumJointGrowthAttempts

        [Campaigns,currentSuccess] = growMultipleTrees( ...
            NeighborList,componentNodes,sources, ...
            phi,psi,sim.nodesPerCampaign,sim);

        if currentSuccess
            growthSuccess = true;
            break;
        end
    end

    if ~growthSuccess
        continue;
    end

    observationSuccess = false;

    for observationAttempt = 1:sim.maximumObservationAttempts

        allNodes = zeros(0,1);
        allLabels = zeros(0,1);
        observedSizes = zeros(trueK,1);

        currentCampaigns = Campaigns;
        valid = true;

        for k = 1:trueK

            treeNodes = Campaigns{k}.Nodes(:);

            detected = rand(length(treeNodes),1) < sim.theta(treeNodes);
            observed = treeNodes(detected);

            if length(observed) < sim.minimumObservedPerCampaign
                valid = false;
                break;
            end

            allNodes = [allNodes;observed]; %#ok<AGROW>
            allLabels = [allLabels; ...
                k*ones(length(observed),1)]; %#ok<AGROW>

            observedSizes(k) = length(observed);
            currentCampaigns{k}.ObservedNodes = observed;
        end

        if ~valid
            continue;
        end

        if abs(length(allNodes)-sim.targetObservedCount) > ...
                sim.observedCountTolerance
            continue;
        end

        if length(unique(allNodes)) ~= length(allNodes)
            continue;
        end

        Campaigns = currentCampaigns;
        observationSuccess = true;
        break;
    end

    if ~observationSuccess
        continue;
    end

    order = randperm(length(allNodes));

    result.Success = true;
    result.Trial = trial;
    result.Sources = sources(:);
    result.Campaigns = Campaigns;
    result.ObservedNodes = allNodes(order);
    result.TrueLabels = allLabels(order);
    result.ObservedCommunitySizes = observedSizes;
    result.SimulationTime = toc(timer);

    return;
end

result.FailureReason = "Maximum simulation attempts exceeded.";
result.SimulationTime = toc(timer);

end

%% ========================================================================
% Select separated sources
%% ========================================================================
function [sources,success] = selectSources( ...
    D,componentID,componentSizes,eligibleComponents,K,sim)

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
                all(D(candidate,selected) >= ...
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
treeParent = cell(K,1);
treeDepth = cell(K,1);

for k = 1:K

    reservedSource(sources(k)) = k;
    owner(sources(k)) = k;

    treeNodes{k} = sources(k);
    treeEdges{k} = zeros(0,2);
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

        [node,parent,found] = selectGrowthNode( ...
            k,treeNodes,treeDepth,owner,reservedSource, ...
            componentMask,NeighborList,utility,sim);

        if ~found
            continue;
        end

        owner(node) = k;
        treeNodes{k}(end+1,1) = node; %#ok<AGROW>
        treeEdges{k}(end+1,:) = [parent,node]; %#ok<AGROW>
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
        'Parent',treeParent{k}, ...
        'Depth',treeDepth{k});
end

allNodes = vertcat(treeNodes{:});
success = length(unique(allNodes)) == length(allNodes);

end

%% ========================================================================
% Select one growth node
%% ========================================================================
function [selectedNode,selectedParent,success] = ...
    selectGrowthNode( ...
    k,treeNodes,treeDepth,owner,reservedSource, ...
    componentMask,NeighborList,utility,sim)

selectedNode = nan;
selectedParent = nan;
success = false;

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
        nodeNeighbors = NeighborList{node};

        freeCount = sum( ...
            componentMask(nodeNeighbors) & ...
            owner(nodeNeighbors) == 0);

        otherOwners = owner(nodeNeighbors);

        competitionCount = sum( ...
            otherOwners ~= 0 & otherOwners ~= k);

        score = utility(node) ...
            -sim.depthPenalty*treeDepth{k}(parent) ...
            +0.03*log1p(freeCount) ...
            -sim.competitionPenalty*competitionCount ...
            +sim.growthRandomness*randn;

        candidateNodes(end+1,1) = node; %#ok<AGROW>
        candidateParents(end+1,1) = parent; %#ok<AGROW>
        candidateScores(end+1,1) = score; %#ok<AGROW>
    end
end

if isempty(candidateNodes)
    return;
end

uniqueNodes = unique(candidateNodes);
bestScores = zeros(length(uniqueNodes),1);
bestParents = zeros(length(uniqueNodes),1);

for i = 1:length(uniqueNodes)

    positions = find(candidateNodes == uniqueNodes(i));

    [bestScores(i),q] = max(candidateScores(positions));
    bestParents(i) = candidateParents(positions(q));
end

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
% Safe inference wrapper
%% ========================================================================
function [result,errorMessage] = runInferenceSafely( ...
    trial,simulation,G,D,phi,psi,priorSample,model)

result = struct;
errorMessage = '';

try
    result = inferOneTrial( ...
        trial,simulation,G,D,phi,psi,priorSample,model);

catch ME
    errorMessage = getReport(ME,'basic','hyperlinks','off');
end

end

%% ========================================================================
% Infer one trial
%% ========================================================================
function output = inferOneTrial( ...
    trial,simulation,G,D,phi,psi,priorSample,model)

timer = tic;

observedNodes = simulation.ObservedNodes(:);
trueLabels = simulation.TrueLabels(:);

n = length(observedNodes);
H = D(observedNodes,observedNodes);

Dpay = buildPayoffDistance( ...
    G,H,observedNodes,phi,psi,model);

Dpay = medianNormalize(Dpay);
Dpay(1:n+1:end) = 0;

[priorMean,priorStd] = estimateSizePrior( ...
    priorSample,model);

candidateK = model.Kmin:min(model.Kmax,n-1);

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
            labels0,K,observedNodes,G,D,Dpay,model);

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

metrics = evaluatePartition(trueLabels,estimatedLabels);

output = struct;

output.EstimatedK = estimatedK;
output.EstimatedLabels = estimatedLabels;

output.ARI = metrics.ARI;
output.NMI = metrics.NMI;
output.PairwiseF1 = metrics.PairwiseF1;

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
function Dpay = buildPayoffDistance( ...
    G,H,observedNodes,phi,psi,model)

n = length(observedNodes);

utility = normalizeVector( ...
    log1p(phi).*sqrt(max(psi,0)));

affinity = zeros(n);

for i = 1:n

    affinity(i,i) = 1;

    for j = i+1:n

        h = H(i,j);

        if ~isfinite(h)

            affinityValue = realmin;

        elseif h <= model.maximumLocalHops

            path = shortestpath( ...
                G,observedNodes(i),observedNodes(j));

            if isempty(path)
                affinityValue = realmin;
            else
                pathUtility = mean(utility(path));

                affinityValue = ...
                    exp(-h/model.payoffDistanceScale) ...
                    *(model.minimumLocalAffinity ...
                    +(1-model.minimumLocalAffinity) ...
                    *pathUtility);
            end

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

values = Dpay(isfinite(Dpay) & Dpay > 0);

if ~isempty(values)

    upper = empiricalQuantile( ...
        values,model.distanceWinsorQuantile);

    finiteMask = isfinite(Dpay);
    Dpay(finiteMask) = min(Dpay(finiteMask),upper);
end

end

%% ========================================================================
% Initialize payoff medoids
%% ========================================================================
function labels = initializePayoffMedoids( ...
    Dpay,K,randomSeed)

stream = RandStream('mt19937ar','Seed',randomSeed);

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
    labels,K,observedNodes,G,D,Dpay,model)

n = length(labels);
previousObjective = inf;

for iteration = 1:model.maximumRefinementIterations

    clusterModel = fitClusterModels( ...
        labels,K,observedNodes,G,D,Dpay,model);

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
    labels,K,observedNodes,G,D,Dpay,model);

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
    labels,K,observedNodes,G,D,Dpay,model)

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

    candidates = sourceCandidates( ...
        G,observedNodes(members), ...
        model.sourceCandidateRadius);

    bestSource = observedNodes(medoidIndex);
    bestCost = inf;

    for q = 1:length(candidates)

        source = candidates(q);
        hops = D(source,observedNodes(members));

        if any(~isfinite(hops))
            continue;
        end

        currentCost = sum(hops);

        if currentCost < bestCost
            bestCost = currentCost;
            bestSource = source;
        end
    end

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

    for i = 1:n

        pairCost = mean(Dpay(i,members));
        medoidCost = Dpay(i,medoid);

        sourceHops = D(source,observedNodes(i));

        if ~isfinite(sourceHops)
            sourceCost = model.maximumSourceCost;
        else
            sourceCost = sourceHops ...
                /max(model.sourceDistanceScale,1);
        end

        cost(i,k) = ...
            model.lambdaAssignmentPair ...
            *(0.5*pairCost+0.5*medoidCost) ...
            +model.lambdaAssignmentSource*sourceCost;
    end
end

end

%% ========================================================================
% Source candidate set
%% ========================================================================
function candidates = sourceCandidates(G,nodes,radius)

candidates = unique(nodes(:));
frontier = candidates;

for step = 1:radius

    newNodes = [];

    for i = 1:length(frontier)
        newNodes = [newNodes; ...
            neighbors(G,frontier(i))]; %#ok<AGROW>
    end

    newNodes = setdiff(unique(newNodes),candidates);
    candidates = union(candidates,newNodes);
    frontier = newNodes;

    if isempty(frontier)
        break;
    end
end

candidates = candidates(:);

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

%% ========================================================================
% Partition metrics
%% ========================================================================
function metrics = evaluatePartition(trueLabels,predictedLabels)

trueLabels = trueLabels(:);
predictedLabels = predictedLabels(:);

[~,~,trueLabels] = unique(trueLabels,'stable');
[~,~,predictedLabels] = unique(predictedLabels,'stable');

n = length(trueLabels);
trueK = max(trueLabels);
predictedK = max(predictedLabels);

contingency = accumarray( ...
    [trueLabels,predictedLabels],1,[trueK,predictedK]);

choose2 = @(x) x.*(x-1)/2;

samePairs = sum(choose2(contingency(:)));

trueSizes = sum(contingency,2);
predictedSizes = sum(contingency,1);

truePairs = sum(choose2(trueSizes));
predictedPairs = sum(choose2(predictedSizes));
totalPairs = choose2(n);

precision = samePairs/max(predictedPairs,eps);
recall = samePairs/max(truePairs,eps);

if precision+recall > 0
    pairwiseF1 = 2*precision*recall/(precision+recall);
else
    pairwiseF1 = 0;
end

expected = truePairs*predictedPairs/max(totalPairs,eps);
maximum = 0.5*(truePairs+predictedPairs);
denominator = maximum-expected;

if abs(denominator) <= eps
    ARI = double(partitionEquivalent( ...
        trueLabels,predictedLabels));
else
    ARI = (samePairs-expected)/denominator;
end

joint = contingency/max(n,1);

pTrue = sum(joint,2);
pPredicted = sum(joint,1);

entropyTrue = entropyValue(pTrue);
entropyPredicted = entropyValue(pPredicted);

mutualInformation = 0;

for i = 1:trueK
    for j = 1:predictedK

        p = joint(i,j);

        if p > 0
            mutualInformation = mutualInformation ...
                +p*log(p/(pTrue(i)*pPredicted(j)));
        end
    end
end

if entropyTrue+entropyPredicted <= eps
    NMI = 1;
else
    NMI = 2*mutualInformation ...
        /(entropyTrue+entropyPredicted);
end

metrics = struct( ...
    'ARI',ARI, ...
    'NMI',NMI, ...
    'PairwiseF1',pairwiseF1);

end

function value = partitionEquivalent(x,y)

value = isequal( ...
    x(:) == x(:)', ...
    y(:) == y(:)');

end

function value = entropyValue(p)

p = p(p > 0);
value = -sum(p.*log(p));

end