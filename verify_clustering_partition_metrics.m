function verify_clustering_partition_metrics()
%VERIFY_CLUSTERING_PARTITION_METRICS Focused checks; no APT simulation.
tol=1e-12;

% Labels and row/column orientation must not affect agreement.
M=apt_clustering_partition_metrics([0 0 -7 -7 100 100], ...
    ["alpha";"alpha";"gamma";"gamma";"beta";"beta"]);
assertMetrics(M,[1 1 1],tol);

% Trivial partitions have well-defined agreement for n>=2.
assertMetrics(apt_clustering_partition_metrics([0 0 0 0],[9 9 9 9]), ...
    [1 1 1],tol);
assertMetrics(apt_clustering_partition_metrics([0 4 -8],[9 7 5]), ...
    [1 1 1],tol);
assertMetrics(apt_clustering_partition_metrics([0 0 0 0],[1 2 3 4]), ...
    [0 0 0],tol);

% Crossed pairs give a known negative adjusted Rand index.
assertMetrics(apt_clustering_partition_metrics([1 1 2 2],[1 2 1 2]), ...
    [-.5 0 0],tol);

% No pairwise evidence: leave all metrics undefined for the caller to handle.
for labels={zeros(0,1),0}
    M=apt_clustering_partition_metrics(labels{1},labels{1});
    assert(all(isnan([M.ARI M.NMI M.PairwiseF1])));
end

% Reject malformed populations rather than silently truncating labels.
assertThrows(@()apt_clustering_partition_metrics([1 2],1), ...
    'APT:PartitionMetricLength');
assertThrows(@()apt_clustering_partition_metrics([1 nan],[1 2]), ...
    'APT:PartitionMetricLabels');
assertThrows(@()apt_clustering_partition_metrics(ones(2),ones(2)), ...
    'APT:PartitionMetricLabels');

% A large relabelled partition exercises the sparse path without n^2 storage.
labels=mod((1:100000)',17);
assertMetrics(apt_clustering_partition_metrics(labels,100-labels), ...
    [1 1 1],tol);
fprintf('Partition metric checks passed.\n');
end

function assertMetrics(M,expected,tol)
actual=[M.ARI M.NMI M.PairwiseF1];
assert(all(abs(actual-expected)<=tol), ...
    'Unexpected [ARI NMI F1]: %s.',mat2str(actual,16));
end

function assertThrows(f,identifier)
try
    f();
catch err
    assert(strcmp(err.identifier,identifier), ...
        'Expected %s; received %s.',identifier,err.identifier);
    return;
end
error('APT:ExpectedError','Expected %s to be raised.',identifier);
end
