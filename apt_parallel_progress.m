function queue=apt_parallel_progress(label,total,workers)
queue=[];if workers==0,return;end
queue=parallel.pool.DataQueue;done=0;last=0;timer=tic;
afterEach(queue,@update);
function update(~)
 done=done+1;
 if done==1||done==total||toc(timer)-last>=15
  fprintf('%s: %d/%d complete\n',label,done,total);last=toc(timer);
 end
end
end
