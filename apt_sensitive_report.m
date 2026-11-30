function R = apt_sensitive_report(R,out)
%APT_SENSITIVE_REPORT Summarize sensitivity trials without altering raw rows.
% R = apt_sensitive_report(R,out) writes the raw long table, a wide summary,
% validity rates, settings, and optional calibration bins to CSV. Pass [] or
% '' as out to obtain the tables without writing files.
%
% Posterior metrics use Valid rows with finite metric values. Core/community
% metrics use all computed finite values, including no-observed-activity
% trials; posterior validity must not inflate clustering/core quality.
% 实验4按Dataset/CoreSweep/SettingID分组，以MeanCoreCount汇总各设置下
% 100次独立试验的隐藏核心数；失败的模拟保留在原始表和有效率表中。
% Std is the
% sample standard deviation; Std, SE, and confidence limits require n >= 2.
% CI95<Metric> is a HALF WIDTH, 1.96*SE: a normal approximation, not a t CI.
% NoAlarmRate uses every attempted row. ConvergenceWarningRate uses only
% Valid rows with finite diagnostics, so exact inference and IDSOnly rows
% with NaN diagnostics are not silently interpreted as warning-free MCMC.

if nargin < 2, out = []; end
if ~isstruct(R) || ~isfield(R,'Trials') || ~istable(R.Trials)
    error('apt_sensitive_report:Trials','R.Trials must be a table.');
end
T = R.Trials; % Work on a local copy; retain the raw table and NaNs in R.
if ~ismember('CoveragePolicy',T.Properties.VariableNames)
    T.CoveragePolicy = repmat("Uniform",height(T),1);
end
if ~ismember('CoreSweep',T.Properties.VariableNames)
    T.CoreSweep = repmat("",height(T),1);
end
keys = {'Dataset','Experiment','CoveragePolicy','CoreSweep','SettingID','Variant'};
required = [keys,{'Valid','Status'}];
missing = setdiff(required,T.Properties.VariableNames,'stable');
if ~isempty(missing)
    error('apt_sensitive_report:Columns','Missing trial columns: %s.',strjoin(missing,', '));
end
for name = {'Dataset','Experiment','CoveragePolicy','CoreSweep','Variant','Status'}
    T.(name{1}) = string(T.(name{1}));
end
if any(ismissing(T.Dataset) | ismissing(T.Experiment) | ...
        ismissing(T.CoveragePolicy) | ismissing(T.Variant))
    error('apt_sensitive_report:GroupKeys','Trial grouping keys must not be missing.');
end
if ~isnumeric(T.SettingID) || any(~isfinite(T.SettingID))
    error('apt_sensitive_report:SettingID','SettingID must contain finite numeric IDs.');
end
if ~islogical(T.Valid) && ~isnumeric(T.Valid)
    error('apt_sensitive_report:Valid','Valid must be logical or numeric zero/one.');
end
valid = isfinite(double(T.Valid)) & double(T.Valid) == 1;
% Every sensitivity comparison uses the same valid snapshots across methods.
methodValid=valid;
if ismember('CommonValid',T.Properties.VariableNames)
 valid=valid&logical(T.CommonValid);
end
metrics = {'MSE','AP','ECE','Recall','Precision','F1','MSEAll', ...
    'MSEUncovered','MSECoveredNonAlarm','TotalIdentifiedRiskLoss', ...
    'HiddenIdentifiedRiskLoss','CoreCount','CorePrecision','CoreJaccard', ...
    'KAccuracy','ARI','NMI','PairwiseF1','Seconds','Rhat','ESS','Acceptance', ...
    'AlarmPrecision','ActualTopologyRate','ConvergenceWarning', ...
    'AssumedFalseAlarmRate','MaxChainDifference','BlockAcceptance','SwapAcceptance', ...
    'CollapsedLeafCount','MSEUnreportedCompromised','MSEUnreportedBenign', ...
    'MSEUncoveredCompromised','MSEUncoveredBenign','MSEAlarm','MeanFalseAlarmProbability'};
unconditionalMetrics = {'CoreCount','CorePrecision','CoreJaccard', ...
    'KAccuracy','ARI','NMI','PairwiseF1'};

if height(T) == 0
    groups = T(:,keys);
    g = zeros(0,1);
else
    [g,groups] = findgroups(T(:,keys));
end
nGroups = height(groups);
groupRows = cell(nGroups,1);
if nGroups > 0
    groupRows = accumarray(g,(1:height(T))',[nGroups,1],@(indices){indices});
end
S = groups;
S.X = nan(nGroups,1);
S.Y = nan(nGroups,1);
S.Setting = strings(nGroups,1);
for k = 1:nGroups
    rows = groupRows{k};
    S.X(k) = local_coordinate(T,R,rows,'X');
    S.Y(k) = local_coordinate(T,R,rows,'Y');
    if ismember('Setting',T.Properties.VariableNames)
        labels = string(T.Setting(rows));
        labels = labels(~ismissing(labels));
        if ~isempty(labels), S.Setting(k) = labels(1); end
    elseif isfield(R,'Settings') && istable(R.Settings) && ...
            all(ismember({'SettingID','Setting'},R.Settings.Properties.VariableNames))
        j = find(R.Settings.SettingID == S.SettingID(k),1);
        if ~isempty(j), S.Setting(k) = string(R.Settings.Setting(j)); end
    end
end

V = S;
V.Attempted = zeros(nGroups,1);
V.MethodValidCount = zeros(nGroups,1);
V.ValidCount = zeros(nGroups,1);
V.ValidRate = nan(nGroups,1);
V.NoAlarmCount = zeros(nGroups,1);
V.NoAlarmRate = nan(nGroups,1);
V.ConvergenceWarningAssessed = zeros(nGroups,1);
V.ConvergenceWarningCount = zeros(nGroups,1);
V.ConvergenceWarningRate = nan(nGroups,1);
status = regexprep(lower(T.Status),'[^a-z]','');
noAlarm = status == "noobservedactivity" | status == "statusnoobservedactivity";
if ismember('AlarmCount',T.Properties.VariableNames)
    counts = double(T.AlarmCount);
    noAlarm = isfinite(counts) & counts == 0;
end
warningValues = nan(height(T),1);
if ismember('ConvergenceWarning',T.Properties.VariableNames)
    warningValues = double(T.ConvergenceWarning);
end
for k = 1:nGroups
    rows = groupRows{k};
    V.Attempted(k) = numel(rows);
    V.MethodValidCount(k) = sum(methodValid(rows));
    V.ValidCount(k) = sum(valid(rows));
    V.ValidRate(k) = V.ValidCount(k)/V.Attempted(k);
    V.NoAlarmCount(k) = sum(noAlarm(rows));
    V.NoAlarmRate(k) = V.NoAlarmCount(k)/V.Attempted(k);
    assessed = rows(valid(rows) & isfinite(warningValues(rows)));
    V.ConvergenceWarningAssessed(k) = numel(assessed);
    V.ConvergenceWarningCount(k) = sum(warningValues(assessed) ~= 0);
    if V.ConvergenceWarningAssessed(k) > 0
        V.ConvergenceWarningRate(k) = V.ConvergenceWarningCount(k)/ ...
            V.ConvergenceWarningAssessed(k);
    end
end
rateNames = {'Attempted','MethodValidCount','ValidCount','ValidRate','NoAlarmCount','NoAlarmRate', ...
    'ConvergenceWarningAssessed','ConvergenceWarningCount','ConvergenceWarningRate'};
for k = 1:numel(rateNames), S.(rateNames{k}) = V.(rateNames{k}); end

for j = 1:numel(metrics)
    metric = metrics{j};
    a = nan(height(T),1);
    if ismember(metric,T.Properties.VariableNames)
        if ~isnumeric(T.(metric)) && ~islogical(T.(metric))
            error('apt_sensitive_report:Metric','%s must be numeric.',metric);
        end
        a = double(T.(metric));
    end
    avg = nan(nGroups,1); sd = avg; se = avg; halfWidth = avg;
    nFinite = zeros(nGroups,1);
    population = valid;
    if ismember(metric,unconditionalMetrics), population = true(height(T),1); end
    for k = 1:nGroups
        rows = groupRows{k};
        values = a(rows);
        values = values(population(rows) & isfinite(values));
        nFinite(k) = numel(values);
        if ~isempty(values), avg(k) = mean(values); end
        if numel(values) >= 2
            sd(k) = std(values,0);
            se(k) = sd(k)/sqrt(numel(values));
            halfWidth(k) = 1.96*se(k);
        end
    end
    S.(['Mean',metric]) = avg;
    S.(['Std',metric]) = sd;
    S.(['SE',metric]) = se;
    S.(['CI95',metric]) = halfWidth;
    S.(['CI95Lower',metric]) = avg-halfWidth;
    S.(['CI95Upper',metric]) = avg+halfWidth;
    S.(['Nfinite',metric]) = nFinite;
end
S.CI95Method = repmat("Normal approximation: mean +/- 1.96 SE (not Student t)",nGroups,1);
R.Summary = S;
R.ValidRates = V;
R.ReportMetadata = struct( ...
    'GroupKeys',{keys}, ...
    'PosteriorMetricPopulation','Common valid snapshots: four methods for experiment 2; five methods for experiments 1 and 3', ...
    'CoreCommunityMetricPopulation','All trials with a computed finite metric, regardless of posterior Valid', ...
    'CoreCommunityMetrics',{unconditionalMetrics}, ...
    'StdDefinition','Sample standard deviation, denominator n-1; NaN for n<2', ...
    'CI95Definition','Normal approximation: mean +/- 1.96 SE; not Student t', ...
    'CI95ColumnDefinition','CI95<Metric> is the half width; Lower/Upper are interval endpoints', ...
    'NoAlarmDenominator','Attempted', ...
    'ConvergenceWarningDenominator','Valid trials with a finite ConvergenceWarning value', ...
    'RawTrialsUnchanged',true);

if isempty(out) || strlength(string(out)) == 0, return; end
out = char(string(out));
if ~isfolder(out), mkdir(out); end
writetable(R.Trials,fullfile(out,'Trials.csv'));
writetable(S,fullfile(out,'Summary.csv'));
writetable(V,fullfile(out,'ValidRates.csv'));
if isfield(R,'Settings') && istable(R.Settings)
    writetable(R.Settings,fullfile(out,'Settings.csv'));
end
if isfield(R,'CalibrationBins') && istable(R.CalibrationBins)
    writetable(R.CalibrationBins,fullfile(out,'CalibrationBins.csv'));
end
families = unique(T.Experiment,'stable');
for j = 1:numel(families)
    suffix = regexprep(char(families(j)),'[^A-Za-z0-9_-]','_');
    writetable(R.Trials(T.Experiment == families(j),:),fullfile(out,['Trials_',suffix,'.csv']));
    writetable(S(S.Experiment == families(j),:),fullfile(out,['Summary_',suffix,'.csv']));
    writetable(V(V.Experiment == families(j),:),fullfile(out,['ValidRates_',suffix,'.csv']));
    if isfield(R,'CalibrationBins') && istable(R.CalibrationBins) && ...
            ismember('Experiment',R.CalibrationBins.Properties.VariableNames)
        C = R.CalibrationBins;
        writetable(C(string(C.Experiment) == families(j),:), ...
            fullfile(out,['CalibrationBins_',suffix,'.csv']));
    end
end
end

function value = local_coordinate(T,R,rows,name)
value = NaN;
if ismember(name,T.Properties.VariableNames)
    values = double(T.(name)(rows));
    values = unique(values(isfinite(values)));
    if numel(values) > 1
        error('apt_sensitive_report:Coordinates', ...
            'One Dataset/Experiment/CoveragePolicy/SettingID/Variant group has inconsistent %s values.',name);
    end
    if ~isempty(values), value = values(1); end
elseif isfield(R,'Settings') && istable(R.Settings) && ...
        all(ismember({'SettingID',name},R.Settings.Properties.VariableNames))
    j = find(R.Settings.SettingID == T.SettingID(rows(1)),1);
    if ~isempty(j), value = double(R.Settings.(name)(j)); end
end
end
