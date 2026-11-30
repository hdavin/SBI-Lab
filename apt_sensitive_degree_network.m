function F=apt_sensitive_degree_network(E0,delta,c,seed)
%APT_SENSITIVE_DEGREE_NETWORK Random edits of a fixed connected baseline.
% The same seed gives nested edit sets for increasing absolute deltas.
% Deletions protect a randomly weighted spanning tree; additions sample
% uniformly from distinct nonedges. Device attributes remain fixed.
validateattributes(delta,{'numeric'},{'scalar','integer','finite'});
validateattributes(seed,{'numeric'},{'scalar','integer','finite','>=',0,'<=',2^32-1});
A=spones(sparse(E0.A));n=E0.N;m=nnz(A)/2;
assert(isequal(size(A),[n n])&&isequal(A,A')&&nnz(diag(A))==0, ...
    'APT:DegreeGraph','The baseline must be a simple undirected graph.');
assert(all(conncomp(graph(A))==1),'APT:DegreeGraph','The baseline must be connected.');
assert(m+delta>=n-1&&m+delta<=n*(n-1)/2, ...
    'APT:DegreeEditCount','Requested edge count cannot form a connected simple graph.');
rs=RandStream('mt19937ar','Seed',seed);edited=zeros(abs(delta),2);
if delta<0
    G=graph(A);G.Edges.Weight=rand(rs,numedges(G),1);
    T=minspantree(G);tree=spones(adjacency(T));
    [u,v]=find(triu(A-tree,1));
    assert(numel(u)>=-delta,'APT:DegreeEditCount','Too few non-tree edges for deletion.');
    order=randperm(rs,numel(u));order=order(1:-delta);
    edited=[u(order(:)),v(order(:))];
    A(sub2ind([n n],edited(:,1),edited(:,2)))=0;
    A(sub2ind([n n],edited(:,2),edited(:,1)))=0;
elseif delta>0
    used=0;
    while used<delta
        % Fixed batch size preserves the accepted prefix across deltas.
        pairs=randi(rs,n,2,4096)';pairs=sort(pairs,2);
        pairs=pairs(pairs(:,1)~=pairs(:,2),:);
        index=sub2ind([n n],pairs(:,1),pairs(:,2));
        pairs=pairs(full(A(index))==0,:);
        if isempty(pairs),continue;end
        [~,keep]=unique(pairs,'rows','stable');pairs=pairs(keep,:);
        take=min(size(pairs,1),delta-used);pairs=pairs(1:take,:);
        edited(used+(1:take),:)=pairs;used=used+take;
        A=spones(A+sparse([pairs(:,1);pairs(:,2)], ...
            [pairs(:,2);pairs(:,1)],1,n,n));
    end
end
A=spones(A);degree=full(sum(A,2));
assert(nnz(A)/2==m+delta&&isequal(A,A')&&nnz(diag(A))==0, ...
    'APT:DegreeEditCount','The edit did not preserve the requested simple edge count.');
assert(all(conncomp(graph(A))==1),'APT:DegreeDisconnected','Edited graph is disconnected.');
if delta==0,F=E0;
else
    F=apt_community('prepare',A,E0.phi,E0.psi,c.Base);
    F.ScopeGraph=apt_scope_graph(A);
    for field={'Positions','AttributeSourceIndices'}
        if isfield(E0,field{1}),F.(field{1})=E0.(field{1});end
    end
end
if isfield(E0,'Generation'),F.Generation=E0.Generation;else,F.Generation=struct;end
F.Generation.ActualMeanDegree=mean(degree);
F.Generation.MinimumDegree=min(degree);F.Generation.MaximumDegree=max(degree);
F.Generation.Connected=true;
F.Generation.DegreeEdit=struct('EdgeDelta',delta,'BaseEdges',m, ...
    'Edges',m+delta,'MeanDegree',2*(m+delta)/n,'Seed',seed, ...
    'Connected',true,'ProtectedRandomSpanningTree',delta<0, ...
    'EditedEndpoints',edited,'Protocol', ...
    "Fixed attributes; random non-tree deletions or uniform distinct nonedge additions");
end
