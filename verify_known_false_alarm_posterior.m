function report=verify_known_false_alarm_posterior(out)
%VERIFY_KNOWN_FALSE_ALARM_POSTERIOR Independent exact and MCMC checks.
% The oracle enumerates NONEMPTY connected sets and uses the full Bernoulli
% likelihood directly, without calling implementation helpers or log ratios.
% Tests are deliberately small; they are not formal sensitivity experiments.
root=fileparts(mfilename('fullpath'));addpath(root,'-begin');
addpath(fullfile(root,'verification'),'-begin');
if nargin<1,out='';end
rows={};
par=struct('Beta',.7,'Lambda',1.1);
base=struct('Method','exact','Seed',1248,'UseDetection',true, ...
    'UseTree',true,'CollapseLeaves',true,'ExactStateLimit',65536);
graphs={pathGraph(2),pathGraph(5),starGraph(6),cycleGraph(4), ...
    sparse([0 1 1 0;1 0 1 0;1 1 0 1;0 0 1 0])};
names={'pair','path','star','cycle','triangle_leaf'};
for gi=1:numel(graphs)
    A=graphs{gi};n=size(A,1);u=linspace(.05,.95,n)';
    covered=true(n,1);covered(end)=false;
    theta=.75*double(covered);zeta=.12*double(covered);
    alarms=1; if n>3,alarms=[1;3];end
    reference=oracle(A,u,alarms,theta,zeta,covered,par,true);
    opt=base;opt.CoveredMask=covered;opt.FalseAlarmProbability=zeta;
    for collapse=[false true]
        opt.CollapseLeaves=collapse;
        post=apt_scope_posterior(A,u,alarms,ones(numel(alarms),1),theta,par,opt);
        check(post.Status=="OK",[names{gi} ': exact status']);
        err=max(abs(post.P-reference.P));check(err<2e-11,[names{gi} ': exact oracle']);
        check(all(post.P>=0 & post.P<=1),[names{gi} ': probabilities']);
        record([names{gi} '_collapse' char(string(collapse))],'exact',err);
    end
end

% False alarms are evidence, not hard anchors; all alarm marginals are soft.
A=pathGraph(4);u=[.1;.25;.4;.15];covered=true(4,1);
theta=.65*ones(4,1);zeta=.3*ones(4,1);alarms=[1;4];
opt=base;opt.FalseAlarmProbability=zeta;opt.CoveredMask=covered;
post=apt_scope_posterior(A,u,alarms,[1;1],theta,par,opt);
check(all(post.P(alarms)<1-1e-6),'Positive FPR must not clamp alarms.');
reference=oracle(A,u,alarms,theta,zeta,covered,par,true);
err=max(abs(post.P-reference.P));check(err<2e-11,'Soft alarm oracle.');
record('alarms_can_be_benign','exact',err);

% Leaf-only singleton scopes are feasible, even without an occupied parent.
% Strongly penalizing the star center makes this missing-state bug obvious.
A=starGraph(6);u=[0;1;1;.2;.2;.2];parLeaf=struct('Beta',3,'Lambda',3.5);
covered=true(6,1);theta=.8*ones(6,1);zeta=.25*ones(6,1);alarms=[2;3];
reference=oracle(A,u,alarms,theta,zeta,covered,parLeaf,true);
opt=base;opt.CoveredMask=covered;opt.FalseAlarmProbability=zeta;
post=apt_scope_posterior(A,u,alarms,[1;1],theta,parLeaf,opt);
err=max(abs(post.P-reference.P));check(err<2e-11,'Collapsed leaf singleton mass.');
record('leaf_singleton_scopes','exact',err);

% With a forbidden star center, every feasible connected scope is a single
% leaf. Collapsing must retain their entire probability mass.
A=starGraph(5);u=linspace(.1,.9,5)';covered=true(5,1);
theta=[1;.75;.75;.75;.75];zeta=.15*ones(5,1);alarms=2;
reference=oracle(A,u,alarms,theta,zeta,covered,par,true);
opt=base;opt.CoveredMask=covered;opt.FalseAlarmProbability=zeta;
post=apt_scope_posterior(A,u,alarms,1,theta,par,opt);
err=max(abs(post.P-reference.P));check(err<2e-11,'Forbidden-center singleton leaves.');
check(post.P(1)<1e-12&&abs(sum(post.P)-1)<1e-12,'Singleton-only support.');
record('forbidden_center_singletons','exact',err);

% Boundary probabilities create genuine hard constraints, independently of
% alarm status. Node1 is a hard true alarm; node2 cannot be compromised;
% node4 is covered/nonalarm with zeta=1 and must therefore be compromised.
A=cycleGraph(4);u=[.2;.8;.4;.1];alarms=[1;3];
covered=true(4,1);theta=[.9;1;.7;.4];zeta=[0;.1;.2;1];
reference=oracle(A,u,alarms,theta,zeta,covered,par,true);
opt=base;opt.CoveredMask=covered;opt.FalseAlarmProbability=zeta;
post=apt_scope_posterior(A,u,alarms,[1;1],theta,par,opt);
err=max(abs(post.P-reference.P));check(err<2e-11,'Mixed boundary oracle.');
check(post.P(1)>1-1e-12&&post.P(2)<1e-12&&post.P(4)>1-1e-12,'Boundary constraints.');
record('mixed_hard_probabilities','exact',err);

% An alarm can be impossible for a compromised state when theta=0.
A=cycleGraph(4);theta=[0;.8;.8;.8];zeta=.2*ones(4,1);alarms=[1;3];
reference=oracle(A,u,alarms,theta,zeta,covered,par,true);
opt=base;opt.CoveredMask=covered;opt.FalseAlarmProbability=zeta;
post=apt_scope_posterior(A,u,alarms,[1;1],theta,par,opt);
err=max(abs(post.P-reference.P));check(err<2e-11&&post.P(1)<1e-12,'Theta0 positive alarm.');
record('theta_zero_alarm','exact',err);

% Impossible evidence and malformed inputs must fail explicitly.
opt=base;opt.CoveredMask=true(4,1);opt.FalseAlarmProbability=[0;.2;.2;.2];
mustFail(@()apt_scope_posterior(A,u,1,1,[0;.8;.8;.8],par,opt),'impossible_alarm');
opt.CoveredMask=[false;true;true;true];opt.FalseAlarmProbability=.2;
mustFail(@()apt_scope_posterior(A,u,1,1,.8*ones(4,1),par,opt),'uncovered_alarm');
for invalid={-.1,1.1,nan,[.1;.2]}
    opt=base;opt.FalseAlarmProbability=invalid{1};opt.CoveredMask=true(4,1);
    mustFail(@()apt_scope_posterior(A,u,1,1,.8*ones(4,1),par,opt),'invalid_fpr');
end
opt=base;opt.FalseAlarmProbability=.2;opt.CoveredMask=true(4,1);
mustFail(@()apt_scope_posterior(A,u,[1;3],[1;2],.8*ones(4,1),par,opt),'multiactivity_explicit_guard');

% The all-zero rate retains the ORIGINAL posterior for K=1 and K=2, exact
% enumeration and seeded MCMC. Seconds is intentionally not compared.
for K=[1 2]
    A=cycleGraph(4);u=linspace(.1,.9,4)';alarms=[1;3];labels=[1;K];theta=.8*ones(4,1);
    for method={'exact','mcmc'}
        opt=base;opt.Method=method{1};opt.BurnIn=80;opt.Samples=120;opt.Thin=1;opt.Chains=2;
        expected=apt_scope_posterior_legacy_reference(A,u,alarms,labels,theta,par,opt);
        opt.FalseAlarmProbability=0;opt.CoveredMask=true(4,1);
        actual=apt_scope_posterior(A,u,alarms,labels,theta,par,opt);
        for f={'P','Membership','Status','Method','RhatSize','ESSSize','MaxChainDifference','ConvergenceWarning'}
            check(isequaln(actual.(f{1}),expected.(f{1})),['Legacy zero-FPR field ' f{1}]);
        end
        record(sprintf('legacy_K%d_%s',K,method{1}),'regression',0);
    end
end

% Independent graph-configuration oracle versus sampled marginals. Compare
% several state-independent symmetric move mixtures, including no blocks.
A=cycleGraph(5);u=linspace(.1,.9,5)';alarms=[1;3];
covered=[true;true;true;false;true];theta=.8*double(covered);zeta=.18*double(covered);
reference=oracle(A,u,alarms,theta,zeta,covered,par,true);
for mixture=[0 0;.2 .2;.6 .2]'
    opt=base;opt.Method='mcmc';opt.CoveredMask=covered;opt.FalseAlarmProbability=zeta;
    opt.BurnIn=2500;opt.Samples=8000;opt.Thin=1;opt.Chains=4;
    opt.FPBlockProbability=mixture(1);opt.FPSwapProbability=mixture(2);opt.FPMaxBlockSize=4;
    post=apt_scope_posterior(A,u,alarms,[1;1],theta,par,opt);
    err=max(abs(post.P-reference.P));check(err<.035,'MCMC versus independent exhaustive oracle.');
    record(sprintf('mcmc_block%.1f_swap%.1f',mixture(1),mixture(2)),'mcmc',err);
end
% Force the collapsed star through MCMC; its empty-core state represents
% singleton leaf configurations and must have correct return probabilities.
A=starGraph(6);u=[0;1;1;.2;.2;.2];alarms=[2;3];covered=true(6,1);
theta=.8*ones(6,1);zeta=.25*ones(6,1);
reference=oracle(A,u,alarms,theta,zeta,covered,parLeaf,true);
opt=base;opt.Method='mcmc';opt.CoveredMask=covered;opt.FalseAlarmProbability=zeta;
opt.BurnIn=1000;opt.Samples=8000;opt.Thin=1;opt.Chains=4;
post=apt_scope_posterior(A,u,alarms,[1;1],theta,parLeaf,opt);
err=max(abs(post.P-reference.P));check(err<.03,'MCMC collapsed leaf singleton state.');
record('mcmc_leaf_singleton','mcmc',err);
report=struct2table(vertcat(rows{:}));
if ~isempty(out),if ~isfolder(out),mkdir(out);end;writetable(report,fullfile(out,'KnownFPPosteriorVerification.csv'));end
disp(report);fprintf('Known-FPR posterior oracle, boundary, regression and MCMC checks passed.\n');

    function record(name,kind,error)
        rows{end+1}=struct('Case',string(name),'Kind',string(kind),'MaxAbsoluteError',error); %#ok<AGROW>
    end
    function check(ok,message)
        assert(ok,'APT:KnownFPVerification','%s',message);
    end
    function mustFail(fun,name)
        failed=false;
        try
            value=fun();
            failed=isfield(value,'Status')&&string(value.Status)~="OK"&& ...
                (~isfield(value,'P')||all(~isfinite(value.P)));
        catch
            failed=true;
        end
        check(failed,['Expected explicit rejection: ' name]);
        record(name,'guard',0);
    end
end

function ref=oracle(A,u,alarms,theta,zeta,covered,par,useTree)
n=size(A,1);D=false(n,1);D(alarms)=true;w=-inf(2^n-1,1);states=false(n,2^n-1);
for index=1:2^n-1
    h=logical(bitget(uint64(index),1:n))';states(:,index)=h;
    nodes=find(h);seen=false(n,1);seen(nodes(1))=true;todo=nodes(1);
    while ~isempty(todo)
        node=todo(end);todo(end)=[];
        neighbors=find(A(:,node)&h&~seen);seen(neighbors)=true;todo=[todo;neighbors]; %#ok<AGROW>
    end
    if any(h&~seen),continue;end
    ll=0;
    for i=find(covered(:))'
        if h(i),p=theta(i);else,p=zeta(i);end
        if D(i),ll=ll+log(p);else,ll=ll+log1p(-p);end
    end
    if any(D&~covered),ll=-inf;end
    tree=0;
    if useTree&&numel(nodes)>1
        B=full(A(nodes,nodes));L=diag(sum(B,2))-B;tree=log(det(L(1:end-1,1:end-1)));
    end
    w(index)=par.Beta*sum(u(h))-par.Lambda*sum(h)+tree+ll;
end
m=max(w);assert(isfinite(m),'Oracle has no supported state.');p=exp(w-m);p=p/sum(p);
ref=struct('P',double(states)*p,'Weights',p,'States',states);
end
function A=pathGraph(n)
A=sparse(1:n-1,2:n,1,n,n);A=A+A';
end
function A=starGraph(n)
A=sparse(ones(1,n-1),2:n,1,n,n);A=A+A';
end
function A=cycleGraph(n)
A=pathGraph(n);A(1,n)=1;A(n,1)=1;
end
