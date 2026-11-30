function R=report_APT_revised(R)
% Retained main experiments 3/4; experiment 4 comparisons use all-device MSE.
R=apt_mse_schema(R);R=apt_sbi_methods(R);c=R.Configuration;out=c.OutputRoot;
if isfield(R,'Exp4Trials')&&~isempty(R.Exp4Trials)&& ...
   ~ismember('CoveragePolicy',R.Exp4Trials.Properties.VariableNames)
 R.Exp4Trials.CoveragePolicy=repmat("Uniform",height(R.Exp4Trials),1);
end
for ex=[3 4]
 field=sprintf('Exp%dTrials',ex);
 if ~isfield(R,field),R.(field)=table;end
 T=R.(field);if isempty(T),continue;end
 if ex==4
  assert(all(ismember({'MSEAll','NodeCount'},T.Properties.VariableNames)), ...
   'APT:AllDeviceMSEResults','Experiment 4 requires saved MSEAll and NodeCount.');
 end
 if ex==4,T=T(T.CoveragePolicy=="Uniform",:);end % 其他策略只用于风险损失表
 if isempty(T),continue;end
 keys={'Dataset','Rate','Theta'};
 switch ex
  case 3,keys={'Dataset','Rate','Theta','Errors'};metrics={'Jaccard','ReferenceCount','CorruptedCount','BothEmpty'};
  case 4,keys={'Dataset','CoveragePolicy','Rate','Theta','Method'};metrics={'MSE','MSEAll','ECE','AP','ConvergenceWarning'};
 end
 [g,S]=findgroups(T(:,keys));
 for m=1:numel(metrics)
  f=metrics{m};S.(f)=nan(height(S),1);S.([f 'ValidTrials'])=zeros(height(S),1);S.([f 'SD'])=nan(height(S),1);
  for j=1:height(S)
   mask=g==j;if ex==3,mask=mask&T.Valid;end
   if ex==4,mask=mask&T.Status=="OK";end
   x=double(T.(f)(mask));x=x(isfinite(x));
   S.([f 'ValidTrials'])(j)=numel(x);
   if ~isempty(x),S.(f)(j)=mean(x);end
   if numel(x)>1,S.([f 'SD'])(j)=std(x);end
  end
 end
 if ex==4
  % Legacy hidden-device diagnostics are retained in their original columns.
  S.PooledMSE=nan(height(S),1);S.PairedIDSOnlyMSE=nan(height(S),1);S.MSESkill=nan(height(S),1);
  S.PooledMSEAll=nan(height(S),1);S.PairedIDSOnlyMSEAll=nan(height(S),1);
  S.MSEAllSkill=nan(height(S),1);
  for j=1:height(S)
   mask=g==j&T.Status=="OK"&isfinite(T.MSE);x=T(mask,:);
   if ~isempty(x)
    S.PooledMSE(j)=sum(x.N.*x.MSE)/sum(x.N);
    % IDS-only scores on EXACTLY the successful snapshots used by this method.
    S.PairedIDSOnlyMSE(j)=sum(x.Positives)/sum(x.N);
    if S.PairedIDSOnlyMSE(j)>0,S.MSESkill(j)=1-S.PooledMSE(j)/S.PairedIDSOnlyMSE(j);end
   end
   mask=g==j&T.Status=="OK"&isfinite(T.MSEAll)&isfinite(T.NodeCount)&T.NodeCount>0;
   x=T(mask,:);
   if ~isempty(x)
    S.PooledMSEAll(j)=sum(x.NodeCount.*x.MSEAll)/sum(x.NodeCount);
    S.PairedIDSOnlyMSEAll(j)=sum(x.Positives)/sum(x.NodeCount);
    if S.PairedIDSOnlyMSEAll(j)>0
     S.MSEAllSkill(j)=1-S.PooledMSEAll(j)/S.PairedIDSOnlyMSEAll(j);
    end
   end
  end
 end
 R.(sprintf('Exp%dSummary',ex))=S;
 writetable(T,fullfile(out,[field '.csv']));writetable(S,fullfile(out,sprintf('Exp%dSummary.csv',ex)));
 fprintf('\nEXPERIMENT %d SUMMARY\n',ex);disp(S);

end
if isfield(R,'ReliabilityBins')&&~isempty(R.ReliabilityBins)
 B=R.ReliabilityBins;writetable(B,fullfile(out,'ReliabilityBins.csv'));
 [g,S]=findgroups(B(:,{'Dataset','CoveragePolicy','Rate','Theta','Method','Bin'}));
 S.Count=splitapply(@sum,B.Count,g);S.MeanProbability=splitapply(@sum,B.SumProbability,g)./S.Count;
 S.EmpiricalFrequency=splitapply(@sum,B.SumTruth,g)./S.Count;
 R.ReliabilitySummary=S;writetable(S,fullfile(out,'ReliabilitySummary.csv'));
end
if isfield(R,'Exp4Trials')&&~isempty(R.Exp4Trials)
 R.MSEComparison=table;R.MSEComparisonPairs=table;
 policy="Uniform";T=R.Exp4Trials(R.Exp4Trials.CoveragePolicy==policy,:);
 if ~isempty(T)
  [B,P]=apt_mse_comparison(T,c.ScopeDatasets,c.ComparisonRate,c.Theta,'MSEAll');
  B.CoveragePolicy=repmat(policy,height(B),1);P.CoveragePolicy=repmat(policy,height(P),1);
  R.MSEComparison=B;R.MSEComparisonPairs=P;
 end
 R.MSEComparisonMetric="MSEAll";
 writetable(R.MSEComparison,fullfile(out,'MSEAllComparison.csv'));
 writetable(R.MSEComparisonPairs,fullfile(out,'MSEAllComparisonPairs.csv'));
 disp(R.MSEComparison);
end
if c.Plot,plot_APT_IEEE(R,out);end
save(fullfile(out,'Results.mat'),'R','-v7.3');fprintf('\nOutputs: %s\n',out);
end
