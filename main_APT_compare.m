function R=main_APT_compare(dataRoot,user)
% MAIN_APT 保留主体实验1、4，沿用原编号与随机种子。
% 实验1 (Fig4)：六网络，K=3、总受损比例15%、覆盖率0.7、theta=0.9；
%   固定攻击/报警并扰动2--10个社区标签，以核心Jaccard相似度评估稳定性。
% 实验2 (Fig5和风险损失表)：六网络，K=1、受损比例5%、覆盖率0.7、
%   theta=0.9；在相同测试快照上比较五方法的全设备MSE。Fig5使用
%   均匀IDS部署，四种部署策略均报告有效识别风险损失 sum_i y_i p_i phi_i。
% 每设置默认100次独立测试；原始MSE仍保存未报警设备指标，MSEAll为全设备。
% 训练/验证攻击独立于测试攻击；参数与运行开关见apt_config.m。
% 每次调用新建结果目录，不加载旧的Results.mat。
if nargin<1||isempty(dataRoot),dataRoot=fileparts(mfilename('fullpath'));end
if nargin<2,user=struct;end
% 默认值集中于apt_config.m，直接调用和运行脚本使用同一组参数。
c=apt_config(user);
workers=apt_start_parallel(c);
if isempty(c.OutputRoot),c.OutputRoot=fullfile(dataRoot,['Coverage_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);end
if ~isfolder(c.OutputRoot),mkdir(c.OutputRoot);end
diary(fullfile(c.OutputRoot,'console.txt')); cleanup=onCleanup(@()diary('off')); %#ok<NASGU>
R=struct('SchemaVersion','main-experiments-3-4-all-devices-v4','Configuration',c,'Exp3Trials',table,'Exp4Trials',table,'ReliabilityBins',table,'BestParameters',table);
R.ScopeFits=struct;
for di=1:numel(c.DatasetNames)
 name=c.DatasetNames{di};
 active=c.Experiments;
 if ~ismember(name,c.ScopeDatasets),active(active==4)=[];end
 if isempty(active),continue;end
 fprintf('\nPreparing %s\n',name);
 [A,phi,psi]=apt_load_dataset(dataRoot,name);
 E=apt_community('prepare',A,phi,psi,c);T=apt_core('prepare',A);
 if ismember(4,c.Experiments) && ismember(name,c.ScopeDatasets),E.ScopeGraph=apt_scope_graph(A);end
 folder=fullfile(c.OutputRoot,name);if ~isfolder(folder),mkdir(folder);end
 for ex=active
  policies={'Uniform'};if ex==4,policies=c.CoveragePolicies;end
  for policyIndex=1:numel(policies)
  policy=policies{policyIndex};c.CoveragePolicy=policy;
  F=E;frac=c.(sprintf('Fraction%d',ex));F.Sim.nodesPerCampaign=max(1,round(frac*E.N));
  K=1;if ex==3,K=3;end
  % Experiment 3 fraction is TOTAL across the three activities.
  if ex==3,F.Sim.nodesPerCampaign=max(1,round(frac*E.N/K));end
  assert(K*F.Sim.nodesPerCampaign<=E.N,'Requested attack size exceeds network size.');
  seed=c.Seed+di*1000000+ex*100000;
  thetas=c.Theta;
  if ex==3,rates=c.RobustRate;else,rates=c.ComparisonRate;end
  % 保留原实验1、2的条件顺序与随机种子。
  conditionRates=rates;conditionThetas=thetas;conditions=1;
  folder=fullfile(c.OutputRoot,name);
  if ex==4
   fprintf('  Coverage policy: %s\n',policy);
   rates=c.ComparisonRate;thetas=c.Theta;
   conditionRates=rates;conditionThetas=thetas;conditions=1;
   folder=fullfile(c.OutputRoot,name,policy);if ~isfolder(folder),mkdir(folder);end
  end
  fit=[];
  if ex==4
   F.CoverageOrder=apt_coverage_order(F,policy);
   if ~isempty(F.CoverageOrder)
    Node=F.CoverageOrder(:);Rank=(1:F.N)';Covered=Rank<=round(c.ComparisonRate*F.N);
    writetable(table(Node,Rank,Covered),fullfile(folder,'CoverageRanking.csv'));
   end
   % Independent simulated attacks for fitting; test truth is never used here.
   training=prepareCases(generate(F,1,c.Exp4TrainingTrials,seed+10000,workers),c,seed+20000,F);
   validation=prepareCases(generate(F,1,c.ValidationTrials,seed+30000,workers),c,seed+40000,F);
   fit=fitScopeModel(F,training,validation,c,name,seed+50000,workers);
   fit.Baselines=apt_fit_scope_baselines(F,training,c,seed+60000);
   R.ScopeFits.(name).(policy)=fit;
   for baselineName={'BAGPF'}
    writetable(fit.Baselines.(baselineName{1}).Candidates,fullfile(folder,[baselineName{1} '_TrainingCandidates.csv']));
   end
   save(fullfile(folder,'scope_training.mat'),'fit','training','validation','-v7.3');
   % 每个网络和覆盖策略在ComparisonRate下独立选择beta/lambda；正式测试真值不参与选择。
   selected=table(string(name),string(policy),fit.Parameters.Beta,fit.Parameters.Lambda, ...
    fit.BestTrainingMSE,fit.ValidTrainingTrials,fit.SelectedGridIndex,fit.Threshold, ...
    fit.TrainingRate,fit.TrainingTrials,fit.ValidationTrials, ...
    fit.GridBoundary.BetaLower,fit.GridBoundary.BetaUpper, ...
    fit.GridBoundary.LambdaLower,fit.GridBoundary.LambdaUpper,fit.GridBoundary.Any, ...
    'VariableNames',{'Dataset','CoveragePolicy','Beta','Lambda','TrainingMSE','ValidTrainingTrials', ...
    'SelectedGridIndex','Threshold','TrainingRate','TrainingTrials','ValidationTrials', ...
    'BetaAtLowerBound','BetaAtUpperBound','LambdaAtLowerBound','LambdaAtUpperBound','AnyGridBoundary'});
   R.BestParameters=[R.BestParameters;selected];
   % 训练完成即写入，尚未完成全部测试时也可查看已训练网络的结果。
   writetable(R.BestParameters,fullfile(c.OutputRoot,'BestParameters.csv'));
   fprintf('  %s selected parameters: beta=%.6g, lambda=%.6g, training MSE=%.8f, threshold=%.2f\n', ...
    name,fit.Parameters.Beta,fit.Parameters.Lambda,fit.BestTrainingMSE,fit.Threshold);
  end
  % 正式测试：同一攻击跨rate/theta共享AlarmUniform及节点随机排列，形成配对比较。
  % 独立攻击并行计算；按原trial顺序汇总，案例选择不受完成顺序影响。
  trialResults=cell(c.Trials,1);
  progress=apt_parallel_progress(sprintf('%s experiment %d',name,ex),c.Trials,workers);
  parfor (trial=1:c.Trials,workers)
   trialResults{trial}=runTrial(F,T,c,name,ex,K,seed, ...
    conditionRates,conditionThetas,fit,trial,folder);
   if ~isempty(progress),send(progress,1);end
  end
  field=sprintf('Exp%dTrials',ex);
  for trial=1:c.Trials
   result=trialResults{trial};R.(field)=[R.(field);result.Rows];
   if ~isempty(result.Bins),R.ReliabilityBins=[R.ReliabilityBins;result.Bins];end
  end
  % Checkpoint after every network/experiment, preserving all trial records.
  save(fullfile(c.OutputRoot,'Results.mat'),'R','-v7.3');
  end % coverage policy
 end
end
R=report_APT_revised(R);
if ~isempty(R.Exp4Trials)
 [R.TotalIdentifiedLossSummary,R.TotalIdentifiedLossComparison]= ...
  export_APT_total_identified_loss(fullfile(c.OutputRoot,'Results.mat'),dataRoot, ...
  fullfile(c.OutputRoot,'Total_loss_tables'),c.OutputRoot);
 save(fullfile(c.OutputRoot,'Results.mat'),'R','-v7.3');
end
end


function result=runTrial(F,T,c,name,ex,K,seed,conditionRates,conditionThetas,fit,trial,folder)
E=F;conditions=numel(conditionRates);
coverageOrder=[];if ex==4,coverageOrder=F.CoverageOrder;end
multiplier=1;if ex==3,multiplier=numel(unique([0 c.ErrorCounts]));elseif ex==4,multiplier=numel(c.ScopeComparisonMethods);end
rows=cell(conditions*multiplier,1);nr=0;
binRows=cell(conditions*10*multiplier*(ex==4),1);nb=0;
   S=apt_community('simulate',F,K,seed+70000+trial);
   % 覆盖选择与真实受损状态无关；同一试验使用固定覆盖随机种子。
   snapshots=cell(conditions,1);
   for ti=1:conditions
    rate=conditionRates(ti);theta=conditionThetas(ti);
    O=apt_observe_coverage(S,rate,theta,seed+90000+trial,coverageOrder);
    alarm=false(E.N,1);alarm(O.ObservedNodes)=true;
    row=struct('Dataset',string(name),'K',K,'Rate',rate,'ActualRate',O.ActualRate, ...
     'CoveredCount',O.CoveredCount,'Theta',theta,'Trial',trial, ...
     'AlarmCount',sum(alarm),'CompromisedCount',sum(S.TrueMask));
    if ex==4,row.CoveragePolicy=string(c.CoveragePolicy);end
    snapshot=struct('Observation',O);
    switch ex
     case 3
      % 实验1：比较无错误真实标签与恰好b个错误标签对应的核心并集。
      % Controlled perturbations of TRUE labels isolate misclassification effects.
      C0=apt_core('infer',T,O.ObservedNodes,O.TrueLabels);details={};
      for b=unique([0 c.ErrorCounts],'stable')
       rng(seed+trial*100+b,'twister');labels=O.TrueLabels;n=numel(labels);
       r=row;r.Errors=b;r.Valid=b<=n;r.ReferenceCount=sum(C0.HiddenCoreMask);
       r.CorruptedCount=nan;r.Intersection=nan;r.Union=nan;r.Jaccard=nan;r.BothEmpty=false;
       if r.Valid
        % Select b distinct alarms and assign each to one of the OTHER two labels.
        % Do not reject samples that empty a community: doing so would bias errors.
        ids=randperm(n,b);labels(ids)=1+mod(labels(ids)-1+randi(K-1,b,1),K);
        assert(sum(labels~=O.TrueLabels)==b);
        C1=apt_core('infer',T,O.ObservedNodes,labels);
        r.CorruptedCount=sum(C1.HiddenCoreMask);
        r.Intersection=sum(C0.HiddenCoreMask&C1.HiddenCoreMask);
        r.Union=sum(C0.HiddenCoreMask|C1.HiddenCoreMask);
        r.BothEmpty=r.Union==0;
        if r.BothEmpty,r.Jaccard=1;else,r.Jaccard=r.Intersection/r.Union;end
        assert(max(abs(C0.StructuralMargin-C1.StructuralMargin))<=b);
       end
       details{end+1}=struct('Errors',b,'Labels',labels,'Valid',r.Valid); %#ok<AGROW>
       nr=nr+1;rows{nr}=r;
      end
      snapshot.ReferenceCore=C0;snapshot.Perturbations=details;
     case 4
      % 实验2：参数已由独立训练确定；测试真值仅用于评分和示例抽样。
      C=apt_core('infer',T,O.ObservedNodes,ones(numel(O.ObservedNodes),1));
      post=apt_scope_posterior(E.ScopeGraph,E.Utility,O.ObservedNodes,ones(numel(O.ObservedNodes),1), ...
       O.NodeDetectionProbability,fit.Parameters,posteriorOptions(c.Posterior,seed+80000+100*trial+ti));
      methods=c.ScopeComparisonMethods;
      for mi=1:numel(methods)
       method=string(methods{mi});baseline=[];
       switch method
        case "SBI",p=post.P;
        case "IDSOnly",p=double(alarm);
        otherwise
         baseline=apt_scope_baseline(method,E.A,E.psi,alarm,O.NodeDetectionProbability,fit.Baselines.(method),seed+80000+100*trial+ti);
         p=baseline.P;
       end
       r=row;r.Method=string(methods{mi});r.Status="OK";
       if method=="SBI",r.Status=post.Status;elseif ~isempty(baseline),r.Status=baseline.Status;end
       % Ground truth is used for evaluation only, after p is inferred.
       r.NodeCount=E.N;r.MeanIdentifiedRiskLoss=nan;r.TotalIdentifiedRiskLoss=nan;
       probabilityValid=numel(p)==E.N&&all(isfinite(p(:)))&&all(p(:)>=-1e-10&p(:)<=1+1e-10);
       if r.Status=="OK"&&~probabilityValid,r.Status="InvalidPosteriorProbability";end
       if r.Status=="OK"
        r.TotalIdentifiedRiskLoss=sum(double(S.TrueMask(:)).*p(:).*E.phi(:));
        r.MeanIdentifiedRiskLoss=r.TotalIdentifiedRiskLoss/E.N;
       end
       r.N=sum(~alarm);r.Positives=sum(S.TrueMask&~alarm);
       r.MSE=nan;r.ECE=nan;r.AP=nan;r.MSEAll=nan;
       if r.Status=="OK",r.MSEAll=mean((p(:)-double(S.TrueMask(:))).^2);end
       r.Rhat=nan;r.ESS=nan;r.ConvergenceWarning=false;
       if method=="SBI",r.Rhat=post.RhatSize;r.ESS=post.ESSSize;r.ConvergenceWarning=post.ConvergenceWarning;elseif method=="BAGPF",r.ESS=baseline.ESS;r.ConvergenceWarning=baseline.ESS<c.BAG.Particles*.05;end
       if r.Status=="OK"&&r.N>0&&strcmp(c.CoveragePolicy,'Uniform')
        M=apt_metrics('risk',S.TrueMask(~alarm),p(~alarm),fit.Threshold);
        r.MSE=M.MSE;r.ECE=M.ECE;r.AP=M.AP;
        for bin=1:10
         br=struct('Dataset',string(name),'CoveragePolicy',string(c.CoveragePolicy),'Rate',rate,'Theta',theta,'Trial',trial,'Method',r.Method, ...
          'Bin',bin,'Count',M.Bins(bin,1),'SumProbability',M.Bins(bin,2),'SumTruth',M.Bins(bin,3));
         nb=nb+1;binRows{nb}=br;
        end
       end
       nr=nr+1;rows{nr}=r;
      end
      snapshot.Posterior=post;snapshot.Core=C;
    end
    snapshots{ti}=snapshot;
   end
   if c.SaveSnapshots,saveTrialSnapshot(fullfile(folder,sprintf('exp%d_trial%02d.mat',ex,trial)),S,snapshots);end

result=struct('Rows',struct2table(vertcat(rows{1:nr})),'Bins',table);
if nb>0,result.Bins=struct2table(vertcat(binRows{1:nb}));end
end

function saveTrialSnapshot(file,S,snapshots)
% Each worker writes a unique file; shared Results.mat is saved by client only.
save(file,'S','snapshots','-v7.3');
end

function S=generate(E,K,n,seed,workers)
S=cell(n,1);
parfor (j=1:n,workers), S{j}=apt_community('simulate',E,K,seed+j); end
end

function cases=prepareCases(attacks,cfg,seed,E)
cases=cell(numel(attacks),1);
for j=1:numel(attacks)
    rate=cfg.ComparisonRate;theta=cfg.Theta;
    S=attacks{j}; O=apt_observe_coverage(S,rate,theta,seed+j,E.CoverageOrder);
    I=struct('EstimatedLabels',ones(numel(O.ObservedNodes),1)); % Known single activity.
    cases{j}=struct('Attack',S,'Observation',O,'Inference',I,'Rate',rate,'Theta',theta);
end
end

function fit=fitScopeModel(E,training,validation,cfg,dataset,seed,workers)
% 实验2参数选择：训练集搜索beta/lambda，验证集选择F1阈值。
% training MSE是训练快照上未报警节点MSE的均值，不是正式测试分数。
grid=apt_training_grid(cfg,dataset);
fprintf('  %s training grid: %d pairs, beta=[%.6g, %.6g], lambda=[%.6g, %.6g]\n', ...
 dataset,size(grid,1),min(grid(:,1)),max(grid(:,1)),min(grid(:,2)),max(grid(:,2))); 
% 参数组合×训练快照展开，避免嵌套parfor，保留原seed+j。
ng=size(grid,1);nt=numel(training);scores=nan(ng*nt,1);warn=false(ng*nt,1);
progress=apt_parallel_progress([dataset ' training'],ng*nt,workers);
parfor (job=1:ng*nt,workers)
 [gi,j]=ind2sub([ng nt],job);par=struct('Beta',grid(gi,1),'Lambda',grid(gi,2));
 C=training{j};O=C.Observation;
 post=apt_scope_posterior(E.ScopeGraph,E.Utility,O.ObservedNodes,C.Inference.EstimatedLabels, ...
  O.NodeDetectionProbability,par,posteriorOptions(cfg.Posterior,seed+j));
 unseen=true(E.N,1);unseen(O.ObservedNodes)=false;
 if post.Status=="OK",scores(job)=mean((post.P(unseen)-C.Attack.TrueMask(unseen)).^2);end
 warn(job)=post.ConvergenceWarning;
 if ~isempty(progress),send(progress,1);end
end
score=reshape(scores,ng,nt);warnings=reshape(warn,ng,nt);
for gi=1:ng
 fprintf('  SBI candidate %d/%d: beta=%.6g, lambda=%.6g, training MSE=%.8f, valid=%d/%d\n', ...
  gi,ng,grid(gi,1),grid(gi,2),mean(score(gi,:),'omitnan'),sum(isfinite(score(gi,:))),nt);
end
objective=mean(score,2,'omitnan'); objective(~isfinite(objective))=inf;
[best,index]=min(objective); assert(isfinite(best),'No usable training snapshots for scope fitting.');
par=struct('Beta',grid(index,1),'Lambda',grid(index,2));
boundary=struct('BetaLower',par.Beta==min(grid(:,1)), ...
    'BetaUpper',par.Beta==max(grid(:,1)), ...
    'LambdaLower',par.Lambda==min(grid(:,2)), ...
    'LambdaUpper',par.Lambda==max(grid(:,2)));
boundary.Any=boundary.BetaLower||boundary.BetaUpper||boundary.LambdaLower||boundary.LambdaUpper;
fprintf('  Best grid candidate %d/%d: beta=%.6g, lambda=%.6g, training MSE=%.8f\n', ...
    index,size(grid,1),par.Beta,par.Lambda,best);
if boundary.Any
 fprintf('  Grid boundary reached: beta lower=%d upper=%d; lambda lower=%d upper=%d. Consider expanding this network''s grid.\n', ...
  boundary.BetaLower,boundary.BetaUpper,boundary.LambdaLower,boundary.LambdaUpper);
end
% 验证快照分别计算，最后按原顺序汇总整数TP/FP/FN。
nv=numel(validation);parts=cell(nv,1);ok=false(nv,1);
progress=apt_parallel_progress([dataset ' validation'],nv,workers);
parfor (j=1:nv,workers)
 C=validation{j};O=C.Observation;localCounts=zeros(numel(cfg.ThresholdGrid),3);
 post=apt_scope_posterior(E.ScopeGraph,E.Utility,O.ObservedNodes,C.Inference.EstimatedLabels, ...
  O.NodeDetectionProbability,par,posteriorOptions(cfg.Posterior,seed+1000+j));
 if post.Status=="OK"
  ok(j)=true;unseen=true(E.N,1);unseen(O.ObservedNodes)=false;
  for qi=1:numel(cfg.ThresholdGrid)
   M=apt_metrics('binary',C.Attack.TrueMask(unseen),post.P(unseen)>=cfg.ThresholdGrid(qi));
   localCounts(qi,:)=[M.TP M.FP M.FN];
  end
 end
 parts{j}=localCounts;
 if ~isempty(progress),send(progress,1);end
end
counts=zeros(numel(cfg.ThresholdGrid),3);valid=sum(ok);
for j=1:nv,counts=counts+parts{j};end
values=2*counts(:,1)./(2*counts(:,1)+counts(:,2)+counts(:,3));
values(~isfinite(values))=-inf;
assert(any(isfinite(values)),'No hidden positive validation samples for threshold selection.');
[~,qi]=max(values);
fit=struct('Variant','SBI','Parameters',par,'Threshold',cfg.ThresholdGrid(qi), ...
    'Dataset',string(dataset),'Grid',grid,'TrainingMSE',score,'TrainingConvergenceWarnings',warnings, ...
    'BestTrainingMSE',best,'ValidTrainingTrials',sum(isfinite(score(index,:))), ...
    'SelectedGridIndex',index,'ValidValidationTrials',valid,'ValidationF1',values, ...
    'TrainingRate',cfg.ComparisonRate,'TrainingTrials',nt,'ValidationTrials',nv, ...
    'GridBoundary',boundary);
end

function opt=posteriorOptions(opt,seed)
opt.Seed=seed;opt.UseDetection=true;opt.UseTree=true;
end
