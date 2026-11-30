function c=apt_config(user)
% 主体评价实验的唯一默认配置入口，供run_APT和main_APT共用。
% 仅保留原编号3、4：3核心对社区误分的鲁棒性（Fig4），
% 4五方法全设备MSE与四种IDS部署策略的损失比较（Fig5及表格）。
% user中的同名字段覆盖默认值。
if nargin<1,user=struct;end
c=struct;
%% 公共参数：保留的主实验及运行时间/敏感性模块共用
c.DatasetNames={'LIoT','Flex','UOS','Inspector','Synthetic','GHOST'};
c.Trials=100;                  % 各实验各网络的正式测试攻击次数
c.Experiments=[3 4];           % 保留原实验编号；单独运行例：Experiments=4
c.Theta=.9;                   % 已覆盖设备检测率；未覆盖设备为0
c.Seed=20260918;
c.OutputRoot='';              % 空值：每次新建带时间戳的目录
c.Plot=true;
c.UseParallel=true;           % 有并行工具箱时使用进程池；否则串行
c.ParallelWorkers=4;          % 进程数；0使用本地配置默认值
c.SaveSnapshots=true;         % 保存逐次攻击、覆盖和推断结果；false可减少磁盘写入
%% 共享模拟参数
c.Restarts=10;                % 共享社区模型的重启参数
c.SourceSeparation=4;         % 多活动源之间最小跳数；用于主实验3
%% 实验3 (Fig4)：报警社区标签错误下的核心Jaccard相似度
c.Fraction3=.15;              % K=3，三个活动合计占网络15%
c.RobustRate=.7;
c.ErrorCounts=[2 4 6 8 10];
%% 实验4 (Fig5及损失表)：五方法全设备MSE和四种部署策略的风险损失
c.ScopeDatasets=c.DatasetNames;
c.Fraction4=.05;              % K=1，单活动占网络5%
c.TrainingTrials=90;          % 保留给敏感性分析的训练攻击次数
c.Exp4TrainingTrials=100;      % 实验4：每个网络及策略在ComparisonRate下的独立训练攻击
c.ValidationTrials=90;        % 实验4：同一覆盖率下的独立验证攻击，仅选择分类阈值
% 实验4：每个网络独立的beta/lambda候选值；组合采用笛卡尔积。
% 保留附件中各网络的独立范围；可分别修改以下六行。
c.DatasetTraining=struct;
c.DatasetTraining.LIoT=struct('BetaValues',linspace(2,9,9),'LambdaValues',linspace(2,9,9));
c.DatasetTraining.Flex=struct('BetaValues',linspace(2,9,9),'LambdaValues',linspace(2,9,9));
c.DatasetTraining.UOS=struct('BetaValues',linspace(2,9,9),'LambdaValues',linspace(2,9,9));
c.DatasetTraining.Inspector=struct('BetaValues',linspace(2,9,9),'LambdaValues',linspace(2,9,9));
c.DatasetTraining.Synthetic=struct('BetaValues',linspace(2,9,9),'LambdaValues',linspace(2,9,9));
c.DatasetTraining.GHOST=struct('BetaValues',linspace(2,9,9),'LambdaValues',linspace(2,9,9));
c.ThresholdGrid=.05:.05:.95;
c.Posterior=struct('BurnIn',2000,'Samples',1000,'Thin',3,'Chains',2);
c.ComparisonRate=.7;          % Fig5及风险损失比较的固定覆盖率
c.CoveragePolicies={'Uniform','Degree','Betweenness','Attractiveness'}; % Fig5仅用Uniform；四种策略均计算风险损失
c.CoveragePolicy='Uniform'; % 内部运行状态
%% 对比方法
c.ScopeComparisonMethods={'IDSOnly','RWR','LGC','BAGPF','SBI'};
c.DiffusionAlpha=.9; % RWR/LGC固定扩散系数；不根据训练/测试标签选择
c.BAG=struct('Particles',256,'Steps',4,'EdgeValues',[.05 .15 .3],'PriorScaleValues',[.5 1]);
%% 应用覆盖配置，并检查参数
assert(isstruct(user)&&isscalar(user),'Configuration must be a scalar structure.');
for f=fieldnames(user)'
    assert(isfield(c,f{1}),'APT:Options','Unknown option: %s. See apt_config.m.',f{1});
    c.(f{1})=user.(f{1});
end
validateattributes(c.UseParallel,{'logical','numeric'},{'scalar','binary'});
validateattributes(c.ParallelWorkers,{'numeric'},{'scalar','integer','nonnegative','finite'});
c.DatasetNames=cellstr(string(c.DatasetNames));c.DatasetNames=c.DatasetNames(:)';
c.ScopeDatasets=cellstr(string(c.ScopeDatasets));c.ScopeDatasets=c.ScopeDatasets(:)';
for f={'Trials','TrainingTrials','Exp4TrainingTrials','ValidationTrials','Restarts'}
    validateattributes(c.(f{1}),{'numeric'},{'scalar','integer','positive'});
end
assert(all(ismember(string(c.ScopeComparisonMethods),["IDSOnly","RWR","LGC","BAGPF","SBI"])));
assert(numel(unique(string(c.ScopeComparisonMethods)))==numel(c.ScopeComparisonMethods));
validateattributes(c.DiffusionAlpha,{'numeric'},{'scalar','>',0,'<',1});
validateattributes(c.BAG.Particles,{'numeric'},{'scalar','integer','positive'});
validateattributes(c.BAG.Steps,{'numeric'},{'scalar','integer','positive'});
assert(all(c.BAG.EdgeValues>0 & c.BAG.EdgeValues<1) && all(c.BAG.PriorScaleValues>0));
validateattributes(c.SourceSeparation,{'numeric'},{'scalar','integer','nonnegative'});
for f={'Theta','RobustRate','ComparisonRate'}
    validateattributes(c.(f{1}),{'numeric'},{'scalar','finite','>',0,'<=',1});
end
assert(all(ismember(c.Experiments,[3 4])) && ~isempty(c.Experiments), ...
    'Main experiments 1 and 2 were removed. Choose Experiments=3, 4, or [3 4].');
assert(numel(unique(c.Experiments))==numel(c.Experiments),'Repeated experiment IDs.');
assert(all(c.ErrorCounts>=0 & mod(c.ErrorCounts,1)==0),'Invalid error counts.');
assert(all([c.Fraction3 c.Fraction4]>0 & [c.Fraction3 c.Fraction4]<=1));
assert(isstruct(c.DatasetTraining)&&isscalar(c.DatasetTraining),'DatasetTraining must be a scalar struct.');
for name=fieldnames(c.DatasetTraining)'
    apt_training_grid(c,name{1});
end
if ismember(4,c.Experiments)
    for name=intersect(c.DatasetNames,c.ScopeDatasets,'stable')
        apt_training_grid(c,name{1});
    end
end
assert(all(c.ThresholdGrid>0 & c.ThresholdGrid<1) && ~isempty(c.ThresholdGrid),'Invalid thresholds.');
assert(all(ismember(string(c.CoveragePolicies),["Uniform","Degree","Betweenness","Attractiveness"])));
assert(numel(unique(string(c.CoveragePolicies)))==numel(c.CoveragePolicies));
if ismember(4,c.Experiments)
 assert(ismember('Uniform',c.CoveragePolicies),'Experiment 4 requires Uniform coverage for Figure 5.');
end
end
