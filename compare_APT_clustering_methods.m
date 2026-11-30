function Comparison = compare_APT_clustering_methods(varargin)
% The action API runs the original benchmarks without file export or truth.
if nargin>0 && (ischar(varargin{1}) || isstring(varargin{1}))
    Comparison=falseAlarmBaselineAction(varargin{:});
    return;
end
if nargin<5,error('Five numeric inputs are required.');end
A=varargin{1};phi=varargin{2};psi=varargin{3};ProposedResults=varargin{4};
trueK=varargin{5};parallelConfig=[];
if nargin>=6,parallelConfig=varargin{6};end
% COMPARE_APT_CLUSTERING_METHODS
% ========================================================================
% Compare the proposed Proposed method with:
%   1. K-means
%   2. Louvain
%   3. Girvan-Newman
%   4. Spectral clustering
%
% Important setting:
%   K-means is directly supplied with the ground-truth number of APT
%   campaigns. The other baseline algorithms retain their original
%   community-number determination mechanisms.
%
% All methods are evaluated on exactly the same IDS-observed devices.
%
% Inputs:
%   A               : network adjacency matrix
%   phi             : device values
%   psi             : device compromise probabilities
%   ProposedResults : output returned by validate_Proposed
%   trueK           : ground-truth number of APT campaigns
%
% Output:
%   Comparison.TrialTable
%   Comparison.Summary
%   Comparison.BaselineInference
%   Comparison.Parameters
%
% K-means requires the Statistics and Machine Learning Toolbox.
% ========================================================================

%% 1. Validate inputs

if nargin < 5
    error(['Five inputs are required: A, phi, psi, ', ...
        'ProposedResults, and trueK.']);
end

if ~isfield(ProposedResults,'Simulation') || ...
        ~isfield(ProposedResults,'Inference')
    error(['ProposedResults must contain Simulation and ', ...
        'Inference fields.']);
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
psi = min(max(double(psi(:)),0),1);

if length(phi) ~= N || length(psi) ~= N
    error('The dimensions of A, phi, and psi are inconsistent.');
end

trueK = round(trueK);

if ~isscalar(trueK) || ~isfinite(trueK) || trueK < 1
    error('trueK must be a positive integer.');
end

Simulation = ProposedResults.Simulation;
ProposedInference = ProposedResults.Inference;

numberOfTrials = length(Simulation);

if length(ProposedInference) ~= numberOfTrials
    error(['ProposedResults.Simulation and ProposedResults.Inference ', ...
        'must contain the same number of trials.']);
end

if nargin<6||isempty(parallelConfig)
 parallelConfig=clustering_parallel_config();
end
workers=exp_parallel_workers(parallelConfig,numberOfTrials);

%% 2. Baseline parameters

parameters=defaultBaselineParameters();

methodNames = [
    "Proposed"
    "K-means"
    "Louvain"
    "Girvan-Newman"
    "Spectral"
    ];

numberOfMethods = length(methodNames);

%% 3. Preallocate trial-level results

totalRows = numberOfTrials*numberOfMethods;

TrialID = zeros(totalRows,1);
Method = strings(totalRows,1);

TrueK = trueK*ones(totalRows,1);
EstimatedK = zeros(totalRows,1);
KCorrect = false(totalRows,1);
KError = zeros(totalRows,1);

% This variable distinguishes supplied K from estimated K.
KExternallyProvided = false(totalRows,1);

ObservedCount = zeros(totalRows,1);

ARI = zeros(totalRows,1);
NMI = zeros(totalRows,1);
PairwiseF1 = zeros(totalRows,1);
Runtime = zeros(totalRows,1);

fprintf('\n');
fprintf('============================================================\n');
fprintf('APT clustering-method comparison\n');
fprintf('============================================================\n');
fprintf('Number of trials : %d\n',numberOfTrials);
fprintf('Ground-truth K   : %d\n',trueK);
fprintf('Candidate K      : {%d,...,%d}\n', ...
    parameters.Kmin,parameters.Kmax);
fprintf('K-means setting  : ground-truth K is supplied\n');
fprintf('============================================================\n');

%% 4. Run all methods

rowIndex = 0;

% Each trial runs all benchmarks on the same observations, with original seeds.
outputs=cell(numberOfTrials,1);inferred=cell(numberOfTrials,1);
queue=exp_parallel_progress('Baseline trials',numberOfTrials,workers);
parfor (trial=1:numberOfTrials,workers)
 [outputs{trial},inferred{trial}]=runBaselineTrial(G,phi,psi,Simulation{trial}, ...
  ProposedInference{trial},trueK,parameters,trial,numberOfMethods);
 if ~isempty(queue),send(queue,1);end
end
BaselineInference=inferred;
% Cheap scoring and file exports stay on the client, in original trial order.
for trial=1:numberOfTrials
 trialOutputs=outputs{trial};trueLabels=Simulation{trial}.TrueLabels(:);
 n=numel(Simulation{trial}.ObservedNodes);
    %% 4.8 Evaluate all methods

    for methodIndex = 1:numberOfMethods

        rowIndex = rowIndex+1;

        output = trialOutputs{methodIndex};
        predictedLabels = output.Labels(:);

        if length(predictedLabels) ~= n
            error(['Trial %d, method %s: the number of predicted ', ...
                'labels differs from the number of observed devices.'], ...
                trial,char(methodNames(methodIndex)));
        end

        predictedLabels = compactLabels(predictedLabels);
        actualPredictedK = numel(unique(predictedLabels));

        if actualPredictedK ~= output.EstimatedK
            error(['Trial %d, method %s: EstimatedK=%d, whereas ', ...
                'the labels contain %d nonempty communities.'], ...
                trial,char(methodNames(methodIndex)), ...
                output.EstimatedK,actualPredictedK);
        end

        metrics = evaluatePartitionLocal( ...
            trueLabels,predictedLabels);

        TrialID(rowIndex) = trial;
        Method(rowIndex) = methodNames(methodIndex);

        TrueK(rowIndex) = trueK;
        EstimatedK(rowIndex) = output.EstimatedK;

        KCorrect(rowIndex) = ...
            output.EstimatedK == trueK;

        KError(rowIndex) = ...
            output.EstimatedK-trueK;

        if isfield(output,'ProvidedK')
            KExternallyProvided(rowIndex) = output.ProvidedK;
        end

        ObservedCount(rowIndex) = n;

        ARI(rowIndex) = metrics.ARI;
        NMI(rowIndex) = metrics.NMI;
        PairwiseF1(rowIndex) = metrics.PairwiseF1;
        Runtime(rowIndex) = output.Runtime;

        % Explicit validation of the K-means setting.
        if methodNames(methodIndex) == "K-means"

            if ~output.ProvidedK
                error('K-means did not report externally supplied K.');
            end

            if output.EstimatedK ~= trueK
                error(['Trial %d: K-means was supplied with K=%d ', ...
                    'but returned EstimatedK=%d.'], ...
                    trial,trueK,output.EstimatedK);
            end

            if ~KCorrect(rowIndex)
                error('K-means KCorrect must equal true.');
            end
        end
    end
end

%% 5. Construct trial-level table

TrialTable = table( ...
    TrialID,Method,TrueK,EstimatedK,KCorrect,KError, ...
    KExternallyProvided,ObservedCount, ...
    ARI,NMI,PairwiseF1,Runtime);

%% 6. Construct method-level summary

Method = methodNames;
NumberOfTrials = numberOfTrials*ones(numberOfMethods,1);

KAccuracy = zeros(numberOfMethods,1);
K_MAE = zeros(numberOfMethods,1);
K_Bias = zeros(numberOfMethods,1);

MeanARI = zeros(numberOfMethods,1);
StdARI = zeros(numberOfMethods,1);

MeanNMI = zeros(numberOfMethods,1);
StdNMI = zeros(numberOfMethods,1);

MeanPairwiseF1 = zeros(numberOfMethods,1);
StdPairwiseF1 = zeros(numberOfMethods,1);

MeanRuntime = zeros(numberOfMethods,1);

KSetting = strings(numberOfMethods,1);

for methodIndex = 1:numberOfMethods

    mask = TrialTable.Method == methodNames(methodIndex);

    KAccuracy(methodIndex) = ...
        mean(TrialTable.KCorrect(mask));

    K_MAE(methodIndex) = ...
        mean(abs(TrialTable.KError(mask)));

    K_Bias(methodIndex) = ...
        mean(TrialTable.KError(mask));

    MeanARI(methodIndex) = ...
        mean(TrialTable.ARI(mask));

    StdARI(methodIndex) = ...
        std(TrialTable.ARI(mask));

    MeanNMI(methodIndex) = ...
        mean(TrialTable.NMI(mask));

    StdNMI(methodIndex) = ...
        std(TrialTable.NMI(mask));

    MeanPairwiseF1(methodIndex) = ...
        mean(TrialTable.PairwiseF1(mask));

    StdPairwiseF1(methodIndex) = ...
        std(TrialTable.PairwiseF1(mask));

    MeanRuntime(methodIndex) = ...
        mean(TrialTable.Runtime(mask),'omitnan');

    if methodNames(methodIndex) == "K-means"
        KSetting(methodIndex) = "Ground-truth K supplied";
    else
        KSetting(methodIndex) = "K estimated";
    end
end

Summary = table( ...
    Method,KSetting,NumberOfTrials, ...
    KAccuracy,K_MAE,K_Bias, ...
    MeanARI,StdARI, ...
    MeanNMI,StdNMI, ...
    MeanPairwiseF1,StdPairwiseF1, ...
    MeanRuntime);

%% 7. Verify that K-means K-accuracy equals one

kmeansMask = TrialTable.Method == "K-means";

assert(all(TrialTable.EstimatedK(kmeansMask) == ...
    TrialTable.TrueK(kmeansMask)), ...
    'K-means did not consistently use the supplied true K.');

assert(all(TrialTable.KCorrect(kmeansMask)), ...
    'K-means KCorrect contains false values.');

kmeansSummaryIndex = ...
    find(Summary.Method == "K-means",1);

assert(abs(Summary.KAccuracy(kmeansSummaryIndex)-1) <= eps, ...
    'The K-means K-accuracy is not one.');

%% 8. Display and save results

fprintf('\n');
fprintf('============================================================\n');
fprintf('Clustering comparison results\n');
fprintf('============================================================\n');

disp(Summary);

fprintf(['Note: K-means K-accuracy equals one by construction ', ...
    'because the ground-truth K is supplied.\n']);

prefix = sprintf( ...
    'APT_clustering_comparison_K_%d',trueK);

writetable(TrialTable,[prefix '_trials.csv']);
writetable(Summary,[prefix '_summary.csv']);

save([prefix '_results.mat'], ...
    'TrialTable','Summary','BaselineInference', ...
    'parameters','methodNames','-v7.3');

%% 9. Create comparison figure

% createComparisonFigure(Summary,prefix);

%% 10. Return

Comparison = struct;

Comparison.TrialTable = TrialTable;
Comparison.Summary = Summary;
Comparison.BaselineInference = BaselineInference;
Comparison.Parameters = parameters;
Comparison.Execution=struct('UseParallel',workers>0,'Workers',workers);

end

%% ========================================================================
% Construct the common observed-device graph
%% ========================================================================

function [trialOutputs,baseline]=runBaselineTrial(G,phi,psi,simulation,proposedInference,trueK,parameters,trial,numberOfMethods)


    if isempty(simulation) || ...
            ~isfield(simulation,'ObservedNodes') || ...
            ~isfield(simulation,'TrueLabels')
        error('Simulation trial %d is invalid.',trial);
    end

    observedNodes = simulation.ObservedNodes(:);
    trueLabels = simulation.TrueLabels(:);

    n = length(observedNodes);

    if n < trueK
        error(['Trial %d contains only %d observed devices, which is ', ...
            'smaller than the ground-truth K=%d.'],trial,n,trueK);
    end

    if length(trueLabels) ~= n
        error('Trial %d has inconsistent nodes and labels.',trial);
    end

    candidateK = parameters.Kmin:min(parameters.Kmax,n);

    %% 4.1 Construct a common observed-device graph

    [W,X] = constructObservedGraph( ...
        G,observedNodes,phi,psi,parameters);

    trialOutputs = cell(numberOfMethods,1);

    %% 4.2 Proposed Proposed method

    proposedOutput = struct;

    proposedOutput.Labels = ...
        proposedInference.EstimatedLabels(:);

    proposedOutput.EstimatedK = ...
        proposedInference.EstimatedK;

    proposedOutput.ProvidedK = false;

    if isfield(proposedInference,'InferenceTime')
        proposedOutput.Runtime = ...
            proposedInference.InferenceTime;
    else
        proposedOutput.Runtime = nan;
    end

    trialOutputs{1} = proposedOutput;

    %% 4.3 K-means with the ground-truth K

    randomSeed = ...
        parameters.baseRandomSeed+10000*trial+100;

    trialOutputs{2} = inferKMeansKnownK( ...
        X,trueK,parameters,randomSeed);

    %% 4.4 Louvain

    randomSeed = ...
        parameters.baseRandomSeed+10000*trial+200;

    trialOutputs{3} = inferLouvainBaseline( ...
        W,parameters,randomSeed);

    %% 4.5 Girvan-Newman

    trialOutputs{4} = inferGirvanNewmanBaseline( ...
        W,candidateK,parameters);

    %% 4.6 Spectral clustering

    randomSeed = ...
        parameters.baseRandomSeed+10000*trial+300;

    trialOutputs{5} = inferSpectralBaseline( ...
        W,candidateK,parameters,randomSeed);

    %% 4.7 Save baseline inference results

    baseline = struct( ...
        'ObservedNodes',observedNodes, ...
        'TrueLabels',trueLabels, ...
        'KMeans',trialOutputs{2}, ...
        'Louvain',trialOutputs{3}, ...
        'GirvanNewman',trialOutputs{4}, ...
        'Spectral',trialOutputs{5});


end

function [W,X] = constructObservedGraph( ...
    G,observedNodes,phi,psi,parameters)

n = length(observedNodes);

H = distances(G,observedNodes,observedNodes);

positiveDistances = H(isfinite(H) & H > 0);

if isempty(positiveDistances)
    distanceScale = 1;
else
    distanceScale = median(positiveDistances);
end

Wfull = zeros(n);

finiteMask = isfinite(H);

Wfull(finiteMask) = ...
    exp(-H(finiteMask)/max(distanceScale,eps));

Wfull(1:n+1:end) = 0;

%% Construct symmetric k-nearest-neighbor graph

neighborCount = min( ...
    parameters.numberOfNeighbors,n-1);

neighborMask = false(n);

for i = 1:n

    [~,order] = sort(Wfull(i,:),'descend');

    order(order == i) = [];
    order = order(Wfull(i,order) > 0);

    keepCount = min(neighborCount,length(order));

    if keepCount > 0
        neighborMask(i,order(1:keepCount)) = true;
    end
end

neighborMask = neighborMask | neighborMask';

W = Wfull.*neighborMask;
W = max(W,W');
W(1:n+1:end) = 0;

%% Repair isolated observed devices

for i = 1:n

    if sum(W(i,:)) > 0
        continue;
    end

    [maximumWeight,j] = max(Wfull(i,:));

    if maximumWeight > 0 && j ~= i
        W(i,j) = maximumWeight;
        W(j,i) = maximumWeight;
    end
end

W = sparse(W);

%% Construct K-means features

utility = ...
    log1p(phi(observedNodes)) ...
    .*psi(observedNodes).^parameters.alpha;

utility = normalizeVectorLocal(utility);

% Topological similarity profile and attack utility.
X = [full(W),utility];

featureMean = mean(X,1);
featureStd = std(X,0,1);

featureStd(~isfinite(featureStd) | featureStd <= eps) = 1;

X = (X-featureMean)./featureStd;
X(~isfinite(X)) = 0;

end

%% ========================================================================
% K-means supplied with the ground-truth K
%% ========================================================================
function output = inferKMeansKnownK( ...
    X,trueK,parameters,randomSeed)

timer = tic;

n = size(X,1);
K = round(trueK);

if K < 1 || K > n
    error('The supplied K=%d is invalid for n=%d devices.',K,n);
end

rng(randomSeed,'twister');

if K == 1

    labels = ones(n,1);

else

    labels = kmeans( ...
        X,K, ...
        'Distance','sqeuclidean', ...
        'Start','plus', ...
        'Replicates',parameters.kmeansRestarts, ...
        'MaxIter',parameters.kmeansMaxIterations, ...
        'EmptyAction','singleton');
end

labels = compactLabels(labels);

actualK = numel(unique(labels));

if actualK ~= K
    error(['K-means was supplied with K=%d but returned %d ', ...
        'nonempty clusters.'],K,actualK);
end

output = struct;

output.Labels = labels;

% K is supplied rather than estimated.
output.EstimatedK = K;
output.ActualK = actualK;
output.ProvidedK = true;

output.Runtime = toc(timer);

end

%% ========================================================================
% Spectral clustering with robust unsupervised K selection
%% ========================================================================
function output = inferSpectralBaseline( ...
    W,candidateK,parameters,randomSeed)

timer = tic;

n = size(W,1);

if n < 1
    error('The spectral-clustering graph is empty.');
end

candidateK = candidateK(:);
candidateK = candidateK( ...
    candidateK >= 1 & candidateK <= n);

if isempty(candidateK)
    error('No valid candidate community number is available.');
end

maximumK = max(candidateK);

%% Construct the normalized affinity matrix

W = sparse(W);
W = max(W,W');
W(1:n+1:end) = 0;

degree = full(sum(W,2));

% Isolated nodes should normally have been repaired when W was built.
% The eps safeguard nevertheless prevents division by zero.
inverseSqrtDegree = zeros(n,1);

positiveDegree = degree > eps;
inverseSqrtDegree(positiveDegree) = ...
    1./sqrt(degree(positiveDegree));

degreeMatrix = spdiags( ...
    inverseSqrtDegree,0,n,n);

normalizedAffinity = ...
    degreeMatrix*W*degreeMatrix;

normalizedAffinity = ...
    (normalizedAffinity+normalizedAffinity')/2;

%% Robustly compute the leading eigenvectors

fullEigenThreshold = 1000;

if n <= fullEigenThreshold

    % Full decomposition is robust and sufficiently fast for the
    % relatively small IDS-observed device graphs.
    [allVectors,allValues] = eig( ...
        full(normalizedAffinity),'vector');

    allVectors = real(allVectors);
    allValues = real(allValues);

    if any(~isfinite(allVectors(:))) || ...
            any(~isfinite(allValues(:)))
        error('Full eigendecomposition returned NaN or Inf.');
    end

    [~,order] = sort(allValues,'descend');

    eigenvectors = ...
        allVectors(:,order(1:maximumK));

else

    options = struct;
    options.isreal = true;
    options.tol = 1e-9;
    options.maxit = 5000;
    options.p = min(n,max(20,2*maximumK+1));

    decompositionValid = false;

    try
        [currentVectors,currentValues,flag] = eigs( ...
            normalizedAffinity,maximumK, ...
            'largestreal',options);

        currentVectors = real(currentVectors);
        currentValues = real(diag(currentValues));

        decompositionValid = ...
            flag == 0 && ...
            size(currentVectors,2) == maximumK && ...
            all(isfinite(currentVectors(:))) && ...
            all(isfinite(currentValues));

    catch ME
        warning(ME.identifier,'Spectral eigs computation failed: %s',ME.message);
    end

    if decompositionValid

        [~,order] = sort(currentValues,'descend');
        eigenvectors = currentVectors(:,order);

    else
        warning(['Not all requested eigenvectors converged. ', ...
            'The full eigendecomposition is used instead.']);

        [allVectors,allValues] = eig( ...
            full(normalizedAffinity),'vector');

        allVectors = real(allVectors);
        allValues = real(allValues);

        if any(~isfinite(allVectors(:))) || ...
                any(~isfinite(allValues))
            error('The fallback eigendecomposition returned NaN or Inf.');
        end

        [~,order] = sort(allValues,'descend');

        eigenvectors = ...
            allVectors(:,order(1:maximumK));
    end
end

%% Generate a partition for every candidate K

candidateScores = -inf(length(candidateK),1);
candidateLabels = cell(length(candidateK),1);

for candidateIndex = 1:length(candidateK)

    K = candidateK(candidateIndex);

    if K == 1

        labels = ones(n,1);

    else

        embedding = eigenvectors(:,1:K);

        % Normalize each row of the spectral embedding.
        rowNorm = sqrt(sum(embedding.^2,2));
        rowNorm(~isfinite(rowNorm) | rowNorm <= eps) = 1;

        embedding = embedding./rowNorm;
        embedding(~isfinite(embedding)) = 0;

        rng(randomSeed+K,'twister');

        labels = kmeans( ...
            embedding,K, ...
            'Distance','sqeuclidean', ...
            'Replicates',parameters.spectralRestarts, ...
            'MaxIter',parameters.kmeansMaxIterations, ...
            'Start','plus', ...
            'EmptyAction','singleton');
    end

    labels = compactLabels(labels);

    candidateLabels{candidateIndex} = labels;

    candidateScores(candidateIndex) = ...
        modularityScore(W,labels);
end

%% Select K according to modularity

selectedIndex = selectBestCandidate( ...
    candidateScores,candidateK);

selectedLabels = ...
    compactLabels(candidateLabels{selectedIndex});

output = struct;
output.Labels = selectedLabels;
output.EstimatedK = numel(unique(selectedLabels));
output.ProvidedK = false;
output.CandidateK = candidateK;
output.CandidateScores = candidateScores;
output.Runtime = toc(timer);

end

%% ========================================================================
% Louvain community detection
%% ========================================================================
function output = inferLouvainBaseline( ...
    W,parameters,randomSeed)

timer = tic;

rng(randomSeed,'twister');

labels = louvainMultilevel( ...
    W,parameters.louvainMaximumLevels, ...
    parameters.louvainMaximumSweeps, ...
    parameters.louvainTolerance);

if max(labels) > parameters.Kmax
    labels = mergeCommunitiesToK( ...
        W,labels,parameters.Kmax);
end

labels = compactLabels(labels);

output = struct;
output.Labels = labels;
output.EstimatedK = numel(unique(labels));
output.ProvidedK = false;
output.Modularity = modularityScore(W,labels);
output.Runtime = toc(timer);

end

%% ========================================================================
% Multilevel Louvain procedure
%% ========================================================================
function finalLabels = louvainMultilevel( ...
    W,maximumLevels,maximumSweeps,tolerance)

originalN = size(W,1);
originalToCurrent = (1:originalN)';
currentW = sparse(W);

for level = 1:maximumLevels

    levelLabels = louvainLocalMoving( ...
        currentW,maximumSweeps,tolerance);

    levelLabels = compactLabels(levelLabels);
    numberOfCommunities = max(levelLabels);

    originalToCurrent = ...
        levelLabels(originalToCurrent);

    originalToCurrent = ...
        compactLabels(originalToCurrent);

    if numberOfCommunities == size(currentW,1)
        break;
    end

    membership = sparse( ...
        1:size(currentW,1), ...
        levelLabels,1, ...
        size(currentW,1), ...
        numberOfCommunities);

    currentW = membership'*currentW*membership;
    currentW = (currentW+currentW')/2;

    if numberOfCommunities <= 1
        break;
    end
end

finalLabels = compactLabels(originalToCurrent);

end

%% ========================================================================
% Louvain local-moving phase
%% ========================================================================
function labels = louvainLocalMoving( ...
    W,maximumSweeps,tolerance)

n = size(W,1);
labels = (1:n)';

degree = full(sum(W,2));
totalWeight2 = sum(degree);

if totalWeight2 <= eps
    labels = ones(n,1);
    return;
end

communityDegree = degree;

for sweep = 1:maximumSweeps

    changed = false;
    nodeOrder = randperm(n);

    for orderIndex = 1:n

        i = nodeOrder(orderIndex);
        oldCommunity = labels(i);
        nodeDegree = degree(i);

        neighborNodes = find(W(i,:) > 0);

        candidateCommunities = unique( ...
            [oldCommunity;labels(neighborNodes)]);

        communityDegree(oldCommunity) = ...
            communityDegree(oldCommunity)-nodeDegree;

        bestCommunity = oldCommunity;
        bestGain = -inf;

        for candidateIndex = 1:length(candidateCommunities)

            candidateCommunity = ...
                candidateCommunities(candidateIndex);

            weightToCommunity = full(sum( ...
                W(i,labels == candidateCommunity)));

            gain = weightToCommunity ...
                -nodeDegree*communityDegree(candidateCommunity) ...
                /totalWeight2;

            if gain > bestGain+tolerance
                bestGain = gain;
                bestCommunity = candidateCommunity;
            end
        end

        labels(i) = bestCommunity;

        communityDegree(bestCommunity) = ...
            communityDegree(bestCommunity)+nodeDegree;

        if bestCommunity ~= oldCommunity
            changed = true;
        end
    end

    labels = compactLabels(labels);

    numberOfCommunities = max(labels);

    communityDegree = accumarray( ...
        labels,degree,[numberOfCommunities,1]);

    if ~changed
        break;
    end
end

end

%% ========================================================================
% Girvan-Newman community detection
%% ========================================================================
function output = inferGirvanNewmanBaseline( ...
    W,candidateK,parameters)

timer = tic;

n = size(W,1);

B = double(W > 0);
B = double((B+B') > 0);
B(1:n+1:end) = 0;

originalW = W;

candidateScores = -inf(length(candidateK),1);
candidateLabels = cell(length(candidateK),1);

currentLabels = compactLabels(conncomp(graph(B))');
currentK = max(currentLabels);

position = find(candidateK == currentK,1);

if ~isempty(position)
    candidateLabels{position} = currentLabels;
    candidateScores(position) = ...
        modularityScore(originalW,currentLabels);
end

edgeRemovalCount = 0;
maximumRemovals = nnz(triu(B));

if isfinite(parameters.GNMaximumEdgeRemovals)
    maximumRemovals = min( ...
        maximumRemovals, ...
        parameters.GNMaximumEdgeRemovals);
end

while nnz(B) > 0 && ...
        currentK < max(candidateK) && ...
        edgeRemovalCount < maximumRemovals

    previousK = currentK;

    while currentK == previousK && ...
            nnz(B) > 0 && ...
            edgeRemovalCount < maximumRemovals

        edgeBetweenness = ...
            edgeBetweennessBrandes(B);

        upperBetweenness = ...
            triu(edgeBetweenness,1);

        maximumValue = max(upperBetweenness(:));

        if maximumValue <= 0 || ~isfinite(maximumValue)
            break;
        end

        [row,column] = find( ...
            upperBetweenness >= maximumValue-1e-12, ...
            1,'first');

        B(row,column) = 0;
        B(column,row) = 0;

        edgeRemovalCount = edgeRemovalCount+1;

        currentLabels = compactLabels( ...
            conncomp(graph(B))');

        currentK = max(currentLabels);
    end

    position = find(candidateK == currentK,1);

    if ~isempty(position)
        candidateLabels{position} = currentLabels;
        candidateScores(position) = ...
            modularityScore(originalW,currentLabels);
    end

    if currentK == previousK
        break;
    end
end

validIndices = find( ...
    ~cellfun(@isempty,candidateLabels));

if isempty(validIndices)

    finalLabels = ones(n,1);

else

    validScores = candidateScores(validIndices);
    validK = candidateK(validIndices);

    localIndex = selectBestCandidate( ...
        validScores,validK);

    selectedIndex = validIndices(localIndex);
    finalLabels = candidateLabels{selectedIndex};
end

finalLabels = compactLabels(finalLabels);

output = struct;
output.Labels = finalLabels;
output.EstimatedK = numel(unique(finalLabels));
output.ProvidedK = false;
output.CandidateK = candidateK(:);
output.CandidateScores = candidateScores;
output.Runtime = toc(timer);

end

%% ========================================================================
% Brandes edge-betweenness algorithm
%% ========================================================================
function edgeBetweenness = edgeBetweennessBrandes(B)

n = size(B,1);
edgeBetweenness = zeros(n);

for source = 1:n

    stack = zeros(n,1);
    stackLength = 0;

    predecessors = cell(n,1);
    sigma = zeros(n,1);
    distance = -ones(n,1);

    sigma(source) = 1;
    distance(source) = 0;

    queue = zeros(n,1);
    queueHead = 1;
    queueTail = 1;
    queue(queueTail) = source;

    while queueHead <= queueTail

        v = queue(queueHead);
        queueHead = queueHead+1;

        stackLength = stackLength+1;
        stack(stackLength) = v;

        neighborNodes = find(B(v,:) > 0);

        for neighborIndex = 1:length(neighborNodes)

            w = neighborNodes(neighborIndex);

            if distance(w) < 0
                queueTail = queueTail+1;
                queue(queueTail) = w;
                distance(w) = distance(v)+1;
            end

            if distance(w) == distance(v)+1
                sigma(w) = sigma(w)+sigma(v);
                predecessors{w}(end+1,1) = v; %#ok<AGROW>
            end
        end
    end

    dependency = zeros(n,1);

    for stackIndex = stackLength:-1:1

        w = stack(stackIndex);

        for predecessorIndex = 1:length(predecessors{w})

            v = predecessors{w}(predecessorIndex);

            if sigma(w) <= eps
                continue;
            end

            contribution = ...
                sigma(v)/sigma(w)*(1+dependency(w));

            edgeBetweenness(v,w) = ...
                edgeBetweenness(v,w)+contribution;

            edgeBetweenness(w,v) = ...
                edgeBetweenness(w,v)+contribution;

            dependency(v) = ...
                dependency(v)+contribution;
        end
    end
end

edgeBetweenness = edgeBetweenness/2;

end

%% ========================================================================
% Merge excessive Louvain communities
%% ========================================================================
function labels = mergeCommunitiesToK( ...
    W,labels,targetK)

labels = compactLabels(labels);

while max(labels) > targetK

    K = max(labels);
    sizes = accumarray(labels,1,[K,1]);

    [~,smallestCommunity] = min(sizes);

    members = find(labels == smallestCommunity);
    otherCommunities = setdiff((1:K)',smallestCommunity);

    connectionWeights = zeros( ...
        length(otherCommunities),1);

    for index = 1:length(otherCommunities)

        otherMembers = find( ...
            labels == otherCommunities(index));

        connectionWeights(index) = ...
            full(sum(sum(W(members,otherMembers))));
    end

    [maximumConnection,bestPosition] = ...
        max(connectionWeights);

    if maximumConnection <= 0
        [~,bestPosition] = max( ...
            sizes(otherCommunities));
    end

    destinationCommunity = ...
        otherCommunities(bestPosition);

    labels(members) = destinationCommunity;
    labels = compactLabels(labels);
end

end

%% ========================================================================
% Weighted modularity
%% ========================================================================
function Q = modularityScore(W,labels)

labels = compactLabels(labels);

degree = full(sum(W,2));
totalWeight2 = sum(degree);

if totalWeight2 <= eps
    Q = 0;
    return;
end

K = max(labels);
Q = 0;

for k = 1:K

    members = find(labels == k);

    internalWeight = ...
        full(sum(sum(W(members,members))));

    totalDegree = sum(degree(members));

    Q = Q ...
        +internalWeight/totalWeight2 ...
        -(totalDegree/totalWeight2)^2;
end

end

%% ========================================================================
% Select the best candidate; prefer smaller K in a tie
%% ========================================================================
function selectedIndex = selectBestCandidate( ...
    scores,candidateK)

scores = scores(:);
candidateK = candidateK(:);

validMask = isfinite(scores);

if ~any(validMask)
    [~,selectedIndex] = min(candidateK);
    return;
end

maximumScore = max(scores(validMask));
tolerance = 1e-10*max(1,abs(maximumScore));

eligible = find( ...
    validMask & scores >= maximumScore-tolerance);

[~,position] = min(candidateK(eligible));
selectedIndex = eligible(position);

end

%% ========================================================================
% Compact arbitrary labels into 1,...,K
%% ========================================================================
function labels = compactLabels(labels)

labels = labels(:);
[~,~,labels] = unique(labels,'stable');

end

%% ========================================================================
% Normalize a vector into [0,1]
%% ========================================================================
function value = normalizeVectorLocal(value)

value = double(value(:));
value(~isfinite(value)) = 0;

minimumValue = min(value);
maximumValue = max(value);

if maximumValue-minimumValue <= eps
    value = 0.5*ones(size(value));
else
    value = ...
        (value-minimumValue)/(maximumValue-minimumValue);
end

end

%% ========================================================================
% ARI, NMI, and pairwise F1
%% ========================================================================
function metrics = evaluatePartitionLocal( ...
    trueLabels,predictedLabels)

trueLabels = trueLabels(:);
predictedLabels = predictedLabels(:);

if length(trueLabels) ~= length(predictedLabels)
    error('True and predicted labels have different lengths.');
end

[~,~,trueLabels] = unique(trueLabels,'stable');
[~,~,predictedLabels] = unique(predictedLabels,'stable');

n = length(trueLabels);
trueK = max(trueLabels);
predictedK = max(predictedLabels);

contingency = accumarray( ...
    [trueLabels,predictedLabels], ...
    1,[trueK,predictedK]);

choose2 = @(x) x.*(x-1)/2;

truePositive = sum(choose2(contingency(:)));

trueSizes = sum(contingency,2);
predictedSizes = sum(contingency,1);

truePairs = sum(choose2(trueSizes));
predictedPairs = sum(choose2(predictedSizes));
totalPairs = choose2(n);

%% Pairwise F1

precision = truePositive/max(predictedPairs,eps);
recall = truePositive/max(truePairs,eps);

if precision+recall > 0
    pairwiseF1 = ...
        2*precision*recall/(precision+recall);
else
    pairwiseF1 = 0;
end

%% ARI

expectedIndex = ...
    truePairs*predictedPairs/max(totalPairs,eps);

maximumIndex = 0.5*(truePairs+predictedPairs);
denominator = maximumIndex-expectedIndex;

if abs(denominator) <= eps

    ARI = double(partitionEquivalentLocal( ...
        trueLabels,predictedLabels));
else
    ARI = ...
        (truePositive-expectedIndex)/denominator;
end

%% NMI

jointProbability = contingency/max(n,1);

trueProbability = sum(jointProbability,2);
predictedProbability = sum(jointProbability,1);

trueEntropy = entropyLocal(trueProbability);
predictedEntropy = entropyLocal(predictedProbability);

mutualInformation = 0;

for i = 1:trueK
    for j = 1:predictedK

        probability = jointProbability(i,j);

        if probability > 0

            mutualInformation = mutualInformation ...
                +probability*log( ...
                probability/( ...
                trueProbability(i)* ...
                predictedProbability(j)));
        end
    end
end

if trueEntropy+predictedEntropy <= eps
    NMI = 1;
else
    NMI = 2*mutualInformation ...
        /(trueEntropy+predictedEntropy);
end

metrics = struct( ...
    'ARI',ARI, ...
    'NMI',NMI, ...
    'PairwiseF1',pairwiseF1);

end

function value = partitionEquivalentLocal(x,y)

value = isequal( ...
    x(:) == x(:)', ...
    y(:) == y(:)');

end

function value = entropyLocal(probability)

probability = probability(probability > 0);
value = -sum(probability.*log(probability));

end

%% ========================================================================
% Create comparison figure
%% ========================================================================
function createComparisonFigure(Summary,prefix)

methodLabels = cellstr(Summary.Method);

metricMatrix = [
    Summary.KAccuracy
    Summary.MeanARI
    Summary.MeanNMI
    Summary.MeanPairwiseF1
    ]';

fig = figure( ...
    'Color','w', ...
    'Position',[100,100,1200,620], ...
    'Renderer','painters');

bar(metricMatrix,'grouped');

ylim([0,1]);
ylabel('Metric value');

xticks(1:4);
xticklabels({ ...
    '$K$-accuracy', ...
    'ARI', ...
    'NMI', ...
    'Pairwise $F_1$'});

set(gca, ...
    'TickLabelInterpreter','latex', ...
    'FontSize',11);

grid on;
box on;

legend(methodLabels, ...
    'Location','southoutside', ...
    'Orientation','horizontal', ...
    'Box','off');

title('Comparison of APT community-decomposition methods');

exportgraphics(fig, ...
    [prefix '_metrics.pdf'], ...
    'ContentType','vector', ...
    'BackgroundColor','white');

exportgraphics(fig, ...
    [prefix '_metrics.png'], ...
    'Resolution',600, ...
    'BackgroundColor','white');

end
function parameters=defaultBaselineParameters()
% Common defaults for the original comparison and false-alarm sensitivity.
parameters = struct;

% Candidate community numbers for methods that estimate K.
parameters.Kmin = 1;
parameters.Kmax = 7;

% Number of neighbors in the observed-device graph.
parameters.numberOfNeighbors = 8;

% Utility exponent.
parameters.alpha = 0.5;

% K-means parameters.
parameters.kmeansRestarts = 20;
parameters.kmeansMaxIterations = 300;

% Spectral clustering parameters.
parameters.spectralRestarts = 20;

% Louvain parameters.
parameters.louvainMaximumLevels = 20;
parameters.louvainMaximumSweeps = 50;
parameters.louvainTolerance = 1e-10;

% Girvan-Newman stopping control.
parameters.GNMaximumEdgeRemovals = inf;

% Random seed.
parameters.baseRandomSeed = 12000;

end

function result=falseAlarmBaselineAction(action,varargin)
switch lower(string(action))
case "fa_prepare"
    A=spones(sparse(varargin{1}));A=spones(A+A');
    A=A-spdiags(diag(A),0,size(A,1),size(A,1));
    parameters=defaultBaselineParameters();
    if numel(varargin)>=4
        o=varargin{4};
        if isfield(o,'BaselineRestarts')
            parameters.kmeansRestarts=o.BaselineRestarts;
            parameters.spectralRestarts=o.BaselineRestarts;
        end
    end
    result=struct('G',graph(A),'phi',double(varargin{2}(:)), ...
        'psi',double(varargin{3}(:)),'Parameters',parameters);
case "fa_infer"
    C=varargin{1};nodes=double(varargin{2}(:));P=varargin{3};
    trueK=varargin{4};trial=varargin{5};n=numel(nodes);p=C.Parameters;
    outputs=cell(5,1);
    outputs{1}=struct('Labels',P.EstimatedLabels(:),'EstimatedK',P.EstimatedK, ...
        'ProvidedK',false,'Runtime',P.InferenceTime,'Status',P.Status);
    if n<2
        for mi=2:5
            outputs{mi}=struct('Labels',ones(n,1),'EstimatedK',double(n>0), ...
                'ProvidedK',mi==2,'Runtime',0,'Status',"OK");
        end
    else
        [W,X]=constructObservedGraph(C.G,nodes,C.phi,C.psi,p);
        candidateK=p.Kmin:min(p.Kmax,n);
        for mi=2:5
            try
                switch mi
                case 2
                    % With fewer alarms than K, K nonempty groups are impossible.
                    B=inferKMeansKnownK(X,min(trueK,n),p,p.baseRandomSeed+10000*trial+100);
                case 3
                    B=inferLouvainBaseline(W,p,p.baseRandomSeed+10000*trial+200);
                case 4
                    B=inferGirvanNewmanBaseline(W,candidateK,p);
                case 5
                    B=inferSpectralBaseline(W,candidateK,p,p.baseRandomSeed+10000*trial+300);
                end
                B.Status="OK";outputs{mi}=B;
            catch failure
                outputs{mi}=struct('Labels',nan(n,1),'EstimatedK',nan, ...
                    'ProvidedK',mi==2,'Runtime',nan,'Status',"Failed", ...
                    'ErrorMessage',string(failure.message));
            end
        end
    end
    result=outputs;
otherwise
    error('APT:ClusteringAction','Unknown action: %s.',action);
end
end
