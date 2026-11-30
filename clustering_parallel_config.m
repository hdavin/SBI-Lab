function config=clustering_parallel_config(user)
% 三个main程序的共享并行默认值：进程池最多4个worker，按随机试验并行。
% 修改本文件的maximumWorkers可统一调整三个入口；0表示自动使用可用进程。
% enable=false强制串行；不在数据集/参数的外层再嵌套启动并行池。
if nargin<1||isempty(user),user=struct;end
config=struct('enable',true,'maximumWorkers',4);
assert(isstruct(user)&&isscalar(user),'Parallel options must be a scalar struct.');
for name=fieldnames(user)'
    assert(isfield(config,name{1}),'APT:ParallelOption','Unknown parallel option: %s.',name{1});
    config.(name{1})=user.(name{1});
end
validateattributes(config.enable,{'logical','numeric'},{'scalar','binary'});
validateattributes(config.maximumWorkers,{'numeric'},{'scalar','integer','nonnegative','finite'});
end
