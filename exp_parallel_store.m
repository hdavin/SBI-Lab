function [data,cleanup]=exp_parallel_store(value,workers)
% 将反复使用的网络/攻击/先验只传到每个worker一次。
% cleanup仅释放本函数创建的Constant，不关闭或删除用户的并行池。
if workers>0
    data=parallel.pool.Constant(value);
    cleanup=onCleanup(@()delete(data));
else
    data=value;cleanup=[];
end
end
