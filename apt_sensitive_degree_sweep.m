function R=apt_sensitive_degree_sweep(R,sourcePhi,sourcePsi,fit,c,datasetSeed,workers,resultFile)
%APT_SENSITIVE_DEGREE_SWEEP Fixed-N topology experiment, checkpointed per delta.
% Attacks are generated on the edited graph used for inference. Original
% trained models and accuracy settings are retained; no topology-blind cache.
if isfield(c,'IncludeDegreeSweep')&&~c.IncludeDegreeSweep,return;end
assert(isfield(fit,'Parameters')&&isfield(fit,'Baselines'), ...
    'APT:DegreeFit','A saved Synthetic SBI/baseline fit is required.');
n=c.DegreeNetworkSize;
networkSeed=apt_sensitive_seed(datasetSeed,sprintf('network_N%d',n));
E0=apt_sensitive_network(n,sourcePhi,sourcePsi,c,networkSeed);m=nnz(E0.A)/2;
mask=string(R.Settings.Experiment)=="network_size" & string(R.Settings.CoreSweep)=="mean_degree";
assert(any(mask),'APT:DegreeSettings','No mean-degree settings were provided.');
indices=find(mask);
for field={'EdgeDelta','NetworkEdges','MeanDegree','GraphSeed'}
    if ~ismember(field{1},R.Settings.Properties.VariableNames)
        R.Settings.(field{1})=nan(height(R.Settings),1);
    end
end
for i=indices(:)'
    delta=R.Settings.EdgeDelta(i);
    assert(isfinite(delta)&&delta==fix(delta)&&m+delta>=n-1&&m+delta<=n*(n-1)/2, ...
        'APT:DegreeEditCount','Invalid edge delta for the baseline graph.');
    R.Settings.NetworkSize(i)=n;R.Settings.NetworkEdges(i)=m+delta;
    R.Settings.MeanDegree(i)=2*(m+delta)/n;
    R.Settings.X(i)=R.Settings.MeanDegree(i);R.Settings.Y(i)=delta;
    R.Settings.GraphSeed(i)=nan;
    label=sprintf('network_size | sweep=mean_degree | N=%d | edge_delta=%+d | mean_degree=%.12g', ...
        n,delta,R.Settings.X(i));
    if iscell(R.Settings.Setting),R.Settings.Setting{i}=label;
    else,R.Settings.Setting(i)=string(label);end
end
if ~isfield(R,'CompletedGroups'),R.CompletedGroups=strings(0,1);end
if ~isfield(R,'DegreeNetworkAudit'),R.DegreeNetworkAudit=table;end
if ~isfield(R,'NetworkInformation'),R.NetworkInformation=table;end
R.DegreeProtocol=struct('Nodes',n,'BaselineEdges',m,'BaselineMeanDegree',2*m/n, ...
    'BaselineNetworkSeed',networkSeed,'EdgeDeltas',c.EdgeDeltas,'Trials',c.Trials, ...
    'FixedAttributes',true,'ModelsRefitted',false,'AttackCacheUsed',false, ...
    'CommonTrialSeedAcrossDeltas',true,'ConnectivityPreserved',true);
context=struct('Orders',struct('Uniform',[]));tc=c;tc.CacheTestAttacks=false;
conditions=R.Settings(mask,:);
for si=1:height(conditions)
    setting=conditions(si,:);delta=setting.EdgeDelta;
    assert(string(setting.CoveragePolicy)=="Uniform",'APT:DegreeCoverage','Degree sweep uses uniform IDS deployment.');
    key="Synthetic/network_size/degreeDelta"+string(sprintf('%+d',delta));
    if ismember(key,string(R.CompletedGroups))
        rows=string(R.Trials.Experiment)=="network_size" & ...
            string(R.Trials.CoreSweep)=="mean_degree" & R.Trials.SettingID==setting.SettingID;
        assert(sum(rows)==5*c.Trials,'APT:DegreeCheckpoint','Completed group has an incomplete trial table.');
        fprintf('  Resume: %s already complete.\n',key);continue;
    end
    fprintf('  Degree sweep: N=%d, delta=%+d, edges=%d, mean degree=%.6g.\n', ...
        n,delta,m+delta,setting.X);
    parts=cell(c.Trials,1);audits=cell(c.Trials,1);
    progress=apt_parallel_progress(char(key),c.Trials,workers);
    parfor (q=1:c.Trials,workers)
        graphSeed=apt_sensitive_seed(datasetSeed,sprintf('degree_edges_q%d',q));
        F=apt_sensitive_degree_network(E0,delta,tc,graphSeed);
        condition=setting;condition.GraphSeed=graphSeed;
        parts{q}=apt_sensitive_trial(F,fit,context,tc,'Synthetic',condition,q,datasetSeed);
        degree=full(sum(F.A,2));
        audits{q}=struct('EdgeDelta',delta,'Trial',q,'GraphSeed',graphSeed, ...
            'Nodes',n,'BaselineEdges',m,'Edges',nnz(F.A)/2,'MeanDegree',mean(degree), ...
            'MinimumDegree',min(degree),'MaximumDegree',max(degree), ...
            'Connected',all(conncomp(graph(F.A))==1),'GraphSHA256',graphHash(F.A));
        if ~isempty(progress),send(progress,1);end
    end
    for q=1:c.Trials,R.Trials=apt_sensitive_append_rows(R.Trials,parts{q}.Rows);end
    audit=struct2table(vertcat(audits{:}));
    R.DegreeNetworkAudit=[R.DegreeNetworkAudit;audit];
    info=table(key,n,m+delta,2*(m+delta)/n,max(audit.MaximumDegree), ...
        'VariableNames',{'Dataset','Nodes','Edges','MeanDegree','MaxDegree'});
    R.NetworkInformation=[R.NetworkInformation;info];
    R.CompletedGroups(end+1,1)=key;
    R=apt_sensitive_report(R,c.OutputRoot);
    writetable(R.DegreeNetworkAudit,fullfile(c.OutputRoot,'DegreeNetworkAudit.csv'));
    writetable(R.NetworkInformation,fullfile(c.OutputRoot,'NetworkInformation.csv'));
    checkpoint(R,resultFile);
    fprintf('  Saved %s (%d trials).\n',key,c.Trials);
end
end

function checkpoint(R,file)
if isempty(file),return;end
temporary=[char(file),'.next.mat'];save(temporary,'R','-v7.3');movefile(temporary,file,'f');
end

function hash=graphHash(A)
[i,j]=find(triu(A,1));bytes=typecast(uint32([size(A,1);i;j]),'uint8');
digest=java.security.MessageDigest.getInstance('SHA-256');digest.update(bytes);
value=typecast(digest.digest(),'uint8');hash=string(lower(reshape(dec2hex(value,2).',1,[])));
end
