function R=merge_sensitive_nested_results(originalFile,nestedFile,out,degreeFile)
%MERGE_SENSITIVE_NESTED_RESULTS Replace experiment 2 using completed results.
% No training or inference is performed. Inputs are never overwritten. OUT
% must be a new directory. Optional DEGREEFILE retains the previously run
% experiment 3(b) when its rows were saved separately from the main results.
if nargin<4,degreeFile='';end
originalFile=char(string(originalFile));nestedFile=char(string(nestedFile));
out=char(string(out));
assert(~isfolder(out)&&~isfile(out),'APT:MergeOutputExists','Choose a new output directory.');
A=load(originalFile,'R');B=load(nestedFile,'R');old=A.R;new=B.R;
assert(isfield(new,'Complete')&&new.Complete,'APT:NestedIncomplete','Nested experiment is incomplete.');
assert(all(string(new.Trials.Experiment)=="risk_loss_fraction"),'APT:NestedFamily','Unexpected replacement experiment.');
assert(new.Configuration.Trials==100&&height(new.Trials)==96000, ...
 'APT:NestedCounts','Expected 100 trials and 96,000 method rows.');
assert(isequal(sort(unique(string(new.Trials.Variant))),sort(["RWR";"LGC";"BAG";"SBI"])), ...
 'APT:NestedMethods','Expected only RWR, LGC, BAG, and SBI.');
keys={'Dataset','CoveragePolicy','SettingID','Variant'};
counts=groupsummary(new.Trials,keys);
assert(height(counts)==960&&all(counts.GroupCount==100),'APT:NestedCounts','Incomplete parameter groups.');
snapshots=groupsummary(new.Trials,{'Dataset','SettingID','Trial'});
assert(height(snapshots)==24000&&all(snapshots.GroupCount==4),'APT:NestedCounts','Incomplete method comparisons.');
assert(height(unique(new.Trials(:,[keys,{'Trial'}]),'rows'))==height(new.Trials), ...
 'APT:NestedDuplicate','Duplicate trial rows.');
auditFields={'NestedTruth','NestedAlarms','NestedHidden','FixedCoverageAndDraws'};
assert(height(new.TrajectoryAudit)==600&&all(all(new.TrajectoryAudit{:,auditFields})), ...
 'APT:NestedAudit','Nested-trajectory audit failed.');
assert(isequaln(old.Fits,new.Fits),'APT:NestedFits','Replacement uses different source fits; inspect provenance first.');

% Reuse the original experiment-2 setting IDs, keeping IDs unique globally.
R=old;oldRisk=string(old.Settings.Experiment)=="risk_loss_fraction";
settings=new.Settings;trials=new.Trials;
mapping=table(new.Settings.SettingID,zeros(height(settings),1), ...
 'VariableNames',{'SourceSettingID','IntegratedSettingID'});
assert(sum(oldRisk)==height(settings),'APT:NestedSettings','Different experiment-2 parameter grids.');
for j=1:height(settings)
 hit=oldRisk & string(old.Settings.CoveragePolicy)==string(settings.CoveragePolicy(j)) & ...
  abs(old.Settings.Fraction-settings.Fraction(j))<1e-12;
 assert(nnz(hit)==1,'APT:NestedSettings','Ambiguous policy/fraction setting.');
 id=old.Settings.SettingID(hit);mapping.IntegratedSettingID(j)=id;
 trials.SettingID(new.Trials.SettingID==settings.SettingID(j))=id;
 settings.SettingID(j)=id;
end
assert(numel(unique(mapping.IntegratedSettingID))==height(mapping));
keep=string(old.Trials.Experiment)~="risk_loss_fraction";
R.Trials=apt_sensitive_append_rows(old.Trials(keep,:),trials);
R.Settings=apt_sensitive_append_rows(old.Settings(~oldRisk,:),settings);
R.Settings=sortrows(R.Settings,'SettingID');
R.NestedRiskTrajectoryAudit=new.TrajectoryAudit;
R.NestedRiskProtocol=new.Protocol;R.NestedRiskConfiguration=new.Configuration;
R.Configuration.RiskTrials=100;R.Configuration.RiskSeed=new.Configuration.Seed;
R.Configuration.LossFractionValues=new.Configuration.LossFractionValues;
R.Configuration.CoveragePolicies=new.Configuration.CoveragePolicies;
R.Configuration.RiskBatchSize=new.Configuration.BatchSize;
R.Configuration.OutputRoot=out;
R.ExperimentSourceConfigurations=struct('Original',old.Configuration,'RiskLoss',new.Configuration);
R.SourceRunDefinitions=struct('Original',old.RunDefinition,'RiskLoss',new.RunDefinition);
R.ResultsIntegration=struct('OriginalFile',originalFile,'NestedFile',nestedFile, ...
 'OriginalSHA256',fileHash(originalFile),'NestedSHA256',fileHash(nestedFile), ...
 'ReplacementExperiment','risk_loss_fraction','OriginalRiskRows',sum(~keep), ...
 'ReplacementRiskRows',height(trials),'RiskSnapshots',height(snapshots), ...
 'RiskTrialsPerSetting',100,'SettingIDMap',mapping,'ModelsRecomputed',false, ...
 'MergedAt',char(datetime('now','Format','yyyy-MM-dd HH:mm:ss')), ...
 'ResultUse','Consolidated results for analysis/replotting; not a resumable simulation checkpoint');

% Include only the already computed density raw rows; never double-add its
% copied size summaries. The original size experiment stays byte-for-value.
degreeRows=0;
if strlength(string(degreeFile))>0
 D=load(char(degreeFile),'R');degree=D.R;
 assert(~any(string(R.Trials.CoreSweep)=="mean_degree"),'APT:DegreeAlreadyMerged','Degree rows are already present.');
 assert(all(string(degree.Trials.Experiment)=="network_size" & ...
  string(degree.Trials.CoreSweep)=="mean_degree"),'APT:DegreeScope','Unexpected density rows.');
 assert(height(degree.Trials)==800,'APT:DegreeRows','Expected 800 precomputed density rows.');
 dSettings=degree.Settings(string(degree.Settings.CoreSweep)=="mean_degree",:);
 dTrials=degree.Trials;oldIDs=dSettings.SettingID;
 for j=1:height(dSettings)
  id=max(R.Settings.SettingID)+j;
  dTrials.SettingID(degree.Trials.SettingID==oldIDs(j))=id;dSettings.SettingID(j)=id;
 end
 R.Trials=apt_sensitive_append_rows(R.Trials,dTrials);
 R.Settings=apt_sensitive_append_rows(R.Settings,dSettings);
 for f={'DegreeNetworkAudit','DegreeProtocol','ZeroDeltaComparison'}
  if isfield(degree,f{1}),R.(f{1})=degree.(f{1});end
 end
 R.Configuration.IncludeDegreeSweep=true;R.Configuration.EdgeDeltas=-3500:500:0;
 R.Configuration.DegreeNetworkSize=2000;
 R.ExperimentSourceConfigurations.NetworkDensity=degree.Configuration;
 R.SourceRunDefinitions.NetworkDensity=degree.RunDefinition;
 R.ResultsIntegration.DegreeFile=char(degreeFile);
 R.ResultsIntegration.DegreeSHA256=fileHash(char(degreeFile));
 R.ResultsIntegration.DegreeSettingIDMap=table(oldIDs,dSettings.SettingID, ...
  'VariableNames',{'SourceSettingID','IntegratedSettingID'});
 R.CompletedGroups=unique([string(R.CompletedGroups);string(degree.CompletedGroups)],'stable');
 degreeRows=height(dTrials);
end
R.SchemaVersion='sbi-sensitivity-integrated-results-v1';
R.RunDefinition=struct('Kind','Consolidated saved results','SourceDefinitions',R.SourceRunDefinitions);
R.Complete=true;
R=apt_sensitive_report(R,[]);
R.ReportMetadata.PosteriorMetricPopulation= ...
 'Common valid snapshots across the methods included in each experiment (experiment 2: RWR/LGC/BAG/SBI)';
R.ReportMetadata.Experiment2Metric='HiddenIdentifiedRiskLoss: sum(p_i*phi_i) over unreported truly compromised devices';
R.ReportMetadata.Experiment2Trials=100;

% Verify all original non-replaced values, including uncertainty estimates.
oldColumns=old.Trials.Properties.VariableNames;
assert(isequaln(R.Trials(1:sum(keep),oldColumns),old.Trials(keep,:)), ...
 'APT:MergePreservation','An original experiment 1, 3, or 4 trial changed.');
preserved=old.Summary(string(old.Summary.Experiment)~="risk_loss_fraction",:);
checkSummary(preserved,R.Summary);
checkSummary(new.Summary,remapSummary(R.Summary,mapping,'risk_loss_fraction'));
if degreeRows>0,checkSummary(degree.DegreeSummary, ...
 remapSummary(R.Summary,R.ResultsIntegration.DegreeSettingIDMap,'network_size'));end
assert(height(R.Trials)==sum(keep)+96000+degreeRows);
R.ResultsIntegration.PreservedOriginalNonRiskRows=sum(keep);
R.ResultsIntegration.AddedExistingDensityRows=degreeRows;
R.ResultsIntegration.Validation='PASS: original non-risk trials/summaries unchanged; nested-risk and density summaries match sources';

mkdir(out);R=apt_sensitive_report(R,out);
R.ReportMetadata.PosteriorMetricPopulation= ...
 'Common valid snapshots across methods included in each experiment; experiment 2 has four methods';
R.ReportMetadata.Experiment2Metric='HiddenIdentifiedRiskLoss: sum(p_i*phi_i) over D_i=0 and y_i=1';
R.ReportMetadata.Experiment2Trials=100;
writetable(mapping,fullfile(out,'NestedRiskSettingIDMap.csv'));
writetable(R.NestedRiskTrajectoryAudit,fullfile(out,'NestedRiskTrajectoryAudit.csv'));
if isfield(R,'DegreeNetworkAudit'),writetable(R.DegreeNetworkAudit,fullfile(out,'DegreeNetworkAudit.csv'));end
save(fullfile(out,'Results_sensitive.mat'),'R','-v7.3');
fid=fopen(fullfile(out,'Integration_validation.txt'),'w');clean=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\nOriginal non-risk rows retained: %d\nNested experiment-2 rows: %d\nPreviously computed density rows added: %d\nTotal rows: %d\n', ...
 R.ResultsIntegration.Validation,sum(keep),height(trials),degreeRows,height(R.Trials));
fprintf('MERGE PASS: %d rows, %d summary groups; no simulation rerun.\n',height(R.Trials),height(R.Summary));
end

function S=remapSummary(S,map,family)
S=S(string(S.Experiment)==string(family)&ismember(S.SettingID,map.IntegratedSettingID),:);
original=S.SettingID;
for j=1:height(map),S.SettingID(original==map.IntegratedSettingID(j))=map.SourceSettingID(j);end
end

function checkSummary(expected,actual)
keys={'Dataset','Experiment','CoveragePolicy','CoreSweep','SettingID','Variant'};
[found,where]=ismember(expected(:,keys),actual(:,keys),'rows');
assert(all(found),'APT:MergeSummary','Missing summary group.');
names=expected.Properties.VariableNames;
assert(all(ismember(names,actual.Properties.VariableNames)),'APT:MergeSummary','Missing summary columns.');
assert(isequaln(expected,actual(where,names)),'APT:MergeSummary','Source summary values changed.');
end

function hash=fileHash(file)
f=fopen(file,'rb');assert(f>=0);cleanup=onCleanup(@()fclose(f)); %#ok<NASGU>
digest=java.security.MessageDigest.getInstance('SHA-256');
while ~feof(f),digest.update(fread(f,1048576,'*uint8'));end
value=typecast(digest.digest(),'uint8');hash=lower(reshape(dec2hex(value,2).',1,[]));
end
