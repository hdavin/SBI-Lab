function outputDir = Supplementar_Materia_plot_hidden_probability_distributions(outputDir)
% Plot hidden-compromised-node probability distributions for six networks.
% Uses saved Experiment 4 snapshots and fitted models. For each network and
% IDS policy, one 2-by-2 figure compares RWR, LGC, BAG, and SBI.

projectRoot = fileparts(mfilename('fullpath'));
datasetNames = {'LIoT','Flex','UOS','Inspector','Synthetic','GHOST'};
policies = {'Uniform','Degree','Betweenness','Attractiveness'};
methods = {'RWR','LGC','BAGPF','SBI'};
trialCount = 100;
comparisonRate = 0.7;
theta = 0.9;
baseSeed = 20261110;
binEdges = 0:0.02:1;

cfg = apt_config(struct('UseParallel',false,'Plot',false));
runRoot = findExperimentRun(projectRoot,datasetNames,policies);

rng(baseSeed,'twister');
trialIDs = sort(randperm(100,trialCount));
selectionTable = table(trialIDs(:),'VariableNames',{'Trial'});
if nargin < 1 || isempty(outputDir)
    outputDir = fullfile(projectRoot, ...
        ['HiddenProbability_Distributions_' ...
         char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
if ~isfolder(outputDir), mkdir(outputDir); end
writetable(selectionTable,fullfile(outputDir,'SelectedTrials.csv'));

% One probability row per hidden compromised node, policy, method, and trial.
detailRows = cell(0,6);
summaryRows = cell(0,6);

for datasetIndex = 1:numel(datasetNames)
    datasetName = datasetNames{datasetIndex};
    datasetOutputDir = fullfile(outputDir,datasetName);
    if ~isfolder(datasetOutputDir), mkdir(datasetOutputDir); end
    metadata = struct('RunRoot',runRoot,'Dataset',datasetName, ...
        'TrialIDs',trialIDs,'Policies',{policies},'Methods',{methods}, ...
        'CoverageRate',comparisonRate,'DetectionRate',theta,'Seed',baseSeed, ...
        'BinEdges',binEdges);
    cacheFile = fullfile(datasetOutputDir,'InferenceResults.mat');
    if isfile(cacheFile)
        cached = load(cacheFile,'Cache');
        if isfield(cached,'Cache') && isfield(cached.Cache,'Metadata') && ...
                isequaln(cached.Cache.Metadata,metadata)
            detailRows = [detailRows; table2cell(cached.Cache.DetailTable)]; %#ok<AGROW>
            summaryRows = [summaryRows; table2cell(cached.Cache.SummaryTable)]; %#ok<AGROW>
            fprintf('\n%s: loaded saved inference results from %s\n', ...
                datasetName,datasetOutputDir);
            continue;
        end
    end
    detailStart = size(detailRows,1)+1;
    summaryStart = size(summaryRows,1)+1;
    [A,phi,psi] = apt_load_dataset(projectRoot,datasetName);
    E = apt_community('prepare',A,phi,psi,cfg);
    E.ScopeGraph = apt_scope_graph(A);
    fprintf('\nProcessing %s (N=%d)\n',datasetName,E.N);

for policyIndex = 1:numel(policies)
    policy = policies{policyIndex};
    policyDir = fullfile(runRoot,datasetName,policy);
    trainingFile = fullfile(policyDir,'scope_training.mat');
    training = load(trainingFile,'fit');
    fit = training.fit;
    assert(isfield(fit,'Baselines') && isfield(fit,'Parameters'), ...
        'Training file is missing fitted inference parameters: %s',trainingFile);
    allProbabilities = cell(numel(methods),1);

    for trialIndex = 1:numel(trialIDs)
        trial = trialIDs(trialIndex);
        snapshotFile = fullfile(policyDir,sprintf('exp4_trial%02d.mat',trial));
        saved = load(snapshotFile,'S','snapshots');
        S = saved.S;
        snapshot = saved.snapshots{1};
        O = snapshot.Observation;
        assert(abs(O.Rate-comparisonRate)<1e-12 && abs(O.Theta-theta)<1e-12, ...
            'Snapshot settings do not match the requested coverage rate/detection rate.');

        alarm = false(E.N,1);
        alarm(O.ObservedNodes) = true;
        hiddenCompromised = find(S.TrueMask(:) & ~alarm);
        if isempty(hiddenCompromised)
            warning('%s trial %d has no hidden compromised nodes.',policy,trial);
            continue;
        end

        baselineSeed = baseSeed + policyIndex*100000 + trial*10;
        posterior = [];
        if isfield(snapshot,'Posterior') && ...
                numel(snapshot.Posterior.P)==E.N && ...
                all(isfinite(snapshot.Posterior.P))
            posterior = snapshot.Posterior.P(:);
        end

        for methodIndex = 1:numel(methods)
            method = methods{methodIndex};
            switch method
                case 'SBI'
                    if isempty(posterior)
                        options = cfg.Posterior;
                        options.Seed = baselineSeed;
                        options.UseDetection = true;
                        options.UseTree = true;
                        result = apt_scope_posterior(E.ScopeGraph,E.Utility, ...
                            O.ObservedNodes,ones(numel(O.ObservedNodes),1), ...
                            O.NodeDetectionProbability,fit.Parameters,options);
                        probability = result.P(:);
                    else
                        probability = posterior;
                    end
                otherwise
                    result = apt_scope_baseline(method,E.A,E.psi,alarm, ...
                        O.NodeDetectionProbability,fit.Baselines.(method), ...
                        baselineSeed);
                    probability = result.P(:);
            end

            if numel(probability)~=E.N || any(~isfinite(probability)) || ...
                    any(probability < -1e-10 | probability > 1+1e-10)
                warning('%s/%s trial %d returned invalid probabilities.', ...
                    policy,method,trial);
                continue;
            end
            probability = min(1,max(0,probability));
            selected = probability(hiddenCompromised);
            allProbabilities{methodIndex} = ...
                [allProbabilities{methodIndex}; selected]; %#ok<AGROW>
            for nodeIndex = 1:numel(hiddenCompromised)
        detailRows(end+1,:) = {datasetName,policy,method,trial, ...
                    hiddenCompromised(nodeIndex),selected(nodeIndex)}; %#ok<AGROW>
            end
        end
    end

    for methodIndex = 1:numel(methods)
        values = allProbabilities{methodIndex};
        if isempty(values), continue; end
        counts = histcounts(values,binEdges);
        fractions = counts/sum(counts);
        for binIndex = 1:numel(counts)
            summaryRows(end+1,:) = {datasetName,policy,methods{methodIndex}, ...
                binEdges(binIndex),binEdges(binIndex+1),fractions(binIndex)};
        end
    end
    fprintf('%s / %s: %d hidden-node probabilities per method.\n', ...
        datasetName,policy,numel(allProbabilities{1}));
end

    datasetDetailTable = cell2table(detailRows(detailStart:end,:), ...
        'VariableNames',{'Dataset','CoveragePolicy','Method','Trial','Node', ...
        'EstimatedProbability'});
    datasetSummaryTable = cell2table(summaryRows(summaryStart:end,:), ...
        'VariableNames',{'Dataset','CoveragePolicy','Method','BinStart','BinEnd','Fraction'});
    Cache = struct('Metadata',metadata,'DetailTable',datasetDetailTable, ...
        'SummaryTable',datasetSummaryTable);
    save(cacheFile,'Cache','-v7.3');
    writetable(datasetDetailTable,fullfile(datasetOutputDir,'HiddenNodeProbabilities.csv'));
    writetable(datasetSummaryTable,fullfile(datasetOutputDir,'ProbabilityHistogramSummary.csv'));
    fprintf('%s inference results saved under %s\n',datasetName,datasetOutputDir);
end

detailTable = cell2table(detailRows,'VariableNames', ...
    {'Dataset','CoveragePolicy','Method','Trial','Node','EstimatedProbability'});
summaryTable = cell2table(summaryRows, ...
    'VariableNames',{'Dataset','CoveragePolicy','Method','BinStart','BinEnd','Fraction'});
writetable(detailTable,fullfile(outputDir,'HiddenNodeProbabilities.csv'));
writetable(summaryTable,fullfile(outputDir,'ProbabilityHistogramSummary.csv'));
plot_synthetic_hidden_probability_panels(outputDir,outputDir);
fprintf('Figures and probability tables saved in:\n%s\n',outputDir);
end

function runRoot = findExperimentRun(projectRoot,datasetNames,policies)
candidates = dir(fullfile(projectRoot,'Coverage_*'));
valid = false(numel(candidates),1);
for i = 1:numel(candidates)
    if ~candidates(i).isdir, continue; end
    valid(i) = true;
    for d = 1:numel(datasetNames)
        base = fullfile(projectRoot,candidates(i).name,datasetNames{d});
        for p = 1:numel(policies)
            policyDir = fullfile(base,policies{p});
            hasTraining = isfile(fullfile(policyDir,'scope_training.mat'));
            hasAllTrials = all(arrayfun(@(t) isfile(fullfile(policyDir, ...
                sprintf('exp4_trial%02d.mat',t))),1:100));
            valid(i) = valid(i) && hasTraining && hasAllTrials;
        end
    end
end
indices = find(valid);
if isempty(indices)
    error(['No Coverage_* run has training files and all 100 Experiment 4 snapshots ' ...
        'for every requested dataset and IDS policy.']);
end
[~,newest] = max([candidates(indices).datenum]);
runRoot = fullfile(projectRoot,candidates(indices(newest)).name);
fprintf('Using saved Experiment 4 snapshots from %s\n',runRoot);
end
