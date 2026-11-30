function fit=apt_runtime_fit(E,c,workers)
% Train once on an independent reference graph; transfer fixed models across N.
% Timing experiment needs probability estimates only, so no decision threshold.
if nargin<3,workers=0;end
nt=c.TrainingTrials;cases=cell(nt,1);F=E;F.ScopeGraph=apt_scope_graph(F.A);
F.Sim.nodesPerCampaign=max(1,round(c.Fraction*F.N));
parfor (q=1:nt,workers)
 seed=apt_runtime_seed(c.Seed,'runtime-training',q);
 S=apt_community('simulate',F,1,seed);
 rate=c.TrainingRates(1+mod(q-1,numel(c.TrainingRates)));
 O=apt_observe_coverage(S,rate,c.Theta,apt_runtime_seed(seed,'coverage'),[]);
 cases{q}=struct('Attack',S,'Observation',O);
end
grid=apt_training_grid(struct('DatasetTraining',struct('Synthetic',c.TrainingGrid)),'Synthetic');
ng=size(grid,1);values=nan(ng*nt,1);statuses=strings(ng*nt,1);
fprintf('Runtime reference training: N=%d, %d attacks, %d SBI candidates.\n',E.N,nt,ng);
progress=apt_parallel_progress('Runtime SBI training',ng*nt,workers);
parfor (job=1:ng*nt,workers)
 [gi,q]=ind2sub([ng nt],job);C=cases{q};O=C.Observation;opt=c.Posterior;
 opt.Seed=apt_runtime_seed(c.Seed,'runtime-training-posterior',q);
 Q=apt_scope_posterior(F.ScopeGraph,F.Utility,O.ObservedNodes, ...
  ones(numel(O.ObservedNodes),1),O.NodeDetectionProbability, ...
  struct('Beta',grid(gi,1),'Lambda',grid(gi,2)),opt);
 hidden=true(F.N,1);hidden(O.ObservedNodes)=false;statuses(job)=Q.Status;
 if Q.Status=="OK"&&any(hidden)&&all(isfinite(Q.P))
  values(job)=mean((Q.P(hidden)-double(C.Attack.TrueMask(hidden))).^2);
 end
 if ~isempty(progress),send(progress,1);end
end
values=reshape(values,ng,nt);common=all(isfinite(values),1);
assert(any(common),'APT:RuntimeTraining','No common valid reference training snapshots.');
loss=mean(values(:,common),2);[~,best]=min(loss);
candidates=table(grid(:,1),grid(:,2),loss,repmat(sum(common),ng,1), ...
 'VariableNames',{'Beta','Lambda','TrainingMSE','CommonValidTrials'});
fit=struct('Parameters',struct('Beta',grid(best,1),'Lambda',grid(best,2)), ...
 'Candidates',candidates,'TrainingMSE',values,'TrainingStatuses',reshape(statuses,ng,nt), ...
 'CommonTrainingMask',common,'ReferenceN',F.N,'ReferenceGeneration',F.Generation, ...
 'TrainingSource',"Independent generated reference network; fixed across test sizes");
fit.Baselines=apt_fit_scope_baselines(F,cases,c.Base,apt_runtime_seed(c.Seed,'runtime-baseline-fit'));
fprintf('Runtime fixed beta=%.6g, lambda=%.6g; BAG particles=%d, steps=%d.\n', ...
 fit.Parameters.Beta,fit.Parameters.Lambda,fit.Baselines.BAGPF.Particles,fit.Baselines.BAGPF.Steps);
end
