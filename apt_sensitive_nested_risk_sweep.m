function R=apt_sensitive_nested_risk_sweep(R,E,fit,context,c,name,workers,resultFile)
%APT_SENSITIVE_NESTED_RISK_SWEEP Experiment 2, checkpointed per snapshot.
% One maximum K=1 attack per independent trial, with connected acquisition-
% order prefixes and fixed coverage/detection draws across all fractions.
% Models are independently fitted at 5% and fixed across fractions/policies.
conditions=R.Settings(string(R.Settings.Experiment)=="risk_loss_fraction",:);
assert(~isempty(conditions)&&isfield(fit,'Baselines'), ...
 'APT:NestedRiskFit','Experiment 2 needs settings and a fixed clean SBI/baseline fit.');
assert(all(conditions.K==1 & conditions.Rate==.7 & conditions.Theta==.9 & ...
 conditions.FalseAlarmRate==0),'APT:NestedRiskProtocol','Invalid nested-risk observation protocol.');
seed=apt_sensitive_seed(c.RiskSeed,name);cc=c;cc.Orders=context.Orders;
cc.Rate=.7;cc.Theta=.9;
attackDir=fullfile(c.OutputRoot,'NestedRisk','Trajectories',name);
caseDir=fullfile(c.OutputRoot,'NestedRisk','Cases',name);
if ~isfolder(attackDir),mkdir(attackDir);end
if ~isfolder(caseDir),mkdir(caseDir);end
R.RiskProtocol=struct('Attack','One maximum attack; connected acquisition-order prefixes', ...
 'Detection','Fixed coverage and per-device IDS draws within a trial', ...
 'Methods',{{'RWR','LGC','BAG','SBI'}},'K',1,'CoverageRate',.7, ...
 'DetectionProbability',.9,'FalseAlarmProbability',0,'Trials',c.RiskTrials, ...
 'RootSeed',c.RiskSeed,'Fractions',c.LossFractionValues, ...
 'Metric','sum(p_i*phi_i) over D_i=0 and y_i=1; no network-size normalization', ...
 'Training','Independent clean 5% fits, fixed across all fractions and policies');
attacks=cell(c.RiskTrials,1);audits=cell(c.RiskTrials,1);
parfor (q=1:c.RiskTrials,workers)
 [attacks{q},audits{q}]=prepareTrajectory(E,cc,name,q,seed,attackDir);
end
if ~isfield(R,'TrajectoryAudit'),R.TrajectoryAudit=table;end
if ~isempty(R.TrajectoryAudit)
 R.TrajectoryAudit(string(R.TrajectoryAudit.Dataset)==string(name),:)=[];
end
R.TrajectoryAudit=[R.TrajectoryAudit;vertcat(audits{:})];
writetable(R.TrajectoryAudit,fullfile(c.OutputRoot,'TrajectoryAudit.csv'));

% Rehydrate per-case files even if a previous process stopped before merging
% its last batch into Results_sensitive.mat. Never infer a saved case again.
nSettings=height(conditions);pieces=cell(c.RiskTrials*nSettings,1);pending=[];
for q=1:c.RiskTrials
 for j=1:nSettings
  ix=(q-1)*nSettings+j;settingID=conditions.SettingID(j);
  file=caseFile(caseDir,q,settingID);
  if isfile(file)
   D=load(file,'result');rows=D.result.Rows;
   assert(height(rows)==4&&all(rows.Trial==q & rows.SettingID==settingID & ...
    string(rows.Dataset)==string(name) & string(rows.Experiment)=="risk_loss_fraction")&& ...
    isequal(sort(string(rows.Variant)),sort(["RWR";"LGC";"BAG";"SBI"])), ...
    'APT:NestedRiskCheckpoint','Cached case identity or method set does not match.');
   pieces{ix}=rows;
  else
   pending(end+1)=ix; %#ok<AGROW>
  end
 end
end
R=mergeDataset(R,pieces,name);checkpoint(R,resultFile);
for first=1:c.RiskBatchSize:numel(pending)
 ids=pending(first:min(numel(pending),first+c.RiskBatchSize-1));
 results=cell(numel(ids),1);batchTimer=tic;
 parfor (z=1:numel(ids),workers)
  ix=ids(z);q=floor((ix-1)/nSettings)+1;j=mod(ix-1,nSettings)+1;
  setting=table2struct(conditions(j,:));
  result=apt_nested_risk_case(E,fit,attacks{q},setting,q,seed,cc,name);
  hidden=result.TrueMask & ~result.AlarmMask;
  result.ProbabilityNodeIDs=find(hidden);result.P=result.P(hidden,:);
  result.ProbabilityScope="Unreported AND truly compromised devices only";
  saveCase(result,caseFile(caseDir,q,setting.SettingID));
  results{z}=result.Rows;
 end
 for z=1:numel(ids),pieces{ids(z)}=results{z};end
 R=mergeDataset(R,pieces,name);checkpoint(R,resultFile);
 fprintf('  Nested risk %s: %d/%d snapshots saved; batch %.1fs.\n', ...
  name,sum(~cellfun(@isempty,pieces)),numel(pieces),toc(batchTimer));
end
assert(all(~cellfun(@isempty,pieces)),'APT:NestedRiskIncomplete','Some nested snapshots are missing.');
key=string(name)+"/risk_loss_fraction";
if ~ismember(key,string(R.CompletedGroups)),R.CompletedGroups(end+1,1)=key;end
R=apt_sensitive_report(R,c.OutputRoot);checkpoint(R,resultFile);
end

function [S,audit]=prepareTrajectory(E,c,name,q,seed,folder)
attackSeed=apt_sensitive_seed(seed,sprintf('nested_attack_q%d',q));
file=fullfile(folder,sprintf('trajectory_%04d.mat',q));
if isfile(file)
 D=load(file,'S');S=D.S;
 assert(S.Seed==attackSeed&&S.TrueK==1&&numel(S.TrueMask)==E.N&& ...
  sum(S.TrueMask)==max(1,round(max(c.LossFractionValues)*E.N)), ...
  'APT:NestedRiskTrajectory','Cached trajectory mismatch.');
else
 F=E;F.Sim.nodesPerCampaign=max(1,round(max(c.LossFractionValues)*E.N));
 S=apt_community('simulate',F,1,attackSeed);
 temporary=[file '.next.mat'];save(temporary,'S','-v7');movefile(temporary,file,'f');
end
prev=false(E.N,1);oldAlarm=struct;oldHidden=struct;covered=struct;
coverageSeed=apt_sensitive_seed(seed,sprintf('nested_coverage_q%d',q));
for fraction=c.LossFractionValues
 T=apt_nested_risk_snapshot(S,fraction);
 assert(all(~prev|T.TrueMask),'Attack sets are not nested.');prev=T.TrueMask;
 assert(isequal(T.AlarmUniform,S.AlarmUniform),'Detection draws changed.');
 for policy=string(c.CoveragePolicies)
  O=apt_observe_coverage(T,c.Rate,c.Theta,coverageSeed,c.Orders.(policy));
  mask=false(E.N,1);mask(O.ObservedNodes)=true;hidden=T.TrueMask&~mask;
  if isfield(oldAlarm,policy)
   assert(all(~oldAlarm.(policy)|mask)&&all(~oldHidden.(policy)|hidden),'Non-nested observations.');
   assert(isequal(covered.(policy),O.CoveredMask),'Coverage changed across fractions.');
  end
  oldAlarm.(policy)=mask;oldHidden.(policy)=hidden;covered.(policy)=O.CoveredMask;
 end
end
audit=table(string(name),q,attackSeed,coverageSeed,S.Campaigns{1}.Source, ...
 E.N,sum(S.TrueMask),true,true,true,true, ...
 'VariableNames',{'Dataset','Trial','AttackSeed','CoverageSeed','SourceNode','NodeCount', ...
 'MaximumCompromisedCount','NestedTruth','NestedAlarms','NestedHidden','FixedCoverageAndDraws'});
end

function R=mergeDataset(R,pieces,name)
if ~isempty(R.Trials)
 mask=string(R.Trials.Dataset)==string(name) & string(R.Trials.Experiment)=="risk_loss_fraction";
 R.Trials(mask,:)=[];
end
present=pieces(~cellfun(@isempty,pieces));
if ~isempty(present),R.Trials=apt_sensitive_append_rows(R.Trials,vertcat(present{:}));end
if isempty(R.Trials),R.RiskCompletedCases=0;
else,R.RiskCompletedCases=sum(string(R.Trials.Experiment)=="risk_loss_fraction")/4;end
end

function file=caseFile(folder,q,settingID)
file=fullfile(folder,sprintf('trial_%04d_setting_%03d.mat',q,settingID));
end

function checkpoint(R,file)
temporary=[char(file) '.next.mat'];save(temporary,'R','-v7.3');movefile(temporary,file,'f');
end

function saveCase(result,file)
temporary=[file '.next.mat'];save(temporary,'result','-v7');movefile(temporary,file,'f');
end
