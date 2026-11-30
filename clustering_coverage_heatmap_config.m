function c=clustering_coverage_heatmap_config(user)
% LIoT覆盖率×检测率敏感性：19×19组，每组100次随机实验，误报率固定0。
% 四张热力图仅展示Proposed；默认K=3，每活动约妥协5%的网络节点。
% 相同trial复用攻击范围、覆盖排列和设备检测随机数，形成配对参数扫描。
% 历史单活动攻击独立于测试；每个参数格重新计算相应报警规模先验。
if nargin<1,user=struct;end
p=clustering_parallel_config;
c=struct('Dataset','LIoT','Method','Proposed','K',3, ...
    'AttackFraction',.05,'Trials',100,'HistoricalTrials',100, ...
    'CoverageValues',.10:.05:1,'DetectionValues',.10:.05:1, ...
    'FalseAlarmRate',0,'Seed',20261031,'ProposedRestarts',10, ...
    'UseParallel',p.enable,'ParallelWorkers',p.maximumWorkers,'OutputRoot','','Resume',true, ...
    'Plot',true,'PlotVisible',false,'FontName','Times New Roman', ...
    'ExportFormats',{{'pdf','svg','fig','png'}},'SaveInference',true);
assert(isstruct(user)&&isscalar(user),'Options must be a scalar struct.');
for name=fieldnames(user)'
    assert(isfield(c,name{1}),'APT:CoverageGridOption','Unknown option: %s.',name{1});
    c.(name{1})=user.(name{1});
end
assert(string(c.Dataset)=="LIoT"&&string(c.Method)=="Proposed", ...
    'This experiment is defined for Proposed on LIoT.');
assert(c.FalseAlarmRate==0,'The false-alarm rate is fixed at zero.');
for name={'K','Trials','HistoricalTrials','ProposedRestarts'}
    validateattributes(c.(name{1}),{'numeric'},{'scalar','finite','integer','positive'});
end
validateattributes(c.ParallelWorkers,{'numeric'},{'scalar','integer','nonnegative','finite'});
validateattributes(c.AttackFraction,{'numeric'},{'scalar','finite','>',0,'<=',1});
assert(c.K*c.AttackFraction<=1,'Requested attack size exceeds the network.');
for name={'CoverageValues','DetectionValues'}
    validateattributes(c.(name{1}),{'numeric'},{'vector','nonempty','finite','>=',0,'<=',1});
    v=sort(reshape(c.(name{1}),1,[]));
    assert(numel(unique(v))==numel(v),'Repeated values in %s.',name{1});c.(name{1})=v;
end
validateattributes(c.Seed,{'numeric'},{'scalar','integer','>=',0,'<=',2^32-16000000});
for name={'UseParallel','Resume','Plot','PlotVisible','SaveInference'}
    validateattributes(c.(name{1}),{'logical','numeric'},{'scalar','binary'});
end
c.ExportFormats=cellstr(string(c.ExportFormats));
assert(all(ismember(c.ExportFormats,{'pdf','svg','fig','png'})),'Unsupported export format.');
end
