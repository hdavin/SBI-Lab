function O=apt_clustering_grid_snapshot(S,coverage,detection)
%APT_CLUSTERING_GRID_SNAPSHOT Reconstruct a paired, zero-false-alarm snapshot.
% S stores one attack and fixed random draws: TrueMask, TruthLabels,
% CoverageOrder (a permutation of all devices), and DetectionUniform.
% Each call selects the first round(coverage*N) devices in that permutation
% and reports covered compromised devices whose fixed draw is below detection.
% There is no resampling or conditioning on alarm count or visible campaigns.
% Endpoint detection=1 reports every covered compromised device, including
% a supplied test draw equal to one. Ground truth only generates observations.
required={'TrueMask','TruthLabels','CoverageOrder','DetectionUniform'};
assert(isstruct(S)&&isscalar(S)&&all(isfield(S,required)), ...
    'APT:GridSnapshotInput','S must contain all four snapshot inputs.');
validateattributes(coverage,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
validateattributes(detection,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
validateattributes(S.TrueMask,{'logical','numeric'},{'vector','nonempty','binary'});
validateattributes(S.TruthLabels,{'numeric'},{'real','finite','vector','integer','nonnegative'});
validateattributes(S.CoverageOrder,{'numeric'},{'real','finite','vector','integer','positive'});
validateattributes(S.DetectionUniform,{'numeric'},{'real','finite','vector','>=',0,'<=',1});
truthMask=logical(S.TrueMask(:));truthLabels=double(S.TruthLabels(:));
order=double(S.CoverageOrder(:));draw=double(S.DetectionUniform(:));
n=numel(truthMask);
assert(numel(truthLabels)==n&&numel(order)==n&&numel(draw)==n, ...
    'APT:GridSnapshotDimensions','Snapshot input lengths differ.');
assert(isequal(sort(order),(1:n)'), ...
    'APT:GridSnapshotPermutation','CoverageOrder must permute all device IDs.');
assert(isequal(truthMask,truthLabels>0), ...
    'APT:GridSnapshotTruth','TrueMask and positive campaign labels disagree.');
covered=false(n,1);covered(order(1:round(coverage*n)))=true;
detected=draw<detection;
if detection==1,detected=true(n,1);end
nodes=find(truthMask&covered&detected);
O=struct('ObservedNodes',nodes,'TrueLabels',truthLabels(nodes), ...
    'CoveredMask',covered,'NodeDetectionProbability',detection*double(covered), ...
    'ActualRate',mean(covered),'AlarmCount',numel(nodes), ...
    'ObservableK',numel(unique(truthLabels(nodes))),'FalseAlarmCount',0);
end
