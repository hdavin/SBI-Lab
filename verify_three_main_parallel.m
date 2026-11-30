function report=verify_three_main_parallel(out)
%VERIFY_THREE_MAIN_PARALLEL 三个入口的进程池/串并行一致性缩小检查。
% 不执行正式100次实验，不删除已有并行池，不修改项目中的主程序。
% 原main_compare_clustering在临时副本中改用60节点路径/K=1/2次试验。
% 新误报入口用2次×2个误报率；热力图入口用2次×2×2个参数格。
if nargin<1||isempty(out),out=tempname;end
assert(~isfolder(out),'Use a fresh test output directory: %s.',out);
mkdir(out);root=fileparts(mfilename('fullpath'));oldPath=path;oldDirectory=pwd;
restore=onCleanup(@()restoreClient(oldPath,oldDirectory)); %#ok<NASGU>
addpath(root,'-begin');

%% Shared pool policy: disabled, no tasks, automatic limit, reuse, nesting.
default=clustering_parallel_config;
assert(default.enable&&default.maximumWorkers==4);
[n,p]=exp_parallel_workers(struct('enable',false,'maximumWorkers',2),2);
assert(n==0&&isempty(p));
[n,p]=exp_parallel_workers(struct('enable',true,'maximumWorkers',0),0);
assert(n==0&&isempty(p));
[workers,pool]=exp_parallel_workers(struct('enable',true,'maximumWorkers',2),2);
assert(workers==2&&~isempty(pool)&&~isa(pool,'parallel.ThreadPool'), ...
    'This check requires an available process pool with at least two workers.');
[automatic,reused]=exp_parallel_workers(struct('enable',true,'maximumWorkers',0),1);
assert(automatic==1&&isequal(pool,reused));
nested=zeros(2,1);
parfor (q=1:2,workers)
    nested(q)=exp_parallel_workers(struct('enable',true,'maximumWorkers',2),1);
end
assert(all(nested==0),'A worker must not start a nested process pool.');
[data,constantCleanup]=exp_parallel_store(struct('X',[1 2 3]),workers);
values=zeros(2,1);
parfor (q=1:2,workers)
    local=exp_parallel_value(data);values(q)=sum(local.X);
end
assert(all(values==6));clear constantCleanup data;
assert(isequal(gcp('nocreate'),pool),'Constant cleanup must retain the pool.');
[serialData,serialCleanup]=exp_parallel_store(struct('X',[1 2 3]),0);
assert(isempty(serialCleanup)&&isequal(exp_parallel_value(serialData),serialData));

%% 1. Exercise the actual main_compare_clustering script in two fixtures.
serialFixture=makeOriginalFixture(root,fullfile(out,'original_serial'),false);
parallelFixture=makeOriginalFixture(root,fullfile(out,'original_parallel'),true);
serialOriginal=runOriginalFixture(serialFixture);
parallelOriginal=runOriginalFixture(parallelFixture);
assert(~serialOriginal.ExecutionParallel.UseParallel&&serialOriginal.ExecutionParallel.Workers==0);
assert(parallelOriginal.ExecutionParallel.UseParallel&&parallelOriginal.ExecutionParallel.Workers==workers);
ES=serialOriginal.Experiments{1,1,1};EP=parallelOriginal.Experiments{1,1,1};
assertTables(ES.Comparison.TrialTable,EP.Comparison.TrialTable, ...
    {'TrialID','Method'}, {'TrueK','EstimatedK','KCorrect','KError', ...
    'KExternallyProvided','ObservedCount','ARI','NMI','PairwiseF1'});
for q=1:2
    assertOriginalAttack(ES.ProposedResults.Simulation{q},EP.ProposedResults.Simulation{q});
end

%% 2. False-alarm main: same attack/coverage/FP draws, metrics and prior.
addpath(root,'-begin');
base=struct('Trials',2,'HistoricalTrials',8,'FalseAlarmValues',[0 .2], ...
    'ProposedRestarts',1,'BaselineRestarts',2,'Plot',false,'ParallelWorkers',2);
c=base;c.UseParallel=false;c.OutputRoot=fullfile(out,'false_alarm_serial');
FS=main_clustering_false_alarms(root,c);
c=base;c.UseParallel=true;c.OutputRoot=fullfile(out,'false_alarm_parallel');
FP=main_clustering_false_alarms(root,c);
assert(~FS.Execution.UseParallel&&FS.Execution.Workers==0);
assert(FP.Execution.UseParallel&&FP.Execution.Workers==workers);
assert(isequaln(FS.SizePrior,FP.SizePrior));
assertTables(FS.Trials,FP.Trials,{'FalseAlarmRate','Trial','Method'}, ...
    {'TrueK','EstimatedK','KAccuracy','ARI','NMI','PairwiseF1', ...
    'RawARI','RawNMI','RawPairwiseF1','AlarmCount','FalseAlarmCount', ...
    'TrueAlarmCount','EvaluationCount','ObservableK'});
for q=1:2
    assertFields(FS.Simulation{q},FP.Simulation{q}, ...
        {'TrueMask','TruthLabels','CoveredMask','TruePositiveNodes','FalseAlarmUniform'});
end

%% 3. Heatmap main: snapshot grid, historical counts and scores agree.
base=struct('Trials',2,'HistoricalTrials',8,'CoverageValues',[.1 1], ...
    'DetectionValues',[.1 1],'ProposedRestarts',1,'Plot',false,'ParallelWorkers',2);
c=base;c.UseParallel=false;c.OutputRoot=fullfile(out,'grid_serial');
GS=clustering_coverage_heatmaps(root,c);
c=base;c.UseParallel=true;c.OutputRoot=fullfile(out,'grid_parallel');
GP=clustering_coverage_heatmaps(root,c);
assert(~GS.Execution.UseParallel&&GS.Execution.Workers==0);
assert(GP.Execution.UseParallel&&GP.Execution.Workers==workers);
assert(isequaln(GS.HistoricalObservedCounts,GP.HistoricalObservedCounts));
assert(isequaln(GS.PriorInformation,GP.PriorInformation));
assertTables(GS.Trials,GP.Trials,{'CoverageRate','DetectionRate','Trial'}, ...
    {'TrueK','EstimatedK','KAccuracy','ARI','NMI','PairwiseF1', ...
    'RawARI','RawNMI','RawPairwiseF1','AlarmCount','ObservableK', ...
    'PriorMean','PriorStd','PositiveHistoryCount','PriorFallback'});
for q=1:2
    assertFields(GS.Simulation{q},GP.Simulation{q}, ...
        {'TrueMask','TruthLabels','CoverageOrder','DetectionUniform'});
end
assert(isequaln(GS.Matrices,GP.Matrices));
[~,retained]=exp_parallel_workers(struct('enable',true,'maximumWorkers',2),2);
assert(isequal(retained,pool),'The experiment entries must reuse the existing pool.');
report=struct('OutputRoot',out,'Workers',workers,'PoolReused',true, ...
    'NestedPoolBlocked',true,'OriginalMainPassed',true, ...
    'FalseAlarmMainPassed',true,'HeatmapMainPassed',true);
save(fullfile(out,'ParallelVerification.mat'),'report');
fprintf('\nAll three main parallel checks passed with %d workers.\nOutput: %s\n',workers,out);
end

function folder=makeOriginalFixture(root,folder,parallelEnabled)
mkdir(folder);files=dir(fullfile(root,'*.m'));
for k=1:numel(files),copyfile(fullfile(root,files(k).name),fullfile(folder,files(k).name));end
file=fullfile(folder,'main_compare_clustering.m');source=fileread(file);
source=replaceOne(source,'(?m)^datasetNames\s*=\s*\{[\s\S]*?\};[^\n]*', ...
    'datasetNames = {''LIoT''};');
source=replaceOne(source,'(?m)^communityValues\s*=\s*[^;]+;', ...
    'communityValues = 1;');
source=replaceOne(source,'(?m)^numberOfTrials\s*=\s*[^;]+;', ...
    'numberOfTrials = 2;');
source=replaceOne(source,'(?m)^stopOnError\s*=\s*[^;]+;', ...
    'stopOnError = true;');
if parallelEnabled,enabled='true';else,enabled='false';end
source=replaceOne(source,'(?m)^requestedParallelConfig\s*=\s*[^;]+;', ...
    sprintf('requestedParallelConfig = clustering_parallel_config(struct(''enable'',%s,''maximumWorkers'',2));',enabled));
fid=fopen(file,'w');assert(fid>=0);cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s',source);clear cleanup;
data=fullfile(folder,'LIoT');mkdir(data);
n=60;A=spdiags(ones(n,2),[-1 1],n,n);phi=(1:n)';psi=.5*ones(n,1);
save(fullfile(data,'LIoT_A.mat'),'A');save(fullfile(data,'LIoT_phi.mat'),'phi');
save(fullfile(data,'LIoT_psi.mat'),'psi');
end

function text=replaceOne(text,pattern,replacement)
matches=regexp(text,pattern,'match');assert(numel(matches)==1,'Fixture source pattern did not match once.');
text=regexprep(text,pattern,replacement,'once');
end

function result=runOriginalFixture(folder)
oldPath=path;oldDirectory=pwd;
cleanup=onCleanup(@()restoreClient(oldPath,oldDirectory)); %#ok<NASGU>
addpath(folder,'-begin');
run(fullfile(folder,'main_compare_clustering.m'));
result=AllResults;
end

function assertOriginalAttack(A,B)
assertFields(A,B,{'Sources','ObservedNodes','TrueLabels','ObservedCommunitySizes'});
assert(numel(A.Campaigns)==numel(B.Campaigns));
for k=1:numel(A.Campaigns),assert(isequal(A.Campaigns{k}.Nodes,B.Campaigns{k}.Nodes));end
end

function assertFields(A,B,names)
for name=names,assert(isequaln(A.(name{1}),B.(name{1})),'Mismatch in %s.',name{1});end
end

function assertTables(A,B,keys,metrics)
A=sortrows(A,keys);B=sortrows(B,keys);
assert(isequal(A(:,keys),B(:,keys)),'Trial keys differ.');
for name=metrics
    x=double(A.(name{1}));y=double(B.(name{1}));
    assert(isequal(isnan(x),isnan(y)),'NaN pattern differs in %s.',name{1});
    finite=isfinite(x)&isfinite(y);
    assert(all(abs(x(finite)-y(finite))<1e-10),'Scores differ in %s.',name{1});
    assert(isequal(isinf(x),isinf(y)),'Inf pattern differs in %s.',name{1});
end
end

function restoreClient(oldPath,oldDirectory)
path(oldPath);cd(oldDirectory);
end
