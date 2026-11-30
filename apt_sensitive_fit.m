function fit=apt_sensitive_fit(E,c,dataset,seed,workers,returnTrainingCases)
% Independently fit the sensitivity suite's single-campaign SBI model.
% Training loss is the mean hidden-node MSE across COMMON valid snapshots.
% Validation selects a threshold using pooled hidden-node TP/FP/FN counts.
% No formal test attacks, true test sizes, or test labels enter this function.
if nargin<5,workers=0;end
if nargin<6,returnTrainingCases=false;end
validateattributes(seed,{'numeric'},{'scalar','real','finite','integer','nonnegative','<=',2^32-1});
validateattributes(workers,{'numeric'},{'scalar','real','finite','integer','nonnegative'});
assert(isstruct(E)&&isscalar(E)&&isfield(E,'ScopeGraph'), ...
    'APT:SensitivityFitInput','E must be prepared and contain ScopeGraph.');
assert(isstruct(c)&&isscalar(c)&&isfield(c,'Base')&&isstruct(c.Base)&&isscalar(c.Base), ...
    'APT:SensitivityFitConfig','c.Base must contain the complete apt_config structure.');
assert(isscalar(string(dataset)),'APT:SensitivityFitInput','dataset must name one network.');
dataset=char(string(dataset));
c=fitDefaults(c);
for name={'TrainingTrials','ValidationTrials'}
    validateattributes(c.(name{1}),{'numeric'},{'scalar','real','finite','integer','positive'});
end
validateattributes(c.TrainingFraction,{'numeric'},{'scalar','real','finite','>',0,'<=',1});
validateattributes(c.TrainingRates,{'numeric'},{'vector','real','nonempty','finite','>',0,'<=',1});
validateattributes(c.Theta,{'numeric'},{'scalar','real','finite','>',0,'<=',1});
validateattributes(c.ThresholdGrid,{'numeric'},{'vector','real','nonempty','finite','>',0,'<',1});
assert(isstruct(c.Posterior)&&isscalar(c.Posterior), ...
    'APT:SensitivityFitConfig','Posterior must be a scalar structure.');
grid=apt_training_grid(struct('DatasetTraining',c.TrainingGrid),dataset);
nt=c.TrainingTrials;nv=c.ValidationTrials;ng=size(grid,1);
% Contiguous disjoint seed blocks, including common inference seeds across
% candidates, make results independent of worker scheduling and grid size.
assert(3*nt+3*nv<2^32,'APT:SensitivityFitSeed','Too many independent seed values requested.');
trainingSeed=seedBlock(seed,0,nt);
trainingCoverageSeed=seedBlock(seed,nt,nt);
trainingPosteriorSeed=seedBlock(seed,2*nt,nt);
validationSeed=seedBlock(seed,3*nt,nv);
validationCoverageSeed=seedBlock(seed,3*nt+nv,nv);
validationPosteriorSeed=seedBlock(seed,3*nt+2*nv,nv);
F=E;F.Sim.nodesPerCampaign=max(1,round(c.TrainingFraction*E.N));
training=generateCases(F,nt,trainingSeed,trainingCoverageSeed,c,workers);
validation=generateCases(F,nv,validationSeed,validationCoverageSeed,c,workers);
fprintf('  %s sensitivity fitting: %d candidates, %d training, %d validation\n', ...
    dataset,ng,nt,nv);
score=nan(ng*nt,1);warn=false(ng*nt,1);status=strings(ng*nt,1);
progress=apt_parallel_progress([dataset ' sensitivity training'],ng*nt,workers);
parfor (job=1:ng*nt,workers)
    [gi,j]=ind2sub([ng nt],job);
    par=struct('Beta',grid(gi,1),'Lambda',grid(gi,2));
    C=training{j};
    post=inferSingle(F,C.Observation,par,c.Posterior,trainingPosteriorSeed(j));
    [valid,localStatus,unseen,p]=usablePosterior(F,post,C.Observation);
    if valid
        score(job)=mean((p-double(C.Attack.TrueMask(unseen))).^2);
    end
    status(job)=localStatus;warn(job)=post.ConvergenceWarning;
    if ~isempty(progress),send(progress,1);end
end
score=reshape(score,ng,nt);warn=reshape(warn,ng,nt);status=reshape(status,ng,nt);
available=isfinite(score);commonValid=all(available,1);commonCount=sum(commonValid);
objective=nan(ng,1);warningRate=nan(ng,1);
if commonCount>0
    objective=mean(score(:,commonValid),2);
    warningRate=mean(double(warn(:,commonValid)),2);
end
% ValidTrials always has the SAME denominator for every objective. Preserve
% individual availability separately so excluded snapshots remain auditable.
candidates=table(grid(:,1),grid(:,2),objective,repmat(commonCount,ng,1), ...
    warningRate,sum(available,2),'VariableNames', ...
    {'Beta','Lambda','TrainingMSE','ValidTrials','ConvergenceWarningRate','AvailableTrials'});
fit=struct('Parameters',struct('Beta',nan,'Lambda',nan),'Threshold',.5, ...
    'Candidates',candidates,'Dataset',string(dataset), ...
    'Status',"NoCommonTrainingSnapshots",'TrainingStatus',"NoCommonTrainingSnapshots", ...
    'ThresholdSelectionStatus',"NotRun",'WarningMessages',strings(0,1), ...
    'SelectedGridIndex',nan,'BestTrainingMSE',nan, ...
    'ValidTrainingTrials',commonCount,'CandidateValidTrainingTrials',sum(available,2), ...
    'CommonTrainingMask',commonValid,'TrainingMSE',score, ...
    'TrainingStatuses',status,'TrainingConvergenceWarnings',warn, ...
    'TrainingRates',cellfun(@(x)x.Observation.Rate,training), ...
    'TrainingFalseAlarmProbabilities',cellfun(@(x)x.Observation.FalseAlarmProbability,training), ...
    'ValidationFalseAlarmProbabilities',cellfun(@(x)x.Observation.FalseAlarmProbability,validation), ...
    'ValidValidationTrials',0,'ValidationStatuses',strings(nv,1), ...
    'ValidationConvergenceWarnings',false(nv,1), ...
    'ValidationPositives',0,'ValidationNodes',0, ...
    'ValidationCounts',zeros(numel(c.ThresholdGrid),4), ...
    'ValidationF1',nan(numel(c.ThresholdGrid),1), ...
    'ThresholdGrid',c.ThresholdGrid(:));
if returnTrainingCases,fit.TrainingCases=training;end
if commonCount==0
    message=sprintf('%s: no common valid training snapshots; parameters remain undefined and threshold remains 0.5.',dataset);
    fit.WarningMessages(end+1,1)=string(message);
    warning('APT:SensitivityNoCommonTrainingSnapshots','%s',message);
    return;
end
[best,index]=min(objective); % Stable first candidate resolves exact ties.
fit.Parameters=struct('Beta',grid(index,1),'Lambda',grid(index,2));
fit.SelectedGridIndex=index;fit.BestTrainingMSE=best;fit.TrainingStatus="OK";
counts=cell(nv,1);valid=false(nv,1);warn=false(nv,1);status=strings(nv,1);
positives=zeros(nv,1);nodes=zeros(nv,1);thresholds=c.ThresholdGrid(:);
par=fit.Parameters;
progress=apt_parallel_progress([dataset ' sensitivity validation'],nv,workers);
parfor (j=1:nv,workers)
    C=validation{j};post=inferSingle(F,C.Observation,par,c.Posterior,validationPosteriorSeed(j));
    [ok,localStatus,unseen,p]=usablePosterior(F,post,C.Observation);
    localCounts=zeros(numel(thresholds),4);
    if ok
        y=logical(C.Attack.TrueMask(unseen));
        positives(j)=sum(y);nodes(j)=numel(y);
        for qi=1:numel(thresholds)
            M=apt_metrics('binary',y,p>=thresholds(qi));
            localCounts(qi,:)=[M.TP M.FP M.FN M.TN];
        end
    end
    counts{j}=localCounts;valid(j)=ok;status(j)=localStatus;warn(j)=post.ConvergenceWarning;
    if ~isempty(progress),send(progress,1);end
end
pooled=zeros(numel(thresholds),4);
for j=1:nv,pooled=pooled+counts{j};end
fit.ValidValidationTrials=sum(valid);fit.ValidationStatuses=status;
fit.ValidationConvergenceWarnings=warn;fit.ValidationCounts=pooled;
fit.ValidationPositives=sum(positives);fit.ValidationNodes=sum(nodes);
if ~any(valid)
    fit.Status="NoUsableValidationSnapshots";
    fit.ThresholdSelectionStatus="DefaultNoUsableValidationSnapshots";
    message=sprintf('%s: no usable validation snapshots; retaining default threshold 0.5.',dataset);
    fit.WarningMessages(end+1,1)=string(message);
    warning('APT:SensitivityNoUsableValidationSnapshots','%s',message);
elseif fit.ValidationPositives==0
    fit.Status="NoPositiveValidationSamples";
    fit.ThresholdSelectionStatus="DefaultNoPositiveValidationSamples";
    message=sprintf('%s: validation has no hidden positive nodes; retaining default threshold 0.5.',dataset);
    fit.WarningMessages(end+1,1)=string(message);
    warning('APT:SensitivityNoPositiveValidationSamples','%s',message);
else
    values=2*pooled(:,1)./(2*pooled(:,1)+pooled(:,2)+pooled(:,3));
    assert(all(isfinite(values)),'APT:SensitivityValidation','Pooled F1 must be finite when validation positives exist.');
    [~,qi]=max(values); % Stable first threshold resolves exact ties.
    fit.Threshold=thresholds(qi);fit.ValidationF1=values;
    fit.Status="OK";fit.ThresholdSelectionStatus="PooledF1";
end
if any(fit.TrainingConvergenceWarnings(:))||any(fit.ValidationConvergenceWarnings)
    message=sprintf('%s: posterior convergence warnings in %d training candidate/trials and %d validation trials; diagnostics retained, snapshots not discarded.', ...
        dataset,sum(fit.TrainingConvergenceWarnings(:)),sum(fit.ValidationConvergenceWarnings));
    fit.WarningMessages(end+1,1)=string(message);
end
fprintf('  %s sensitivity fit: beta=%.6g, lambda=%.6g, common training=%d/%d, MSE=%.8f, threshold=%.2f, status=%s\n', ...
    dataset,par.Beta,par.Lambda,commonCount,nt,best,fit.Threshold,fit.Status);
end

function c=fitDefaults(c)
d=struct('TrainingTrials',c.Base.TrainingTrials,'ValidationTrials',c.Base.ValidationTrials, ...
    'TrainingFraction',.05, ...
    'TrainingRates',[.3 .5 .7 .9],'Theta',.9, ...
    'TrainingFalseAlarmValues',0, ...
    'TrainingGrid',c.Base.DatasetTraining,'ThresholdGrid',c.Base.ThresholdGrid, ...
    'Posterior',c.Base.Posterior);
for name=fieldnames(d)'
    if ~isfield(c,name{1}),c.(name{1})=d.(name{1});end
end
end

function seeds=seedBlock(seed,offset,n)
seeds=mod(double(seed)+double(offset)+(1:n)',2^32);
end

function cases=generateCases(E,n,attackSeeds,coverageSeeds,c,workers)
cases=cell(n,1);rates=c.TrainingRates(:);fpValues=c.TrainingFalseAlarmValues(:);
parfor (j=1:n,workers)
    S=apt_community('simulate',E,1,attackSeeds(j));
    rate=rates(1+mod(j-1,numel(rates)));
    % Explicit empty ranking means Uniform, regardless of E.CoverageOrder.
    O=apt_observe_coverage(S,rate,c.Theta,coverageSeeds(j),[]);
    % 仅用于独立训练/验证观测生成；真实标签不传入后验。
    zeta=fpValues(1+mod(j-1,numel(fpValues)));
    O.FalseAlarmProbability=zeta;
    if zeta>0
        fpStream=RandStream('mt19937ar','Seed', ...
            apt_sensitive_seed(coverageSeeds(j),'independent_training_false_alarms'));
        fp=O.CoveredMask & ~S.TrueMask & rand(fpStream,E.N,1)<zeta;
        O.ObservedNodes=unique([O.ObservedNodes;find(fp)]);
    end
    cases{j}=struct('Attack',S,'Observation',O);
end
end

function post=inferSingle(E,O,par,opt,seed)
opt.Seed=seed;opt.UseDetection=true;opt.UseTree=true;
opt.CoveredMask=O.CoveredMask;
if isfield(O,'FalseAlarmProbability'),opt.FalseAlarmProbability=O.FalseAlarmProbability;end
post=apt_scope_posterior(E.ScopeGraph,E.Utility,O.ObservedNodes, ...
    ones(numel(O.ObservedNodes),1),O.NodeDetectionProbability,par,opt);
end

function [valid,status,unseen,p]=usablePosterior(E,post,O)
unseen=true(E.N,1);unseen(O.ObservedNodes)=false;
status=string(post.Status);valid=false;p=[];
if status~="OK",return;end
if ~any(unseen),status="NoHiddenNodes";return;end
p=post.P(unseen);
if any(~isfinite(p))||any(p< -1e-12|p>1+1e-12)
    status="InvalidPosteriorProbability";return;
end
p=min(1,max(0,p)); % Only roundoff at the probability bounds is tolerated.
valid=true;
end
