function R=main_runtime_comparison(dataRoot,user)
% MAIN_RUNTIME_COMPARISON Synthetic sizes 100:100:10000, 10 paired tests each.
% R=main_runtime_comparison; R=main_runtime_comparison([],struct('Profile','quick'));
% Training may be parallel; measured inference always serial, one compute thread.
if nargin<1||isempty(dataRoot),dataRoot=fileparts(mfilename('fullpath'));end
if isstruct(dataRoot)
 assert(nargin<2,'Pass options as the first or second argument.');
 user=dataRoot;dataRoot=fileparts(mfilename('fullpath'));
elseif nargin<2,user=struct;end
c=runtime_comparison_config(user);codeRoot=fileparts(mfilename('fullpath'));
oldPath=path;addpath(codeRoot);pathCleanup=onCleanup(@()path(oldPath)); %#ok<NASGU>
randomState=rng;randomCleanup=onCleanup(@()rng(randomState)); %#ok<NASGU>
if isempty(c.OutputRoot)
 c.OutputRoot=fullfile(dataRoot,['Runtime_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
if ~isfolder(c.OutputRoot),mkdir(c.OutputRoot);end
file=fullfile(c.OutputRoot,'Results_runtime.mat');definition=runDefinition(c,dataRoot,codeRoot);
environment=currentEnvironment;
if isfile(file)
 assert(c.Resume,'APT:RuntimeExists','Output exists. Enable Resume or choose another OutputRoot.');
 D=load(file,'R');R=D.R;
 assert(isequaln(R.RunDefinition,definition),'APT:RuntimeResumeMismatch', ...
  'Configuration, source, or inputs changed. Use a new OutputRoot.');
 assert(isequaln(R.Environment.Machine,environment.Machine),'APT:RuntimeEnvironmentMismatch', ...
  'MATLAB version or computer environment changed. Use a new OutputRoot for comparable timings.');
else
 R=struct('SchemaVersion','sbi-runtime-v1','Configuration',c,'RunDefinition',definition, ...
  'Fit',struct,'Trials',table,'Summary',table,'NetworkInformation',table, ...
  'CompletedSizes',[],'Methods',["IDSOnly","RWR","LGC","BAG","SBI"], ...
  'Environment',environment);
end
R.Configuration=c;
diary(fullfile(c.OutputRoot,'console_runtime.txt'));diaryCleanup=onCleanup(@()diary('off')); %#ok<NASGU>
fprintf('Synthetic runtime comparison: %d sizes, %d test snapshots/size.\n',numel(c.Sizes),c.Trials);
fprintf('Serial inference, one compute thread; training/generation/scoring excluded.\nOutput: %s\n',c.OutputRoot);
if strcmpi(c.Profile,'quick'),fprintf('QUICK CHECK: short chains and small training sample; not publication results.\n');end
[~,phi,psi]=apt_load_dataset(dataRoot,'Synthetic');
if isempty(fieldnames(R.Fit))
 E=apt_runtime_network(c.ReferenceN,phi,psi,c,apt_runtime_seed(c.Seed,'runtime-reference-network'));
 parallelCfg=struct('UseParallel',c.UseParallelTraining,'ParallelWorkers',c.ParallelWorkers);
 workers=apt_start_parallel(parallelCfg);R.Fit=apt_runtime_fit(E,c,workers);
 saveCheckpoint(R,file);
end
fid=fopen(fullfile(c.OutputRoot,'RuntimeEnvironment.txt'),'w');
assert(fid>=0,'Cannot write runtime environment.');
fprintf(fid,'%s\n',evalc('disp(R.Environment.Machine)'));fclose(fid);
writetable(R.Fit.Candidates,fullfile(c.OutputRoot,'RuntimeTrainingCandidates.csv'));
writetable(R.Fit.Baselines.BAGPF.Candidates,fullfile(c.OutputRoot,'RuntimeBAGTrainingCandidates.csv'));
% No parfor/background jobs in measured runs. Restore user's setting on exit.
oldThreads=maxNumCompThreads(1);threadCleanup=onCleanup(@()maxNumCompThreads(oldThreads)); %#ok<NASGU>
for N=c.Sizes
 if ismember(N,R.CompletedSizes),fprintf('Resume: N=%d complete.\n',N);continue;end
 E=apt_runtime_network(N,phi,psi,c,apt_runtime_seed(c.Seed,'runtime-test-network',N));
 E.Sim.nodesPerCampaign=max(1,round(c.Fraction*N));
 info=E.Generation;
 fprintf('\nN=%d, edges=%d, mean degree=%.3f; warming up each method.\n',N,nnz(E.A)/2,info.ActualMeanDegree);
 % Discard an independent warm-up snapshot per N, including all method code.
 for attempt=1:100
  seed=apt_runtime_seed(c.Seed,'runtime-warmup',N,attempt);
  S=apt_community('simulate',E,1,seed);O=apt_observe_coverage(S,c.Rate,c.Theta,apt_runtime_seed(seed,'coverage'),[]);
  if ~isempty(O.ObservedNodes),break;end
 end
 assert(~isempty(O.ObservedNodes),'Could not generate a warm-up with alarms.');
 for m=1:numel(R.Methods)
  infer(R.Methods(m),E,O,R.Fit,c,apt_runtime_seed(seed,R.Methods(m)));
 end
 rows=cell(c.Trials*numel(R.Methods),1);
 for q=1:c.Trials
  seed=apt_runtime_seed(c.Seed,'runtime-test-attack',N,q);
  S=apt_community('simulate',E,1,seed);
  O=apt_observe_coverage(S,c.Rate,c.Theta,apt_runtime_seed(seed,'coverage'),[]);
  alarm=false(N,1);alarm(O.ObservedNodes)=true;
  stream=RandStream('mt19937ar','Seed',apt_runtime_seed(seed,'method-order'));
  order=randperm(stream,numel(R.Methods));
  for position=1:numel(order)
   m=order(position);method=R.Methods(m);
   r=struct('Dataset',"Synthetic",'N',N,'Edges',nnz(E.A)/2,'Trial',q, ...
    'Method',method,'Order',position,'Rate',c.Rate,'Theta',c.Theta, ...
    'AlarmCount',sum(alarm),'CompromisedCount',sum(S.TrueMask), ...
    'Seconds',nan,'ElapsedSeconds',nan,'Status',"NoObservedActivity",'ErrorID',"", ...
    'Valid',false,'CommonValid',false,'MSE',nan,'MSEAll',nan,'ESS',nan, ...
    'Rhat',nan,'Acceptance',nan,'RetainedSamples',nan,'ConvergenceWarning',false);
   if any(alarm)
    inferenceSeed=apt_runtime_seed(seed,method); % Shared bookkeeping is outside timing.
    timer=tic;
    try
     Q=infer(method,E,O,R.Fit,c,inferenceSeed);elapsed=toc(timer);
     r.ElapsedSeconds=elapsed;r.Status=string(Q.Status);
     r.ESS=Q.ESS;r.Rhat=Q.Rhat;r.Acceptance=Q.Acceptance;
     r.RetainedSamples=Q.Samples;r.ConvergenceWarning=Q.ConvergenceWarning;
     r.Valid=r.Status=="OK"&&numel(Q.P)==N&&all(isfinite(Q.P))&&all(Q.P>=0&Q.P<=1);
     if r.Valid
      r.Seconds=elapsed;
      r.MSE=mean((Q.P(~alarm)-double(S.TrueMask(~alarm))).^2);
      r.MSEAll=mean((Q.P-double(S.TrueMask)).^2);
     end
    catch err
     r.ElapsedSeconds=toc(timer);r.Status="Error";r.ErrorID=string(err.identifier);
     warning('APT:RuntimeInference','N=%d trial=%d %s: %s',N,q,method,err.message);
    end
   end
   rows{(q-1)*numel(R.Methods)+m}=struct2table(r);
  end
  fprintf('  N=%d test %d/%d complete.\n',N,q,c.Trials);
 end
 T=vertcat(rows{:});
 for q=1:c.Trials
  ix=T.Trial==q;T.CommonValid(ix)=all(T.Valid(ix));
 end
 R.Trials=[R.Trials;T];R.CompletedSizes(end+1)=N;
 R.NetworkInformation=[R.NetworkInformation;struct2table(struct('N',N,'Edges',nnz(E.A)/2, ...
  'TargetMeanDegree',c.TargetMeanDegree,'MeanDegree',info.ActualMeanDegree, ...
  'MaxDegree',max(full(sum(E.A,2))),'Radius',info.Radius,'AddedLinks',info.AddedLinks, ...
  'NetworkSeed',info.Seed,'Connected',all(conncomp(E.G)==1)))];
 R=report(R,c.OutputRoot);saveCheckpoint(R,file);
end
R=report(R,c.OutputRoot);
if c.Plot
 R.FigureArtifacts=plot_runtime_comparison(R,c.OutputRoot,c);
 writetable(R.FigureArtifacts,fullfile(c.OutputRoot,'RuntimeFigureArtifacts.csv'));
end
saveCheckpoint(R,file);fprintf('\nRuntime comparison complete: %s\n',file);
end

function Q=infer(method,E,O,fit,c,seed)
% The timed call includes algorithm input conversion and own graph preprocessing.
% Shared raw adjacency, attributes and IDS snapshot already exist for every method.
alarm=false(E.N,1);alarm(O.ObservedNodes)=true;
Q=struct('P',[],'Status',"OK",'ESS',nan,'Rhat',nan,'Acceptance',nan, ...
 'Samples',nan,'ConvergenceWarning',false);
switch method
 case "IDSOnly",Q.P=double(alarm);
 case "SBI"
  % Normalize raw target-attractiveness scores in this timed method, not in a cache.
  u=log1p(E.phi).*sqrt(E.psi);span=max(u)-min(u);
  if span<=eps,u=.5*ones(E.N,1);else,u=(u-min(u))/span;end
  opt=c.Posterior;opt.Seed=seed;
  P=apt_scope_posterior(E.A,u,find(alarm),ones(sum(alarm),1),O.NodeDetectionProbability,fit.Parameters,opt);
  Q.P=P.P;Q.Status=P.Status;Q.ESS=P.ESSSize;Q.Rhat=P.RhatSize;
  Q.Acceptance=P.Acceptance;Q.Samples=P.Samples;Q.ConvergenceWarning=P.ConvergenceWarning;
 otherwise
  internal=char(method);if method=="BAG",internal='BAGPF';end
  P=apt_scope_baseline(internal,E.A,E.psi,alarm,O.NodeDetectionProbability,fit.Baselines.(internal),seed);
  Q.P=P.P;Q.Status=P.Status;Q.ESS=P.ESS;
end
end

function R=report(R,out)
T=R.Trials;rows={};sizes=sort(unique(T.N));
for N=sizes(:)'
 for method=R.Methods
  ix=T.N==N&T.Method==method;v=T.Seconds(ix&T.CommonValid);n=numel(v);
  mu=mean(v);sd=std(v);if n<2,sd=nan;end
  se=sd/sqrt(n);half=1.96*se;
  med=median(v);mse=mean(T.MSE(ix&T.CommonValid));
  r=struct('N',N,'Method',method,'AttemptedTrials',sum(ix),'ValidTrials',n, ...
   'ValidRate',n/max(1,sum(ix)),'MethodValidTrials',sum(T.Valid(ix)), ...
   'NoAlarmTrials',sum(T.AlarmCount(ix)==0),'MeanSeconds',mu,'StdSeconds',sd, ...
   'MedianSeconds',med,'SESeconds',se,'CI95Lower',mu-half,'CI95Upper',mu+half, ...
   'MeanMSE',mse,'MeanESS',mean(T.ESS(ix&T.CommonValid),'omitnan'), ...
   'MeanRhat',mean(T.Rhat(ix&T.CommonValid),'omitnan'));
  rows{end+1,1}=struct2table(r); %#ok<AGROW>
 end
end
if ~isempty(rows),R.Summary=vertcat(rows{:});end
writetable(T,fullfile(out,'RuntimeTrials.csv'));
writetable(R.Summary,fullfile(out,'RuntimeSummary.csv'));
writetable(R.NetworkInformation,fullfile(out,'RuntimeNetworkInformation.csv'));
if ~isempty(rows)
 times=table(sizes,'VariableNames',{'N'});mse=times;
 for method=R.Methods
  S=R.Summary(R.Summary.Method==method,:);[~,order]=ismember(sizes,S.N);
  times.(method)=S.MeanSeconds(order);mse.(method)=S.MeanMSE(order);
 end
 writetable(times,fullfile(out,'RuntimeMeanSeconds.csv'));
 writetable(mse,fullfile(out,'RuntimeMeanMSE.csv'));
end
end

function saveCheckpoint(R,file)
temporary=[file '.next.mat'];save(temporary,'R','-v7.3');movefile(temporary,file,'f');
end
function d=runDefinition(c,root,codeRoot)
ignored={'Sizes','OutputRoot','Resume','Plot','PlotVisible','FontName','ExportFormats', ...
 'RuntimeLogY','UseParallelTraining','ParallelWorkers'};
d=struct('Configuration',rmfield(c,ignored),'Inputs',struct,'Code',struct);
for part={'A','phi','psi'}
 file=fullfile(root,'Synthetic',['Synthetic_' part{1} '.mat']);
 d.Inputs.(part{1})=fileHash(file);
end
files=dir(fullfile(codeRoot,'*.m'));
for j=1:numel(files),d.Code.(erase(files(j).name,'.m'))=fileHash(fullfile(codeRoot,files(j).name));end
end
function h=fileHash(file)
fid=fopen(file,'rb');assert(fid>=0,'Cannot read %s.',file);cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
b=fread(fid,inf,'*uint8');md=java.security.MessageDigest.getInstance('SHA-256');md.update(b);
v=typecast(md.digest(),'uint8');h=lower(reshape(dec2hex(v,2).',1,[]));
end

function E=currentEnvironment
cpu=string(getenv('PROCESSOR_IDENTIFIER'));
if ismac
 [status,value]=system('sysctl -n machdep.cpu.brand_string');
 if status==0,cpu=string(strtrim(value));end
end
E=struct('Machine',struct('MATLABVersion',version,'Computer',computer, ...
 'CPU',cpu,'ComputeThreads',1),'Timestamp',char(datetime('now')),'Software',evalc('ver'));
end
