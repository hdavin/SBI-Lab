function R=main_sensitive_synthetic(sourceResults,user)
%MAIN_SENSITIVE_SYNTHETIC Extend an existing run without retraining.
% Reuse its size summaries and fitted models; compute 20 fixed-N trials at
% each edge delta in a NEW output directory. Original results remain intact.
if nargin<1||isempty(sourceResults)
    [file,folder]=uigetfile('*.mat','Select original Results_sensitive.mat');
    if isequal(file,0),R=[];return;end
    sourceResults=fullfile(folder,file);
end
if nargin<2,user=struct;end
assert(isstruct(user)&&isscalar(user),'Options must be a scalar struct.');
sourceResults=canonicalPath(sourceResults);
assert(isfile(sourceResults),'APT:SyntheticSource','Cannot read source results.');
loaded=load(sourceResults,'R');assert(isfield(loaded,'R'),'APT:SyntheticSource','The selected file must contain R.');
source=loaded.R;clear loaded;
assert(isfield(source,'Fits')&&isfield(source.Fits,'Synthetic'), ...
    'APT:SyntheticFit','The source has no fitted Synthetic models.');
assert(isfield(source,'Summary')&&isfield(source,'ValidRates'), ...
    'APT:SyntheticSource','The source must contain saved size summaries.');
codeRoot=fileparts(mfilename('fullpath'));oldPath=path;addpath(codeRoot,'-begin');
pathCleanup=onCleanup(@()path(oldPath)); %#ok<NASGU>
dataRoot=fileparts(fileparts(sourceResults));
% A supplied data root can be inferred from the saved inputs' original run.
if ~isfolder(fullfile(dataRoot,'Synthetic'))
    dataRoot=codeRoot;
end
inputHashes=validateInputs(source,dataRoot);
options=source.Configuration;
options.OutputRoot='';options.DatasetNames={'Synthetic'};
options.Experiments={'network_size'};options.NetworkSizes=[];
options.IncludeDegreeSweep=true;options.DegreeNetworkSize=2000;
options.EdgeDeltas=-3500:500:0;options.Trials=20;
options.CacheTestAttacks=false;
for field=fieldnames(user)',options.(field{1})=user.(field{1});end
options.DatasetNames={'Synthetic'};options.Experiments={'network_size'};
options.NetworkSizes=[];options.IncludeDegreeSweep=true;options.CacheTestAttacks=false;
c=sensitive_analysis_config(options);
if isempty(c.OutputRoot)
    c.OutputRoot=fullfile(dataRoot,['SensitivitySynthetic_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
c.OutputRoot=canonicalPath(c.OutputRoot);
assert(~strcmp(c.OutputRoot,canonicalPath(fileparts(sourceResults))), ...
    'APT:SyntheticOutput','Choose a new output directory; the original run is read-only.');
if ~isfolder(c.OutputRoot),mkdir(c.OutputRoot);end
resultFile=fullfile(c.OutputRoot,'Results_sensitive.mat');
definition=runDefinition(c,sourceResults,inputHashes,codeRoot);
if isfile(resultFile)
    assert(c.Resume,'APT:SyntheticExists','Output exists; enable Resume or choose another directory.');
    loaded=load(resultFile,'R');R=loaded.R;
    assert(isequaln(R.RunDefinition,definition),'APT:SyntheticResumeMismatch', ...
        'Source results, inputs, options, or inference code changed. Choose a new OutputRoot.');
else
    sizeMask=string(source.Summary.Experiment)=="network_size" & string(source.Summary.CoreSweep)=="";
    validMask=string(source.ValidRates.Experiment)=="network_size" & string(source.ValidRates.CoreSweep)=="";
    assert(any(sizeMask),'APT:SyntheticSizeSummary','The source has no original size-sweep summaries.');
    R=struct('SchemaVersion','sbi-synthetic-size-degree-v1','Configuration',c, ...
        'RunDefinition',definition,'Settings',table,'Trials',table,'Summary',table, ...
        'ValidRates',table,'CalibrationBins',table,'CompletedGroups',strings(0,1), ...
        'Fits',struct('Synthetic',source.Fits.Synthetic),'NetworkInformation',table, ...
        'DegreeNetworkAudit',table,'SourceResultsFile',string(sourceResults), ...
        'SourceSizeSummary',source.Summary(sizeMask,:), ...
        'SourceSizeValidRates',source.ValidRates(validMask,:));
    reference=string(source.Trials.Experiment)=="network_size" & source.Trials.NetworkSize==c.DegreeNetworkSize ...
        & string(source.Trials.CoreSweep)=="";
    R.SourceZeroTrialReference=source.Trials(reference,{'Trial','Variant','MSEAll','Status','Valid','CommonValid'});
    R.Provenance=struct('SourceResultsFile',string(sourceResults), ...
        'SourceResultsSHA256',definition.SourceResultsSHA256,'SourceInputHashes',inputHashes, ...
        'FitReused',true,'Parameters',source.Fits.Synthetic.Parameters, ...
        'BaselineMethods',{fieldnames(source.Fits.Synthetic.Baselines)}, ...
        'OriginalResultsModified',false,'OriginalSizeSummaryRecomputed',false);
end
R.Configuration=c;
settings=apt_sensitive_settings(c);
settings=settings(string(settings.CoreSweep)=="mean_degree",:);
offset=0;if isfield(source,'Settings')&&~isempty(source.Settings),offset=max(source.Settings.SettingID);end
settings.SettingID=offset+(1:height(settings))';R.Settings=settings;
diary(fullfile(c.OutputRoot,'console_sensitive_synthetic.txt'));
diaryCleanup=onCleanup(@()diary('off')); %#ok<NASGU>
fprintf('Synthetic fixed-N edge sweep: N=%d, %d deltas, %d trials per delta.\n', ...
    c.DegreeNetworkSize,numel(c.EdgeDeltas),c.Trials);
fprintf('Source: %s\nOutput: %s\n',sourceResults,c.OutputRoot);
if strcmpi(c.Profile,'quick'),fprintf('QUICK PROFILE: integration check only; not a final scientific result.\n');end
[~,phi,psi]=apt_load_dataset(dataRoot,'Synthetic');
datasetSeed=apt_sensitive_seed(c.Seed,'Synthetic');workers=apt_start_parallel(c);
R=apt_sensitive_degree_sweep(R,phi,psi,R.Fits.Synthetic,c,datasetSeed,workers,resultFile);
R=apt_sensitive_report(R,c.OutputRoot);
R.DegreeSummary=R.Summary;R.DegreeValidRates=R.ValidRates;
R.Summary=appendSourceRows(R.SourceSizeSummary,R.DegreeSummary);
R.ValidRates=appendSourceRows(R.SourceSizeValidRates,R.DegreeValidRates);
R.ZeroDeltaComparison=compareZero(R);
writetable(R.Summary,fullfile(c.OutputRoot,'Summary.csv'));
writetable(R.ValidRates,fullfile(c.OutputRoot,'ValidRates.csv'));
writetable(R.DegreeSummary,fullfile(c.OutputRoot,'Summary_mean_degree.csv'));
writetable(R.ZeroDeltaComparison,fullfile(c.OutputRoot,'ZeroDeltaComparison.csv'));
if c.Plot
    R.FigureArtifacts=plot_sensitive_analysis(R,c.OutputRoot,c);
    writetable(R.FigureArtifacts,fullfile(c.OutputRoot,'FigureArtifacts.csv'));
end
checkpoint(R,resultFile);
fprintf('Synthetic extension complete: %s\n',resultFile);
end

function hashes=validateInputs(source,root)
assert(isfield(source,'RunDefinition')&&isfield(source.RunDefinition,'Inputs'), ...
    'APT:SyntheticSourceDefinition','The source must include its input fingerprints.');
hashes=struct;
for suffix={'A','phi','psi'}
    key=['Synthetic_' suffix{1}];file=fullfile(root,'Synthetic',[key '.mat']);
    assert(isfile(file),'APT:SyntheticInput','Missing %s.',file);
    hashes.(key)=fileHash(file);
    assert(isfield(source.RunDefinition.Inputs,key)&&strcmp(hashes.(key),source.RunDefinition.Inputs.(key)), ...
        'APT:SyntheticInputChanged','Synthetic input changed since the original run: %s.',key);
end
end

function definition=runDefinition(c,sourceFile,inputs,root)
ignored={'OutputRoot','Resume','Plot','PlotVisible','ExportFormats','FontName','UseParallel','ParallelWorkers'};
ignored=intersect(ignored,fieldnames(c));
definition=struct('Configuration',rmfield(c,ignored),'SourceResultsFile',string(sourceFile), ...
    'SourceResultsSHA256',fileHash(sourceFile),'Inputs',inputs,'Code',struct);
files={'main_sensitive_synthetic','apt_sensitive_degree_network','apt_sensitive_degree_sweep', ...
    'sensitive_analysis_config','apt_sensitive_settings','apt_sensitive_network', ...
    'apt_sensitive_trial','apt_sensitive_seed','apt_sensitive_report','apt_load_dataset', ...
    'apt_community','apt_scope_graph','apt_scope_posterior','apt_scope_posterior_fp', ...
    'apt_scope_baseline','apt_metrics','apt_observe_coverage','apt_coverage_order'};
for k=1:numel(files)
    file=fullfile(root,[files{k} '.m']);
    if ~isfile(file),file=which(files{k});end
    assert(~isempty(file)&&isfile(file),'APT:SyntheticCode','Missing inference dependency %s.',files{k});
    definition.Code.(files{k})=fileHash(file);
end
end

function T=appendSourceRows(source,target)
% The plot uses saved size means; report-only columns absent in either table
% are not needed to combine these two already summarized experiments.
names=intersect(source.Properties.VariableNames,target.Properties.VariableNames,'stable');
required={'Dataset','Experiment','CoveragePolicy','CoreSweep','SettingID','Variant','X'};
assert(all(ismember(required,names)),'APT:SyntheticSummarySchema','Incompatible summary keys.');
T=[source(:,names);target(:,names)];
end

function comparison=compareZero(R)
comparison=table;
if isempty(R.SourceZeroTrialReference)||isempty(R.Trials),return;end
T=R.Trials(R.Trials.EdgeDelta==0,:);S=R.SourceZeroTrialReference;
methods=unique(string(S.Variant),'stable');
for method=methods(:)'
    old=S(string(S.Variant)==method,:);new=T(string(T.Variant)==method,:);
    [found,index]=ismember(old.Trial,new.Trial);differences=nan(height(old),1);
    differences(found)=new.MSEAll(index(found))-old.MSEAll(found);
    finite=isfinite(differences);maximum=nan;if any(finite),maximum=max(abs(differences(finite)));end
    row=table(method,sum(found),sum(finite),maximum, ...
        'VariableNames',{'Method','MatchedTrials','FinitePairs','MaxAbsMSEAllDifference'});
    comparison=[comparison;row]; %#ok<AGROW>
end
end

function checkpoint(R,file)
temporary=[file '.next.mat'];save(temporary,'R','-v7.3');movefile(temporary,file,'f');
end

function value=fileHash(file)
fid=fopen(file,'rb');assert(fid>=0,'Cannot read %s.',file);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
bytes=fread(fid,inf,'*uint8');md=java.security.MessageDigest.getInstance('SHA-256');md.update(bytes);
digest=typecast(md.digest(),'uint8');value=lower(reshape(dec2hex(digest,2).',1,[]));
end

function value=canonicalPath(value)
value=char(java.io.File(char(string(value))).getCanonicalPath());
end
