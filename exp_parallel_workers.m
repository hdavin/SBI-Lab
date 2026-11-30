function [workers,pool]=exp_parallel_workers(config,tasks)
% 三个主程序共用进程池；0 worker表示串行，maximumWorkers=0表示自动。
% 只复用/创建进程池，不删除已有池，也不从worker内嵌套启动池。
workers=0;pool=[];
if nargin<1,config=struct;end
if nargin<2,tasks=inf;end
config=clustering_parallel_config(config);
validateattributes(tasks,{'numeric'},{'scalar','real','nonnegative'});
assert(isinf(tasks)||(isfinite(tasks)&&tasks==floor(tasks)),'Tasks must be an integer or Inf.');
if ~config.enable||tasks==0,return;end
if ~license('test','Distrib_Computing_Toolbox')||isempty(ver('parallel'))
 warning('APT:ParallelUnavailable','Parallel Computing Toolbox unavailable; serial execution.');return;
end
if ~isempty(getCurrentTask())
 warning('APT:NestedParallel','Worker task detected; no nested process pool is started.');return;
end
try
 pool=gcp('nocreate');
 if isempty(pool)
  try
   cluster=parcluster('Processes');
  catch
   cluster=parcluster('local');
  end
  requested=config.maximumWorkers;
  if requested==0,requested=cluster.NumWorkers;end
  count=min([requested,cluster.NumWorkers,tasks]);
  pool=parpool(cluster,max(1,count));
 elseif isa(pool,'parallel.ThreadPool')
  warning('APT:ThreadPool','Existing thread pool retained; using serial execution. Use a process pool.');return;
 end
 requested=config.maximumWorkers;if requested==0,requested=pool.NumWorkers;end
 workers=min([requested,pool.NumWorkers,tasks]);
catch err
 warning('APT:ParallelUnavailable','Cannot start process pool: %s; serial execution.',err.message);
 workers=0;pool=[];
end
end
