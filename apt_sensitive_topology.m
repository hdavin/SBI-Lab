function [F,actual]=apt_sensitive_topology(E,rate,c,seed)
% Add spurious observed links without removing any real link or device.
% Attack generation always uses E (the true graph), not F (the inferred graph).
% Reusing the seed makes the added-edge sets nested as rate increases.
F=E;actual=0;if rate==0,return;end
n=E.N;m=nnz(E.A)/2;
target=min(round(rate*m),n*(n-1)/2-m);
if target==0,return;end
B=E.A;stream=RandStream('mt19937ar','Seed',seed);added=0;attempts=0;
while added<target
 i=randi(stream,n);j=randi(stream,n);attempts=attempts+1;
 if i~=j && B(i,j)==0,B(i,j)=1;B(j,i)=1;added=added+1;end
 assert(attempts<max(10000,1000*target),'APT:TopologySampling','Cannot sample requested nonedges.');
end
F=apt_community('prepare',B,E.phi,E.psi,c.Base);
F.ScopeGraph=apt_scope_graph(B);actual=added/m;
end
