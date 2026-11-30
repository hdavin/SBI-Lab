function O=apt_observe_coverage(S,rate,theta,coverageSeed,order)
% 先均匀随机选择固定比例的覆盖节点，再在已受损且已覆盖的节点上产生报警。
% 同一攻击跨rate使用同一个coverageSeed，覆盖集合嵌套；不同攻击使用独立种子。
% RandStream为局部随机流，不改变模拟攻击或推断使用的全局随机流。
validateattributes(rate,{'numeric'},{'scalar','finite','>=',0,'<=',1});
validateattributes(theta,{'numeric'},{'scalar','finite','>=',0,'<=',1});
n=numel(S.TrueMask);
stream=RandStream('mt19937ar','Seed',coverageSeed);
if nargin<5||isempty(order)
 order=randperm(stream,n);
else
 order=order(:);assert(numel(order)==n && isequal(sort(order),(1:n)'), ...
  'Coverage order must be a permutation of all node indices.');
end
covered=false(n,1);covered(order(1:round(rate*n)))=true;
nodeTheta=theta*double(covered);
O=apt_community('observe',S,nodeTheta);
O.Rate=rate;O.ActualRate=mean(covered);O.Theta=theta;
O.CoveredCount=sum(covered);O.CoveredMask=covered;
O.NodeDetectionProbability=nodeTheta;O.CoverageSeed=coverageSeed;
end
