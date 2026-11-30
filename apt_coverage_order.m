function order=apt_coverage_order(E,policy)
% Ranking uses topology/attributes only, never attack or alarm ground truth.
policy=string(policy);
switch policy
 case "Uniform",order=[];return;
 case "Degree",score=full(sum(E.A~=0,2));
 case "Betweenness",score=centrality(graph(E.A~=0),'betweenness');
 case "Attractiveness",score=E.Utility(:);
 otherwise,error('Unknown coverage policy: %s',policy);
end
assert(numel(score)==E.N && all(isfinite(score)),'Invalid coverage ranking.');
[~,order]=sortrows([-double(score(:)),(1:E.N)'],[1 2]);
end
