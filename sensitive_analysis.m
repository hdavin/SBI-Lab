function R=sensitive_analysis(dataRoot,user)
% SENSITIVE_ANALYSIS 四个敏感性分析实验。
% 只运行已知误报率实验：Experiments=1，或run_sensitive_false_alarms。
% 1 (FigSensitivity01)：六网络；覆盖率0.7、检测率0.9、K=1、受损比例5%；
%    扫描已覆盖且真实未受损节点的误报概率0.01:0.01:0.10，比较五方法全设备MSE。
% 2 (FigSensitivity02)：六网络、四种IDS部署；100条独立K=1攻击轨迹，
%    最大20%攻击的连通增长前缀为0.02:0.02:0.20，部署和检测随机数固定；
%    RWR/LGC/BAG/SBI比较未报警且真实受损设备的sum_i p_i phi_i。
% 3 (FigSensitivity03_Synthetic_MSEAll)：(a)规模1000:200:3000；
%    (b)固定2000节点，随机增删-3500:500:0条边（8组，负数表示删边），比较五方法全设备MSE
%    随实际平均度的变化。每点20次；删除时保持连通，真实图用于攻击和推断。
% 4 (FigSensitivity04)：六网络、K=1，每参数点100次；(a)受损比例
%    0.02:0.02:0.40，固定覆盖率0.7/检测率0.9；(b)覆盖率
%    0.10:0.05:1.00，固定受损比例0.20/检测率0.9；(c)检测率
%    0.60:0.02:0.96，固定受损比例0.20/覆盖率0.7。纵轴均为平均隐藏核心数。
% 1、3默认每设置20次；2的RiskTrials=100；4的CoreTrials=100。
% 示例：R=sensitive_analysis(dataRoot,struct('Experiments',1:4));
if nargin<1||isempty(dataRoot),dataRoot=fileparts(mfilename('fullpath'));end
if isstruct(dataRoot)
 assert(nargin<2,'Pass options either as the first or second argument.');
 user=dataRoot;dataRoot=fileparts(mfilename('fullpath'));
elseif nargin<2,user=struct;end
c=sensitive_analysis_config(user);
codeRoot=fileparts(mfilename('fullpath'));oldPath=path;addpath(codeRoot);
pathCleanup=onCleanup(@()path(oldPath)); %#ok<NASGU>
if isempty(c.OutputRoot)
 c.OutputRoot=fullfile(dataRoot,['Sensitivity_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
if ~isfolder(c.OutputRoot),mkdir(c.OutputRoot);end
resultFile=fullfile(c.OutputRoot,'Results_sensitive.mat');
definition=runDefinition(c,dataRoot,codeRoot);
if isfile(resultFile)
 assert(c.Resume,'APT:SensitivityExists','Output already exists. Enable Resume or select a new OutputRoot.');
 saved=load(resultFile,'R');R=saved.R;
 assert(isequaln(R.RunDefinition,definition),'APT:SensitivityResumeMismatch', ...
  'Settings, source code, or input data changed. Use a new OutputRoot; old results were not overwritten.');
else
 R=struct('SchemaVersion','sbi-sensitivity-nested-risk-v3','Configuration',c,'RunDefinition',definition, ...
  'Settings',table,'Trials',table,'Summary',table,'CalibrationBins',table, ...
  'Fits',struct,'FalseAlarmFits',struct,'CompletedGroups',strings(0,1),'NetworkInformation',table);
end
R.Configuration=c;
% 保存完整参数索引以支持续跑时追加实验；只执行用户选中的设置。
allc=c;
allc.Experiments={'false_alarms','risk_loss_fraction', ...
    'network_size','hidden_core_sweeps'};
R.Settings=apt_sensitive_settings(allc);
settings=R.Settings(ismember(R.Settings.Experiment,string(c.Experiments)),:);
writetable(R.Settings,fullfile(c.OutputRoot,'Settings.csv'));
diary(fullfile(c.OutputRoot,'console_sensitive.txt'));diaryCleanup=onCleanup(@()diary('off')); %#ok<NASGU>
fprintf('SBI sensitivity: %s, %d datasets, %d conditions, %d test trials/condition.\n', ...
 c.Profile,numel(c.DatasetNames),height(settings),c.Trials);
if ismember('hidden_core_sweeps',c.Experiments)
 fprintf('  Structural-core sweep: %d test trials/setting.\n',c.CoreTrials);
end
if ismember('risk_loss_fraction',c.Experiments)
 fprintf('  Nested hidden-risk sweep: %d independent trajectories/network; four methods.\n',c.RiskTrials);
end
fprintf('Output: %s\n',c.OutputRoot);
if strcmpi(c.Profile,'quick'),fprintf('QUICK PROFILE: integration check only; do not report these estimates as final results.\n');end
hasSize=ismember('network_size',c.Experiments);
needsFit=any(ismember(c.Experiments,{'false_alarms','risk_loss_fraction','network_size'}));
needsKnownFit=c.KnownFalseAlarmModel&&ismember('false_alarms',c.Experiments);
needsCleanFit=any(ismember(c.Experiments,{'risk_loss_fraction','network_size'})) || ...
 (ismember('false_alarms',c.Experiments)&&~c.KnownFalseAlarmModel);
totalGroups=numel(c.DatasetNames)*(numel(c.Experiments)-double(hasSize)) + ...
 (numel(c.NetworkSizes)+double(c.IncludeDegreeSweep)*numel(c.EdgeDeltas))*double(hasSize);
workers=apt_start_parallel(c);
for di=1:numel(c.DatasetNames)
 name=c.DatasetNames{di};datasetSeed=apt_sensitive_seed(c.Seed,name);
 if hasSize&&numel(c.Experiments)==1&&~strcmp(name,'Synthetic'),continue;end
 fprintf('\nPreparing %s\n',name);
 [A,phi,psi]=apt_load_dataset(dataRoot,name);
 E=apt_community('prepare',A,phi,psi,c.Base);
 if needsFit,E.ScopeGraph=apt_scope_graph(A);end
 folder=fullfile(c.OutputRoot,name);if ~isfolder(folder),mkdir(folder);end
 if c.CacheTestAttacks && ~isfolder(fullfile(folder,'TestAttacks')),mkdir(fullfile(folder,'TestAttacks'));end
 if isempty(R.NetworkInformation)||~any(string(R.NetworkInformation.Dataset)==string(name))
  info=table(string(name),E.N,nnz(A)/2,mean(full(sum(A,2))),max(full(sum(A,2))), ...
   'VariableNames',{'Dataset','Nodes','Edges','MeanDegree','MaxDegree'});
  R.NetworkInformation=[R.NetworkInformation;info];
 end
 fit=struct;
 if needsCleanFit
  if ~isfield(R.Fits,name)
   fit=apt_sensitive_fit(E,c,name,apt_sensitive_seed(datasetSeed,'fit'),workers,true);
   assert(all(isfinite([fit.Parameters.Beta,fit.Parameters.Lambda])), ...
    'APT:SensitivityFit','No common valid training snapshots for %s. Increase TrainingTrials or TrainingRates.',name);
   fit.Baselines=apt_fit_scope_baselines(E,fit.TrainingCases,c.Base, ...
    apt_sensitive_seed(datasetSeed,'baseline_fit'));
   fit=rmfield(fit,'TrainingCases');
   R.Fits.(name)=fit;
   saveCheckpoint(R,resultFile);
  end
  fit=R.Fits.(name);
  writetable(fit.Candidates,fullfile(folder,'TrainingCandidates.csv'));
  fprintf('  Fixed beta=%.6g, lambda=%.6g, validation threshold=%.3g\n', ...
   fit.Parameters.Beta,fit.Parameters.Lambda,fit.Threshold);
 end
 knownFit=struct;
 if needsKnownFit
  if ~isfield(R.FalseAlarmFits,name)
   fc=c;fc.TrainingRates=c.KnownFPTrainingRates;
   fc.TrainingFalseAlarmValues=c.KnownFPTrainingValues;
   knownFit=apt_sensitive_fit(E,fc,name, ...
       apt_sensitive_seed(datasetSeed,'known_fp_fit'),workers,true);
   assert(all(isfinite([knownFit.Parameters.Beta,knownFit.Parameters.Lambda])), ...
       'APT:SensitivityFit','No common valid noisy training snapshots for %s.',name);
   knownFit.Baselines=apt_fit_scope_baselines(E,knownFit.TrainingCases,c.Base, ...
       apt_sensitive_seed(datasetSeed,'known_fp_baseline_fit'));
   knownFit=rmfield(knownFit,'TrainingCases');
   knownFit.ObservationProtocol="Known false-alarm probability; independently generated noisy training and validation attacks";
   R.FalseAlarmFits.(name)=knownFit;saveCheckpoint(R,resultFile);
  end
  knownFit=R.FalseAlarmFits.(name);
  writetable(knownFit.Candidates,fullfile(folder,'TrainingCandidates_known_false_alarms.csv'));
  fprintf('  Known-FP fixed beta=%.6g, lambda=%.6g; training rates=%s, false-alarm levels=%s\n', ...
      knownFit.Parameters.Beta,knownFit.Parameters.Lambda, ...
      mat2str(c.KnownFPTrainingRates),mat2str(c.KnownFPTrainingValues));
 end
 context=struct('Orders',struct('Uniform',[]));
 if needsFit&&ismember('risk_loss_fraction',c.Experiments)
  for policy=string(c.CoveragePolicies)
   context.Orders.(char(policy))=apt_coverage_order(E,policy);
  end
 end
 if ismember('hidden_core_sweeps',c.Experiments)
  context.CoreGraph=apt_core('prepare',A);
 end
 for ei=1:numel(c.Experiments)
  ex=string(c.Experiments{ei});key=string(name)+"/"+ex;
  if ex=="network_size"&&~strcmp(name,'Synthetic'),continue;end
  if ex=="network_size"
   conditions=settings(settings.Experiment==ex & string(settings.CoreSweep)~="mean_degree",:);
   assert(isfield(fit,'Baselines'),'Missing baseline models for Synthetic size experiment.');
   for si=1:height(conditions)
    n=conditions.NetworkSize(si);sizeKey=key+"/N"+string(n);
    if ismember(sizeKey,R.CompletedGroups)
     fprintf('  Resume: %s already complete.\n',sizeKey);continue;
    end
    F=apt_sensitive_network(n,phi,psi,c, ...
      apt_sensitive_seed(datasetSeed,sprintf('network_N%d',n)));
    parts=cell(c.Trials,1);
    progress=apt_parallel_progress(char(sizeKey),c.Trials,workers);
    setting=conditions(si,:);
    parfor (q=1:c.Trials,workers)
     parts{q}=apt_sensitive_trial(F,fit,context,c,name,setting,q,datasetSeed);
     if ~isempty(progress),send(progress,1);end
    end
    for q=1:c.Trials,R.Trials=apt_sensitive_append_rows(R.Trials,parts{q}.Rows);end
    R.CompletedGroups(end+1,1)=sizeKey;
    netInfo=table(string(sizeKey),F.N,nnz(F.A)/2, ...
     mean(full(sum(F.A,2))),max(full(sum(F.A,2))), ...
     'VariableNames',R.NetworkInformation.Properties.VariableNames);
    R.NetworkInformation=[R.NetworkInformation;netInfo];
    R=apt_sensitive_report(R,c.OutputRoot);saveCheckpoint(R,resultFile);
    fprintf('  Saved %s.\n',sizeKey);
   end
   if c.IncludeDegreeSweep
    R=apt_sensitive_degree_sweep(R,phi,psi,fit,c,datasetSeed,workers,resultFile);
   end
   continue;
  end
  if ismember(key,R.CompletedGroups),fprintf('  Resume: %s already complete.\n',ex);continue;end
  if ex=="risk_loss_fraction"
   R=apt_sensitive_nested_risk_sweep(R,E,fit,context,c,name,workers,resultFile);
   fprintf('  Saved %s (%d nested trajectories).\n',key,c.RiskTrials);
   continue;
  end
  conditions=settings(settings.Experiment==ex,:);
  activeFit=fit;
  if ex=="false_alarms"&&c.KnownFalseAlarmModel,activeFit=knownFit;end
  nTrials=c.Trials;
  if ex=="hidden_core_sweeps",nTrials=c.CoreTrials;end
  parts=cell(nTrials,1);
  progress=apt_parallel_progress(char(key),nTrials,workers);
  parfor (q=1:nTrials,workers)
   parts{q}=apt_sensitive_trial(E,activeFit,context,c,name,conditions,q,datasetSeed);
   if ~isempty(progress),send(progress,1);end
  end
  for q=1:nTrials,R.Trials=apt_sensitive_append_rows(R.Trials,parts{q}.Rows);end
  R.CompletedGroups(end+1,1)=key;
  R=apt_sensitive_report(R,c.OutputRoot);
  saveCheckpoint(R,resultFile);
  fprintf('  Saved %s (%d/%d dataset/experiment groups complete).\n',key, ...
  numel(R.CompletedGroups),totalGroups);
 end
end
R=apt_sensitive_report(R,c.OutputRoot);
writetable(R.NetworkInformation,fullfile(c.OutputRoot,'NetworkInformation.csv'));
saveCheckpoint(R,resultFile);
if c.Plot
 R.FigureArtifacts=plot_sensitive_analysis(R,c.OutputRoot,c);
 writetable(R.FigureArtifacts,fullfile(c.OutputRoot,'FigureArtifacts.csv'));
 saveCheckpoint(R,resultFile);
end
fprintf('\nSensitivity suite complete: %s\n',resultFile);
end

function saveCheckpoint(R,file)
% Finish writing a new file before replacing the previous checkpoint.
temporary=[file '.next.mat'];
save(temporary,'R','-v7.3');movefile(temporary,file,'f');
end

function d=runDefinition(c,dataRoot,codeRoot)
% Exact input/code hashes prevent accidental reuse after source/data edits.
ignored={'OutputRoot','Resume','Plot','PlotVisible','ExportFormats','FontName', ...
 'UseParallel','ParallelWorkers','RiskBatchSize','Experiments'};
cfg=rmfield(c,ignored);d=struct('Configuration',cfg,'Inputs',struct,'Code',struct);
for name=c.DatasetNames
 for suffix={'A','phi','psi'}
  file=fullfile(dataRoot,name{1},[name{1} '_' suffix{1} '.mat']);
  assert(isfile(file),'APT:SensitivityData','Missing input file: %s.',file);
  d.Inputs.([name{1} '_' suffix{1}])=fileHash(file);
 end
end
files=dir(fullfile(codeRoot,'*.m'));
for i=1:numel(files),d.Code.(erase(files(i).name,'.m'))=fileHash(fullfile(codeRoot,files(i).name));end
end

function h=fileHash(file)
fid=fopen(file,'rb');assert(fid>=0,'Cannot read %s.',file);cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
bytes=fread(fid,inf,'*uint8');md=java.security.MessageDigest.getInstance('SHA-256');md.update(bytes);
value=typecast(md.digest(),'uint8');h=lower(reshape(dec2hex(value,2).',1,[]));
end
