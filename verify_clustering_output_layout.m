function report=verify_clustering_output_layout(out)
%VERIFY_CLUSTERING_OUTPUT_LAYOUT Check timestamp outputs and error cleanup.
% Uses two-trial fixtures only; never modifies live code or formal results.
if nargin<1||isempty(out),out=tempname;end
assert(~isfolder(out),'Use a fresh verification directory.');
mkdir(out);
stage=fileparts(mfilename('fullpath'));
source=fullfile(stage,'main_compare_clustering.m');
assert(isfile(source),'Place the updated main_compare_clustering.m next to this verifier.');
live=stage;
if ~isfile(fullfile(live,'validate_Proposed.m'))
 live='/Users/devin/Desktop/APT_IEEE_Main_Compare';
end
assert(isfile(fullfile(live,'validate_Proposed.m')),'Clustering dependencies were not found.');
checks=checkcode(source,'-id');
assert(~any(string({checks.id})=="PARSE"),'Updated entry has a parse error.');
oldPath=path;oldDirectory=pwd;
cleanup=onCleanup(@()restoreClient(oldPath,oldDirectory)); %#ok<NASGU>

%% Actual simulator and all five methods, with only two trials.
actual=makeFixture(source,live,fullfile(out,'actual'),false);
inputFiles=dir(fullfile(actual,'LIoT','*.mat'));
contents=cell(numel(inputFiles),1);
for k=1:numel(inputFiles)
 contents{k}=filereadBytes(fullfile(inputFiles(k).folder,inputFiles(k).name));
end
% Sentinels detect accidental deletion of old global partial/checkpoint files.
sentinelCSV=fullfile(actual,'APT_clustering_comparison_partial.csv');
writeLocal(sentinelCSV,'pre-existing result: preserve me');
sentinelMAT=fullfile(actual,'APT_clustering_comparison_checkpoint.mat');
sentinel=314159;save(sentinelMAT,'sentinel');
first=runFixture(actual);
second=runFixture(actual);
assert(~strcmp(first.OutputRoot,second.OutputRoot),'Every invocation must create a fresh run.');
checkRun(first,actual,5);
checkRun(second,actual,5);
assert(strcmp(fileread(sentinelCSV),'pre-existing result: preserve me'));
D=load(sentinelMAT);assert(D.sentinel==sentinel);
after=dir(fullfile(actual,'LIoT','*'));after=after(~[after.isdir]);
assert(numel(after)==numel(inputFiles),'Source dataset directory gained output files.');
for k=1:numel(inputFiles)
 assert(isequal(contents{k},filereadBytes(fullfile(inputFiles(k).folder,inputFiles(k).name))));
end

%% Fail the first configuration inside its working directory; continue next.
failed=makeFixture(source,live,fullfile(out,'intentional_failure'),true);
writeFailureStubs(failed);
lastwarn('');
recovered=runFixture(failed);
[warningMessage,~]=lastwarn;
assert(~contains(warningMessage,'onCleanup'),'Cleanup must not throw while handling a method error.');
assert(sum(recovered.Summary.Status=="Failed")==5);
assert(sum(recovered.Summary.Status=="Success")==5);
assert(isempty(recovered.Experiments{1,1,1}));
assert(~isempty(recovered.Experiments{1,1,2}));
root=recovered.OutputRoot;
assert(isfile(fullfile(root,'LIoT_theta_row_01_K_1','comparison_error.txt')));
assert(isfile(fullfile(root,'LIoT_theta_row_01_K_1','proposed_marker.txt')));
assert(isfile(fullfile(root,'LIoT_theta_row_01_K_2','baseline_marker.txt')));
assert(~isfile(fullfile(failed,'proposed_marker.txt')));
assert(~isfolder(fullfile(failed,'LIoT','Clustering_comparison_results')));
assert(~isfile(fullfile(failed,'APT_clustering_comparison_partial.csv')));
assert(~isfile(fullfile(failed,'APT_clustering_comparison_checkpoint.mat')));

report=struct('FirstOutput',first.OutputRoot,'SecondOutput',second.OutputRoot, ...
 'FailureOutput',recovered.OutputRoot,'InputFilesPreserved',true, ...
 'UniqueTimestampRuns',true,'FailureThenRecovery',true,'ActualMethodsPassed',true);
save(fullfile(out,'ClusteringOutputVerification.mat'),'report');
fprintf('PASS: timestamp outputs, source preservation, five actual methods and error cleanup.\n%s\n',out);
end

function folder=makeFixture(source,live,folder,failFirst)
mkdir(folder);
names={'validate_Proposed.m','compare_APT_clustering_methods.m', ...
 'clustering_parallel_config.m','exp_parallel_workers.m','exp_parallel_store.m', ...
 'exp_parallel_value.m','exp_parallel_progress.m'};
for k=1:numel(names),copyfile(fullfile(live,names{k}),fullfile(folder,names{k}));end
text=fileread(source);
text=replaceOne(text,'(?m)^datasetNames\s*=\s*\{[\s\S]*?\};[^\n]*', ...
 'datasetNames = {''LIoT''};');
if failFirst,communities='[1 2]';stop='false';else,communities='1';stop='true';end
text=replaceOne(text,'(?m)^communityValues\s*=\s*[^;]+;', ...
 ['communityValues = ' communities ';']);
text=replaceOne(text,'(?m)^numberOfTrials\s*=\s*[^;]+;','numberOfTrials = 2;');
text=replaceOne(text,'(?m)^stopOnError\s*=\s*[^;]+;',['stopOnError = ' stop ';']);
text=replaceOne(text,'(?m)^requestedParallelConfig\s*=\s*[^;]+;', ...
 'requestedParallelConfig = clustering_parallel_config(struct(''enable'',false,''maximumWorkers'',1));');
writeLocal(fullfile(folder,'main_compare_clustering.m'),text);
data=fullfile(folder,'LIoT');mkdir(data);
n=60;A=spdiags(ones(n,2),[-1 1],n,n);phi=(1:n)';psi=.5*ones(n,1);
save(fullfile(data,'LIoT_A.mat'),'A');save(fullfile(data,'LIoT_phi.mat'),'phi');
save(fullfile(data,'LIoT_psi.mat'),'psi');
end

function text=replaceOne(text,pattern,replacement)
matches=regexp(text,pattern,'match');
assert(numel(matches)==1,'Fixture patch must match exactly once: %s',pattern);
text=regexprep(text,pattern,replacement,'once');
end

function result=runFixture(folder)
oldPath=path;oldDirectory=pwd;
cleanup=onCleanup(@()restoreClient(oldPath,oldDirectory)); %#ok<NASGU>
cd(folder);addpath(folder,'-begin');
clear validate_Proposed compare_APT_clustering_methods;
log=evalc('run(fullfile(folder,''main_compare_clustering.m''));');
assert(strcmp(pwd,folder),'Method execution must restore the caller directory.');
result=AllResults;
writeLocal(fullfile(result.OutputRoot,'verification_console.log'),log);
end

function checkRun(R,folder,recordCount)
assert(isfolder(R.OutputRoot));
[runParent,runName]=fileparts(R.OutputRoot);
assert(strcmp(runParent,folder)&&startsWith(runName,'Clustering_'));
assert(height(R.Summary)==recordCount&&all(R.Summary.Status=="Success"));
assert(all(startsWith(R.Summary.ResultDirectory,string(R.OutputRoot)+filesep)));
assert(isfile(fullfile(R.OutputRoot,'APT_clustering_all_results_summary.csv')));
assert(isfile(fullfile(R.OutputRoot,'APT_clustering_all_results.mat')));
assert(isfile(fullfile(R.OutputRoot,'APT_clustering_overall_method_summary.csv')));
assert(~isfile(fullfile(R.OutputRoot,'APT_clustering_comparison_partial.csv')));
assert(~isfile(fullfile(R.OutputRoot,'APT_clustering_comparison_checkpoint.mat')));
experiment=fullfile(R.OutputRoot,'LIoT_theta_row_01_K_1');
assert(isfolder(experiment));
assert(isfile(fullfile(experiment,'LIoT_comparison_theta_row_01_K_1.mat')));
assert(~isfolder(fullfile(folder,'LIoT','Clustering_comparison_results')));
assert(~isfile(fullfile(folder,'APT_clustering_all_results.mat')));
end

function writeFailureStubs(folder)
proposed=strjoin({ ...
 'function R=validate_Proposed(varargin)', ...
 'fid=fopen(''proposed_marker.txt'',''w'');fprintf(fid,''inside experiment'');fclose(fid);', ...
 'if varargin{5}==1,error(''Verify:IntentionalFailure'',''Injected method error'');end', ...
 'R=struct(''Simulation'',{{}},''Inference'',{{}});', ...
 'end'},newline);
compare=strjoin({ ...
 'function R=compare_APT_clustering_methods(varargin)', ...
 'fid=fopen(''baseline_marker.txt'',''w'');fprintf(fid,''inside experiment'');fclose(fid);', ...
 'Method=["Proposed";"K-means";"Louvain";"Girvan-Newman";"Spectral"];', ...
 'KAccuracy=ones(5,1);K_MAE=zeros(5,1);K_Bias=zeros(5,1);', ...
 'MeanARI=ones(5,1);StdARI=zeros(5,1);MeanNMI=ones(5,1);StdNMI=zeros(5,1);', ...
 'MeanPairwiseF1=ones(5,1);StdPairwiseF1=zeros(5,1);MeanRuntime=zeros(5,1);', ...
 'Summary=table(Method,KAccuracy,K_MAE,K_Bias,MeanARI,StdARI,MeanNMI,StdNMI,MeanPairwiseF1,StdPairwiseF1,MeanRuntime);', ...
 'R=struct(''Summary'',Summary,''TrialTable'',table((1:2)'',''VariableNames'',{''TrialID''}));', ...
 'end'},newline);
writeLocal(fullfile(folder,'validate_Proposed.m'),proposed);
writeLocal(fullfile(folder,'compare_APT_clustering_methods.m'),compare);
end

function data=filereadBytes(file)
fid=fopen(file,'rb');assert(fid>=0);cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
data=fread(fid,Inf,'*uint8');
end

function writeLocal(file,text)
fid=fopen(file,'w');assert(fid>=0);cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s',text);
end

function restoreClient(oldPath,oldDirectory)
path(oldPath);if isfolder(oldDirectory),cd(oldDirectory);end
end
