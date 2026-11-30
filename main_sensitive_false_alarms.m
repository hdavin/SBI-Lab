% 已知误报率的敏感性实验入口，只运行敏感性实验1。
% 六网络，gamma=.7、theta=.9、K=1、受损比例5%，每设置20次测试。
% 每次创建新输出目录；不要指定旧版Sensitivity结果目录来续跑。
rootDirectory=fileparts(mfilename('fullpath'));
addpath(rootDirectory,'-begin');

clear apt_scope_posterior apt_scope_posterior_fp apt_scope_baseline ...
    apt_fit_scope_baselines apt_sensitive_fit apt_sensitive_trial ...
    apt_sensitive_report main_sensitive_analysis sensitive_analysis_config;
rehash;
cfg=struct('Experiments',1,'KnownFalseAlarmModel',true, ...
    'Trials',20,'FalseAlarmValues',.01:.01:.10);
ResultsSensitive=sensitive_analysis(rootDirectory,cfg);
