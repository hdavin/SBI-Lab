function E=apt_sensitive_network(N,sourcePhi,sourcePsi,c,seed)
% Connected synthetic geometric mesh for the MSE size sensitivity experiment.
% This generates a NEW network, rather than resizing the original dataset.
% Constant spatial density and radius keep expected local degree comparable.
% Radius queries use spatial bins; no dense N-by-N distance matrix is formed.
% Paired empirical resampling preserves the source attributes' association.
validateattributes(N,{'numeric'},{'scalar','integer','finite','>=',3});
validateattributes(seed,{'numeric'}, ...
    {'scalar','integer','finite','nonnegative','<=',2^32-1});
assert(isstruct(c)&&isscalar(c)&&isfield(c,'Base'), ...
    'APT:RuntimeNetworkOptions','c.Base must contain apt_config options.');
if ~isfield(c,'TargetMeanDegree'),c.TargetMeanDegree=6;end
validateattributes(c.TargetMeanDegree,{'numeric'}, ...
    {'scalar','real','finite','positive'});
validateattributes(sourcePhi,{'numeric'}, ...
    {'vector','real','nonempty','finite','nonnegative'});
validateattributes(sourcePsi,{'numeric'}, ...
    {'vector','real','nonempty','finite','>=',0,'<=',1});
sourcePhi=double(sourcePhi(:));sourcePsi=double(sourcePsi(:));
assert(numel(sourcePhi)==numel(sourcePsi), ...
    'APT:RuntimeNetworkAttributes','Source attribute vectors must have equal length.');

rs=RandStream('mt19937ar','Seed',seed);
side=sqrt(double(N));
positions=side*rand(rs,N,2);
radius=sqrt(c.TargetMeanDegree/pi);
% At most approximately N bins, including unusually small requested radii.
binWidth=max(radius,side/ceil(sqrt(double(N))));
binSide=max(1,ceil(side/binWidth));
binXY=min(binSide,1+floor(positions/binWidth));
binID=binXY(:,1)+binSide*(binXY(:,2)-1);
bins=cell(binSide^2,1);
[sortedBin,order]=sort(binID);
first=[1;find(diff(sortedBin))+1];last=[first(2:end)-1;N];
for j=1:numel(first)
    bins{sortedBin(first(j))}=order(first(j):last(j));
end

rows=cell(N,1);columns=cell(N,1);
for i=1:N
    x=max(1,binXY(i,1)-1):min(binSide,binXY(i,1)+1);
    y=max(1,binXY(i,2)-1):min(binSide,binXY(i,2)+1);
    [xx,yy]=ndgrid(x,y);
    nearby=xx(:)+binSide*(yy(:)-1);
    candidates=vertcat(bins{nearby});
    candidates=candidates(candidates>i); % Each undirected edge is stored once.
    delta=positions(candidates,:)-positions(i,:);
    candidates=candidates(sum(delta.^2,2)<=radius^2);
    rows{i}=repmat(i,numel(candidates),1);columns{i}=candidates;
end
from=vertcat(rows{:});to=vertcat(columns{:});
A=spones(sparse([from;to],[to;from],1,N,N));
originalEdges=nnz(A)/2;
[components,componentSizes]=conncomp(graph(A));
componentCount=numel(componentSizes);
added=zeros(max(0,componentCount-1),2);addedLengths=zeros(size(added,1),1);

if componentCount>1
    % Every Euclidean MST edge lies in the planar Delaunay triangulation.
    % Constructing its sparse edge graph avoids all-pairs distance storage.
    triangulation=delaunayTriangulation(positions);
    candidateEdges=edges(triangulation);
    lengths=sqrt(sum((positions(candidateEdges(:,1),:)- ...
        positions(candidateEdges(:,2),:)).^2,2));
    tree=minspantree(graph(candidateEdges(:,1),candidateEdges(:,2),lengths,N));
    assert(numedges(tree)==N-1,'APT:RuntimeNetworkMST', ...
        'The Delaunay edge graph must admit a spanning tree.');
    [~,sorted]=sort(tree.Edges.Weight);
    treeEdges=tree.Edges.EndNodes(sorted,:);
    treeLengths=tree.Edges.Weight(sorted);
    parent=1:componentCount;used=0;
    for j=1:size(treeEdges,1)
        left=components(treeEdges(j,1));right=components(treeEdges(j,2));
        while parent(left)~=left
            parent(left)=parent(parent(left));left=parent(left);
        end
        while parent(right)~=right
            parent(right)=parent(parent(right));right=parent(right);
        end
        if left==right,continue;end
        parent(right)=left;used=used+1;
        added(used,:)=treeEdges(j,:);addedLengths(used)=treeLengths(j);
        if used==componentCount-1,break;end
    end
    assert(used==componentCount-1,'APT:RuntimeNetworkConnection', ...
        'Euclidean MST connectors did not connect all radius-graph components.');
    A=spones(A+sparse([added(:,1);added(:,2)], ...
        [added(:,2);added(:,1)],1,N,N));
end

assert(all(conncomp(graph(A))==1),'APT:RuntimeNetworkConnection', ...
    'The generated network must be connected.');
indices=randi(rs,numel(sourcePhi),N,1);
E=apt_community('prepare',A,sourcePhi(indices),sourcePsi(indices),c.Base);
E.ScopeGraph=apt_scope_graph(A);
E.Positions=positions;
E.AttributeSourceIndices=indices;
degree=full(sum(A,2));
E.Generation=struct('Seed',seed,'TargetMeanDegree',c.TargetMeanDegree, ...
    'Radius',radius,'Area',side^2,'OriginalRadiusEdges',originalEdges, ...
    'OriginalComponents',componentCount,'AddedLinks',size(added,1), ...
    'AddedLinkEndpoints',added,'AddedLinkLengths',addedLengths, ...
    'ActualMeanDegree',mean(degree),'MinimumDegree',min(degree), ...
    'MaximumDegree',max(degree),'Connected',true, ...
    'Topology',"Uniform random geometric mesh with Euclidean MST connectors", ...
    'Attributes',"Paired empirical resampling with replacement");
end
