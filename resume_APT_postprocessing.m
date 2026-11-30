function R=resume_APT_postprocessing(resultsFile,dataRoot,out)
% Resume reporting/table export from saved trials, without training or SBI inference.
% Default: write into a new Postprocessed_* folder, preserving source Results.mat.
% R=resume_APT_postprocessing; % choose the Results.mat saved before the error
if nargin<1||isempty(resultsFile)
 [file,folder]=uigetfile('*.mat','Select saved APT Results.mat');
 if isequal(file,0),R=[];return;end
 resultsFile=fullfile(folder,file);
end
codeRoot=fileparts(mfilename('fullpath'));
if nargin<2||isempty(dataRoot),dataRoot=codeRoot;end
sourceFolder=fileparts(resultsFile);
if isempty(sourceFolder),sourceFolder=pwd;resultsFile=fullfile(sourceFolder,resultsFile);end
if nargin<3||isempty(out)
 out=fullfile(sourceFolder,['Postprocessed_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))]);
end
assert(~strcmp(char(java.io.File(out).getCanonicalPath()),char(java.io.File(sourceFolder).getCanonicalPath())), ...
 'APT:PostprocessOutput','Use a separate output folder to preserve the source result.');
D=load(resultsFile,'R');assert(isfield(D,'R'),'Select a Results.mat containing R.');R=D.R;
assert(isfield(R,'Configuration')&&any(isfield(R,{'Exp3Trials','Exp4Trials'})), ...
 'APT:PostprocessInput','Select results from main_APT, not sensitivity/runtime results.');
for ex=[3 4]
 field=sprintf('Exp%dTrials',ex);if ~isfield(R,field),R.(field)=table;end
end
if ~isfolder(out),mkdir(out);end
oldPath=path;addpath(codeRoot,'-begin');cleanup=onCleanup(@()path(oldPath)); %#ok<NASGU>
rehash;
R.Configuration.OutputRoot=out;
R=report_APT_revised(R);
if ~isempty(R.Exp4Trials)
 [R.TotalIdentifiedLossSummary,R.TotalIdentifiedLossComparison]= ...
  export_APT_total_identified_loss(fullfile(out,'Results.mat'),dataRoot, ...
  fullfile(out,'Total_loss_tables'),sourceFolder);
 save(fullfile(out,'Results.mat'),'R','-v7.3');
end
fprintf('Postprocessing finished; original saved trials preserved.\nOutput: %s\n',out);
end
