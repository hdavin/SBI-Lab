function C=apt_core(action,varargin)
% Exact full-graph structural core; DFS is only a computation device.
switch lower(action)
case 'prepare', C=nhcPrepareGraph(varargin{1});
case 'infer', C=nhcInfer(varargin{:});
otherwise, error('Unknown action');
end
end

function T = nhcPrepareGraph(A)
% 在完整无向图上执行一次迭代式 DFS。low 保存回边能到达的最早时间。
% DFS 树仅用于计算删点连通分量；所有原图边均参与 low 值更新。
timer = tic;
validateattributes(A,{'numeric','logical'},{'2d','square','nonempty','real'});
if any(~isfinite(nonzeros(A)))
    error('NHC:Graph','Adjacency contains NaN or Inf.');
end
A = spones(sparse(double(A)));
A = spones(A+A');
N = size(A,1);
A = A-spdiags(diag(A),0,N,N);
neighbors = cell(N,1);
for i = 1:N, neighbors{i} = find(A(:,i)); end
entry = zeros(N,1); last = zeros(N,1); low = zeros(N,1);
parent = zeros(N,1); component = zeros(N,1);
stack = zeros(N,1); next = ones(N,1);
separatingChild = false(N,1);
clock = 0; componentCount = 0;
for root = 1:N
    if entry(root) ~= 0, continue; end
    componentCount = componentCount+1;
    clock = clock+1;
    entry(root) = clock; low(root) = clock;
    component(root) = componentCount;
    top = 1; stack(top) = root;
    while top > 0
        v = stack(top);
        if next(v) <= numel(neighbors{v})
            w = neighbors{v}(next(v));
            next(v) = next(v)+1;
            if entry(w) == 0
                parent(w) = v;
                component(w) = componentCount;
                clock = clock+1;
                entry(w) = clock; low(w) = clock;
                top = top+1; stack(top) = w;
            elseif w ~= parent(v)
                low(v) = min(low(v),entry(w));
            end
        else
            last(v) = clock;
            top = top-1;
            p = parent(v);
            if p ~= 0
                low(p) = min(low(p),low(v));
                separatingChild(v) = low(v) >= entry(p);
            end
        end
    end
end
T = struct('N',N,'Adjacency',A,'Neighbors',{neighbors}, ...
    'Entry',entry,'Last',last,'Parent',parent,'Component',component, ...
    'ComponentCount',componentCount, ...
    'SeparatingChildren',find(separatingChild),'PreprocessSeconds',toc(timer));
end

function C = nhcInfer(T,alarmNodes,estimatedLabels)
% 这里仅接收完整网络、报警节点和估计标签；不接收真实攻击树或真实源。
timer = tic;
alarmNodes = nhcNodeIDs(alarmNodes,T.N,'alarmNodes');
if numel(unique(alarmNodes)) ~= numel(alarmNodes)
    error('NHC:Alarms','alarmNodes contains duplicates.');
end
validateattributes(estimatedLabels,{'numeric'}, ...
    {'real','finite','integer','positive'});
estimatedLabels = estimatedLabels(:);
if numel(estimatedLabels) ~= numel(alarmNodes)
    error('NHC:Labels','One label is required for each alarm, in the same order.');
end
[labelValues,~,group] = unique(estimatedLabels);
K = numel(labelValues); N = T.N;
alarmMask = false(N,1); alarmMask(alarmNodes) = true;
if K == 0
    counts = zeros(0,1); maxima = zeros(N,0); coreByGroup = false(N,0);
    margin = zeros(N,1);
else
    counts = accumarray(group,1,[K,1]);
    for k = 1:K
        if numel(unique(T.Component(alarmNodes(group==k)))) ~= 1
            error('NHC:InfeasibleCommunity', ...
                'Community label %g spans disconnected graph components.',labelValues(k));
        end
    end
    % DFS 子树在访问顺序中是连续区间；前缀和快速计算各社区报警数。
    byOrder = full(sparse(T.Entry(alarmNodes),group,1,N,K));
    prefix = [zeros(1,K); cumsum(byOrder,1)];
    subtreeCounts = prefix(T.Last+1,:)-prefix(T.Entry,:);
    separatedSum = zeros(N,K); maxima = zeros(N,K);
    child=T.SeparatingChildren;parent=T.Parent(child);
    for k=1:K
        current=subtreeCounts(child,k);
        separatedSum(:,k)=accumarray(parent,current,[N,1],@sum,0);
        maxima(:,k)=accumarray(parent,current,[N,1],@max,0);
    end
    % 删去 v 后的其余部分形成父侧分量。根节点也适用此公式。
    atNode = full(sparse(alarmNodes,group,1,N,K));
    remainder = bsxfun(@minus,counts',separatedSum)-atNode;
    maxima = max(maxima,remainder);
    gap = bsxfun(@minus,counts',maxima);
    coreByGroup = bsxfun(@and,gap>0,~alarmMask);
    margin = sum(gap,2);
    margin(alarmMask) = 0;  % 只对未报警设备定义隐藏核心余量。
end
coreMask = any(coreByGroup,2);
communityNodes = cell(K,1);
for k = 1:K, communityNodes{k} = find(coreByGroup(:,k)); end
C = struct('AlarmNodes',alarmNodes,'AlarmMask',alarmMask, ...
    'EstimatedLabels',estimatedLabels,'LabelValues',labelValues, ...
    'CommunityCount',K,'CommunityAlarmCounts',counts, ...
    'MaxComponentAlarmCounts',maxima,'CoreByCommunity',{communityNodes}, ...
    'StructuralMargin',margin,'HiddenCoreNodes',find(coreMask), ...
    'HiddenCoreMask',coreMask,'PredictedCompromisedNodes',find(alarmMask|coreMask), ...
    'UnresolvedUnreportedNodes',find(~alarmMask & ~coreMask), ...
    'InferenceSeconds',toc(timer));
end

function ids = nhcNodeIDs(ids,N,name)
validateattributes(ids,{'numeric'},{'real','finite','integer','positive'});
ids = double(ids(:));
if any(ids>N), error('NHC:NodeIDs','%s contains a node outside 1:N.',name); end
end

