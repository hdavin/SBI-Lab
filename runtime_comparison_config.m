function c=runtime_comparison_config(user)
% Runtime experiment only; original sensitivity/main experiment defaults unchanged.
if nargin<1,user=struct;end
assert(isstruct(user)&&isscalar(user),'Options must be a scalar struct.');
baseUser=struct('Experiments',4,'Plot',false,'SaveSnapshots',false);
if isfield(user,'Base')
 for f=fieldnames(user.Base)',baseUser.(f{1})=user.Base.(f{1});end
end
base=apt_config(baseUser);
c=struct('Profile','full','Sizes',100:100:10000,'Trials',10,'Seed',20261025, ...
 'Rate',.7,'Theta',.9,'Fraction',.05,'TargetMeanDegree',6,'ReferenceN',1000, ...
 'TrainingTrials',90,'TrainingRates',[.3 .5 .7 .9], ...
 'TrainingGrid',base.DatasetTraining.Synthetic,'Base',base,'Posterior',base.Posterior, ...
 'UseParallelTraining',true,'ParallelWorkers',4,'OutputRoot','','Resume',true, ...
 'Plot',true,'PlotVisible',false,'FontName','Times New Roman', ...
 'ExportFormats',{{'pdf','svg','fig','png'}},'RuntimeLogY',true);
if isfield(user,'Profile')&&strcmpi(user.Profile,'quick')
 c.Profile='quick';c.Sizes=[100 200];c.Trials=2;c.ReferenceN=100;c.TrainingTrials=2;
 c.TrainingGrid=struct('BetaValues',5,'LambdaValues',5);
 c.Posterior=struct('BurnIn',20,'Samples',20,'Thin',1,'Chains',2);
end
for f=fieldnames(user)'
 assert(isfield(c,f{1}),'APT:RuntimeOptions','Unknown runtime option: %s.',f{1});
 if ~strcmp(f{1},'Base'),c.(f{1})=user.(f{1});end
end
assert(any(strcmpi(c.Profile,{'full','quick'})),'Profile must be full or quick.');
for f={'Sizes','ReferenceN'}
 validateattributes(c.(f{1}),{'numeric'},{'vector','nonempty','finite','integer','>=',4});
end
assert(isscalar(c.ReferenceN),'ReferenceN must be scalar.');
assert(numel(unique(c.Sizes))==numel(c.Sizes),'Repeated network sizes.');c.Sizes=sort(c.Sizes(:)');
for f={'Trials','TrainingTrials'}
 validateattributes(c.(f{1}),{'numeric'},{'scalar','finite','integer','positive'});
end
for f={'Rate','Theta','Fraction'}
 validateattributes(c.(f{1}),{'numeric'},{'scalar','finite','>',0,'<=',1});
end
validateattributes(c.TrainingRates,{'numeric'},{'vector','nonempty','finite','>',0,'<=',1});
validateattributes(c.TargetMeanDegree,{'numeric'},{'scalar','finite','>',0});
validateattributes(c.Seed,{'numeric'},{'scalar','finite','integer','nonnegative','<',2^31});
validateattributes(c.ParallelWorkers,{'numeric'},{'scalar','finite','integer','nonnegative'});
for f={'UseParallelTraining','Resume','Plot','PlotVisible','RuntimeLogY'}
 validateattributes(c.(f{1}),{'logical','numeric'},{'scalar','binary'});
end
for f={'BurnIn','Samples','Thin','Chains'}
 assert(isfield(c.Posterior,f{1}),'Missing Posterior.%s.',f{1});
 validateattributes(c.Posterior.(f{1}),{'numeric'},{'scalar','finite','integer','nonnegative'});
end
assert(c.Posterior.Samples>0&&c.Posterior.Thin>0&&c.Posterior.Chains>0,'Invalid sampling budget.');
% Same sampler budget at every N. Force MCMC to avoid a changing exact/MCMC boundary.
c.Posterior.Method='mcmc';
apt_training_grid(struct('DatasetTraining',struct('Synthetic',c.TrainingGrid)),'Synthetic');
c.ExportFormats=cellstr(string(c.ExportFormats));c.ExportFormats=c.ExportFormats(:)';
assert(all(ismember(c.ExportFormats,{'pdf','svg','fig','png'})),'Invalid export format.');
end
