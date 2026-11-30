function verify_clustering_grid_snapshot()
%VERIFY_CLUSTERING_GRID_SNAPSHOT Focused checks, with no APT simulation.
S=struct('TrueMask',logical([0 1 0 1 1 0 0 1 0 0]'), ...
    'TruthLabels',[0 1 0 1 2 0 0 3 0 0]', ...
    'CoverageOrder',[8 4 2 5 10 9 7 6 3 1]', ...
    'DetectionUniform',[.5 0 .5 .5 1 .5 .5 .25 .5 .5]');
original=S;
full=apt_clustering_grid_snapshot(S,1,1);
assert(isequal(full.ObservedNodes,find(S.TrueMask)));
assert(isequal(full.TrueLabels,S.TruthLabels(full.ObservedNodes)));
assert(full.ObservableK==3&&full.AlarmCount==4&&full.FalseAlarmCount==0);
assert(all(full.CoveredMask)&&all(full.NodeDetectionProbability==1));
assert(isequal(S,original),'Snapshot generation must not mutate stored draws.');

for rate=0:.1:1
    previous=zeros(0,1);
    for theta=0:.1:1
        O=apt_clustering_grid_snapshot(S,rate,theta);
        assert(all(ismember(previous,O.ObservedNodes)),'Detection snapshots are not nested.');
        assert(all(S.TrueMask(O.ObservedNodes)&O.CoveredMask(O.ObservedNodes)));
        assert(O.FalseAlarmCount==0);
        assert(sum(O.CoveredMask)==round(rate*numel(S.TrueMask)));
        assert(all(O.NodeDetectionProbability==theta*double(O.CoveredMask)));
        previous=O.ObservedNodes;
    end
end
for theta=0:.1:1
    previous=zeros(0,1);
    for rate=0:.1:1
        O=apt_clustering_grid_snapshot(S,rate,theta);
        assert(all(ismember(previous,O.ObservedNodes)),'Coverage snapshots are not nested.');
        previous=O.ObservedNodes;
    end
end
assert(isempty(apt_clustering_grid_snapshot(S,0,1).ObservedNodes));
assert(isempty(apt_clustering_grid_snapshot(S,1,0).ObservedNodes));
boundary=apt_clustering_grid_snapshot(S,.25,.5);
assert(sum(boundary.CoveredMask)==3);
assert(isequal(boundary.ObservedNodes,[2;8])); % Draw=.5 is excluded at theta=.5.
row=S;row.TrueMask=row.TrueMask';row.TruthLabels=row.TruthLabels';
row.CoverageOrder=row.CoverageOrder';row.DetectionUniform=row.DetectionUniform';
assert(isequal(apt_clustering_grid_snapshot(row,1,1),full));
bad=S;bad.CoverageOrder(1)=bad.CoverageOrder(2);
assertThrows(@()apt_clustering_grid_snapshot(bad,.7,.9),'APT:GridSnapshotPermutation');
bad=S;bad.TruthLabels(1)=1;
assertThrows(@()apt_clustering_grid_snapshot(bad,.7,.9),'APT:GridSnapshotTruth');
bad=S;bad.DetectionUniform(end)=[];
assertThrows(@()apt_clustering_grid_snapshot(bad,.7,.9),'APT:GridSnapshotDimensions');
fprintf('Paired grid snapshot checks passed.\n');
end

function assertThrows(f,identifier)
try
    f();
catch failure
    assert(strcmp(failure.identifier,identifier), ...
        'Expected %s, received %s.',identifier,failure.identifier);
    return;
end
error('APT:ExpectedError','Expected %s.',identifier);
end
