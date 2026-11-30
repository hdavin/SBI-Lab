% MAIN_COMPARE_CLUSTERING
% ========================================================================
% Main function for comparing APT community-decomposition methods:
%
%   1. Proposed (proposed method)
%   2. K-means
%   3. Louvain
%   4. Girvan-Newman
%   5. Spectral clustering
%
% For each experimental configuration, the proposed method and all
% baseline methods are evaluated using exactly the same simulated APT
% campaigns and IDS-observed devices.
%
% Required files:
%   validate_Proposed.m
%   compare_APT_clustering_methods.m
%
% Expected dataset structure:
%
%   Project root/
%       main_compare_clustering.m
%       validate_Proposed.m
%       compare_APT_clustering_methods.m
%       LIoT/
%           LIoT_phi.mat
%           LIoT_psi.mat
%           LIoT_A.mat, A.mat, or LIoT.mat
%
% Output:
%   AllResults.Summary
%   AllResults.Experiments
%   AllResults.OutputRoot: Project root/Clustering_<timestamp>/
%   All experiment files, summaries, and checkpoints stay in that run folder.
%
% Usage:
%   main_compare_clustering;  % Script creates AllResults.
% ========================================================================

clc;
close all;

%% 1. Locate the project directory

rootDirectory = fileparts(mfilename('fullpath'));

if isempty(rootDirectory)
    rootDirectory = pwd;
end

addpath(rootDirectory,'-begin');

validateFile = fullfile( ...
    rootDirectory,'validate_Proposed.m');

comparisonFile = fullfile( ...
    rootDirectory,'compare_APT_clustering_methods.m');

if ~isfile(validateFile)
    error('validate_Proposed.m was not found in %s.', ...
        rootDirectory);
end

if ~isfile(comparisonFile)
    error(['compare_APT_clustering_methods.m was not found ', ...
        'in %s.'],rootDirectory);
end

%% 2. Experimental configuration

% Datasets to be evaluated
datasetNames = {
    'LIoT' 'Flex' 'UOS' 'Inspector' 'Synthetic' 'GHOST' 
    };%  

% Each row is one experiment setting; column j is the probability for node j.
% N is obtained separately for each dataset from size(A,1).
% Keep this builder consistent with run_all_Proposed_experiments.m.
% Edit it to supply your own four node-specific row vectors.

% Ground-truth numbers of APT campaigns
communityValues = [2,3,4];

% Number of independent Monte Carlo trials
numberOfTrials = 100;

% 三个main共用进程池设置，默认4个进程；修改clustering_parallel_config.m。
% 并行层级为独立trial：Proposed和各基准内部使用parfor。数据集/参数外层
% 保持顺序，避免嵌套parfor以及多个进程同时切换目录或覆盖输出文件。
requestedParallelConfig = clustering_parallel_config();
[parallelWorkers,~] = exp_parallel_workers(requestedParallelConfig,numberOfTrials);
parallelConfig = requestedParallelConfig;
parallelConfig.enable = parallelWorkers>0;
parallelConfig.maximumWorkers = max(1,parallelWorkers);
executionParallel = struct('UseParallel',parallelWorkers>0, ...
    'Workers',parallelWorkers,'MATLABVersion',version);

% If true, an existing result is loaded instead of recomputed.
reuseExistingResults = false;

% Stop the complete batch if one configuration fails.
stopOnError = false;

% Empty: create a fresh Clustering_<timestamp> folder in the project root.
% To reuse a previous run, set its full path here and reuseExistingResults=true.
outputRoot = '';

%% 3. Print configuration

% devices with the different theta rand in [0.6, 0.9]
numberOfThetaValues = 1; % Number of ROWS, not number of matrix elements.
rng(2025,'twister');
% 独立输入随机流：不受算法运行顺序或并行调度影响。
thetaStream=RandStream('mt19937ar','Seed',2025);

rate = 0.7; %。70%节点覆盖IDS


thetaBuilder = @(N) cell2mat(arrayfun( ...
    @(~) double(randperm(thetaStream,N) <= round(rate*N)), ...
    (1:numberOfThetaValues)', 'UniformOutput', false))...
    .*(0.8+0.2*rand(thetaStream,numberOfThetaValues,N));

% devices with the same theta set equal in [0.6 0.9]
% numberOfThetaValues = 10; % Number of ROWS, not number of matrix elements.
% thetaBuilder = @(N) repmat(linspace(0.6,0.9,numberOfThetaValues)',1,N); 

numberOfDatasets = length(datasetNames);
thetaValuesByDataset = cell(numberOfDatasets,1);
numberOfCommunityValues = length(communityValues);

totalExperiments = ...
    numberOfDatasets* ...
    numberOfThetaValues* ...
    numberOfCommunityValues;

if isempty(outputRoot)
    outputStem = fullfile(rootDirectory, ...
        ['Clustering_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
    outputRoot = outputStem;
    outputSuffix = 0;
    while isfolder(outputRoot) || isfile(outputRoot)
        outputSuffix = outputSuffix+1;
        outputRoot = sprintf('%s_%02d',outputStem,outputSuffix);
    end
end
% Resolve configured relative paths before temporarily changing directories.
outputRoot = char(java.io.File(outputRoot).getCanonicalPath());
if ~isfolder(outputRoot)
    [created,message] = mkdir(outputRoot);
    assert(created,'APT:ClusteringOutput','Cannot create output directory: %s',message);
end

fprintf('\n');
fprintf('============================================================\n');
fprintf('APT community-decomposition comparison\n');
fprintf('============================================================\n');
fprintf('Datasets          : %s\n', ...
    strjoin(datasetNames,', '));
fprintf('Theta settings    : %d rows per dataset\n',numberOfThetaValues);
fprintf('True K            : %s\n',mat2str(communityValues));
fprintf('Trials per setting: %d\n',numberOfTrials);
fprintf('Parallel requested: %d; actual worker limit: %d\n', ...
    requestedParallelConfig.enable,parallelWorkers);
fprintf('Total settings    : %d\n',totalExperiments);
fprintf('Project directory : %s\n',rootDirectory);
fprintf('Output directory  : %s\n',outputRoot);
fprintf('============================================================\n');

%% 4. Preallocate result containers

ExperimentResults = cell( ...
    numberOfDatasets, ...
    numberOfThetaValues, ...
    numberOfCommunityValues);

recordTemplate = struct( ...
    'Dataset',"", ...
    'ThetaIndex',nan, ...
    'IDSTheta',"", ... % Full vector as text for CSV (datasets may differ in N).
    'TrueK',nan, ...
    'NumberOfTrials',numberOfTrials, ...
    'Method',"", ...
    'Status',"NotRun", ...
    'KAccuracy',nan, ...
    'K_MAE',nan, ...
    'K_Bias',nan, ...
    'MeanARI',nan, ...
    'StdARI',nan, ...
    'MeanNMI',nan, ...
    'StdNMI',nan, ...
    'MeanPairwiseF1',nan, ...
    'StdPairwiseF1',nan, ...
    'MeanRuntime',nan, ...
    'ExperimentTime',nan, ...
    'ResultDirectory',"", ...
    'ErrorMessage',"");

methodNames = [
    "Proposed"
    "K-means"
    "Louvain"
    "Girvan-Newman"
    "Spectral"
    ];

maximumRecordCount = ...
    totalExperiments*length(methodNames);

summaryRecords = repmat( ...
    recordTemplate,maximumRecordCount,1);

recordIndex = 0;
experimentIndex = 0;

%% 5. Iterate over datasets

for datasetIndex = 1:numberOfDatasets

    datasetName = datasetNames{datasetIndex};

    datasetDirectory = fullfile( ...
        rootDirectory,datasetName);

    fprintf('\n');
    fprintf('############################################################\n');
    fprintf('Loading dataset: %s\n',datasetName);
    fprintf('############################################################\n');

    try
        [A,phi,psi,dataInformation] = ...
            loadComparisonDataset( ...
            datasetDirectory,datasetName);

        validateComparisonData( ...
            A,phi,psi,datasetName);

        N = size(A,1);
        thetaValues = thetaBuilder(N); % numberOfThetaValues-by-N matrix.
        validateattributes(thetaValues,{'numeric'}, ...
            {'real','finite','size',[numberOfThetaValues,N], ...
             '>=',0,'<=',1},mfilename,'thetaValues');
        thetaValuesByDataset{datasetIndex} = thetaValues;

        fprintf('Adjacency file: %s\n', ...
            dataInformation.AdjacencyFile);

        fprintf('Adjacency variable: %s\n', ...
            dataInformation.AdjacencyVariable);

        fprintf('Number of devices: %d\n',size(A,1));

    catch ME
        warning('Dataset %s could not be loaded:\n%s', ...
            datasetName,ME.message);

        % Add failed records for all parameter settings and methods.
        for thetaIndex = 1:numberOfThetaValues
            for communityIndex = 1:numberOfCommunityValues
                for methodIndex = 1:length(methodNames)

                    recordIndex = recordIndex+1;

                    summaryRecords(recordIndex).Dataset = ...
                        string(datasetName);

                    summaryRecords(recordIndex).ThetaIndex = thetaIndex;
                    % No theta vector is available if the dataset cannot be loaded.

                    summaryRecords(recordIndex).TrueK = ...
                        communityValues(communityIndex);

                    summaryRecords(recordIndex).Method = ...
                        methodNames(methodIndex);

                    summaryRecords(recordIndex).Status = "Failed";

                    summaryRecords(recordIndex).ErrorMessage = ...
                        string(ME.message);
                end
            end
        end

        if stopOnError
            rethrow(ME);
        end

        continue;
    end

    % Input dataset folders are read only. Each setting gets a uniquely named
    % subfolder directly inside this run's timestamped output directory.

    %% 5.2 Iterate over IDS detection probabilities

    for thetaIndex = 1:numberOfThetaValues

        IDS_theta = thetaValues(thetaIndex,:); % Exactly one 1-by-N row.

        %% 5.3 Iterate over true community numbers

        for communityIndex = 1:numberOfCommunityValues

            community_num = ...
                communityValues(communityIndex);

            experimentIndex = experimentIndex+1;

            experimentName = sprintf( ...
                '%s_theta_row_%02d_K_%d', ...
                datasetName,thetaIndex,community_num);

            experimentDirectory = fullfile( ...
                outputRoot,experimentName);

            if ~isfolder(experimentDirectory)
                mkdir(experimentDirectory);
            end

            completeResultFile = fullfile( ...
                experimentDirectory, ...
                sprintf( ...
                '%s_comparison_theta_row_%02d_K_%d.mat', ...
                datasetName,thetaIndex,community_num));

            fprintf('\n');
            fprintf('------------------------------------------------------------\n');
            fprintf('Experiment %d/%d\n', ...
                experimentIndex,totalExperiments);
            fprintf('Dataset  : %s\n',datasetName);
            fprintf('Theta row: %d (1-by-%d)\n',thetaIndex,numel(IDS_theta));
            fprintf('Theta    : %s\n',strcat(mat2str(IDS_theta(1)),' ... ',mat2str(IDS_theta(end))));
            fprintf('True K   : %d\n',community_num);
            fprintf('Trials   : %d\n',numberOfTrials);
            fprintf('Output   : %s\n',experimentDirectory);
            fprintf('------------------------------------------------------------\n');

            experimentTimer = tic;

            try
                %% 5.3.1 Reuse or run the experiment

                reuseThisExperiment = false;
                if reuseExistingResults && isfile(completeResultFile)
                    loadedResult = load(completeResultFile,'Experiment');
                    if isfield(loadedResult,'Experiment')
                        cachedExperiment = loadedResult.Experiment;
                        reuseThisExperiment = ...
                            isstruct(cachedExperiment) && isscalar(cachedExperiment) && ...
                            isfield(cachedExperiment,'IDSTheta') && ...
                            isequal(cachedExperiment.IDSTheta,IDS_theta) && ...
                            isfield(cachedExperiment,'Dataset') && ...
                            strcmp(cachedExperiment.Dataset,datasetName) && ...
                            isfield(cachedExperiment,'TrueK') && ...
                            isequal(cachedExperiment.TrueK,community_num) && ...
                            isfield(cachedExperiment,'NumberOfTrials') && ...
                            isequal(cachedExperiment.NumberOfTrials,numberOfTrials) && ...
                            isfield(cachedExperiment,'Comparison') && ...
                            isstruct(cachedExperiment.Comparison) && ...
                            isscalar(cachedExperiment.Comparison) && ...
                            isfield(cachedExperiment.Comparison,'Summary') && ...
                            isfield(cachedExperiment.Comparison,'TrialTable');
                    end
                    if ~reuseThisExperiment
                        fprintf('Cached configuration differs or is incomplete; recomputing.\n');
                    end
                end

                if reuseThisExperiment
                    fprintf('Loading matching existing comparison results...\n');
                    Experiment = cachedExperiment;
                    Experiment.ThetaIndex = thetaIndex;
                    Experiment.ThetaValues = thetaValues;
                else
                    % These methods export relative files. A function-scoped
                    % cleanup restores pwd immediately, including on failure.
                    [ProposedResults,Comparison] = runComparisonInDirectory( ...
                        experimentDirectory,rootDirectory, ...
                        A,phi,psi,IDS_theta,community_num,numberOfTrials,parallelConfig);

                    %% Store complete experiment

                    Experiment = struct;

                    Experiment.Dataset = datasetName;
                    Experiment.ThetaIndex = thetaIndex;
                    Experiment.IDSTheta = IDS_theta; % Numeric 1-by-N vector.
                    Experiment.ThetaValues = thetaValues; % Detection-setting rows by N devices.
                    Experiment.TrueK = community_num;
                    Experiment.NumberOfTrials = numberOfTrials;
                    Experiment.RequestedParallelConfig = requestedParallelConfig;
                    Experiment.ExecutionParallel = executionParallel;

                    Experiment.DataInformation = dataInformation;
                    Experiment.ProposedResults = ProposedResults;
                    Experiment.Comparison = Comparison;

                    Experiment.ElapsedTime = toc(experimentTimer);
                    Experiment.CreatedAt = ...
                        datestr(now,'yyyy-mm-dd HH:MM:SS');

                    save(completeResultFile, ...
                        'Experiment','-v7.3');

                end

                elapsedTime = toc(experimentTimer);
                % Batch metadata does not relabel the computation of cached results.
                Experiment.BatchExecutionParallel = executionParallel;
                Experiment.OutputRoot = outputRoot;
                Experiment.ResultDirectory = experimentDirectory;

                ExperimentResults{ ...
                    datasetIndex, ...
                    thetaIndex, ...
                    communityIndex} = Experiment;

                %% 5.3.2 Save explicitly named comparison tables

                currentSummary = ...
                    Experiment.Comparison.Summary;

                currentTrialTable = ...
                    Experiment.Comparison.TrialTable;

                summaryCSV = fullfile( ...
                    experimentDirectory, ...
                    sprintf( ...
                    '%s_theta_row_%02d_K_%d_summary.csv', ...
                    datasetName,thetaIndex,community_num));

                trialsCSV = fullfile( ...
                    experimentDirectory, ...
                    sprintf( ...
                    '%s_theta_row_%02d_K_%d_trials.csv', ...
                    datasetName,thetaIndex,community_num));

                writetable(currentSummary,summaryCSV);
                writetable(currentTrialTable,trialsCSV);

                %% 5.3.3 Add summary records

                for methodIndex = 1:height(currentSummary)

                    recordIndex = recordIndex+1;

                    summaryRecords(recordIndex).Dataset = ...
                        string(datasetName);

                    summaryRecords(recordIndex).ThetaIndex = thetaIndex;
                    summaryRecords(recordIndex).IDSTheta = ...
                        string(mat2str(IDS_theta,17));

                    summaryRecords(recordIndex).TrueK = ...
                        community_num;

                    summaryRecords(recordIndex).NumberOfTrials = ...
                        numberOfTrials;

                    summaryRecords(recordIndex).Method = ...
                        string(currentSummary.Method(methodIndex));

                    summaryRecords(recordIndex).Status = "Success";

                    summaryRecords(recordIndex).KAccuracy = ...
                        currentSummary.KAccuracy(methodIndex);

                    summaryRecords(recordIndex).K_MAE = ...
                        currentSummary.K_MAE(methodIndex);

                    summaryRecords(recordIndex).K_Bias = ...
                        currentSummary.K_Bias(methodIndex);

                    summaryRecords(recordIndex).MeanARI = ...
                        currentSummary.MeanARI(methodIndex);

                    summaryRecords(recordIndex).StdARI = ...
                        currentSummary.StdARI(methodIndex);

                    summaryRecords(recordIndex).MeanNMI = ...
                        currentSummary.MeanNMI(methodIndex);

                    summaryRecords(recordIndex).StdNMI = ...
                        currentSummary.StdNMI(methodIndex);

                    summaryRecords(recordIndex).MeanPairwiseF1 = ...
                        currentSummary.MeanPairwiseF1(methodIndex);

                    summaryRecords(recordIndex).StdPairwiseF1 = ...
                        currentSummary.StdPairwiseF1(methodIndex);

                    summaryRecords(recordIndex).MeanRuntime = ...
                        currentSummary.MeanRuntime(methodIndex);

                    summaryRecords(recordIndex).ExperimentTime = ...
                        elapsedTime;

                    summaryRecords(recordIndex).ResultDirectory = ...
                        string(experimentDirectory);
                end

                fprintf('\nExperiment completed successfully.\n');
                fprintf('Elapsed time: %.3f seconds\n',elapsedTime);

                %disp(currentSummary);

            catch ME
                elapsedTime = toc(experimentTimer);

                warning([ ...
                    'Comparison failed for dataset=%s, ', ...
                    'thetaRow=%d, K=%d:\n%s'], ...
                    datasetName,thetaIndex, ...
                    community_num,ME.message);

                errorReport = getReport( ...
                    ME,'extended','hyperlinks','off');

                errorFile = fullfile( ...
                    experimentDirectory,'comparison_error.txt');

                writeTextFileLocal(errorFile,errorReport);

                for methodIndex = 1:length(methodNames)

                    recordIndex = recordIndex+1;

                    summaryRecords(recordIndex).Dataset = ...
                        string(datasetName);

                    summaryRecords(recordIndex).ThetaIndex = thetaIndex;
                    summaryRecords(recordIndex).IDSTheta = ...
                        string(mat2str(IDS_theta,17));

                    summaryRecords(recordIndex).TrueK = ...
                        community_num;

                    summaryRecords(recordIndex).Method = ...
                        methodNames(methodIndex);

                    summaryRecords(recordIndex).Status = "Failed";

                    summaryRecords(recordIndex).ExperimentTime = ...
                        elapsedTime;

                    summaryRecords(recordIndex).ResultDirectory = ...
                        string(experimentDirectory);

                    summaryRecords(recordIndex).ErrorMessage = ...
                        string(errorReport);
                end

                if stopOnError
                    rethrow(ME);
                end
            end

            close all force;

            %% 5.3.4 Save an intermediate checkpoint

            validRecords = summaryRecords(1:recordIndex);
            PartialSummary = struct2table(validRecords);

            writetable(PartialSummary,fullfile( ...
                outputRoot, ...
                'APT_clustering_comparison_partial.csv'));

            save(fullfile( ...
                outputRoot, ...
                'APT_clustering_comparison_checkpoint.mat'), ...
                'ExperimentResults','summaryRecords', ...
                'recordIndex','experimentIndex', ...
                'datasetNames','thetaValuesByDataset', ...
                'communityValues','numberOfTrials','requestedParallelConfig', ...
                'parallelConfig','executionParallel','outputRoot','-v7.3');
        end
    end
end

%% 6. Construct the final global summary

summaryRecords = summaryRecords(1:recordIndex);
AllSummary = struct2table(summaryRecords);

finalSummaryCSV = fullfile( ...
    outputRoot, ...
    'APT_clustering_all_results_summary.csv');

finalResultsMAT = fullfile( ...
    outputRoot, ...
    'APT_clustering_all_results.mat');

writetable(AllSummary,finalSummaryCSV);

save(finalResultsMAT, ...
    'AllSummary','ExperimentResults', ...
    'datasetNames','thetaValuesByDataset', ...
    'communityValues','numberOfTrials', ...
    'reuseExistingResults','requestedParallelConfig','parallelConfig', ...
    'executionParallel','outputRoot','-v7.3');

%% 7. Create an overall comparison figure

successfulMask = AllSummary.Status == "Success";

if any(successfulMask)

    SuccessfulSummary = AllSummary(successfulMask,:);

    OverallSummary = createOverallMethodSummary( ...
        SuccessfulSummary,methodNames);

    overallSummaryCSV = fullfile( ...
        outputRoot, ...
        'APT_clustering_overall_method_summary.csv');

    writetable(OverallSummary,overallSummaryCSV);

else
    OverallSummary = table;
    warning('No successful experiments are available for plotting.');
end

%% 8. Remove intermediate files after normal completion

partialFile = fullfile( ...
    outputRoot, ...
    'APT_clustering_comparison_partial.csv');

checkpointFile = fullfile( ...
    outputRoot, ...
    'APT_clustering_comparison_checkpoint.mat');

if isfile(partialFile)
    delete(partialFile);
end

if isfile(checkpointFile)
    delete(checkpointFile);
end

%% 9. Print final information

fprintf('\n');
fprintf('============================================================\n');
fprintf('All clustering comparisons completed\n');
fprintf('============================================================\n');
fprintf('Total summary records : %d\n',height(AllSummary));
fprintf('Successful records    : %d\n',sum(successfulMask));
fprintf('Failed records        : %d\n',sum(~successfulMask));
fprintf('Output directory      : %s\n',outputRoot);
fprintf('Summary CSV           : %s\n',finalSummaryCSV);
fprintf('Complete MAT file     : %s\n',finalResultsMAT);
fprintf('============================================================\n');

%% 10. Return results

AllResults = struct;

AllResults.Summary = AllSummary;
AllResults.OverallSummary = OverallSummary;
AllResults.Experiments = ExperimentResults;

AllResults.DatasetNames = datasetNames;
AllResults.ThetaValues = thetaValuesByDataset; % Numeric matrix per dataset.
AllResults.CommunityValues = communityValues;
AllResults.NumberOfTrials = numberOfTrials;
AllResults.RootDirectory = rootDirectory;
AllResults.OutputRoot = outputRoot;
AllResults.ParallelConfig = requestedParallelConfig;
AllResults.RuntimeParallelConfig = parallelConfig;
AllResults.ExecutionParallel = executionParallel;

%% ========================================================================
% Run relative-output methods with exception-safe working-directory cleanup.
%% ========================================================================
function [ProposedResults,Comparison] = runComparisonInDirectory( ...
    experimentDirectory,rootDirectory,A,phi,psi,IDS_theta, ...
    community_num,numberOfTrials,parallelConfig)

entryDirectory = pwd;
directoryCleanup = onCleanup(@() restoreComparisonDirectory( ...
    entryDirectory,rootDirectory)); %#ok<NASGU>
cd(experimentDirectory);

fprintf('\nRunning the proposed method...\n');
ProposedResults = validate_Proposed(A,phi,psi,IDS_theta, ...
    community_num,numberOfTrials,parallelConfig);

fprintf('\nRunning baseline clustering methods...\n');
Comparison = compare_APT_clustering_methods( ...
    A,phi,psi,ProposedResults,community_num,parallelConfig);
end

function restoreComparisonDirectory(entryDirectory,rootDirectory)
% A folder may have been removed while a long experiment was running.
% Cleanup must not throw or mask the actual computation error.
candidates = {entryDirectory,rootDirectory,tempdir};
for index = 1:numel(candidates)
    if isfolder(candidates{index})
        try
            cd(candidates{index});
            return;
        catch
            % Try the next surviving directory if permissions changed.
        end
    end
end
end

%% ========================================================================
% Load one dataset
%% ========================================================================
function [A,phi,psi,information] = ...
    loadComparisonDataset(datasetDirectory,datasetName)

if ~isfolder(datasetDirectory)
    error('Dataset directory does not exist: %s', ...
        datasetDirectory);
end

phiFile = fullfile( ...
    datasetDirectory, ...
    sprintf('%s_phi.mat',datasetName));

psiFile = fullfile( ...
    datasetDirectory, ...
    sprintf('%s_psi.mat',datasetName));

if ~isfile(phiFile)
    error('The phi file does not exist: %s',phiFile);
end

if ~isfile(psiFile)
    error('The psi file does not exist: %s',psiFile);
end

[phi,phiVariable] = ...
    loadVectorLocal(phiFile,'phi');

[psi,psiVariable] = ...
    loadVectorLocal(psiFile,'psi');

expectedN = length(phi);

if length(psi) ~= expectedN
    error(['The lengths of phi and psi differ: ', ...
        '%d versus %d.'],length(phi),length(psi));
end

candidateFiles = {
    fullfile(datasetDirectory, ...
        sprintf('%s_A.mat',datasetName))
    fullfile(datasetDirectory,'A.mat')
    fullfile(datasetDirectory, ...
        sprintf('%s.mat',datasetName))
    };

A = [];
adjacencyFile = "";
adjacencyVariable = "";

for fileIndex = 1:length(candidateFiles)

    currentFile = candidateFiles{fileIndex};

    if ~isfile(currentFile)
        continue;
    end

    [candidateMatrix,candidateVariable,found] = ...
        findAdjacencyLocal(currentFile,expectedN);

    if found
        A = candidateMatrix;
        adjacencyFile = string(currentFile);
        adjacencyVariable = string(candidateVariable);
        break;
    end
end

% Search other MAT files if conventional file names are unavailable.
if isempty(A)

    matFiles = dir(fullfile(datasetDirectory,'*.mat'));

    for fileIndex = 1:length(matFiles)

        currentFile = fullfile( ...
            datasetDirectory,matFiles(fileIndex).name);

        if strcmpi(currentFile,phiFile) || ...
                strcmpi(currentFile,psiFile)
            continue;
        end

        [candidateMatrix,candidateVariable,found] = ...
            findAdjacencyLocal(currentFile,expectedN);

        if found
            A = candidateMatrix;
            adjacencyFile = string(currentFile);
            adjacencyVariable = string(candidateVariable);
            break;
        end
    end
end

if isempty(A)
    error(['No square numeric adjacency matrix of size ', ...
        '%d-by-%d was found in %s.'], ...
        expectedN,expectedN,datasetDirectory);
end

information = struct;
information.Dataset = string(datasetName);
information.DatasetDirectory = string(datasetDirectory);
information.AdjacencyFile = adjacencyFile;
information.AdjacencyVariable = adjacencyVariable;
information.PhiFile = string(phiFile);
information.PhiVariable = string(phiVariable);
information.PsiFile = string(psiFile);
information.PsiVariable = string(psiVariable);
information.NodeCount = size(A,1);

end

%% ========================================================================
% Find an adjacency matrix
%% ========================================================================
function [A,variableName,found] = ...
    findAdjacencyLocal(fileName,expectedN)

A = [];
variableName = "";
found = false;

information = whos('-file',fileName);

if isempty(information)
    return;
end

names = string({information.name});

priority = find(strcmpi(names,'A'));

remaining = setdiff( ...
    1:length(information),priority,'stable');

searchOrder = [priority(:);remaining(:)];

for index = 1:length(searchOrder)

    current = information(searchOrder(index));

    if length(current.size) ~= 2 || ...
            current.size(1) ~= expectedN || ...
            current.size(2) ~= expectedN
        continue;
    end

    validClass = ismember(current.class,{ ...
        'double','single','logical', ...
        'uint8','uint16','uint32','uint64', ...
        'int8','int16','int32','int64'});

    if ~validClass
        continue;
    end

    loaded = load(fileName,current.name);
    candidate = loaded.(current.name);

    if ~(isnumeric(candidate) || islogical(candidate))
        continue;
    end

    if any(~isfinite(double(candidate(:))))
        continue;
    end

    A = double(candidate);
    variableName = string(current.name);
    found = true;
    return;
end

end

%% ========================================================================
% Load a numeric vector
%% ========================================================================
function [value,variableName] = ...
    loadVectorLocal(fileName,preferredName)

information = whos('-file',fileName);

if isempty(information)
    error('The MAT file contains no variables: %s',fileName);
end

names = string({information.name});

preferredIndex = find( ...
    strcmpi(names,preferredName),1);

searchOrder = [ ...
    preferredIndex(:)
    setdiff((1:length(information))', ...
    preferredIndex(:),'stable')
    ];

for index = 1:length(searchOrder)

    current = information(searchOrder(index));

    validClass = ismember(current.class,{ ...
        'double','single','logical', ...
        'uint8','uint16','uint32','uint64', ...
        'int8','int16','int32','int64'});

    isVector = ...
        length(current.size) == 2 && ...
        (current.size(1) == 1 || current.size(2) == 1);

    if ~validClass || ~isVector
        continue;
    end

    loaded = load(fileName,current.name);
    value = double(loaded.(current.name)(:));
    variableName = string(current.name);
    return;
end

error('No numeric vector was found in %s.',fileName);

end

%% ========================================================================
% Validate dataset
%% ========================================================================
function validateComparisonData(A,phi,psi,datasetName)

if ~ismatrix(A) || size(A,1) ~= size(A,2)
    error('The adjacency matrix of %s is not square.',datasetName);
end

N = size(A,1);

if length(phi) ~= N
    error('Dataset %s: length(phi) differs from N.',datasetName);
end

if length(psi) ~= N
    error('Dataset %s: length(psi) differs from N.',datasetName);
end

if any(~isfinite(double(A(:))))
    error('Dataset %s: A contains NaN or Inf.',datasetName);
end

if any(~isfinite(phi)) || any(phi < 0)
    error('Dataset %s: phi is invalid.',datasetName);
end

if any(~isfinite(psi))
    error('Dataset %s: psi contains NaN or Inf.',datasetName);
end

if any(psi < 0 | psi > 1)
    warning('Dataset %s: psi will be truncated to [0,1].', ...
        datasetName);
end

end

%% ========================================================================
% Aggregate results over datasets, theta, and K
%% ========================================================================
function OverallSummary = createOverallMethodSummary( ...
    SuccessfulSummary,methodNames)

numberOfMethods = length(methodNames);

Method = methodNames(:);
NumberOfSettings = zeros(numberOfMethods,1);

MeanKAccuracy = nan(numberOfMethods,1);
MeanK_MAE = nan(numberOfMethods,1);
MeanARI = nan(numberOfMethods,1);
MeanNMI = nan(numberOfMethods,1);
MeanPairwiseF1 = nan(numberOfMethods,1);
MeanRuntime = nan(numberOfMethods,1);

for methodIndex = 1:numberOfMethods

    mask = SuccessfulSummary.Method == ...
        methodNames(methodIndex);

    NumberOfSettings(methodIndex) = sum(mask);

    if ~any(mask)
        continue;
    end

    MeanKAccuracy(methodIndex) = mean( ...
        SuccessfulSummary.KAccuracy(mask), ...
        'omitnan');

    MeanK_MAE(methodIndex) = mean( ...
        SuccessfulSummary.K_MAE(mask), ...
        'omitnan');

    MeanARI(methodIndex) = mean( ...
        SuccessfulSummary.MeanARI(mask), ...
        'omitnan');

    MeanNMI(methodIndex) = mean( ...
        SuccessfulSummary.MeanNMI(mask), ...
        'omitnan');

    MeanPairwiseF1(methodIndex) = mean( ...
        SuccessfulSummary.MeanPairwiseF1(mask), ...
        'omitnan');

    MeanRuntime(methodIndex) = mean( ...
        SuccessfulSummary.MeanRuntime(mask), ...
        'omitnan');
end

OverallSummary = table( ...
    Method,NumberOfSettings, ...
    MeanKAccuracy,MeanK_MAE, ...
    MeanARI,MeanNMI,MeanPairwiseF1,MeanRuntime);

end

%% ========================================================================
% Write an error report
%% ========================================================================
function writeTextFileLocal(fileName,textContent)

fileID = fopen(fileName,'w');

if fileID < 0
    warning('The error-report file could not be created: %s',fileName);
    return;
end

cleanupObject = onCleanup(@() fclose(fileID)); %#ok<NASGU>

fprintf(fileID,'%s\n',char(textContent));

end
