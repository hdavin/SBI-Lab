function artifacts = plot_runtime_comparison(R,out,c)
%PLOT_RUNTIME_COMPARISON Synthetic-network inference-time scaling.
% R.Summary contains N, Method, MeanSeconds, StdSeconds, and ValidTrials.
% All means use common valid timing snapshots. All network sizes are plotted;
% markers are thinned only for readability. Error bars show one standard
% deviation. A fixed inference budget is not a proof of time complexity.
% c.RuntimeLogY defaults to true. PDF/SVG contain vector graphics only.

if nargin < 3 || isempty(c)
    if isfield(R,'Configuration'), c=R.Configuration; else, c=struct(); end
end
if nargin < 2 || isempty(out), out=fullfile(pwd,'runtime_figures'); end
if ~isfield(c,'FontName'), c.FontName='Times New Roman'; end
if ~isfield(c,'PlotVisible'), c.PlotVisible=false; end
if ~isfield(c,'ExportFormats'), c.ExportFormats={'pdf','svg','fig','png'}; end
if ~isfield(c,'RuntimeLogY'), c.RuntimeLogY=true; end
if ~isfield(R,'Summary') || ~istable(R.Summary)
    error('APT:RuntimeSummary','R.Summary must be a table.');
end
S=R.Summary;
required={'N','Method','MeanSeconds','StdSeconds','ValidTrials'};
if ~all(ismember(required,S.Properties.VariableNames))
    error('APT:RuntimeSummary','Runtime summary is missing required columns.');
end
out=char(string(out));
if ~isfolder(out), mkdir(out); end
artifacts=table('Size',[0,6], ...
    'VariableTypes',{'string','string','string','string','logical','string'}, ...
    'VariableNames',{'Experiment','Figure','Format','Path','Success','Message'});
if isempty(S), return; end
S.Method=replace(string(S.Method),"BAGPF","BAG");
sizes=sort(unique(S.N(isfinite(S.N))));
if isempty(sizes), return; end
visible='off';
if (islogical(c.PlotVisible) || isnumeric(c.PlotVisible)) && c.PlotVisible
    visible='on';
elseif ischar(c.PlotVisible) || isstring(c.PlotVisible)
    visible=char(string(c.PlotVisible));
end
font=char(string(c.FontName));
fig=figure('Visible',visible,'Color','w','Units','centimeters', ...
    'Position',[2 2 17.8 10.8]);
set(fig,'DefaultAxesFontName',font,'DefaultTextFontName',font, ...
    'DefaultTextInterpreter','none','DefaultAxesTickLabelInterpreter','none', ...
    'DefaultLegendInterpreter','none');
ax=axes(fig,'Position',[.13 .18 .83 .76]);
hold(ax,'on');
set(ax,'FontName',font,'FontSize',9,'LineWidth',.8,'TickDir','out', ...
    'Box','on','Layer','top','XTickLabelRotation',0, ...
    'TickLabelInterpreter','none','GridAlpha',.13,'YMinorGrid','off');
grid(ax,'on');
if c.RuntimeLogY, ax.YScale='log'; end
methods=["IDSOnly","RWR","LGC","BAG","SBI"];
colors=[3 195 245;221 84 0;237 177 32;197 143 255;23 251 153]/255;
% Darker edges improve readability without changing the method color coding.
markers={'o','s','^','d','v'};
lines={'-','--','-.',':','-'};
handles=gobjects(0,1); labels=strings(0,1);
allPositive=double(S.MeanSeconds(isfinite(S.MeanSeconds) & S.MeanSeconds>0));
if isempty(allPositive), positiveFloor=realmin;
else, positiveFloor=max(realmin,min(allPositive)*.05); end
markerIndices=unique([1: max(1,ceil(numel(sizes)/12)):numel(sizes),numel(sizes)]);
for j=1:numel(methods)
    Q=S(S.Method==methods(j),:);
    if isempty(Q), continue; end
    if numel(unique(Q.N))~=height(Q)
        error('APT:RuntimeDuplicate','Duplicate N/Method rows for %s.',methods(j));
    end
    [found,row]=ismember(sizes,Q.N);
    y=nan(size(sizes)); spread=nan(size(sizes)); count=zeros(size(sizes));
    y(found)=Q.MeanSeconds(row(found));
    spread(found)=Q.StdSeconds(row(found));
    count(found)=Q.ValidTrials(row(found));
    valid=isfinite(y) & count>0 & y>=0;
    if c.RuntimeLogY, valid=valid & y>0; end
    y(~valid)=nan;
    if ~any(valid), continue; end
    handles(end+1,1)=plot(ax,sizes,y,'Color',colors(j,:), ...
        'LineStyle',lines{j},'LineWidth',1.35,'Marker',markers{j}, ...
        'MarkerSize',4.5,'MarkerIndices',markerIndices, ...
        'MarkerFaceColor','w','MarkerEdgeColor',colors(j,:)*.68, ...
        'DisplayName',char(methods(j))); %#ok<AGROW>
    labels(end+1,1)=methods(j); %#ok<AGROW>
    hasSpread=valid & count>=2 & isfinite(spread) & spread>=0;
    lower=spread(hasSpread);
    if c.RuntimeLogY
        % Clip only the drawn lower error extent; the saved SD is unchanged.
        lower=min(lower,max(0,y(hasSpread)-positiveFloor));
    end
    errorbar(ax,sizes(hasSpread),y(hasSpread),lower,spread(hasSpread), ...
        'LineStyle','none','Color',colors(j,:)*.8,'LineWidth',.45, ...
        'CapSize',1.8,'HandleVisibility','off');
end
xlabel(ax,'Number of devices, N','FontName',font,'FontSize',10,'Interpreter','none');
ylabel(ax,'Inference time (s)','FontName',font,'FontSize',10,'Interpreter','none');
if numel(sizes)==1
    xlim(ax,sizes+[-1 1]*max(1,.05*sizes));
else
    xlim(ax,[min(sizes),max(sizes)]);
end
if numel(sizes)<=12, xticks(ax,sizes); end
if ~isempty(handles)
    legend(ax,handles,cellstr(labels),'Location','northwest','FontName',font, ...
        'FontSize',9,'Box','on','Interpreter','none');
else
    text(ax,.5,.5,'No common valid timing snapshots','Units','normalized', ...
        'HorizontalAlignment','center','FontName',font,'FontSize',9);
end
annotation(fig,'textbox',[.08 .01 .88 .07], ...
    'String','Mean +/- standard deviation over common valid test snapshots.', ...
    'EdgeColor','none','HorizontalAlignment','center', ...
    'FontName',font,'FontSize',8,'Interpreter','none');
drawnow;
objects=findall(fig,'-property','FontName');
for j=1:numel(objects), objects(j).FontName=font; end
artifacts=local_export(fig,out,'FigRuntime_scaling',c);
if strcmp(visible,'off'), close(fig); end
end

function A=local_export(fig,out,stem,c)
formats=unique(lower(erase(string(c.ExportFormats),'.')),'stable');
formats=formats(:);
A=table(repmat("runtime_scaling",numel(formats),1), ...
    repmat(string(stem),numel(formats),1),formats,strings(numel(formats),1), ...
    false(numel(formats),1),strings(numel(formats),1), ...
    'VariableNames',{'Experiment','Figure','Format','Path','Success','Message'});
set(fig,'PaperPositionMode','auto');
for j=1:numel(formats)
    format=char(formats(j)); file=fullfile(out,[stem,'.',format]);
    A.Path(j)=string(file);
    try
        switch format
            case 'fig'
                savefig(fig,file);
            case {'pdf','svg'}
                try
                    exportgraphics(fig,file,'ContentType','vector','BackgroundColor','white');
                catch
                    print(fig,file,['-d',format],'-painters');
                end
            case 'png'
                try
                    exportgraphics(fig,file,'Resolution',300,'BackgroundColor','white');
                catch
                    print(fig,file,'-dpng','-r300');
                end
            otherwise
                error('APT:RuntimeExportFormat','Unsupported export format: %s.',format);
        end
        A.Success(j)=isfile(file);
        if ~A.Success(j), error('APT:RuntimeMissingExport','Export did not create %s.',file); end
    catch problem
        A.Message(j)=string(problem.message);
        warning('APT:RuntimeExport','Could not export %s: %s',file,problem.message);
    end
end
end
