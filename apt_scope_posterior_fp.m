function out=apt_scope_posterior_fp(A,u,alarms,labels,theta,par,opt)
%APT_SCOPE_POSTERIOR_FP Connected single-activity posterior with known FPR.
% Alarms are evidence rather than mandatory members. Covered-device factors
% are Bernoulli(theta_i) if compromised and Bernoulli(zeta_i) otherwise.
% The activity is conditioned to have a nonempty connected scope. No true
% states, attack sizes, origins or compromise order enter this function.
% Soft degree-one nodes are integrated exactly, INCLUDING the alternative
% explanations in which the full scope consists of just one such leaf.
if nargin<7,opt=struct;end
opt=fillDefaults(opt,struct('Method','auto','ExactStateLimit',65536, ...
    'BurnIn',2000,'Samples',1000,'Thin',3,'Chains',2,'Seed',1, ...
    'CacheLimit',20000,'UseDetection',true,'UseTree',true,'CollapseLeaves',true, ...
    'FPBlockProbability',.2,'FPSwapProbability',.2,'FPSingletonProbability',.05, ...
    'FPMaxBlockSize',8));
timer=tic;
if isstruct(A),net=A;else,net=apt_scope_graph(A);end
A=net.A;N=net.N;u=double(u(:));theta=double(theta(:));
if isscalar(theta),theta=repmat(theta,N,1);end
zeta=double(opt.FalseAlarmProbability(:));
if isscalar(zeta),zeta=repmat(zeta,N,1);end
validateattributes(u,{'numeric'},{'numel',N,'finite','real'});
validateattributes(theta,{'numeric'},{'numel',N,'finite','real','>=',0,'<=',1});
validateattributes(zeta,{'numeric'},{'numel',N,'finite','real','>=',0,'<=',1});
validateattributes(par.Beta,{'numeric'},{'scalar','finite','real','>=',0});
validateattributes(par.Lambda,{'numeric'},{'scalar','finite','real'});
for field={'BurnIn','CacheLimit'}
    validateattributes(opt.(field{1}),{'numeric'},{'scalar','finite','integer','nonnegative'});
end
for field={'Samples','Thin','Chains','ExactStateLimit','FPMaxBlockSize'}
    validateattributes(opt.(field{1}),{'numeric'},{'scalar','finite','integer','positive'});
end
moveProbability=[opt.FPBlockProbability,opt.FPSwapProbability,opt.FPSingletonProbability];
validateattributes(moveProbability,{'numeric'},{'vector','numel',3,'finite','real','>=',0,'<',1});
assert(sum(moveProbability)<1,'APT:FalseAlarmMoves','Move probabilities must sum to less than one.');
assert(any(strcmpi(opt.Method,{'auto','exact','mcmc'})),'APT:FalseAlarmMethod','Unknown inference method.');
alarms=alarms(:);labels=labels(:);
if ~isempty(alarms),validateattributes(alarms,{'numeric'},{'vector','integer','>=',1,'<=',N});end
assert(numel(alarms)==numel(labels)&&numel(unique(alarms))==numel(alarms), ...
    'APT:FalseAlarmInput','Invalid alarm nodes or labels.');
[~,~,labels]=unique(labels);K=max([0;labels]);
assert(K<=1,'APT:FalseAlarmCommunities', ...
    'Known-FPR soft scopes currently support a single activity (K=1).');
D=false(N,1);D(alarms)=true;
if isfield(opt,'CoveredMask')
    validateattributes(opt.CoveredMask,{'logical','numeric'},{'vector','numel',N,'binary'});
    covered=logical(opt.CoveredMask(:));
else
    covered=theta>0;
end
assert(~any(D&~covered),'APT:FalseAlarmCoverage','An uncovered device cannot produce an alarm.');
rng(opt.Seed,'twister');
out=struct('P',nan(N,1),'Membership',nan(N,K),'Status',"NoObservedActivity", ...
    'Method',"none",'Seconds',0,'Acceptance',nan,'RhatSize',nan, ...
    'ESSSize',nan,'MaxChainDifference',nan,'ConvergenceWarning',false, ...
    'Samples',0,'LogZ',nan,'TraceSize',[],'CollapsedLeafCount',0, ...
    'BlockAcceptance',nan,'SwapAcceptance',nan,'SingletonAcceptance',nan, ...
    'ObservationModel',"KnownFalseAlarmBernoulli", ...
    'KnownFalseAlarmProbability',opt.FalseAlarmProbability, ...
    'HardAlarmCount',0,'SoftAlarmCount',0,'ReducedCoreNodeCount',N);
if K==0,out.Seconds=toc(timer);return;end

% Remove only constants common to every feasible state. Zero-likelihood
% boundaries are exact restrictions; no epsilon changes the observation law.
logL0=zeros(N,1);logL1=zeros(N,1);
if opt.UseDetection
    positive=covered&D;negative=covered&~D;
    logL0(positive)=log(zeta(positive));logL1(positive)=log(theta(positive));
    logL0(negative)=log1p(-zeta(negative));logL1(negative)=log1p(-theta(negative));
end
zero0=isinf(logL0)&logL0<0;zero1=isinf(logL1)&logL1<0;
if any(zero0&zero1),out.Status="ImpossibleObservation";out.Seconds=toc(timer);return;end
mustIn=zero0;mustOut=zero1;soft=~mustIn&~mustOut;
evidence=zeros(N,1);evidence(soft)=logL1(soft)-logL0(soft);
constant=sum(logL0(~mustIn))+sum(logL1(mustIn));
coefficient=par.Beta*u-par.Lambda+evidence;
out.HardAlarmCount=sum(D&mustIn);out.SoftAlarmCount=sum(D&~mustIn);

% Leaf attachments do not change a spanning-tree count. If the parent is in
% the core scope, leaf i contributes (1+exp(c_i)); its conditional membership
% is logistic(c_i). A leaf alone is also a valid connected nonempty scope.
leaves=zeros(0,1);parents=zeros(0,1);parentFactor=zeros(N,1);
if opt.CollapseLeaves&&N>2
    candidates=net.LeafIDs(~mustIn(net.LeafIDs)&~mustOut(net.LeafIDs));
    candidateParents=net.LeafParents(~mustIn(net.LeafIDs)&~mustOut(net.LeafIDs));
    safe=~ismember(candidateParents,candidates);
    leaves=candidates(safe);parents=candidateParents(safe);
    parentFactor=accumarray(parents,softplus(coefficient(leaves)),[N,1]);
end
allowed=~mustOut;allowed(leaves)=false;
coreIDs=find(allowed);free=find(allowed&~mustIn);
coreCoefficient=coefficient+parentFactor;
leafProbability=logistic(coefficient(leaves));
singletonLog=-inf;singletonProbability=zeros(numel(leaves),1);
if ~any(mustIn)&&~isempty(leaves)
    singletonLog=logsumexp(coefficient(leaves));
    singletonProbability=exp(coefficient(leaves)-singletonLog);
end
out.CollapsedLeafCount=numel(leaves);out.ReducedCoreNodeCount=numel(coreIDs);
if any(mustIn&~allowed)
    out.Status="InfeasibleCommunity";out.Seconds=toc(timer);return;
end

fastCache=exist('dictionary','class')==8;
if fastCache,cache=dictionary(string.empty,double.empty);
else,cache=containers.Map('KeyType','char','ValueType','double');end
cacheCount=0;
exact=numel(free)<=floor(log2(opt.ExactStateLimit))&&N*2^numel(free)<=5e6;
if strcmpi(opt.Method,'exact')&&~exact
    error('APT:Enumeration','ExactStateLimit exceeded. Use auto or mcmc.');
end
if exact&&~strcmpi(opt.Method,'mcmc')
    count=2^numel(free);weights=-inf(count,1);states=zeros(N,count);
    for t=1:count
        h=mustIn;h(free)=logical(bitget(uint64(t-1),1:numel(free)));
        weights(t)=stateWeight(h);states(:,t)=marginals(h);
    end
    relativeZ=logsumexp(weights);
    if ~isfinite(relativeZ)
        out.Status="InfeasibleCommunity";out.Seconds=toc(timer);return;
    end
    w=exp(weights-relativeZ);out.P=states*w;out.Membership=out.P;
    out.Status="OK";out.Method="exact";out.Samples=sum(isfinite(weights));
    out.LogZ=relativeZ+constant;out.Seconds=toc(timer);return;
end

% No data-driven alarm is immutable. Different small connected starts avoid
% the old initialization that connected every false alarm before sampling.
base=mustIn;
if any(base)
    G=graph(A(allowed,allowed));local=zeros(N,1);local(allowed)=1:numel(coreIDs);
    ids=find(base);
    for j=2:numel(ids)
        path=shortestpath(G,local(ids(1)),local(ids(j)));
        if isempty(path),out.Status="InfeasibleCommunity";out.Seconds=toc(timer);return;end
        base(coreIDs(path))=true;
    end
elseif isempty(coreIDs)
    if isfinite(singletonLog)
        out.P=marginals(base);out.Membership=out.P;out.Method="exact";
        out.Status="OK";out.Samples=1;out.LogZ=singletonLog+constant;
        out.Seconds=toc(timer);return;
    end
    out.Status="InfeasibleCommunity";out.Seconds=toc(timer);return;
end
[edgeI,edgeJ]=find(triu(A,1));
keep=allowed(edgeI)&allowed(edgeJ);edgeI=edgeI(keep);edgeJ=edgeJ(keep);
neighbors=cell(N,1);
for i=coreIDs',neighbors{i}=find(A(:,i)&allowed);end
means=zeros(N,opt.Chains);trace=zeros(opt.Samples,opt.Chains);
accepted=zeros(1,4);attempted=zeros(1,4);
for chain=1:opt.Chains
    h=base;
    if ~any(h)
        [~,rank]=sort(coreCoefficient(coreIDs),'descend');
        if chain==1,chosen=coreIDs(rank(1));
        else,chosen=coreIDs(rank(randi(min(numel(rank),max(10,ceil(sqrt(N)))))));end
        h(chosen)=true;
        % A short positive-score growth is an initialization only. All valid
        % states, including rejected alarms and singleton leaves, remain free.
        for j=1:min(numel(coreIDs),20*(chain-1))
            b=boundary(h);b=b(coreCoefficient(b)>0);
            if isempty(b),break;end
            h(b(randi(numel(b))))=true;
        end
    end
    current=stateWeight(h);sample=0;
    assert(isfinite(current),'APT:FalseAlarmInitialization','No valid initial scope.');
    for step=1:opt.BurnIn+opt.Samples*opt.Thin
        new=h;logHastings=0;r=rand;move=1;candidate=false;
        if r<opt.FPBlockProbability
            % A random path is sampled independently of state; flipping the
            % same vertex set is an involution, so the proposal is symmetric.
            move=2;
            if ~isempty(coreIDs)
                block=coreIDs(randi(numel(coreIDs)));target=randi(opt.FPMaxBlockSize);
                while numel(block)<target
                    next=setdiff(neighbors{block(end)},block);
                    if isempty(next),break;end
                    block(end+1,1)=next(randi(numel(next))); %#ok<AGROW>
                end
                if ~any(mustIn(block)),new(block)=~new(block);candidate=true;end
            end
        elseif r<opt.FPBlockProbability+opt.FPSwapProbability
            % An undirected edge is chosen independently of state. Exchange
            % its endpoints only when exactly one is in the current scope.
            move=3;
            if ~isempty(edgeI)
                e=randi(numel(edgeI));pair=[edgeI(e);edgeJ(e)];
                if h(pair(1))~=h(pair(2))&&~any(mustIn(pair))
                    new(pair)=~new(pair);candidate=true;
                end
            end
        elseif r<sum(moveProbability)
            move=4;
            % Allows singleton scopes in different components to communicate.
            if sum(h)==1&&~any(mustIn)
                new(:)=false;new(coreIDs(randi(numel(coreIDs))))=true;candidate=true;
            end
        else
            birth=rand<.5;
            if birth,pool=boundary(h);else,pool=find(h&~mustIn);end
            if ~isempty(pool)
                node=pool(randi(numel(pool)));new(node)=~h(node);candidate=true;
                if birth,reverse=sum(new&~mustIn);else,reverse=numel(boundary(new));end
                if reverse==0,candidate=false;
                else,logHastings=log(numel(pool))-log(reverse);end
            end
        end
        attempted(move)=attempted(move)+1;
        if candidate
            proposed=stateWeight(new);
            if isfinite(proposed)&&log(rand)<min(0,proposed-current+logHastings)
                h=new;current=proposed;accepted(move)=accepted(move)+1;
            end
        end
        if step>opt.BurnIn&&mod(step-opt.BurnIn,opt.Thin)==0
            sample=sample+1;p=marginals(h);
            means(:,chain)=means(:,chain)+p;trace(sample,chain)=sum(p);
        end
    end
end
means=means/opt.Samples;out.P=mean(means,2);out.Membership=out.P;
out.Method="mcmc";out.Status="OK";out.TraceSize=trace;
out.Acceptance=sum(accepted)/sum(attempted);
out.BlockAcceptance=safeRatio(accepted(2),attempted(2));
out.SwapAcceptance=safeRatio(accepted(3),attempted(3));
out.SingletonAcceptance=safeRatio(accepted(4),attempted(4));
[out.RhatSize,out.ESSSize]=diagnostics(trace);
out.MaxChainDifference=max(max(means,[],2)-min(means,[],2));
out.ConvergenceWarning=out.RhatSize>1.1||out.ESSSize<100||out.MaxChainDifference>.15;
out.Samples=opt.Samples*opt.Chains;out.Seconds=toc(timer);

    function b=boundary(h)
        if ~any(h),b=coreIDs;else,b=find(~h&allowed&(A*double(h)>0));end
    end
    function p=marginals(h)
        p=double(h);
        if any(h)
            p(leaves)=double(h(parents)).*leafProbability;
        elseif isfinite(singletonLog)
            p(leaves)=singletonProbability;
        end
    end
    function value=stateWeight(h)
        if any(mustIn&~h)||any(h&~allowed),value=-inf;return;end
        ids=find(h);key=['n' sprintf('%d,',ids)];if fastCache,key=string(key);end
        if isKey(cache,key),value=cache(key);return;end
        n=numel(ids);
        if n==0
            value=singletonLog;
        else
            B=A(ids,ids);connected=n==1;
            if n>1&&nnz(B)>=2*(n-1)
                [~,~,blocks]=dmperm(B+speye(n));connected=numel(blocks)==2;
            end
            if ~connected,value=-inf;
            else
                treeLog=0;
                if opt.UseTree&&n>1&&nnz(B)/2>n-1
                    L=spdiags(sum(B,2),0,n,n)-B;
                    [C,flag]=chol(L(1:end-1,1:end-1));
                    assert(flag==0,'APT:Laplacian','Connected-scope Laplacian failed Cholesky.');
                    treeLog=2*sum(log(diag(C)));
                end
                value=sum(coreCoefficient(h))+treeLog;
            end
        end
        if cacheCount<opt.CacheLimit,cache(key)=value;cacheCount=cacheCount+1;end
    end
end

function x=softplus(x)
x=max(x,0)+log1p(exp(-abs(x)));
end
function p=logistic(x)
p=zeros(size(x));positive=x>=0;
p(positive)=1./(1+exp(-x(positive)));
e=exp(x(~positive));p(~positive)=e./(1+e);
end
function v=logsumexp(x)
v=max(x);if isempty(v)||~isfinite(v),v=-inf;else,v=v+log(sum(exp(x-v)));end
end
function x=safeRatio(a,b)
x=nan;if b>0,x=a/b;end
end
function [rhat,ess]=diagnostics(trace)
[n,m]=size(trace);half=floor(n/2);
if half<3,rhat=nan;ess=nan;return;end
x=[trace(1:half,:),trace(end-half+1:end,:)];
W=mean(var(x,0,1));B=half*var(mean(x,1),0,2);
if W==0
    if B==0,rhat=1;else,rhat=inf;end
else,rhat=sqrt(((half-1)/half*W+B/half)/W);end
rho=zeros(min(200,n-2),1);centered=trace-mean(trace,1);denom=sum(centered.^2,1);
for lag=1:numel(rho)
    valid=denom>0;if ~any(valid),break;end
    rho(lag)=mean(sum(centered(1:end-lag,valid).*centered(1+lag:end,valid),1)./denom(valid));
end
positive=0;
for lag=1:2:numel(rho)-1
    pair=rho(lag)+rho(lag+1);if pair<=0,break;end
    positive=positive+pair;
end
ess=min(n*m,n*m/(1+2*positive));
end
function s=fillDefaults(s,d)
for f=fieldnames(d)'
    if ~isfield(s,f{1}),s.(f{1})=d.(f{1});end
end
end
