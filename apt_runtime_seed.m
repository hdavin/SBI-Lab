function seed=apt_runtime_seed(base,varargin)
% Stable seed tags include role, N and trial; independent of execution order.
tags=strings(1,numel(varargin));
for j=1:numel(varargin)
 tag=string(varargin{j});assert(isscalar(tag),'Runtime seed tags must be scalar.');
 tags(j)=tag;
end
seed=apt_sensitive_seed(base,strjoin(["runtime-v1",tags],"/"));
end
