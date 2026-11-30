function fit=apt_fit_scope_baselines(E,cases,c,seed)
% Same independent training snapshots as SBI; minimize mean snapshot MSE.
fit=struct;means=cellfun(@(x)mean(x.Attack.TrueMask),cases);prevalence=mean(means);
% RWR/LGC use fixed alpha: no training labels or MSE-based tuning.
fit.RWR=struct('Alpha',c.DiffusionAlpha);fit.LGC=struct('Alpha',c.DiffusionAlpha);
best=inf;rows=[];
for edge=c.BAG.EdgeValues
 for scale=c.BAG.PriorScaleValues
  model=struct('Edge',edge,'PriorScale',scale,'Prevalence',prevalence,'Particles',c.BAG.Particles,'Steps',c.BAG.Steps);
  scores=nan(numel(cases),1);
  for j=1:numel(cases)
   C=cases{j};O=C.Observation;alarm=false(E.N,1);alarm(O.ObservedNodes)=true;
   opt=struct;
   if isfield(O,'FalseAlarmProbability'),opt.FalseAlarmProbability=O.FalseAlarmProbability;end
   if isfield(O,'CoveredMask'),opt.CoveredMask=O.CoveredMask;end
   Q=apt_scope_baseline('BAGPF',E.A,E.psi,alarm,O.NodeDetectionProbability,model,seed+j,opt);
   if Q.Status=="OK" && any(~alarm),scores(j)=mean((Q.P(~alarm)-C.Attack.TrueMask(~alarm)).^2);end
  end
  value=mean(scores,'omitnan');rows=[rows;edge scale value]; %#ok<AGROW>
  if value<best,best=value;model.TrainingMSE=value;fit.BAGPF=model;end
 end
end
assert(isfield(fit,'BAGPF'),'No valid BAGPF training snapshots.');
fit.BAGPF.Candidates=array2table(rows,'VariableNames',{'Edge','PriorScale','TrainingMSE'});
fprintf('  BAG training MSE %.6f (particle approximation)\n',best);
end
