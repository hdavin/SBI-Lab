function workers=apt_start_parallel(cfg)
% Process workers isolate rng(seed) and avoid changing an existing thread pool.
workers=0;
if ~cfg.UseParallel,return;end
if ~license('test','Distrib_Computing_Toolbox')||isempty(ver('parallel'))
 warning('APT:ParallelUnavailable','Parallel Computing Toolbox unavailable; using serial execution.');return;
end
try
 pool=gcp('nocreate');
 if isempty(pool)
  cluster=parcluster('Processes');requested=cfg.ParallelWorkers;
  if requested==0,requested=cluster.NumWorkers;end
  requested=min(requested,cluster.NumWorkers);pool=parpool(cluster,requested);
 elseif isa(pool,'parallel.ThreadPool')
  warning('APT:ThreadPool','Existing thread pool retained; using serial execution. Use a process pool for this code.');return;
 end
 workers=pool.NumWorkers;
 if cfg.ParallelWorkers>0,workers=min(workers,cfg.ParallelWorkers);end
 fprintf('Parallel execution: %d process workers.\n',workers);
catch err
 warning('APT:ParallelUnavailable','Could not start process pool: %s. Using serial execution.',err.message);
end
end
