function R=main_robustness_hidden_risk_loss(out)
% Actual risk loss from truly compromised devices without IDS alarms.
% Reuses the attack and IDS seeds from main_robustness_imperfect_rationality.
if nargin<1||isempty(out)
    out=fullfile(fileparts(mfilename('fullpath')), ...
        ['Robustness_HiddenRiskLoss_' char(datetime('now','Format','yyyyMMdd'))]);
end
root=fileparts(mfilename('fullpath'));
base=apt_config(struct('UseParallel',true,'ParallelWorkers',4));
sourcePath=fullfile(root,'Sensitivity_20261031_195249_370','Results_sensitive.mat');
sourceData=load(sourcePath,'R');source=sourceData.R;
datasets=cellstr(string(base.DatasetNames));pValues=0:.1:1;trials=100;
coverage=.7;detection=.9;rootSeed=20261111;
workers=apt_start_parallel(struct('UseParallel',true,'ParallelWorkers',4));
methods={'RWR','LGC','BAGPF','SBI'};
policies={'Uniform','Degree','Betweenness','Attractiveness'};
rows=cell(numel(datasets)*numel(policies)*numel(pValues),1);ri=0;
if ~isfolder(out),mkdir(out);end
cacheDir=fullfile(out,'InferenceData');
if ~isfolder(cacheDir),mkdir(cacheDir);end
for di=1:numel(datasets)
    dataset=datasets{di};[A,phi,psi]=apt_load_dataset(root,dataset);
    E=apt_community('prepare',A,phi,psi,base);
    E.ScopeGraph=apt_scope_graph(A);fit=source.Fits.(dataset);
    coverageOrders=struct;
    for policyIndex=1:numel(policies)
        coverageOrders.(policies{policyIndex})=apt_coverage_order(E,policies{policyIndex});
    end
    E.Sim.nodesPerCampaign=max(1,round(.05*E.N));
    fprintf('Risk loss: %s (N=%d)\n',dataset,E.N);
    for policyIndex=1:numel(policies)
    policy=policies{policyIndex};
    for pi=1:numel(pValues)
        p=pValues(pi);E.Sim.nonRationalProbability=p;
        if strcmp(policy,'Uniform')
            cachePath=fullfile(cacheDir,sprintf('%s_p_%0.1f.mat',dataset,p));
        else
            cachePath=fullfile(cacheDir,sprintf('%s_%s_p_%0.1f.mat',policy,dataset,p));
        end
        expectedMetadata=struct('Version',1,'Dataset',dataset,'NodeCount',E.N, ...
            'P',p,'Trials',trials,'RootSeed',rootSeed,'Coverage',coverage, ...
            'Detection',detection,'AttackFraction',.05,'IDSDeployment',policy, ...
            'Methods',{methods});
        legacyMetadata=rmfield(expectedMetadata,'IDSDeployment');
        Cache=[];
        if isfile(cachePath)
            cached=load(cachePath,'Cache');
            metadataMatches=isfield(cached,'Cache')&&isfield(cached.Cache,'Metadata')&& ...
                (isequaln(cached.Cache.Metadata,expectedMetadata)|| ...
                (strcmp(policy,'Uniform')&&isequaln(cached.Cache.Metadata,legacyMetadata)));
            if metadataMatches
                Cache=cached.Cache;
                fprintf('  %s p=%.1f loaded inference cache\n',policy,p);
            end
        end
        if isempty(Cache)
            trialCache=cell(trials,1);
        parfor (q=1:trials,workers)
            attackSeed=seedFor(rootSeed,di,pi,q,'attack');
            S=apt_community('simulate',E,1,attackSeed);
            alarmStream=RandStream('mt19937ar','Seed',seedFor(rootSeed,di,0,q,'alarm'));
            S.AlarmUniform=rand(alarmStream,E.N,1);
            coverageSeed=seedFor(rootSeed,di,0,q,'coverage');
            O=apt_observe_coverage(S,coverage,detection,coverageSeed, ...
                coverageOrders.(policy));
            alarm=false(E.N,1);alarm(O.ObservedNodes)=true;
            truth=logical(S.TrueMask(:));covered=logical(O.CoveredMask(:));
            hiddenUncovered=truth&~covered;
            hiddenMissed=truth&covered&~alarm;
            probabilityByMethod=zeros(E.N,numel(methods));
            statusByMethod=strings(1,numel(methods));
            for mi=1:numel(methods)
                method=methods{mi};
                inferSeed=seedFor(rootSeed,di,pi,q,[policy '_' method]);
                if isempty(O.ObservedNodes)
                    probability=zeros(E.N,1);status="NoObservedActivity";
                elseif strcmp(method,'SBI')
                    opt=base.Posterior;opt.Seed=inferSeed;
                    opt.UseDetection=true;opt.UseTree=true;
                    post=apt_scope_posterior(E.ScopeGraph,E.Utility,O.ObservedNodes, ...
                        ones(numel(O.ObservedNodes),1),O.NodeDetectionProbability, ...
                        fit.Parameters,opt);
                    probability=post.P(:);status=string(post.Status);
                else
                    baseline=fit.Baselines.(method);
                    result=apt_scope_baseline(method,E.A,E.psi,alarm, ...
                        O.NodeDetectionProbability,baseline,inferSeed);
                    probability=result.P(:);status=string(result.Status);
                end
                validStatus=status=="OK"||status=="NoObservedActivity";
                validShape=numel(probability)==E.N&&isreal(probability);
                finiteProbability=validShape&&all(isfinite(probability));
                validRange=finiteProbability&&all(probability>=-1e-10&probability<=1+1e-10);
                if ~(validStatus&&validRange)
                    finiteValues=probability(isfinite(probability));
                    if isempty(finiteValues),rangeMin=nan;rangeMax=nan;
                    else,rangeMin=min(finiteValues);rangeMax=max(finiteValues);end
                    error('APT:HiddenRiskInference', ...
                        ['Invalid %s probability on %s, p=%.1f, trial=%d: ' ...
                        'status=%s, size=%d (expected %d), finite=%d, range=[%.16g, %.16g].'], ...
                        method,dataset,p,q,char(status),numel(probability),E.N, ...
                        finiteProbability,rangeMin,rangeMax);
                end
                % Match the main experiment's 1e-10 roundoff tolerance.
                probability=min(1,max(0,probability));
                probabilityByMethod(:,mi)=probability;
                statusByMethod(mi)=status;
            end
            trialCache{q}=struct('Truth',truth,'Covered',covered,'Alarm',alarm, ...
                'HiddenUncovered',hiddenUncovered,'HiddenMissed',hiddenMissed, ...
                'Probabilities',probabilityByMethod,'Status',statusByMethod);
        end
            Cache=packCache(trialCache,expectedMetadata,E.N,trials,numel(methods));
            save(cachePath,'Cache','-v7.3');
            fprintf('  p=%.1f cached inference data\n',p);
        end
        ri=ri+1;rows{ri}=makeTrialRows(Cache,dataset,policy,E.N,p,phi,methods);
        fprintf('  %s p=%.1f complete (%d/%d)\n',policy,p,pi,numel(pValues));
    end
    end
end
T=vertcat(rows{:});S=summarize(T);
writetable(T,fullfile(out,'HiddenRiskLoss_TrialResults.csv'));
writetable(S,fullfile(out,'HiddenRiskLoss_Summary.csv'));
R=struct('Definition','sum(y_i*P_i*phi_i) over uncovered compromises plus covered misses', ...
    'Configuration',struct('DatasetNames',{datasets},'PValues',pValues, ...
    'Trials',trials,'AttackFraction',.05,'CoverageRate',coverage, ...
    'DetectionProbability',detection,'IDSDeployments',{policies}, ...
    'Seed',rootSeed),'TrialResults',T,'Summary',S);
save(fullfile(out,'HiddenRiskLoss_Results.mat'),'R','-v7.3');
R.FigureArtifacts=plot_robustness_hidden_risk_loss(R,out);
save(fullfile(out,'HiddenRiskLoss_Results.mat'),'R','-v7.3');
fprintf('Hidden risk loss analysis complete: %s\n',out);
end

function Cache=packCache(trialCache,metadata,nodeCount,trials,methodCount)
Cache=struct('Metadata',metadata,'Truth',false(nodeCount,trials), ...
    'Covered',false(nodeCount,trials),'Alarm',false(nodeCount,trials), ...
    'HiddenUncovered',false(nodeCount,trials),'HiddenMissed',false(nodeCount,trials), ...
    'Probabilities',zeros(nodeCount,trials,methodCount), ...
    'Status',strings(trials,methodCount));
for q=1:trials
    x=trialCache{q};
    Cache.Truth(:,q)=x.Truth;Cache.Covered(:,q)=x.Covered;
    Cache.Alarm(:,q)=x.Alarm;Cache.HiddenUncovered(:,q)=x.HiddenUncovered;
    Cache.HiddenMissed(:,q)=x.HiddenMissed;
    Cache.Probabilities(:,q,:)=reshape(x.Probabilities,nodeCount,1,methodCount);
    Cache.Status(q,:)=x.Status;
end
end

function T=makeTrialRows(Cache,dataset,policy,nodeCount,p,phi,methods)
trialRows=cell(Cache.Metadata.Trials*numel(methods),1);ri=0;
for q=1:Cache.Metadata.Trials
    truth=Cache.Truth(:,q);hiddenUncovered=Cache.HiddenUncovered(:,q);
    hiddenMissed=Cache.HiddenMissed(:,q);
    for mi=1:numel(methods)
        ri=ri+1;probability=Cache.Probabilities(:,q,mi);
        lossUncovered=sum(probability(hiddenUncovered).*double(phi(hiddenUncovered)));
        lossMissed=sum(probability(hiddenMissed).*double(phi(hiddenMissed)));
        trialRows{ri}=table(string(dataset),string(policy),nodeCount,p,q,string(methods{mi}), ...
            nnz(truth),nnz(hiddenUncovered),nnz(hiddenMissed), ...
            nnz(hiddenUncovered)+nnz(hiddenMissed),lossUncovered, ...
            lossMissed,lossUncovered+lossMissed,Cache.Status(q,mi), ...
            'VariableNames',{'Dataset','CoveragePolicy','NodeCount','P','Trial','Method', ...
            'CompromisedCount','UncoveredCompromisedCount', ...
            'MissedCoveredCompromisedCount','UnreportedCompromisedCount', ...
            'LossUncovered','LossMissedCovered', ...
            'TotalHiddenRiskLoss','Status'});
    end
end
T=vertcat(trialRows{:});
end

function seed=seedFor(rootSeed,datasetIndex,pIndex,trial,tag)
textValue=sprintf('%s|%d|%d|%d|%s',num2str(rootSeed),datasetIndex,pIndex,trial,tag);
bytes=uint8(textValue);value=0;
for k=1:numel(bytes),value=mod(value*65599+double(bytes(k)),2^32-1);end
seed=value;
end

function S=summarize(T)
groups=findgroups(T.Dataset,T.CoveragePolicy,T.P,T.Method);
dataset=splitapply(@(x)x(1),T.Dataset,groups);
coveragePolicy=splitapply(@(x)x(1),T.CoveragePolicy,groups);
P=splitapply(@(x)x(1),T.P,groups);
method=splitapply(@(x)x(1),T.Method,groups);
nodeCount=splitapply(@(x)x(1),T.NodeCount,groups);
trials=splitapply(@numel,T.TotalHiddenRiskLoss,groups);
fields={'LossUncovered','LossMissedCovered','TotalHiddenRiskLoss', ...
    'UncoveredCompromisedCount','MissedCoveredCompromisedCount', ...
    'UnreportedCompromisedCount'};
S=table(dataset,coveragePolicy,nodeCount,P,method,trials,'VariableNames', ...
    {'Dataset','CoveragePolicy','NodeCount','P','Method','Trials'});
for j=1:numel(fields)
    x=T.(fields{j});
    S.(['Mean' fields{j}])=splitapply(@mean,x,groups);
    S.(['Std' fields{j}])=splitapply(@std,x,groups);
    S.(['CI95' fields{j}])=splitapply(@(z)1.96*std(z)/sqrt(numel(z)),x,groups);
end
end
