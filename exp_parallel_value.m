function value=exp_parallel_value(data)
% 同一parfor主体支持进程池和parfor(...,0)串行复核。
if isa(data,'parallel.pool.Constant'),value=data.Value;
else,value=data;end
end
