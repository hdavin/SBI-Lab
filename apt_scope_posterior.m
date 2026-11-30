function out=apt_scope_posterior(A,u,alarms,labels,theta,par,opt)
% Posterior of connected, possibly overlapping activity scopes.
% W(H)=prod_k exp(beta*U(Hk)-lambda*|Hk|)*tau(Hk)
%      *prod_{i not alarm}(1-theta_i)^(1{i in union Hk}).
% No origins, propagation order, true labels, or true attack sizes enter here.
% A可为邻接矩阵，或apt_scope_graph(A)生成的预处理结构。
% Small problems: exact enumeration. Otherwise: Metropolis-Hastings sampling.
if nargin<7, opt=struct; end
% Known false-positive probabilities use a soft-observation, single-activity
% posterior. The zero-FPR/default branch below is retained without changes.
if isfield(opt,'FalseAlarmProbability')
    validateattributes(opt.FalseAlarmProbability,{'numeric'}, ...
        {'vector','nonempty','real','finite','>=',0,'<=',1}, ...
        mfilename,'FalseAlarmProbability');
    if isstruct(A),inputN=A.N;else,inputN=size(A,1);end
    assert(isscalar(opt.FalseAlarmProbability)||numel(opt.FalseAlarmProbability)==inputN, ...
        'APT:FalseAlarmProbability','FalseAlarmProbability must be scalar or have one value per node.');
    if any(opt.FalseAlarmProbability(:)>0)
        out=apt_scope_posterior_fp(A,u,alarms,labels,theta,par,opt);
        return;
    end
end
opt=defaults(opt,struct('Method','auto','ExactStateLimit',65536, ...
    'BurnIn',2000,'Samples',1000,'Thin',3,'Chains',2,'Seed',1, ...
    'CacheLimit',20000,'UseDetection',true,'UseTree',true,'CollapseLeaves',true));
rng(opt.Seed,'twister');
if isstruct(A),net=A;else,net=apt_scope_graph(A);end
A=net.A;N=net.N;u=u(:);
alarms=alarms(:); labels=labels(:); theta=theta(:);
if isscalar(theta), theta=repmat(theta,N,1); end
assert(numel(u)==N && numel(theta)==N && all(theta>=0&theta<=1),'Invalid node inputs.');
assert(numel(alarms)==numel(labels) && numel(unique(alarms))==numel(alarms),'Invalid alarms.');
assert(all(isfinite(u)) && all(isfinite(theta)),'Inputs must be finite.');
assert(par.Beta>=0 && isfinite(par.Beta) && isfinite(par.Lambda),'Invalid prior parameters.');
timer=tic; [~,~,labels]=unique(labels); K=max([0;labels]);
D=false(N,1); D(alarms)=true;
out=struct('P',nan(N,1),'Membership',nan(N,K),'Status',"NoObservedActivity", ...
    'Method',"none",'Seconds',0,'Acceptance',nan,'RhatSize',nan, ...
    'ESSSize',nan,'MaxChainDifference',nan,'ConvergenceWarning',false, ...
    'Samples',0,'LogZ',nan,'TraceSize',[],'CollapsedLeafCount',0);
% K=0 is outside the observed-activity model, not evidence of no attack.
if K==0, out.Seconds=toc(timer); return; end
anchors=false(N,K);
for k=1:K, anchors(alarms(labels==k),k)=true; end
loga=zeros(N,1);
if opt.UseDetection, loga(~D)=log1p(-theta(~D)); end
forbidden=isinf(loga)&loga<0;
allowed=~forbidden;
% Hard perfect-detection exclusions can make misclassified communities infeasible.
if any(forbidden) || ~net.Connected
for k=1:K
    reachable=flood(A,allowed,find(anchors(:,k),1));
    if ~all(reachable(anchors(:,k)))
        out.Status="InfeasibleCommunity"; out.Seconds=toc(timer); return;
    end
end
end
% Exactly marginalize unreported degree-one vertices. This retains all
% feasible full-graph explanations; it does NOT delete alternative routes.
% For a leaf whose parent is in m scopes, its nonempty membership subsets
% sum to (1+exp(beta*u-lambda))^m-1. IDS evidence enters only once.
leaves=[]; parents=[]; leafZ=zeros(0,K+1); leafMembership=zeros(0,K+1);
parentFactor=zeros(N,K+1);
if opt.CollapseLeaves
    keep=~D(net.LeafIDs) & ~forbidden(net.LeafIDs);
    leaves=net.LeafIDs(keep);parents=net.LeafParents(keep);
    logb=par.Beta*u(leaves)-par.Lambda; softb=softplus(logb);
    leafZ=zeros(numel(leaves),K+1); leafMembership=zeros(numel(leaves),K+1);
    for m=1:K
        x=m*softb; logNonempty=x+log(-expm1(-x));
        leafZ(:,m+1)=softplus(loga(leaves)+logNonempty);
        leafMembership(:,m+1)=exp(loga(leaves)+logb+(m-1)*softb-leafZ(:,m+1));
        parentFactor(:,m+1)=accumarray(parents,leafZ(:,m+1),[N,1]);
    end
    allowed(leaves)=false;
end
out.CollapsedLeafCount=numel(leaves);
% dictionary避免containers.Map重复的动态类型检查；旧MATLAB仍可使用Map。
fastCache=exist('dictionary','class')==8;
if fastCache,cache=dictionary(string.empty,double.empty);
else,cache=containers.Map('KeyType','char','ValueType','double');end
cacheCount=0;
free=find(~anchors & repmat(allowed,1,K));
exact=(numel(free)<=floor(log2(opt.ExactStateLimit))) && N*2^numel(free)<=5e6;
if strcmpi(opt.Method,'exact') && ~exact
    error('APT:Enumeration','ExactStateLimit exceeded. Use auto or mcmc.');
end
if exact && ~strcmpi(opt.Method,'mcmc')
    count=2^numel(free); weights=-inf(count,1); states=zeros(N,count);
    memberships=zeros(N,K); configurations=cell(count,1);
    for t=1:count
        H=anchors;
        H(free)=logical(bitget(uint64(t-1),1:numel(free)));
        v=0;
        for k=1:K, v=v+scopeWeight(H(:,k)); end
        x=any(H,2); occupancy=sum(H,2);
        weights(t)=v+sum(loga(x))+sum(parentFactor((1:N)'+N*occupancy));
        [prob,memb]=fullMarginals(H,occupancy);
        states(:,t)=prob; configurations{t}=memb;
    end
    z=max(weights); assert(isfinite(z),'No positive-weight feasible configuration.');
    w=exp(weights-z); w=w/sum(w);
    for t=find(w>0)', memberships=memberships+w(t)*configurations{t}; end
    out.P=double(states)*w; out.Membership=memberships;
    out.Method="exact"; out.LogZ=z+log(sum(exp(weights-z)));
    out.Samples=sum(isfinite(weights)); out.Status="OK";
    out.Seconds=toc(timer); return;
end
% Deterministic connector is an initialization only. All original graph edges
% remain available to proposals and to the matrix-tree determinant.
G=graph(A(allowed,allowed)); allowedIDs=find(allowed);
local=zeros(N,1); local(allowed)=1:numel(allowedIDs);
initial=anchors;
for k=1:K
    ids=find(anchors(:,k));
    for j=2:numel(ids)
        path=shortestpath(G,local(ids(1)),local(ids(j)));
        initial(allowedIDs(path),k)=true;
    end
end
means=zeros(N,opt.Chains); members=zeros(N,K); trace=zeros(opt.Samples,opt.Chains);
accepted=0; attempted=0;
for chain=1:opt.Chains
    H=initial;
    % Different initial expansions expose (but cannot rule out) poor mixing.
    if chain>1
        for j=1:min(N,20*(chain-1))
            k=randi(K); b=boundary(H(:,k));
            if ~isempty(b), H(b(randi(numel(b))),k)=true; end
        end
    end
    scopeLog=zeros(K,1);
    for k=1:K, scopeLog(k)=scopeWeight(H(:,k)); end
    occupancy=sum(H,2); sample=0;
    for step=1:opt.BurnIn+opt.Samples*opt.Thin
        k=randi(K); h=H(:,k); new=h; birth=rand<.5;
        if birth
            pool=boundary(h);
        else
            pool=find(h & ~anchors(:,k));
        end
        attempted=attempted+1;
        if ~isempty(pool)
            i=pool(randi(numel(pool))); new(i)=~h(i);
            newLog=scopeWeight(new,birth);
            if isfinite(newLog)
                if birth
                    reverse=sum(new & ~anchors(:,k));
                    obs=loga(i)*(occupancy(i)==0);
                else
                    reverse=numel(boundary(new));
                    obs=-loga(i)*(occupancy(i)==1);
                end
                % k and birth/death probabilities cancel. Candidate pool sizes
                % do not cancel, hence this Hastings correction is essential.
                newCount=occupancy(i)+double(birth)*2-1;
                leafChange=parentFactor(i,newCount+1)-parentFactor(i,occupancy(i)+1);
                ratio=newLog-scopeLog(k)+obs+leafChange+log(numel(pool))-log(reverse);
                if log(rand)<min(0,ratio)
                    H(:,k)=new; scopeLog(k)=newLog;
                    occupancy(i)=occupancy(i)+double(birth)*2-1;
                    accepted=accepted+1;
                end
            end
        end
        if step>opt.BurnIn && mod(step-opt.BurnIn,opt.Thin)==0
            sample=sample+1; [prob,memb]=fullMarginals(H,occupancy);
            means(:,chain)=means(:,chain)+prob;
            members=members+memb;
            trace(sample,chain)=sum(prob);
        end
    end
end
means=means/opt.Samples;
out.P=mean(means,2); out.Membership=members/(opt.Samples*opt.Chains);
out.Method="mcmc"; out.Status="OK";
out.Acceptance=accepted/attempted; out.TraceSize=trace;
[out.RhatSize,out.ESSSize]=diagnostics(trace);
out.MaxChainDifference=max(max(means,[],2)-min(means,[],2));
out.ConvergenceWarning=out.RhatSize>1.1 || out.ESSSize<100 || out.MaxChainDifference>.15;
out.Samples=opt.Samples*opt.Chains; out.Seconds=toc(timer);

    function b=boundary(h)
        b=find(~h & allowed & (A*double(h)>0));
    end
    function [prob,memb]=fullMarginals(H,occupancy)
        prob=double(occupancy>0); memb=double(H);
        if isempty(leaves), return; end
        indices=(1:numel(leaves))'+numel(leaves)*occupancy(parents);
        prob(leaves)=-expm1(-leafZ(indices));
        memb(leaves,:)=double(H(parents,:)).*leafMembership(indices);
    end
    function v=scopeWeight(h,knownConnected)
        if nargin<2,knownConnected=false;end
        ids=find(h);key=sprintf('%d,',ids);if fastCache,key=string(key);end
        if isKey(cache,key),v=cache(key);return;end
        B=A(ids,ids);n=numel(ids);connected=knownConnected || n==1;
        if n>1 && ~connected && nnz(B)>=2*(n-1)
            % 对称邻接矩阵加单位阵的不可约块就是连通分量。
            % 稀疏dmperm代替逐节点MATLAB循环，保留完整诱导子图。
            [~,~,blocks]=dmperm(B+speye(n));connected=numel(blocks)==2;
        end
        if n==0 || ~connected
            v=-inf;
        else
            lt=0;
            if opt.UseTree && n>1 && nnz(B)/2>n-1
                L=spdiags(sum(B,2),0,n,n)-B;
                [C,flag]=chol(L(1:end-1,1:end-1));
                if flag~=0, error('APT:Laplacian','Connected-scope Laplacian failed Cholesky.'); end
                lt=2*sum(log(diag(C)));
            end
            v=par.Beta*sum(u(h))-par.Lambda*n+lt;
        end
        if cacheCount<opt.CacheLimit,cache(key)=v;cacheCount=cacheCount+1;end
    end
end

function y=softplus(x)
y=max(x,0)+log1p(exp(-abs(x)));
end

function reached=flood(A,allowed,root)
N=size(A,1); reached=false(N,1);
if isempty(root)||~allowed(root), return; end
queue=zeros(N,1); queue(1)=root; reached(root)=true; last=1; first=1;
while first<=last
    i=queue(first); first=first+1;
    next=find(A(:,i));next=next(allowed(next)&~reached(next));
    reached(next)=true; queue(last+(1:numel(next)))=next; last=last+numel(next);
end
end

function [rhat,ess]=diagnostics(trace)
% Split-chain Rhat and conservative initial-positive autocorrelation ESS of
% union size. These are diagnostics, not a proof of MCMC convergence.
[n,m]=size(trace); half=floor(n/2);
if half<3, rhat=nan; ess=nan; return; end
x=[trace(1:half,:),trace(end-half+1:end,:)];
W=mean(var(x,0,1)); B=half*var(mean(x,1),0,2);
if W==0
    if B==0, rhat=1; else, rhat=inf; end
else, rhat=sqrt(((half-1)/half*W+B/half)/W); end
rho=zeros(min(200,n-2),1);
centered=trace-mean(trace,1); denom=sum(centered.^2,1);
for lag=1:numel(rho)
    valid=denom>0;
    if ~any(valid), break; end
    rho(lag)=mean(sum(centered(1:end-lag,valid).*centered(1+lag:end,valid),1)./denom(valid));
end
positive=0;
for lag=1:2:numel(rho)-1
    pair=rho(lag)+rho(lag+1); if pair<=0, break; end
    positive=positive+pair;
end
ess=min(n*m,n*m/(1+2*positive));
end

function s=defaults(s,d)
for f=fieldnames(d)'
    if ~isfield(s,f{1}), s.(f{1})=d.(f{1}); end
end
end
