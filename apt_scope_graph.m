function Q=apt_scope_graph(A)
% 固定图的预处理，只在每个网络上执行一次，可在训练/验证/测试间复用。
% 不保存或复用历史后验结果，不删除原图上的任何可行路径。
A=spones(sparse(A));n=size(A,1);
assert(size(A,2)==n && n>0 && isequal(A,A'),'Scope graph must be nonempty and undirected.');
assert(nnz(diag(A))==0,'Scope graph must not contain self loops.');
degree=full(sum(A,2));ids=find(degree==1);parents=zeros(numel(ids),1);
for j=1:numel(ids),parents(j)=find(A(:,ids(j)),1);end
Q=struct('A',A,'N',n,'LeafIDs',ids,'LeafParents',parents, ...
 'Connected',all(conncomp(graph(A))==1));
end
