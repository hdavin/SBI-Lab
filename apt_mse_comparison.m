function [summary,pairs]=apt_mse_comparison(T,names,rate,theta,metric)
% Common valid snapshots across all present methods, with an explicit metric.
% Default MSE preserves legacy callers, including risk-loss table adapters.
% MSEAll uses every device and requires NodeCount; it never substitutes MSE.
if nargin<5||isempty(metric),metric='MSE';end
metric=char(string(metric));
assert(ismember(metric,{'MSE','MSEAll'}),'APT:MSEComparisonMetric', ...
    'Select MSE or MSEAll.');
T=apt_mse_schema(T);
required={'Dataset','Rate','Theta','Trial','Method','Status',metric};
isAll=strcmp(metric,'MSEAll');
countField='N';if isAll,countField='NodeCount';end
required=[required,{countField}];
assert(all(ismember(required,T.Properties.VariableNames)), ...
    'APT:MSEComparisonColumns', ...
    'Comparison of %s requires its own values and %s. No metric substitution is permitted.',metric,countField);
T.Method=string(T.Method);T.Dataset=string(T.Dataset);T.Status=string(T.Status);
names=cellstr(string(names));
summary=table;pairs=table;
order=["IDSOnly","RWR","LGC","BAGPF","SBI"];
methods=order(ismember(order,unique(T.Method)));
if isempty(methods),return;end
for di=1:numel(names)
    name=string(names{di});U=T(T.Dataset==name & abs(T.Rate-rate)<1e-9 & abs(T.Theta-theta)<1e-9,:);
    trial=unique(U.Trial);n=numel(trial);values=nan(n,numel(methods));counts=nan(size(values));valid=true(n,1);
    for m=1:numel(methods)
        V=U(U.Method==methods(m),:);assert(numel(unique(V.Trial))==height(V),'Duplicate trial records.');
        [found,index]=ismember(trial,V.Trial);valid=valid&found;
        at=find(found);rows=index(found);values(at,m)=V.(metric)(rows);counts(at,m)=V.(countField)(rows);
        valid(at)=valid(at)&V.Status(rows)=="OK"&isfinite(V.(metric)(rows));
        if isAll
            valid(at)=valid(at)&isfinite(V.NodeCount(rows))&V.NodeCount(rows)>0;
        end
    end
    if any(valid),assert(all(all(counts(valid,:)==counts(valid,1))),'Different evaluation node sets.');end
    P=table(repmat(name,n,1),repmat(rate,n,1),repmat(theta,n,1),trial,valid, ...
        'VariableNames',{'Dataset','Rate','Theta','Trial','Included'});
    for m=1:numel(methods),P.(methods(m))=values(:,m);end
    if isAll
        P.EvaluationMetric=repmat("MSEAll",n,1);
        P.EvaluationPopulation=repmat("AllDevices",n,1);
        P.NodeCount=counts(:,1);
    end
    pairs=[pairs;P]; %#ok<AGROW>
    for m=1:numel(methods)
        x=values(valid,m);r=struct('Dataset',name,'Rate',rate,'Theta',theta,'Method',methods(m), ...
            'MSE',mean(x),'SD',std(x),'PairedTrials',numel(x),'ExcludedPairs',sum(~valid));
        if isAll
            % MSE is the plotting ordinate; the explicit alias/metadata make
            % CSV consumers aware that these values cover all devices.
            r.MSEAll=r.MSE;r.EvaluationMetric="MSEAll";r.EvaluationPopulation="AllDevices";
        end
        summary=[summary;struct2table(r)]; %#ok<AGROW>
    end
end
end
