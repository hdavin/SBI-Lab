function out=main_plot_APT_IEEE(resultsFile,out,fonts)
% Redraw coverage-rate Results.mat without rerunning simulations or overwriting it.
% Only retained main experiments: 3 -> Fig4, 4 -> Fig5 (all-device MSE).
% Example: main_plot_APT_IEEE('/path/to/Coverage_xxx/Results.mat');
if nargin<3,fonts=struct;end
if nargin<1||isempty(resultsFile)
    [file,path]=uigetfile('*.mat','Select coverage-rate Results.mat');
    if isequal(file,0),out='';return;end
    resultsFile=fullfile(path,file);
end
if nargin<2||isempty(out)
    out=fullfile(fileparts(resultsFile),['Results_figures_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
if ~isfolder(out),mkdir(out);end
D=load(resultsFile,'R');assert(isfield(D,'R'),'Select Results.mat containing R.');
D.R=apt_mse_schema(D.R);
% Some saved runs contain trials only. Rebuild missing summaries using the
% original reporting rules; all writes go into the new figure directory.
missingSummary=false;
for ex=[3 4]
    trialField=sprintf('Exp%dTrials',ex);summaryField=sprintf('Exp%dSummary',ex);
    if isfield(D.R,trialField)&&~isempty(D.R.(trialField))&&~isfield(D.R,summaryField)
        missingSummary=true;
    end
end
if missingSummary
    savedConfig=D.R.Configuration;
    D.R.Configuration.OutputRoot=out;D.R.Configuration.Plot=false;
    reportLog=evalc('D.R=report_APT_revised(D.R);');
    D.R.Configuration=savedConfig;
    logFile=fopen(fullfile(out,'Summary_rebuild.log'),'w');
    if logFile>=0,fprintf(logFile,'%s',reportLog);fclose(logFile);end
end
plot_APT_IEEE(D.R,out,fonts);
fprintf('Results figures saved to %s\n',out);
end

