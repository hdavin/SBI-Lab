function result=apt_sensitive_trial(E,fit,context,c,name,conditions,q,seed)
% 实验1、3：五方法在同一攻击与IDS快照上比较；真值仅用于评分。
% 实验2由apt_sensitive_nested_risk_sweep调度，不能走旧的独立攻击路径。
% 实验3(b)必须关闭攻击缓存，按修改后的真实拓扑重新生成攻击。
% 实验4：跳过概率模型，仅由报警位置和完整网络计算结构性必要隐藏核心。
assert(~any(string(conditions.Experiment)=="risk_loss_fraction"), ...
 'APT:NestedRiskDispatch','Run experiment 2 through sensitive_analysis and its nested-risk sweep.');
if all(string(conditions.Experiment)=="hidden_core_sweeps")
 result=coreSweepTrial(E,context,c,name,conditions,q,seed);
 return;
end
rows={};attacks=struct;observations=struct;
methods=["IDSOnly","RWR","LGC","BAG","SBI"];
for ci=1:height(conditions)
 setting=table2struct(conditions(ci,:));r=emptyRow(setting,name,q,E.N,c);
 r.NetworkEdges=nnz(E.A)/2;r.MeanDegree=2*r.NetworkEdges/E.N;
 tag=sprintf('N%d_K%d_fraction%.12g',E.N,setting.K,setting.Fraction);
 attackKey=sprintf('n%d_k%d_f%d',E.N,setting.K,round(setting.Fraction*1e9));
 if ~isfield(attacks,attackKey)
  F=E;F.Sim.nodesPerCampaign=max(1,round(setting.Fraction*E.N));
  try
   attackSeed=apt_sensitive_seed(seed,sprintf('attack_%s_q%d',tag,q));
   attacks.(attackKey)=testAttack(F,setting.K,attackSeed,c,name,attackKey,q);
  catch err
   if ~ismember(string(err.identifier),["APT:Sources","APT:Growth"]),rethrow(err);end
   r.Status="SimulationFailed";r.ErrorIdentifier=string(err.identifier);
   r.ErrorMessage=string(err.message);appendFailed(r);continue;
  end
 end
 S=attacks.(attackKey);
 policy=char(string(setting.CoveragePolicy));
 assert(isfield(context.Orders,policy),'Missing coverage ranking for %s.',policy);
 observationKey=[attackKey '_' policy];
 if ~isfield(observations,observationKey)
  coverageSeed=apt_sensitive_seed(seed,sprintf('coverage_q%d',q));
  observations.(observationKey)=apt_observe_coverage(S,setting.Rate,setting.Theta, ...
   coverageSeed,context.Orders.(policy));
 end
 O=observations.(observationKey);
 if setting.FalseAlarmRate>0
  stream=RandStream('mt19937ar','Seed',apt_sensitive_seed(seed,sprintf('false_alarm_q%d',q)));
  falseAlarms=~S.TrueMask & O.CoveredMask & rand(stream,E.N,1)<setting.FalseAlarmRate;
  O.ObservedNodes=unique([O.ObservedNodes;find(falseAlarms)]);
 end
 alarm=false(E.N,1);alarm(O.ObservedNodes)=true;
 r.AlarmCount=sum(alarm);r.TrueAlarmCount=sum(alarm&S.TrueMask);
 r.FalseAlarmCount=sum(alarm&~S.TrueMask);r.CompromisedCount=sum(S.TrueMask);
 r.CoveredCount=sum(O.CoveredMask);r.UnreportedCount=sum(~alarm);
 r.HiddenCompromisedCount=sum(~alarm&S.TrueMask);r.ActualRate=mean(O.CoveredMask);
 r.AlarmPrecision=apt_metrics('ratio',r.TrueAlarmCount,r.AlarmCount);
 r.EstimatedK=double(any(alarm));r.KAccuracy=double(r.EstimatedK==setting.K);
 if ~any(alarm)
  r.Status="NoObservedActivity";appendFailed(r);continue;
 end
 par=fit.Parameters;r.Beta=par.Beta;r.Lambda=par.Lambda;r.AssumedTheta=setting.Theta;
 knownFP=string(setting.Experiment)=="false_alarms"&&c.KnownFalseAlarmModel;
 opt=c.Posterior;observationOptions=struct;
 if knownFP
  opt=c.KnownFPPosterior;
  observationOptions=struct('FalseAlarmProbability',setting.FalseAlarmRate, ...
      'CoveredMask',O.CoveredMask);
  opt.FalseAlarmProbability=setting.FalseAlarmRate;opt.CoveredMask=O.CoveredMask;
  r.AssumedFalseAlarmRate=setting.FalseAlarmRate;
  r.ObservationModel="Known false-alarm probability";
 else
  r.AssumedFalseAlarmRate=0;r.ObservationModel="Hard alarms (legacy)";
 end
 r.BurnIn=opt.BurnIn;
 opt.Seed=apt_sensitive_seed(seed,sprintf('posterior_%s_q%d',tag,q));
 opt.UseDetection=true;opt.UseTree=true;
 timer=tic;
 try
  labels=ones(numel(O.ObservedNodes),1);
  post=apt_scope_posterior(E.ScopeGraph,E.Utility,O.ObservedNodes,labels, ...
   O.NodeDetectionProbability,par,opt);
  r.Seconds=toc(timer);r.PosteriorSeconds=post.Seconds;
  r.Status=string(post.Status);r.InferenceMethod=post.Method;
  r.RetainedSamples=post.Samples;r.Rhat=post.RhatSize;
  r.ESS=post.ESSSize;r.Acceptance=post.Acceptance;
  for diagnostic={'MaxChainDifference','BlockAcceptance','SwapAcceptance','CollapsedLeafCount'}
   if isfield(post,diagnostic{1}),r.(diagnostic{1})=post.(diagnostic{1});end
  end
  if post.Method=="mcmc",r.ConvergenceWarning=double(post.ConvergenceWarning);end
  r.Valid=r.Status=="OK"&&any(~alarm)&&validProbability(post.P,E.N);
  if r.Status=="OK"&&~r.Valid,r.Status="InvalidPosteriorProbability";end
  if r.Valid,r=score(r,post.P,S,E.phi,alarm,O.CoveredMask,fit.Threshold);end
 catch err
  r.Seconds=toc(timer);r.Status="InferenceFailed";
  r.ErrorIdentifier=string(err.identifier);r.ErrorMessage=string(err.message);
  r.Valid=false;
 end
 methodRows=cell(numel(methods),1);methodRows{end}=r;
 for mi=1:numel(methods)-1
  method=methods(mi);b=clearMethod(r,method);timer=tic;
  try
   if method=="IDSOnly"
    p=double(alarm);status="OK";ess=nan;
    b.ObservationModel="Direct IDS alarms";
   else
    internal=char(method);if method=="BAG",internal='BAGPF';end
    Q=apt_scope_baseline(internal,E.A,E.psi,alarm, ...
     O.NodeDetectionProbability,fit.Baselines.(internal), ...
     apt_sensitive_seed(seed,sprintf('%s_%s_q%d',internal,tag,q)),observationOptions);
    p=Q.P;status=string(Q.Status);ess=Q.ESS;
   end
   b.Seconds=toc(timer);b.PosteriorSeconds=b.Seconds;
   b.Status=status;b.ESS=ess;b.InferenceMethod=method;
   b.Valid=status=="OK"&&any(~alarm)&&validProbability(p,E.N);
   if status=="OK"&&~b.Valid,b.Status="InvalidPosteriorProbability";end
   if b.Valid,b=score(b,p,S,E.phi,alarm,O.CoveredMask,fit.Threshold);end
  catch err
   b.Seconds=toc(timer);b.Status="InferenceFailed";
   b.ErrorIdentifier=string(err.identifier);b.ErrorMessage=string(err.message);
   b.Valid=false;
  end
  methodRows{mi}=b;
 end
 common=all(cellfun(@(x)x.Valid,methodRows));
 for mi=1:numel(methods)
  methodRows{mi}.CommonValid=common;
  rows{end+1}=methodRows{mi}; %#ok<AGROW>
 end
end
result=struct('Rows',struct2table(vertcat(rows{:})));
 function appendFailed(row)
  for j=1:numel(methods)
   b=clearMethod(row,methods(j));b.CommonValid=false;
   b.Status=row.Status;b.ErrorIdentifier=row.ErrorIdentifier;
   b.ErrorMessage=row.ErrorMessage;
   rows{end+1}=b; %#ok<AGROW>
  end
 end
end

function result=coreSweepTrial(E,context,c,name,conditions,q,seed)
% 实验4每个网络×参数点×q返回一条记录，最终对CoreCount取100次均值。
% (a) fraction=.02:.02:.40，固定rate=.7/theta=.9；
% (b) rate=.10:.05:1，固定fraction=.2/theta=.9；
% (c) theta=.60:.02:.96，固定fraction=.2/rate=.7。
% 相同q和受损比例复用攻击样本；覆盖节点排列及各设备检测随机数也共用，
% 因而(b,c)的横向比较是配对的。结构核心计算只使用图和报警集合；
% 真实受损状态仅用于CorePrecision审计，不参与推断。
rows=cell(height(conditions),1);attacks=struct;failures=struct;
coverageSeed=apt_sensitive_seed(seed,sprintf('coverage_q%d',q));
for ci=1:height(conditions)
 setting=table2struct(conditions(ci,:));r=emptyRow(setting,name,q,E.N,c);
 r.NetworkEdges=nnz(E.A)/2;r.MeanDegree=2*r.NetworkEdges/E.N;
 tag=sprintf('N%d_K%d_fraction%.12g',E.N,setting.K,setting.Fraction);
 attackKey=sprintf('n%d_k%d_f%d',E.N,setting.K,round(setting.Fraction*1e9));
 if ~isfield(attacks,attackKey)&&~isfield(failures,attackKey)
  F=E;F.Sim.nodesPerCampaign=max(1,round(setting.Fraction*E.N));
  try
   attackSeed=apt_sensitive_seed(seed,sprintf('attack_%s_q%d',tag,q));
   attacks.(attackKey)=testAttack(F,setting.K,attackSeed,c,name,attackKey,q);
  catch err
   if ~ismember(string(err.identifier),["APT:Sources","APT:Growth"]),rethrow(err);end
   failures.(attackKey)=struct('Identifier',string(err.identifier), ...
    'Message',string(err.message));
  end
 end
 if isfield(failures,attackKey)
  r.Status="SimulationFailed";r.ErrorIdentifier=failures.(attackKey).Identifier;
  r.ErrorMessage=failures.(attackKey).Message;rows{ci}=r;continue;
 end
 S=attacks.(attackKey);
 O=apt_observe_coverage(S,setting.Rate,setting.Theta,coverageSeed,[]);
 alarm=O.ObservedNodes(:);r.CompromisedCount=sum(S.TrueMask);
 r.CoveredCount=sum(O.CoveredMask);r.ActualRate=mean(O.CoveredMask);
 r.AlarmCount=numel(alarm);r.TrueAlarmCount=numel(alarm);
 r.FalseAlarmCount=0;r.UnreportedCount=E.N-numel(alarm);
 r.HiddenCompromisedCount=sum(S.TrueMask)-numel(alarm);
 if ~isempty(alarm),r.AlarmPrecision=1;end
 r.EstimatedK=double(~isempty(alarm));
 r.KAccuracy=double(r.EstimatedK==1);
 timer=tic;
 try
  if isempty(alarm)
   coreMask=false(E.N,1);
  else
   C=apt_core('infer',context.CoreGraph,alarm,ones(numel(alarm),1));
   coreMask=C.HiddenCoreMask;
  end
  r.Seconds=toc(timer);r.CoreCount=sum(coreMask);
  r.CorePrecision=apt_metrics('ratio',sum(coreMask&S.TrueMask),r.CoreCount);
  r.Status="OK";r.Valid=true;r.CommonValid=true;
  r.InferenceMethod="structural_core";
 catch err
  r.Seconds=toc(timer);r.Status="CoreInferenceFailed";
  r.ErrorIdentifier=string(err.identifier);r.ErrorMessage=string(err.message);
 end
 rows{ci}=r;
end
result=struct('Rows',struct2table(vertcat(rows{:})));
end

function r=emptyRow(setting,name,q,n,c)
r=setting;r.Dataset=string(name);r.Trial=q;r.NodeCount=n;
r.Status="NotRun";r.Valid=false;r.CommonValid=false;
r.ObservationModel="NotRun";
r.ErrorIdentifier="";r.ErrorMessage="";r.InferenceMethod="none";
r.BurnIn=c.Posterior.BurnIn;
fields={'MSE','AP','ECE','Recall','Precision','F1','MSEAll','MSEUncovered', ...
 'MSECoveredNonAlarm','TotalIdentifiedRiskLoss','HiddenIdentifiedRiskLoss', ...
 'CoreCount','CorePrecision','CoreJaccard','KAccuracy','ARI','NMI','PairwiseF1', ...
 'Seconds','PosteriorSeconds','Rhat','ESS','Acceptance', ...
 'AlarmPrecision','ConvergenceWarning','Beta','Lambda','AssumedTheta', ...
 'EstimatedK','ActualRate','AlarmCount','TrueAlarmCount','FalseAlarmCount', ...
 'CompromisedCount','CoveredCount','UnreportedCount','HiddenCompromisedCount', ...
 'RetainedSamples','AssumedFalseAlarmRate','MaxChainDifference','BlockAcceptance', ...
 'SwapAcceptance','CollapsedLeafCount','MSEUnreportedCompromised','MSEUnreportedBenign', ...
 'MSEUncoveredCompromised','MSEUncoveredBenign','MSEAlarm', ...
 'MeanFalseAlarmProbability'};
for f=fields,r.(f{1})=nan;end
end

function b=clearMethod(r,method)
b=r;b.Variant=string(method);b.Status="NotRun";b.Valid=false;
for f={'MSE','AP','ECE','Recall','Precision','F1','MSEAll','MSEUncovered', ...
 'MSECoveredNonAlarm','TotalIdentifiedRiskLoss','HiddenIdentifiedRiskLoss', ...
 'CoreCount','CorePrecision','CoreJaccard','KAccuracy','ARI','NMI', ...
 'PairwiseF1','EstimatedK','Seconds','PosteriorSeconds','Rhat','ESS', ...
 'Acceptance','ConvergenceWarning','RetainedSamples','Beta','Lambda', ...
 'MaxChainDifference','BlockAcceptance','SwapAcceptance','CollapsedLeafCount', ...
 'MSEUnreportedCompromised','MSEUnreportedBenign','MSEUncoveredCompromised', ...
 'MSEUncoveredBenign','MSEAlarm','MeanFalseAlarmProbability'}
 b.(f{1})=nan;
end
b.ErrorIdentifier="";b.ErrorMessage="";
end

function ok=validProbability(p,n)
ok=numel(p)==n&&all(isfinite(p(:)))&&all(p(:)>=-1e-10&p(:)<=1+1e-10);
end

function r=score(r,p,S,phi,alarm,covered,threshold)
p=min(1,max(0,p(:)));y=S.TrueMask(:);unreported=~alarm;
M=apt_metrics('risk',y(unreported),p(unreported),threshold);
for f={'MSE','AP','ECE','Recall','Precision','F1'},r.(f{1})=M.(f{1});end
r.MSEAll=mean((p-double(y)).^2);
r.MSEUncovered=maskedMSE(p,y,~covered);
r.MSECoveredNonAlarm=maskedMSE(p,y,covered&unreported);
r.MSEUnreportedCompromised=maskedMSE(p,y,unreported&y);
r.MSEUnreportedBenign=maskedMSE(p,y,unreported&~y);
r.MSEUncoveredCompromised=maskedMSE(p,y,~covered&y);
r.MSEUncoveredBenign=maskedMSE(p,y,~covered&~y);
r.MSEAlarm=maskedMSE(p,y,alarm);
if any(alarm&~y),r.MeanFalseAlarmProbability=mean(p(alarm&~y));end
r.TotalIdentifiedRiskLoss=sum(double(y).*p.*phi);
r.HiddenIdentifiedRiskLoss=sum(double(y(unreported)).*p(unreported).*phi(unreported));
end
function x=maskedMSE(p,y,mask)
x=nan;if any(mask),x=mean((p(mask)-double(y(mask))).^2);end
end

function S=testAttack(E,K,seed,c,dataset,key,q)
useCache=c.CacheTestAttacks&&~isempty(c.OutputRoot);
if useCache
 folder=fullfile(c.OutputRoot,dataset,'TestAttacks');
 if ~isfolder(folder),mkdir(folder);end
 file=fullfile(folder,sprintf('%s_trial%04d.mat',key,q));
 if isfile(file)
  saved=load(file,'S');S=saved.S;
  assert(S.Seed==seed&&S.TrueK==K&&numel(S.TrueMask)==E.N&& ...
   sum(S.TrueMask)==K*E.Sim.nodesPerCampaign, ...
   'APT:SensitivityAttackCache','Cached attack differs from this condition.');
  return;
 end
end
S=apt_community('simulate',E,K,seed);
if useCache
 temporary=[file '.tmp.mat'];save(temporary,'S','-v7');movefile(temporary,file,'f');
end
end
