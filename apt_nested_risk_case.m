function result=apt_nested_risk_case(E,fit,Smax,setting,q,datasetSeed,c,name)
% Four methods share one nested attack and immutable IDS observation.
% Truth, source, and growth order enter only audit fields and final scoring.
if istable(setting)
    assert(height(setting)==1,'APT:NestedCaseSetting','Expected one setting.');
    setting=table2struct(setting);
end
assert(isstruct(setting)&&isscalar(setting)&&setting.K==1&& ...
    setting.Rate==.7&&setting.Theta==.9, ...
    'APT:NestedCaseProtocol','This experiment fixes K=1, Rate=0.7, and Theta=0.9.');
S=apt_nested_risk_snapshot(Smax,setting.Fraction);n=E.N;
assert(numel(S.TrueMask)==n&&numel(E.phi)==n, ...
    'APT:NestedCaseNodeCount','The attack and network must have the same nodes.');
phi=double(E.phi(:));
assert(all(isfinite(phi)&phi>=0),'APT:NestedCaseValues','Node values must be finite and nonnegative.');
policy=char(string(setting.CoveragePolicy));
assert(isfield(c.Orders,policy),'APT:NestedCaseCoverage','Missing coverage ranking for %s.',policy);
coverageSeed=apt_sensitive_seed(datasetSeed,sprintf('nested_coverage_q%d',q));
O=apt_observe_coverage(S,setting.Rate,setting.Theta,coverageSeed,c.Orders.(policy));
alarm=false(n,1);alarm(O.ObservedNodes)=true;hidden=~alarm&S.TrueMask;
assert(~any(alarm&~S.TrueMask)&&~any(alarm&~O.CoveredMask), ...
    'APT:NestedCaseObservation','This protocol permits only covered true alarms.');
methods=["RWR","LGC","BAG","SBI"];P=nan(n,numel(methods));
rows=repmat(emptyRow(setting,name,q,E,fit,S,O,alarm,hidden,phi,c),numel(methods),1);
for mi=1:numel(methods)
    method=methods(mi);r=rows(mi);r.Variant=method;r.Method=method;
    r.InferenceMethod=method;
    seedTag=sprintf('nested_%s_q%d_policy%s_fraction%.12g', ...
        char(method),q,policy,setting.Fraction);
    r.InferenceSeed=apt_sensitive_seed(datasetSeed,seedTag);
    if ~any(alarm)
        r.Status="NoObservedActivity";r.Seconds=0;r.PosteriorSeconds=0;
        rows(mi)=r;continue;
    end
    timer=tic;
    try
        if method=="SBI"
            opt=c.Posterior;opt.Seed=r.InferenceSeed;
            opt.UseDetection=true;opt.UseTree=true;
            % Independent fit parameters and observed labels only; no test truth.
            labels=ones(numel(O.ObservedNodes),1);
            post=apt_scope_posterior(E.ScopeGraph,E.Utility,O.ObservedNodes, ...
                labels,O.NodeDetectionProbability,fit.Parameters,opt);
            p=post.P;r.Status=string(post.Status);r.InferenceMethod=string(post.Method);
            r.PosteriorSeconds=post.Seconds;r.RetainedSamples=post.Samples;
            r.Rhat=post.RhatSize;r.ESS=post.ESSSize;r.Acceptance=post.Acceptance;
            for diagnostic={'MaxChainDifference','BlockAcceptance','SwapAcceptance','CollapsedLeafCount'}
                if isfield(post,diagnostic{1}),r.(diagnostic{1})=post.(diagnostic{1});end
            end
            if string(post.Method)=="mcmc"
                r.ConvergenceWarning=double(post.ConvergenceWarning);
            end
        else
            internal=char(method);if method=="BAG",internal='BAGPF';end
            Q=apt_scope_baseline(internal,E.A,E.psi,alarm, ...
                O.NodeDetectionProbability,fit.Baselines.(internal),r.InferenceSeed);
            p=Q.P;r.Status=string(Q.Status);r.ESS=Q.ESS;
            r.PosteriorSeconds=toc(timer);
        end
        r.Seconds=toc(timer);
        if isnumeric(p)&&isreal(p)&&isvector(p)&&numel(p)==n
            P(:,mi)=double(p(:));
        end
        r.Valid=r.Status=="OK"&&validProbability(p,n);
        if r.Status=="OK"&&~r.Valid,r.Status="InvalidPosteriorProbability";end
        if r.Valid
            % Tolerate only roundoff at the endpoints; save the exact values scored.
            p=min(1,max(0,double(p(:))));P(:,mi)=p;
            r.HiddenIdentifiedRiskLoss=sum(p(hidden).*phi(hidden));
            r.TotalIdentifiedRiskLoss=sum(p(S.TrueMask).*phi(S.TrueMask));
            r.MSEAll=mean((p-double(S.TrueMask)).^2);
            if any(~alarm),r.MSE=mean((p(~alarm)-double(S.TrueMask(~alarm))).^2);end
        end
    catch err
        r.Seconds=toc(timer);r.Status="InferenceFailed";r.Valid=false;
        r.ErrorIdentifier=string(err.identifier);r.ErrorMessage=string(err.message);
    end
    rows(mi)=r;
end
common=all([rows.Valid]);
for mi=1:numel(methods),rows(mi).CommonValid=common;end
result=struct('Rows',struct2table(rows),'P',P,'Methods',methods, ...
    'AlarmMask',alarm,'CoveredMask',O.CoveredMask,'TrueMask',S.TrueMask, ...
    'NodeDetectionProbability',O.NodeDetectionProbability, ...
    'AttackSeed',S.Seed,'CoverageSeed',coverageSeed, ...
    'SourceNode',S.Campaigns{1}.Source,'NTrue',nnz(S.TrueMask));
end

function r=emptyRow(setting,name,q,E,fit,S,O,alarm,hidden,phi,c)
r=setting;r.Dataset=string(name);r.Trial=q;r.NodeCount=E.N;
r.Variant="";r.Method="";r.Status="NotRun";r.Valid=false;r.CommonValid=false;
r.ObservationModel="Hard alarms; fixed coverage and per-device draws";
r.ErrorIdentifier="";r.ErrorMessage="";r.InferenceMethod="none";
r.AttackSeed=S.Seed;r.CoverageSeed=O.CoverageSeed;r.SourceNode=S.Campaigns{1}.Source;
r.NTrue=nnz(S.TrueMask);r.CompromisedCount=r.NTrue;r.ActualFraction=r.NTrue/E.N;
r.NetworkEdges=nnz(E.A)/2;r.MeanDegree=2*r.NetworkEdges/E.N;
r.ActualRate=O.ActualRate;r.CoveredCount=nnz(O.CoveredMask);
r.AlarmCount=nnz(alarm);r.TrueAlarmCount=nnz(alarm&S.TrueMask);r.FalseAlarmCount=0;
r.UnreportedCount=nnz(~alarm);r.HiddenCompromisedCount=nnz(hidden);
r.HiddenTrueValue=sum(phi(hidden));r.TotalTrueValue=sum(phi(S.TrueMask));
r.Beta=fit.Parameters.Beta;r.Lambda=fit.Parameters.Lambda;
r.AssumedTheta=O.Theta;r.AssumedFalseAlarmRate=0;r.BurnIn=c.Posterior.BurnIn;
fields={'InferenceSeed','Seconds','PosteriorSeconds','HiddenIdentifiedRiskLoss', ...
    'TotalIdentifiedRiskLoss','MSE','MSEAll','Rhat','ESS','Acceptance', ...
    'RetainedSamples','ConvergenceWarning','MaxChainDifference', ...
    'BlockAcceptance','SwapAcceptance','CollapsedLeafCount'};
for f=fields,r.(f{1})=nan;end
end

function ok=validProbability(p,n)
ok=isnumeric(p)&&isreal(p)&&isvector(p)&&numel(p)==n&& ...
    all(isfinite(p(:)))&&all(p(:)>=-1e-10&p(:)<=1+1e-10);
end
