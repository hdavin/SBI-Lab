function Q=apt_scope_baseline(method,A,psi,alarm,theta,model,seed,opt)
% Adapted snapshot baselines. No test truth, origins or compromise order used.
% Optional known-FPR observation model; omitted/all-zero rates retain the
% original benchmark calculations exactly. RWR/LGC remain fixed-alpha,
% max-normalized diffusion heuristics, without supervised calibration.
A=sparse(A);n=size(A,1);alarm=logical(alarm(:));theta=theta(:);
if nargin<8||isempty(opt),opt=struct;end
[knownFP,ell1,ell0]=observationLikelihoods(n,alarm,theta,opt);
Q=struct('P',double(alarm),'Status',"OK",'ESS',nan);
if knownFP,Q.ObservationModel="KnownFalseAlarmProbability";end
if ~any(alarm),Q.Status="NoObservedActivity";return;end
switch string(method)
 case {"RWR","LGC"}
  d=max(full(sum(A,2)),1);
  if string(method)=="RWR",W=A*spdiags(1./d,0,n,n);y=double(alarm)/sum(alarm);
  else,W=spdiags(1./sqrt(d),0,n,n)*A*spdiags(1./sqrt(d),0,n,n);y=double(alarm);end
  z=y;
  for it=1:500
   next=model.Alpha*(W*z)+(1-model.Alpha)*y;
   if norm(next-z,inf)<1e-10,z=next;break;end
   z=next;
  end
  z=z/max(max(z),eps);
  % Fixed normalization is a score-to-[0,1] convention, not learned calibration.
  prior=min(1-eps,max(0,z));
  if knownFP
   numerator=prior.*ell1;
   denominator=numerator+(1-prior).*ell0;
   assert(all(denominator>0),'APT:BaselineImpossibleObservation', ...
    'An IDS outcome has zero probability under both compromise states.');
   Q.P=numerator./denominator;
  else
   Q.P=prior.*(1-theta)./max(1-prior.*theta,eps);Q.P(alarm)=1;
  end
 case "BAGPF"
  % Persistent OR transitions; final-step evidence-guided importance proposal.
  % Particle approximation, NOT the exact MMSE algorithm of the cited BAG paper.
  rs=RandStream('mt19937ar','Seed',seed);np=model.Particles;
  X=false(n,np);edge=min(.99,max(0,model.Edge*psi(:)));
  rho=max(1e-8,min(.2,model.PriorScale*model.Prevalence/(model.Steps+1) / ...
   (1+model.Edge*mean(full(sum(A,2))))^(model.Steps/2)));
  for step=1:model.Steps
   q=double(X)+(1-double(X)).*(1-(1-rho)*(1-edge).^full(A*double(X)));
   if step<model.Steps,X=rand(rs,n,np)<q;end
  end
  if knownFP
   % Given the preceding particle, final transitions factor across nodes.
   % Propose from the exact local Bernoulli posterior. Each particle's
   % importance correction is the product of its evidence normalizers.
   numerator=q.*ell1;
   normalizer=numerator+(1-q).*ell0;
   proposal=zeros(size(q));positive=normalizer>0;
   proposal(positive)=numerator(positive)./normalizer(positive);
   X=rand(rs,n,np)<proposal;
   logw=sum(log(normalizer),1);
   if ~any(isfinite(logw))
    Q.P=nan(n,1);Q.Status="ImpossibleObservation";return;
   end
  else
   X=rand(rs,n,np)<q;X(alarm,:)=true;
   hard=~alarm & theta==1;X(hard,:)=false;
   logw=sum(log(max(q(alarm,:),realmin)),1)+sum(log(max(1-q(hard,:),realmin)),1);
   soft=~alarm & theta<1;
   logw=logw+log1p(-theta(soft))'*double(X(soft,:));
  end
  w=exp(logw-max(logw));w=w/sum(w);
  Q.P=double(X)*w';
  if ~knownFP,Q.P(alarm)=1;end
  Q.ESS=1/sum(w.^2);
 otherwise,error('Unknown baseline %s',method);
end
Q.P=max(0,min(1,Q.P));
end

function [knownFP,ell1,ell0]=observationLikelihoods(n,alarm,theta,opt)
assert(isstruct(opt)&&isscalar(opt),'APT:BaselineOptions','Options must be a scalar structure.');
zeta=0;
if isfield(opt,'FalseAlarmProbability'),zeta=double(opt.FalseAlarmProbability(:));end
validateattributes(zeta,{'numeric'},{'nonempty','vector','real','finite','>=',0,'<=',1});
if isscalar(zeta),zeta=repmat(zeta,n,1);end
assert(numel(zeta)==n,'APT:BaselineObservation','FalseAlarmProbability must be scalar or length N.');
knownFP=any(zeta>0);ell1=[];ell0=[];
if ~knownFP,return;end
assert(numel(theta)==n&&all(isfinite(theta)&theta>=0&theta<=1), ...
 'APT:BaselineObservation','Detection probabilities must be finite and length N.');
assert(numel(alarm)==n,'APT:BaselineObservation','Alarm mask must have length N.');
if isfield(opt,'CoveredMask')
 covered=opt.CoveredMask(:);
 assert(numel(covered)==n&&all(isfinite(double(covered)))&&all(covered==0|covered==1), ...
  'APT:BaselineObservation','CoveredMask must be a binary vector of length N.');
 covered=logical(covered);
else
 covered=theta>0;
end
assert(~any(alarm&~covered),'APT:BaselineObservation','An uncovered device cannot generate an IDS alarm.');
ell1=ones(n,1);ell0=ones(n,1);
positive=covered&alarm;negative=covered&~alarm;
ell1(positive)=theta(positive);ell0(positive)=zeta(positive);
ell1(negative)=1-theta(negative);ell0(negative)=1-zeta(negative);
assert(~any(ell1==0&ell0==0),'APT:BaselineImpossibleObservation', ...
 'An IDS outcome has zero probability under both compromise states.');
end
