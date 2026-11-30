function [Summary,TrialDetails,out]=export_APT_parameter_brier(resultsInput,out)
% Export every saved beta/lambda candidate's TRAINING MSE, without inference.
% export_APT_parameter_brier                         % select result folder
% export_APT_parameter_brier('/path/to/Coverage_xxx')
% export_APT_parameter_brier('/path/to/Results.mat')
if nargin<1||isempty(resultsInput)
    resultsInput=uigetdir(pwd,'Select the result folder containing dataset subfolders');
    if isequal(resultsInput,0),Summary=table;TrialDetails=table;out='';return;end
end
root=char(resultsInput);if isfile(root),root=fileparts(root);end
assert(isfolder(root),'APT:ResultsFolder','Result folder does not exist: %s',root);
if nargin<2||isempty(out)
    out=fullfile(root,['Parameter_MSE_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
files=dir(fullfile(root,'*','scope_training.mat'));
assert(~isempty(files),'APT:NoTrainingFiles','No dataset/scope_training.mat files were found in %s.',root);
names=strings(numel(files),1);
for k=1:numel(files),[~,name]=fileparts(files(k).folder);names(k)=string(name);end
order=["LIoT";"Flex";"UOS";"Inspector";"Synthetic";"GHOST"];
names=[order(ismember(order,names));setdiff(names,order,'stable')];
Summary=table;TrialDetails=table;
for di=1:numel(names)
    name=names(di);file=fullfile(root,char(name),'scope_training.mat');
    D=load(file,'fit');
    assert(isfield(D,'fit')&&all(isfield(D.fit,{'Grid','TrainingMSE','SelectedGridIndex'})), ...
        'APT:MissingGridScores','Missing saved parameter grid or training scores in %s.',file);
    fit=D.fit;grid=double(fit.Grid);score=double(fit.TrainingMSE);
    assert(size(grid,2)==2&&size(score,1)==size(grid,1),'APT:GridShape', ...
        'Rows of fit.Grid and fit.TrainingMSE must correspond.');
    assert(~any(isinf(score(:)))&&all(isfinite(grid(:))),'APT:InvalidGridScores', ...
        'Expected finite grid values and MSE values or NaN for failed trials.');
    assert(all(score(isfinite(score))>=0&score(isfinite(score))<=1),'APT:InvalidMSE','MSE scores must lie in [0,1].');
    ng=size(grid,1);nt=size(score,2);selected=fit.SelectedGridIndex;
    assert(isscalar(selected)&&ismember(selected,1:ng),'APT:SelectedCandidate','Invalid selected grid index.');
    avg=mean(score,2,'omitnan');valid=sum(isfinite(score),2);sd=nan(ng,1);
    for gi=1:ng
        values=score(gi,isfinite(score(gi,:)));
        if numel(values)>1,sd(gi)=std(values);end
    end
    hasWarnings=isfield(fit,'TrainingConvergenceWarnings');warningCount=nan(ng,1);
    if hasWarnings
        assert(isequal(size(fit.TrainingConvergenceWarnings),size(score)));
        warningCount=sum(logical(fit.TrainingConvergenceWarnings)&isfinite(score),2);
    end
    T=table(repmat(name,ng,1),(1:ng)',grid(:,1),grid(:,2),avg,sd,valid, ...
        repmat(nt,ng,1),nt-valid,warningCount,(1:ng)'==selected, ...
        'VariableNames',{'Dataset','Candidate','Beta','Lambda','MeanTrainingMSE','TrainingMSESD', ...
        'ValidTrainingTrials','TotalTrainingTrials','FailedTrainingTrials','ConvergenceWarnings','IsSelected'});
    [candidate,trial]=ndgrid(1:ng,1:nt);
    perTrialWarning=nan(numel(score),1);
    if hasWarnings,perTrialWarning=double(fit.TrainingConvergenceWarnings(:));end
    U=table(repmat(name,numel(score),1),candidate(:),grid(candidate(:),1),grid(candidate(:),2), ...
        trial(:),score(:),isfinite(score(:)),perTrialWarning, ...
        'VariableNames',{'Dataset','Candidate','Beta','Lambda','TrainingTrial','MSE','Valid','ConvergenceWarning'});
    Summary=[Summary;T];TrialDetails=[TrialDetails;U]; %#ok<AGROW>
    fprintf('\n%s: saved parameter grid (training MSE)\n',name);
    fprintf('Candidate      beta    lambda    Mean MSE    Valid/Total    Selected\n');
    for gi=1:ng
        mark='';if gi==selected,mark='*';end
        fprintf('%9d  %8.6g  %8.6g  %12.8f    %4d/%-4d      %s\n', ...
            gi,grid(gi,1),grid(gi,2),avg(gi),valid(gi),nt,mark);
    end
end
if ~isfolder(out),mkdir(out);end
writetable(Summary,fullfile(out,'ParameterMSESummary.csv'));
writetable(TrialDetails,fullfile(out,'ParameterMSETrials.csv'));
writetable(Summary(Summary.IsSelected,:),fullfile(out,'SelectedParameterMSE.csv'));
save(fullfile(out,'ParameterMSE.mat'),'Summary','TrialDetails');
fprintf('\nTraining-grid MSE tables saved to %s\n',out);
end
