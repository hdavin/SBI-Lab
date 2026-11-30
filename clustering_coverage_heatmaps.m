function R=clustering_coverage_heatmaps(dataRoot,user)
% CLUSTERING_COVERAGE_HEATMAPS LIoT上Proposed的覆盖率×检测率热力图。
% 默认19×19个参数格，每格100次，误报率0，K=3，每活动约妥协5%。
% 横轴为CoverageRate，纵轴为DetectionRate；四图为Kacc、ARI、NMI、F1。
% 同一trial在全部参数格复用攻击范围、覆盖排列和设备检测随机数；
% 不按报警数/可见活动数重抽样。独立历史单活动样本在每格重建规模先验。
% 原始未定义指标保留NaN，参与均值的指标按0处理，失败也按0计入100次。
% 并行：历史参数格、历史/测试攻击和每覆盖列中的独立试验使用parfor；
% 外层覆盖率循环及结果写盘保持顺序，网络/攻击/先验在worker中只缓存一次。
% 单独重画：D=load(resultFile,'R');plot_clustering_coverage_heatmaps(D.R,out,D.R.Configuration);
if nargin<1||isempty(dataRoot),dataRoot=fileparts(mfilename('fullpath'));end
if isstruct(dataRoot),user=dataRoot;dataRoot=fileparts(mfilename('fullpath'));
elseif nargin<2,user=struct;end
c=clustering_coverage_heatmap_config(user);
codeRoot=fileparts(mfilename('fullpath'));addpath(codeRoot,'-begin');
[A,phi,psi,inputFiles]=loadInputs(dataRoot);
if isempty(c.OutputRoot)
    c.OutputRoot=fullfile(dataRoot,['Heatmaps_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
if ~isfolder(c.OutputRoot),mkdir(c.OutputRoot);end
file=fullfile(c.OutputRoot,'Results_clustering_coverage_heatmaps.mat');
definition=runDefinition(c,codeRoot,inputFiles);
settings=gridSettings(c);
if isfile(file)
    assert(c.Resume,'APT:CoverageGridExists','Select a new OutputRoot or enable Resume.');
    D=load(file,'R');R=D.R;
    assert(isequaln(R.RunDefinition,definition),'APT:CoverageGridResume', ...
        'Configuration, code, or data changed. Use a new OutputRoot.');
else
    R=struct('SchemaVersion','clustering-coverage-grid-v1','Configuration',c, ...
        'RunDefinition',definition,'Settings',settings,'Trials',table,'Summary',table, ...
        'CompletedCoverageIndices',zeros(0,1),'Simulation',{{}}, ...
        'HistorySimulation',{{}},'HistoricalObservedCounts',[], ...
        'PriorInformation',table,'Inference',{{}},'Matrices',struct);
end
R.Configuration=c;R.Settings=settings;
writetable(settings,fullfile(c.OutputRoot,'Settings_coverage_detection.csv'));
diary(fullfile(c.OutputRoot,'console_coverage_grid.txt'));
diaryCleanup=onCleanup(@()diary('off')); %#ok<NASGU>
fprintf('LIoT Proposed: %d coverage x %d detection settings, %d trials/cell, false alarms=0.\n', ...
    numel(c.CoverageValues),numel(c.DetectionValues),c.Trials);
parallel=clustering_parallel_config(struct('enable',c.UseParallel,'maximumWorkers',c.ParallelWorkers));
workers=exp_parallel_workers(parallel,max(c.Trials,c.HistoricalTrials));
R.Execution=struct('UseParallel',workers>0,'Workers',workers,'MATLABVersion',version, ...
    'RequestedParallel',parallel,'WorkerDataCached',workers>0,'HistoricalPriorGridParallel',workers>0, ...
    'PairedAcrossSettings',true,'PrimaryPopulation','All IDS alarms (zero false positives)');
fprintf('Trial execution: %d process workers (0 = serial).\n',workers);
% Full-visibility snapshots here are only a simulator interface: their alarm
% fields are discarded. Actual observations are rebuilt from saved uniforms.
engineOptions=struct('K',c.K,'AttackFraction',c.AttackFraction, ...
    'CoverageRate',1,'DetectionRate',1,'Seed',c.Seed,'ProposedRestarts',c.ProposedRestarts);
C=validate_Proposed('fa_prepare',A,phi,psi,engineOptions);
R.Parameters=struct('Simulation',C.SimulationParameters,'Model',C.ModelParameters);
if isempty(R.Simulation)
    H=C;H.Options.Seed=c.Seed+10000000;
    H.SimulationParameters.baseRandomSeed=H.Options.Seed;
    history=cell(c.HistoricalTrials,1);
    queue=exp_parallel_progress('Independent historical scopes',c.HistoricalTrials,workers);
    parfor (q=1:c.HistoricalTrials,workers)
        S=validate_Proposed('fa_simulate',H,1,q);
        history{q}=pairedAttack(S,H.Options.Seed,q);
        if ~isempty(queue),send(queue,1);end
    end
    simulation=cell(c.Trials,1);
    queue=exp_parallel_progress('Paired test scopes',c.Trials,workers);
    parfor (q=1:c.Trials,workers)
        S=validate_Proposed('fa_simulate',C,c.K,q);
        simulation{q}=pairedAttack(S,c.Seed,q);
        if ~isempty(queue),send(queue,1);end
    end
    % 各参数格的历史报警统计相互独立，列切片输出后按SettingID顺序合并。
    historyPayload=struct('History',{history},'Model',C.ModelParameters);
    [historyData,historyDataCleanup]=exp_parallel_store(historyPayload,workers);
    priorColumns=cell(height(settings),1);priors=cell(height(settings),1);
    queue=exp_parallel_progress('Historical prior grid',height(settings),workers);
    parfor (ci=1:height(settings),workers)
        local=exp_parallel_value(historyData);
        column=zeros(numel(local.History),1);
        for q=1:numel(local.History)
            O=apt_clustering_grid_snapshot(local.History{q},settings.CoverageRate(ci),settings.DetectionRate(ci));
            column(q)=O.AlarmCount;
        end
        P=validate_Proposed('fa_prior',column,local.Model);
        P.SettingID=ci;P.CoverageRate=settings.CoverageRate(ci);
        P.DetectionRate=settings.DetectionRate(ci);priors{ci}=P;
        priorColumns{ci}=column;
        if ~isempty(queue),send(queue,1);end
    end
    counts=horzcat(priorColumns{:});
    clear historyDataCleanup historyData;
    R.Simulation=simulation;R.HistorySimulation=history;
    R.HistoricalObservedCounts=counts;R.PriorInformation=struct2table(vertcat(priors{:}));
    R.Inference=cell(numel(c.CoverageValues),1);
    writetable(R.PriorInformation,fullfile(c.OutputRoot,'Historical_size_priors.csv'));
    saveCheckpoint(R,file);
end
payload=struct('Context',C,'Simulation',{R.Simulation}, ...
    'HistoricalObservedCounts',R.HistoricalObservedCounts,'PriorInformation',R.PriorInformation);
[workerData,workerDataCleanup]=exp_parallel_store(payload,workers); %#ok<NASGU>
% One checkpoint per coverage column keeps the large grid resumable without
% repeatedly writing the entire MAT file after each individual cell.
for xi=1:numel(c.CoverageValues)
    if ismember(xi,R.CompletedCoverageIndices)
        fprintf('Resume: coverage %.2f complete.\n',c.CoverageValues(xi));continue;
    end
    rows=settings(settings.CoverageIndex==xi,:);
    fprintf('\nCoverage %.2f (%d/%d): %d detection levels x %d trials\n', ...
        c.CoverageValues(xi),xi,numel(c.CoverageValues),height(rows),c.Trials);
    parts=cell(c.Trials,1);details=cell(c.Trials,1);
    queue=exp_parallel_progress(sprintf('Coverage %.2f',c.CoverageValues(xi)),c.Trials,workers);
    parfor (q=1:c.Trials,workers)
        local=exp_parallel_value(workerData);
        [parts{q},details{q}]=evaluateColumn(local.Context,local.Simulation{q},rows, ...
            local.HistoricalObservedCounts,local.PriorInformation,c,q);
        if ~isempty(queue),send(queue,1);end
    end
    for q=1:c.Trials,R.Trials=[R.Trials;parts{q}];end
    if c.SaveInference,R.Inference{xi}=details;end
    R.CompletedCoverageIndices(end+1,1)=xi;
    R.Summary=summarize(R.Trials);R.Matrices=matrixTables(R.Summary,c);
    writetable(R.Trials,fullfile(c.OutputRoot,'Trials_coverage_detection.csv'));
    writetable(R.Summary,fullfile(c.OutputRoot,'Summary_coverage_detection.csv'));
    writeMatrices(R.Matrices,c,c.OutputRoot);
    saveCheckpoint(R,file);
end
if c.Plot
    R.FigureArtifacts=plot_clustering_coverage_heatmaps(R,c.OutputRoot,c);
    writetable(R.FigureArtifacts,fullfile(c.OutputRoot,'FigureArtifacts.csv'));
    saveCheckpoint(R,file);
end
fprintf('\nCompleted: %s\n',file);
end

function S=pairedAttack(original,seed,q)
n=numel(original.TrueMask);
stream=RandStream('mt19937ar','Seed',mod(seed+2000000+q,2^32-1));
order=randperm(stream,n)';
detectionStream=RandStream('mt19937ar','Seed',mod(seed+4000000+q,2^32-1));
scopes=cellfun(@(x)x.Nodes(:),original.Campaigns,'UniformOutput',false);
S=struct('TrueMask',original.TrueMask(:),'TruthLabels',original.TruthLabels(:), ...
    'Sources',original.Sources,'Scopes',{scopes},'CoverageOrder',order, ...
    'DetectionUniform',rand(detectionStream,n,1),'Trial',q, ...
    'SimulationBaseSeed',seed,'CoverageSeed',mod(seed+2000000+q,2^32-1), ...
    'DetectionSeed',mod(seed+4000000+q,2^32-1));
end

function [T,details]=evaluateColumn(C,S,settings,counts,priorInfo,c,q)
rows=cell(height(settings),1);details=cell(height(settings),1);
cache=containers.Map('KeyType','char','ValueType','any');
for ci=1:height(settings)
    setting=settings(ci,:);id=setting.SettingID;
    O=apt_clustering_grid_snapshot(S,setting.CoverageRate,setting.DetectionRate);
    prior=priorInfo(priorInfo.SettingID==id,:);
    % Reuse only mathematically identical inputs within this trial. A changed
    % historical prior must not reuse a partition from another parameter cell.
    key=[sprintf('%.17g_%.17g|',prior.Mean,prior.Std),sprintf('%d,',O.ObservedNodes)];
    timer=tic;hit=isKey(cache,key);
    if hit
        P=cache(key);
    else
        try
            P=validate_Proposed('fa_infer',C,O.ObservedNodes,counts(:,id),q);
        catch failure
            P=struct('EstimatedK',nan,'EstimatedLabels',nan(O.AlarmCount,1), ...
                'InferenceTime',nan,'Status',"Failed",'ErrorMessage',string(failure.message));
        end
        if P.Status=="OK",cache(key)=P;end
    end
    raw=struct('ARI',nan,'NMI',nan,'PairwiseF1',nan);
    r=struct('SettingID',id,'CoverageRate',setting.CoverageRate, ...
        'DetectionRate',setting.DetectionRate,'FalseAlarmRate',0,'Trial',q, ...
        'Method',"Proposed",'TrueK',c.K,'EstimatedK',P.EstimatedK, ...
        'KAccuracy',0,'ARI',0,'NMI',0,'PairwiseF1',0, ...
        'RawARI',nan,'RawNMI',nan,'RawPairwiseF1',nan, ...
        'Status',string(P.Status),'ErrorMessage',"",'AlarmCount',O.AlarmCount, ...
        'ObservableK',O.ObservableK,'CoveredCount',sum(O.CoveredMask), ...
        'ActualCoverage',O.ActualRate,'CompromisedCount',sum(S.TrueMask), ...
        'UndefinedPartition',true,'Seconds',toc(timer),'InferenceSeconds',P.InferenceTime, ...
        'CacheHit',hit,'PriorMean',prior.Mean,'PriorStd',prior.Std, ...
        'PositiveHistoryCount',prior.PositiveCount,'PriorFallback',prior.UsedFallback);
    if isfield(P,'ErrorMessage'),r.ErrorMessage=string(P.ErrorMessage);end
    if P.Status=="OK"
        labels=P.EstimatedLabels(:);
        assert(numel(labels)==O.AlarmCount&&all(isfinite(labels)));
        assert(numel(unique(labels))==P.EstimatedK);
        if isfield(P,'PriorMean')
            assert(abs(P.PriorMean-prior.Mean)<1e-12&&abs(P.PriorStd-prior.Std)<1e-12);
        end
        r.KAccuracy=double(P.EstimatedK==c.K);
        raw=apt_clustering_partition_metrics(O.TrueLabels,labels);
    end
    for metric={'ARI','NMI','PairwiseF1'}
        r.(['Raw' metric{1}])=raw.(metric{1});
        if isfinite(raw.(metric{1})),r.(metric{1})=raw.(metric{1});end
    end
    r.UndefinedPartition=~all(isfinite([raw.ARI raw.NMI raw.PairwiseF1]));
    rows{ci}=r;
    if c.SaveInference
        details{ci}=struct('SettingID',id,'ObservedNodes',O.ObservedNodes, ...
            'EstimatedLabels',P.EstimatedLabels,'EstimatedK',P.EstimatedK, ...
            'Status',P.Status,'PriorMean',prior.Mean,'PriorStd',prior.Std);
    end
end
T=struct2table(vertcat(rows{:}));
end

function T=gridSettings(c)
[detection,coverage]=ndgrid(c.DetectionValues,c.CoverageValues);
[yi,xi]=ndgrid(1:numel(c.DetectionValues),1:numel(c.CoverageValues));
T=table((1:numel(coverage))',coverage(:),detection(:),xi(:),yi(:), ...
    repmat(c.Trials,numel(coverage),1),'VariableNames', ...
    {'SettingID','CoverageRate','DetectionRate','CoverageIndex','DetectionIndex','Trials'});
end

function S=summarize(T)
[g,S]=findgroups(T(:,{'SettingID','CoverageRate','DetectionRate','Method'}));
S.Trials=zeros(height(S),1);S.Failures=S.Trials;S.NoAlarmCount=S.Trials;
S.UndefinedPartitionCount=S.Trials;
metrics={'KAccuracy','ARI','NMI','PairwiseF1','AlarmCount','ObservableK'};
for metric=metrics
    for prefix={'Mean','Std','CI95'},S.([prefix{1} metric{1}])=nan(height(S),1);end
end
for gi=1:height(S)
    mask=g==gi;S.Trials(gi)=sum(mask);S.Failures(gi)=sum(T.Status(mask)~="OK");
    S.NoAlarmCount(gi)=sum(T.AlarmCount(mask)==0);
    S.UndefinedPartitionCount(gi)=sum(T.UndefinedPartition(mask));
    for metric=metrics
        x=T.(metric{1})(mask);S.(['Mean' metric{1}])(gi)=mean(x);
        if numel(x)>1
            S.(['Std' metric{1}])(gi)=std(x);
            S.(['CI95' metric{1}])(gi)=1.96*std(x)/sqrt(numel(x));
        end
    end
end
end

function M=matrixTables(S,c)
M=struct;metrics={'KAccuracy','ARI','NMI','PairwiseF1'};
for metric=metrics
    Z=nan(numel(c.DetectionValues),numel(c.CoverageValues));
    for k=1:height(S)
        [~,xi]=min(abs(c.CoverageValues-S.CoverageRate(k)));
        [~,yi]=min(abs(c.DetectionValues-S.DetectionRate(k)));
        Z(yi,xi)=S.(['Mean' metric{1}])(k);
    end
    M.(metric{1})=Z;
end
end

function writeMatrices(M,c,out)
names=matlab.lang.makeValidName(compose('Coverage_%.2f',c.CoverageValues));
for metric=fieldnames(M)'
    T=array2table(M.(metric{1}),'VariableNames',cellstr(names));
    T=addvars(T,c.DetectionValues(:),'Before',1,'NewVariableNames','DetectionRate');
    writetable(T,fullfile(out,['Matrix_' metric{1} '.csv']));
end
end

function [A,phi,psi,files]=loadInputs(root)
files=fullfile(root,'LIoT',{'LIoT_A.mat','LIoT_phi.mat','LIoT_psi.mat'});
names={'A','phi','psi'};values=cell(3,1);
for k=1:3
    assert(isfile(files{k}),'Missing input: %s.',files{k});D=load(files{k});
    assert(isfield(D,names{k}),'Missing variable %s.',names{k});values{k}=D.(names{k});
end
A=values{1};phi=double(values{2}(:));psi=double(values{3}(:));
end

function saveCheckpoint(R,file)
temporary=[file '.next.mat'];save(temporary,'R','-v7.3');movefile(temporary,file,'f');
end

function d=runDefinition(c,root,files)
ignored={'OutputRoot','Resume','Plot','PlotVisible','FontName','ExportFormats','UseParallel','ParallelWorkers'};
d=struct('Configuration',rmfield(c,ignored),'Inputs',struct,'Code',struct);
for k=1:numel(files),d.Inputs.(sprintf('File%d',k))=hashFile(files{k});end
code={'clustering_coverage_heatmaps','clustering_coverage_heatmap_config', ...
    'validate_Proposed','apt_clustering_grid_snapshot','apt_clustering_partition_metrics', ...
    'exp_parallel_workers','exp_parallel_store','exp_parallel_value'};
for k=1:numel(code),d.Code.(code{k})=hashFile(fullfile(root,[code{k} '.m']));end
end

function value=hashFile(file)
fid=fopen(file,'rb');assert(fid>=0,'Cannot read %s.',file);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
bytes=fread(fid,inf,'*uint8');digest=java.security.MessageDigest.getInstance('SHA-256');
digest.update(bytes);value=lower(reshape(dec2hex(typecast(digest.digest(),'uint8'),2).',1,[]));
end
