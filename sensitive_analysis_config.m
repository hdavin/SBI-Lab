function c=sensitive_analysis_config(user)
% 四个敏感性分析实验的参数入口；编号和图号见main_sensitive_analysis.m。
% 1误报-MSE、3网络规模/平均度-MSE：每点Trials次。
% 2嵌套攻击-未报警真实受损设备风险损失：每网络RiskTrials条独立轨迹。
% 4三联图(a)受损比例、(b)IDS覆盖率、(c)IDS检测率与平均隐藏核心数：
% 每点CoreTrials次；与概率估计无关，不使用beta/lambda训练。
% 实验1默认误报率已知：KnownFalseAlarmModel=true，单独进行含噪训练。
% KnownFPTraining*控制训练观测，KnownFPPosterior控制该实验的测试采样。
if nargin<1,user=struct;end
assert(isstruct(user)&&isscalar(user),'Options must be a scalar struct.');
base=apt_config(struct('Experiments',4,'Plot',false,'SaveSnapshots',false));
if isfield(user,'Base')
 for f=fieldnames(user.Base)',base.(f{1})=user.Base.(f{1});end
end
names={'false_alarms','risk_loss_fraction','network_size','hidden_core_sweeps'};
% 实验4固定项：K=1，(a)gamma=.7/theta=.9；(b)fraction=.2/theta=.9；
% (c)fraction=.2/gamma=.7。CoreTrials=100只用于实验4。
% 实验1--3的扫描网格分别由FalseAlarmValues、LossFractionValues、
% NetworkSizes控制；EdgeDeltas为实验3(b)的增删边数，负数表示删除。
% IncludeDegreeSweep=false时仅运行旧规模扫描；Core*Values用于实验4。
c=struct('Base',base,'Profile','full','DatasetNames',{base.DatasetNames}, ...
 'Experiments',{names},'Trials',20,'CoreTrials',100,'RiskTrials',100, ...
 'RiskBatchSize',48,'RiskSeed',[],'Seed',20261026,'OutputRoot','', ...
 'Resume',true,'CacheTestAttacks',true,'Plot',true,'PlotVisible',false, ...
 'FontName','Times New Roman','ExportFormats',{{'pdf','svg','fig','png'}}, ...
 'UseParallel',true,'ParallelWorkers',4, ...
 'Rate',.7,'Theta',.9,'Fraction',.05,'TrainingFraction',.05, ...
 'TrainingTrials',base.TrainingTrials,'ValidationTrials',base.ValidationTrials, ...
 'TrainingRates',[.3 .5 .7 .9],'TrainingGrid',base.DatasetTraining, ...
 'ThresholdGrid',base.ThresholdGrid,'Posterior',base.Posterior, ...
 'TargetMeanDegree',6,'CoveragePolicies',{base.CoveragePolicies}, ...
 'NetworkSizes',1000:200:3000, ...
 'IncludeDegreeSweep',true,'DegreeNetworkSize',2000, ...
 'EdgeDeltas',-3500:500:0, ...
 'LossFractionValues',.02:.02:.20, ...
 'FalseAlarmValues',.01:.01:.10, ...
 'KnownFalseAlarmModel',true, ...
 'KnownFPTrainingValues',.01:.01:.10,'KnownFPTrainingRates',[], ...
 'TrainingFalseAlarmValues',0, ...
 'KnownFPPosterior',struct('BurnIn',4000,'Samples',2000,'Thin',3,'Chains',4, ...
   'FPBlockProbability',.2,'FPSwapProbability',.2,'FPMaxBlockSize',8), ...
 'CoreFractionValues',.02:.02:.40, ...
 'CoreCoverageValues',.10:.05:1, ...
 'CoreDetectionValues',.60:.02:.96, ...
 'CoreBaseFraction',.20);
if isfield(user,'Profile')&&strcmpi(user.Profile,'quick')
 c.Profile='quick';c.DatasetNames={'LIoT','Synthetic'};c.Trials=2;c.CoreTrials=2;c.RiskTrials=2;
 c.TrainingTrials=2;c.ValidationTrials=2;
 c.NetworkSizes=[1000 1200];c.EdgeDeltas=[-1000 0 1000];
 c.LossFractionValues=[.02 .04];
 c.FalseAlarmValues=[.01 .10];
 c.CoreFractionValues=[.02 .20 .40];
 c.CoreCoverageValues=[.1 .7 1];
 c.CoreDetectionValues=[.6 .9 .96];
 c.Posterior=struct('BurnIn',20,'Samples',20,'Thin',1,'Chains',2);
 c.KnownFPPosterior=c.Posterior;c.KnownFPTrainingValues=[.01 .10];
 c.Base.Restarts=2;
 for name=c.Base.DatasetNames
  c.TrainingGrid.(name{1})=struct('BetaValues',5,'LambdaValues',5);
 end
 c.Base.BAG.Particles=32;c.Base.BAG.EdgeValues=.1;c.Base.BAG.PriorScaleValues=1;
end
for f=fieldnames(user)'
 assert(isfield(c,f{1}),'APT:SensitivityOptions','Unknown option: %s.',f{1});
 if ~strcmp(f{1},'Base'),c.(f{1})=user.(f{1});end
end
if isempty(c.KnownFPTrainingRates),c.KnownFPTrainingRates=c.Rate;end
% Match the completed standalone nested experiment's test seed family.
if isempty(c.RiskSeed),c.RiskSeed=apt_sensitive_seed(c.Seed,'nested_risk_v1');end
if isnumeric(c.Experiments)
 assert(~isempty(c.Experiments)&&all(ismember(c.Experiments,1:4)), ...
  'APT:SensitivityExperiment','Select experiment IDs 1:4.');
 c.Experiments=names(c.Experiments);
else,c.Experiments=cellstr(string(c.Experiments));end
c.Experiments=c.Experiments(:)';
assert(~isempty(c.Experiments)&&all(ismember(c.Experiments,names))&& ...
 numel(unique(c.Experiments))==numel(c.Experiments),'Invalid/repeated experiment.');
c.DatasetNames=cellstr(string(c.DatasetNames));c.DatasetNames=c.DatasetNames(:)';
assert(~isempty(c.DatasetNames)&&all(ismember(c.DatasetNames,base.DatasetNames))&& ...
 numel(unique(c.DatasetNames))==numel(c.DatasetNames),'Invalid/repeated dataset.');
if ismember('network_size',c.Experiments)
 assert(ismember('Synthetic',c.DatasetNames), ...
  'APT:SensitivityDataset','Network-size experiment requires Synthetic.');
end
c.ExportFormats=cellstr(string(c.ExportFormats));c.ExportFormats=c.ExportFormats(:)';
assert(any(strcmpi(c.Profile,{'full','quick'})),'Profile must be full or quick.');
for f={'Trials','CoreTrials','RiskTrials','RiskBatchSize','TrainingTrials','ValidationTrials'}
 validateattributes(c.(f{1}),{'numeric'},{'scalar','integer','positive','finite'});
end
validateattributes(c.RiskSeed,{'numeric'}, ...
 {'scalar','integer','finite','nonnegative','<=',2^32-1});
if ismember('risk_loss_fraction',c.Experiments)
 assert(c.TrainingFraction==.05&&c.Theta==.9&&all(c.TrainingFalseAlarmValues==0), ...
  'APT:NestedTrainingProtocol', ...
  'Experiment 2 requires independent clean 5%% training with Theta=0.9.');
end
for f={'Rate','Theta','Fraction','TrainingFraction','CoreBaseFraction'}
 validateattributes(c.(f{1}),{'numeric'},{'scalar','finite','>',0,'<=',1});
end
if isempty(c.NetworkSizes)
 assert(c.IncludeDegreeSweep||~ismember('network_size',c.Experiments), ...
  'APT:SensitivitySizeGrid','An empty size grid requires the degree sweep.');
else
 validateattributes(c.NetworkSizes,{'numeric'},{'vector','nonempty','integer','>=',3});
end
validateattributes(c.DegreeNetworkSize,{'numeric'},{'scalar','integer','finite','>=',3});
validateattributes(c.EdgeDeltas,{'numeric'},{'vector','nonempty','integer','finite'});
for f={'TrainingRates','LossFractionValues','CoreFractionValues', ...
       'CoreCoverageValues','CoreDetectionValues'}
 validateattributes(c.(f{1}),{'numeric'},{'vector','nonempty','finite','>',0,'<=',1});
end
for f={'FalseAlarmValues','KnownFPTrainingValues'}
 validateattributes(c.(f{1}),{'numeric'},{'vector','nonempty','finite','>',0,'<=',1});
end
validateattributes(c.TrainingFalseAlarmValues,{'numeric'}, ...
 {'vector','nonempty','finite','>=',0,'<=',1});
for f={'NetworkSizes','EdgeDeltas','TrainingRates','LossFractionValues','FalseAlarmValues', ...
       'CoreFractionValues','CoreCoverageValues','CoreDetectionValues', ...
       'KnownFPTrainingValues','TrainingFalseAlarmValues','KnownFPTrainingRates'}
 value=c.(f{1})(:)';
 assert(numel(unique(value))==numel(value),'Repeated values in %s.',f{1});
 c.(f{1})=value;
end
c.LossFractionValues=sort(c.LossFractionValues);
validateattributes(c.TargetMeanDegree,{'numeric'},{'scalar','finite','positive'});
c.CoveragePolicies=cellstr(string(c.CoveragePolicies));c.CoveragePolicies=c.CoveragePolicies(:)';
assert(isequal(sort(string(c.CoveragePolicies)), ...
 sort(["Uniform","Degree","Betweenness","Attractiveness"])), ...
 'APT:SensitivityCoverage','Risk-loss sensitivity requires all four IDS deployment policies.');
for f={'UseParallel','Resume','CacheTestAttacks','Plot','PlotVisible','KnownFalseAlarmModel','IncludeDegreeSweep'}
 validateattributes(c.(f{1}),{'logical','numeric'},{'scalar','binary'});
end
validateattributes(c.ParallelWorkers,{'numeric'},{'scalar','integer','nonnegative'});
assert(all(ismember(c.ExportFormats,{'pdf','svg','fig','png'})),'Unknown export format.');
for f={'BurnIn','Samples','Thin','Chains'}
 validateattributes(c.Posterior.(f{1}),{'numeric'},{'scalar','integer','nonnegative'});
end
assert(c.Posterior.Samples>0&&c.Posterior.Thin>0&&c.Posterior.Chains>0);
validateattributes(c.KnownFPTrainingRates,{'numeric'}, ...
 {'vector','nonempty','finite','>',0,'<=',1});
for f={'BurnIn','Samples','Thin','Chains'}
 validateattributes(c.KnownFPPosterior.(f{1}),{'numeric'}, ...
  {'scalar','integer','finite','nonnegative'});
end
assert(c.KnownFPPosterior.Samples>0&&c.KnownFPPosterior.Thin>0&&c.KnownFPPosterior.Chains>0);
for name=c.DatasetNames,apt_training_grid(struct('DatasetTraining',c.TrainingGrid),name{1});end
end
