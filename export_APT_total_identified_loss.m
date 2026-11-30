function [Summary,Wide,out]=export_APT_total_identified_loss(resultsFile,dataRoot,out,snapshotRoot)
% Network TOTAL effectively identified risk loss: sum_i(y_i*p_i*phi_i).
% No figures, no training and no SBI posterior rerun. Average network totals
% over the same valid snapshots for all methods. Ground truth is scoring-only.
if nargin<1||isempty(resultsFile)
 [name,folder]=uigetfile('*.mat','Select Results.mat');
 if isequal(name,0),Summary=table;Wide=table;out='';return;end
 resultsFile=fullfile(folder,name);
end
if nargin<2||isempty(dataRoot),dataRoot=fileparts(mfilename('fullpath'));end
if nargin<3||isempty(out),out=fullfile(fileparts(resultsFile),['TotalIdentifiedLoss_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);end
if nargin<4||isempty(snapshotRoot),snapshotRoot=fileparts(resultsFile);end
if ~isfolder(out),mkdir(out);end
D=load(resultsFile,'R');R=apt_mse_schema(D.R);T=R.Exp4Trials;c=R.Configuration;
ready=ismember('MeanIdentifiedRiskLoss',T.Properties.VariableNames) || ...
 (isfield(R,'IdentifiedRiskLossDefinition') && strcmp(R.IdentifiedRiskLossDefinition,'mean(y_i * p_i * phi_i)') && ...
  isfield(R,'ExpectedLossTrials') && ismember('Method',R.ExpectedLossTrials.Properties.VariableNames));
if ~ready
 keys={'Dataset','CoveragePolicy','Rate','Theta','Trial','Method','Status'};
 U=T(:,keys);U.MeanLoss=nan(height(U),1);U.TotalLoss=nan(height(U),1);
 U.NodeCount=zeros(height(U),1);U.Source=repmat("SavedSBIOrReplayedBaseline",height(U),1);
 workers=apt_start_parallel(c);
 for name=unique(U.Dataset,'stable')'
  [A,phi,psi]=apt_load_dataset(dataRoot,char(name));
  di=find(strcmp(c.DatasetNames,char(name)),1);assert(~isempty(di));
  for policy=unique(U.CoveragePolicy(U.Dataset==name),'stable')'
   fprintf('Computing TOTAL identified loss: %s / %s\n',name,policy);
   if isfield(R,'ScopeFits') && isfield(R.ScopeFits,char(name)) && isfield(R.ScopeFits.(name),char(policy))
    fit=R.ScopeFits.(name).(policy);
   else
    F=load(fullfile(snapshotRoot,char(name),char(policy),'scope_training.mat'),'fit');fit=F.fit;
   end
   trials=unique(U.Trial(U.Dataset==name & U.CoveragePolicy==policy));parts=cell(numel(trials),1);indices=cell(size(parts));input=cell(size(parts));
   for j=1:numel(trials)
    indices{j}=find(U.Dataset==name & U.CoveragePolicy==policy & U.Trial==trials(j));input{j}=U(indices{j},:);
   end
   base=c.Seed+di*1000000+4*100000+80000;
   parfor (j=1:numel(trials),workers)
    file=fullfile(snapshotRoot,char(name),char(policy),sprintf('exp4_trial%02d.mat',trials(j)));
    parts{j}=recoverTrial(input{j},file,A,phi,psi,fit,base);
   end
   for j=1:numel(trials),U(indices{j},:)=parts{j};end
   % Recovery checkpoint: useful if a long export is interrupted.
   save(fullfile(out,'RecoveryCheckpoint.mat'),'U','-v7.3');
  end
 end
 R.ExpectedLossTrials=U;R.IdentifiedRiskLossDefinition='mean(y_i * p_i * phi_i)';
end
R=apt_expected_loss(R,dataRoot,snapshotRoot);U=R.ExpectedLossTrials;
Summary=table;Pairs=table;
for policy=string(c.CoveragePolicies)
 V=U(U.CoveragePolicy==policy,:);if isempty(V),continue;end
 Q=V(:,{'Dataset','Rate','Theta','Trial','Method','Status','NodeCount','TotalLoss'});
 Q.Properties.VariableNames{'NodeCount'}='N';Q.Properties.VariableNames{'TotalLoss'}='MSE';
 [B,P]=apt_mse_comparison(Q,c.ScopeDatasets,c.ComparisonRate,c.Theta);
 B.Properties.VariableNames{'MSE'}='MeanTotalIdentifiedLoss';
 B.CoveragePolicy=repmat(policy,height(B),1);P.CoveragePolicy=repmat(policy,height(P),1);
 Summary=[Summary;B];Pairs=[Pairs;P]; %#ok<AGROW>
end
keys={'CoveragePolicy','Dataset','Rate','Theta'};Wide=unique(Summary(:,keys),'rows','stable');
order=["BAGPF","IDSOnly","RWR","LGC","SBI"];
for method=order
 label=char(method);if method=="BAGPF",label='BAG';end
 Wide.(label)=nan(height(Wide),1);
 for j=1:height(Wide)
  at=Summary.Dataset==Wide.Dataset(j) & Summary.CoveragePolicy==Wide.CoveragePolicy(j) & Summary.Method==method;
  if any(at),Wide.(label)(j)=Summary.MeanTotalIdentifiedLoss(at);end
 end
end
Wide.ValidTrials=zeros(height(Wide),1);
for j=1:height(Wide)
 at=Summary.Dataset==Wide.Dataset(j) & Summary.CoveragePolicy==Wide.CoveragePolicy(j);
 Wide.ValidTrials(j)=min(Summary.PairedTrials(at));
end
writetable(Summary,fullfile(out,'TotalIdentifiedLossSummary.csv'));
writetable(Wide,fullfile(out,'TotalIdentifiedLossNetworkRows.csv'));
writetable(Pairs,fullfile(out,'TotalIdentifiedLossPairs.csv'));
writetable(U,fullfile(out,'TotalIdentifiedLossTrials.csv'));
Wide=transpose_APT_loss_tables(out);
R.TotalIdentifiedLossSummary=Summary;R.TotalIdentifiedLossComparison=Wide;
R.TotalIdentifiedLossPairs=Pairs;R.Configuration.OutputRoot=out;
save(fullfile(out,'Results.mat'),'R','-v7.3');
fprintf('Tables only (no figures): %s\n',out);
end

function V=recoverTrial(V,file,A,phi,psi,fit,base)
assert(isfile(file),'APT:MissingSnapshot','Missing %s: total identified risk cannot be reconstructed from MSE alone.',file);
D=load(file,'snapshots','S');y=double(D.S.TrueMask(:));n=numel(phi);assert(numel(y)==n);
for ti=1:numel(D.snapshots)
 snap=D.snapshots{ti};O=snap.Observation;
 idx=find(abs(V.Rate-O.Rate)<1e-9 & abs(V.Theta-O.Theta)<1e-9);
 alarm=false(n,1);alarm(O.ObservedNodes)=true;
 for j=idx'
  method=V.Method(j);status="OK";
  if method=="SBI",p=snap.Posterior.P;status=snap.Posterior.Status;
  elseif method=="IDSOnly",p=double(alarm);
  else
   Q=apt_scope_baseline(method,A,psi,alarm,O.NodeDetectionProbability,fit.Baselines.(method),base+100*V.Trial(j)+ti);
   p=Q.P;status=Q.Status;
  end
  V.NodeCount(j)=n;
  if V.Status(j)=="OK" && status=="OK"
   assert(numel(p)==n && all(isfinite(p)) && all(p>=0 & p<=1));
   V.TotalLoss(j)=sum(y.*p(:).*phi(:));V.MeanLoss(j)=V.TotalLoss(j)/n;
  elseif status~="OK",V.Status(j)=status;
  end
 end
end
end
