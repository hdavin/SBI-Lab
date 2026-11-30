function artifacts=replot_sensitive_all_devices(resultsFile,out)
% 只重画已有结果：全设备MSE，误报率0.01:0.01:0.10，不重跑后验。
% resultsFile为Results_sensitive.mat路径；省略时弹出文件选择框。
if nargin<1||isempty(resultsFile)
 [name,folder]=uigetfile('Results_sensitive.mat','选择已有敏感性实验结果');
 if isequal(name,0),artifacts=table;return;end
 resultsFile=fullfile(folder,name);
end
resultsFile=char(string(resultsFile));
D=load(resultsFile,'R');assert(isfield(D,'R'),'The MAT file must contain R.');
if isfield(D.R,'Configuration'),c=D.R.Configuration;else,c=struct;end
c.FalseAlarmValues=.01:.01:.10;
if nargin<2||isempty(out)
 out=fullfile(fileparts(resultsFile),'Figures_all_devices_FPR_001_010');
end
artifacts=plot_sensitive_analysis(D.R,out,c);
writetable(artifacts,fullfile(out,'FigureArtifacts_all_devices.csv'));
fprintf('All-device MSE figures: %s\n',char(string(out)));
end
