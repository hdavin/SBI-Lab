function R=apt_expected_loss(R,dataRoot,snapshotRoot)
% Evaluation: sum_i(y_i * p_i * phi_i)/N; only true compromises contribute.
% Ground truth is used for scoring only, never passed to inference.
% Old inference snapshots contain SBI probabilities; other methods are replayed
% with saved models and original inference seeds, without fitting parameters.
if nargin<2||isempty(dataRoot),dataRoot=fileparts(mfilename('fullpath'));end
if nargin<3||isempty(snapshotRoot),snapshotRoot=R.Configuration.OutputRoot;end
if ~isfield(R,'Exp4Trials')||isempty(R.Exp4Trials),return;end
R=apt_mse_schema(R);T=R.Exp4Trials;c=R.Configuration;
keys={'Dataset','CoveragePolicy','Rate','Theta','Trial','Method','Status'};
if ~ismember('CoveragePolicy',T.Properties.VariableNames),T.CoveragePolicy=repmat("Uniform",height(T),1);end
% New runs record the metric immediately when each method's p is available.
if all(ismember({'MeanIdentifiedRiskLoss','TotalIdentifiedRiskLoss','NodeCount'},T.Properties.VariableNames))
 U=T(:,[keys {'MeanIdentifiedRiskLoss','TotalIdentifiedRiskLoss','NodeCount'}]);
 U.Properties.VariableNames{'MeanIdentifiedRiskLoss'}='MeanLoss';
 U.Properties.VariableNames{'TotalIdentifiedRiskLoss'}='TotalLoss';
 U.Source=repmat("RecordedMethodProbabilities",height(U),1);
elseif isfield(R,'IdentifiedRiskLossDefinition') && strcmp(R.IdentifiedRiskLossDefinition,'mean(y_i * p_i * phi_i)') && isfield(R,'ExpectedLossTrials') && ismember('Method',R.ExpectedLossTrials.Properties.VariableNames)
 U=R.ExpectedLossTrials;
 assert(height(U)==height(T),'Saved method-risk trials do not match Exp4Trials.');
else
 U=T(:,keys);U.MeanLoss=nan(height(U),1);U.TotalLoss=nan(height(U),1);U.NodeCount=zeros(height(U),1);U.Source=strings(height(U),1);
 for name=unique(U.Dataset,'stable')'
  [A,phi,psi]=apt_load_dataset(dataRoot,char(name));n=numel(phi);
  di=find(strcmp(c.DatasetNames,char(name)),1);assert(~isempty(di));
  for policy=unique(U.CoveragePolicy(U.Dataset==name),'stable')'
   fprintf('Recovering method risk: %s / %s\n',name,policy);
   if isfield(R,'ScopeFits') && isfield(R.ScopeFits,char(name)) && isfield(R.ScopeFits.(name),char(policy))
    fit=R.ScopeFits.(name).(policy);
   else
    D=load(fullfile(snapshotRoot,char(name),char(policy),'scope_training.mat'),'fit');fit=D.fit;
   end
   for trial=unique(U.Trial(U.Dataset==name & U.CoveragePolicy==policy))'
    mask=U.Dataset==name & U.CoveragePolicy==policy & U.Trial==trial;
    file=fullfile(snapshotRoot,char(name),char(policy),sprintf('exp4_trial%02d.mat',trial));
    assert(isfile(file),'APT:MissingSnapshot', ...
     'Missing %s. Method-specific risk requires saved node probabilities or inference snapshots; MSE alone is insufficient.',file);
    D=load(file,'snapshots','S');
    assert(isfield(D,'S') && isfield(D.S,'TrueMask'),'Saved compromise truth is required for evaluation.');
    y=double(D.S.TrueMask(:));assert(numel(y)==n);
    for ti=1:numel(D.snapshots)
     snap=D.snapshots{ti};O=snap.Observation;
     idx=find(mask & abs(U.Rate-O.Rate)<1e-9 & abs(U.Theta-O.Theta)<1e-9);
     if isempty(idx),continue;end
     alarm=false(n,1);alarm(O.ObservedNodes)=true;
     seed=c.Seed+di*1000000+4*100000+80000+100*trial+ti;
     for j=idx'
      method=U.Method(j);p=[];status="OK";
      if method=="SBI"
       p=snap.Posterior.P;status=snap.Posterior.Status;
      elseif method=="IDSOnly"
       p=double(alarm);
      else
       Q=apt_scope_baseline(method,A,psi,alarm,O.NodeDetectionProbability,fit.Baselines.(method),seed);
       p=Q.P;status=Q.Status;
      end
      U.NodeCount(j)=n;
      if U.Status(j)=="OK" && status=="OK"
       assert(numel(p)==n && all(isfinite(p)) && all(p>=0 & p<=1),'Invalid device probabilities.');
       U.TotalLoss(j)=sum(y.*p(:).*phi(:));U.MeanLoss(j)=U.TotalLoss(j)/n;
      else
       if status~="OK",U.Status(j)=status;end
      end
      U.Source(j)="SavedSBIOrReplayedBaseline";
     end
    end
   end
  end
 end
end
% Common valid snapshots across methods for the four deployment-policy loss comparisons.
summary=table;pairs=table;
for policy=string(c.CoveragePolicies)
 V=U(U.CoveragePolicy==policy,:);
 if isempty(V),continue;end
 Q=V(:,{'Dataset','Rate','Theta','Trial','Method','Status','NodeCount','MeanLoss'});
 Q.Properties.VariableNames{'NodeCount'}='N';Q.Properties.VariableNames{'MeanLoss'}='MSE';
 [B,P]=apt_mse_comparison(Q,c.ScopeDatasets,c.ComparisonRate,c.Theta);
 B.Properties.VariableNames{'MSE'}='MeanLoss';
 B.CoveragePolicy=repmat(policy,height(B),1);P.CoveragePolicy=repmat(policy,height(P),1);
 summary=[summary;B];pairs=[pairs;P]; %#ok<AGROW>
end
R.IdentifiedRiskLossDefinition='mean(y_i * p_i * phi_i)';
R.ExpectedLossTrials=U;R.ExpectedLossSummary=summary;R.ExpectedLossPairs=pairs;
end
