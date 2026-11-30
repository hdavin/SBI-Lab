function M=apt_clustering_partition_metrics(truth,pred)
%APT_CLUSTERING_PARTITION_METRICS Label-invariant partition agreement.
% M=apt_clustering_partition_metrics(truth,pred) returns ARI, NMI and
% PairwiseF1. Labels may be arbitrary finite numbers (including zero),
% logical values, strings, categorical values, or cell arrays of character
% vectors. Missing labels are rejected. Row/column orientation is ignored.
%
% The caller chooses the evaluation population before calling this helper.
% For the false-alarm experiment, all alarms enter clustering, whereas the
% primary partition metrics use only genuinely compromised alarm devices.
% Fewer than two evaluated devices gives NaN for every metric. Two matching
% singleton partitions have PairwiseF1=1, since both contain no same-group
% pairs. NMI uses the arithmetic mean of the two partition entropies.
%
% A sparse contingency table avoids constructing an n-by-n pair matrix.

t=labelCodes(truth,'truth');
p=labelCodes(pred,'pred');
if numel(t)~=numel(p)
    error('APT:PartitionMetricLength','Truth and prediction lengths differ.');
end
M=struct('ARI',nan,'NMI',nan,'PairwiseF1',nan);
n=numel(t);
if n<2,return;end

nt=max(t);np=max(p);
C=sparse(t,p,1,nt,np);
trueSizes=full(sum(C,2));
predSizes=full(sum(C,1))';
[row,col,counts]=find(C);
% MATLAB preserves row orientation for find() on a sparse row vector.
% Keep every contingency coordinate/count column-shaped to avoid implicit
% expansion when one of the partitions contains a single community.
row=row(:);col=col(:);counts=counts(:);
choose2=@(x)x.*(x-1)/2;
tp=sum(choose2(counts));
truePairs=sum(choose2(trueSizes));
predPairs=sum(choose2(predSizes));
totalPairs=choose2(n);

pairDenominator=truePairs+predPairs;
if pairDenominator==0
    M.PairwiseF1=1;
else
    M.PairwiseF1=2*tp/pairDenominator;
end

expected=truePairs*predPairs/totalPairs;
maximum=.5*(truePairs+predPairs);
denominator=maximum-expected;
if abs(denominator)<=eps(max(1,maximum))*8
    % Every nonempty true/predicted group must correspond one-to-one.
    M.ARI=double(nt==np && nnz(C)==nt);
else
    M.ARI=(tp-expected)/denominator;
end

q=counts/n;
pt=trueSizes/n;pp=predSizes/n;
mi=sum(q.*log(q./(pt(row).*pp(col))));
ht=-sum(pt.*log(pt));hp=-sum(pp.*log(pp));
if ht+hp<=eps
    M.NMI=1;
else
    M.NMI=2*mi/(ht+hp);
end

% Only guard floating-point roundoff at the metric bounds.
M.ARI=max(-1,min(1,M.ARI));
M.NMI=max(0,min(1,M.NMI));
M.PairwiseF1=max(0,min(1,M.PairwiseF1));
end

function code=labelCodes(labels,name)
supported=isnumeric(labels)||islogical(labels)||isstring(labels)|| ...
    iscategorical(labels)||iscellstr(labels);
if ~supported || (~isempty(labels)&&~isvector(labels))
    error('APT:PartitionMetricLabels','%s must be a supported label vector.',name);
end
labels=labels(:);
if isnumeric(labels)||islogical(labels)
    if ~isreal(labels)||any(~isfinite(labels))
        error('APT:PartitionMetricLabels','%s labels must be finite and real.',name);
    end
elseif any(ismissing(labels))
    error('APT:PartitionMetricLabels','%s labels must not be missing.',name);
end
if isempty(labels),code=zeros(0,1);return;end
[~,~,code]=unique(labels);
code=double(code(:));
end
