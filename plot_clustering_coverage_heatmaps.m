function artifacts=plot_clustering_coverage_heatmaps(R,out,opt)
%PLOT_CLUSTERING_COVERAGE_HEATMAPS Four Proposed-only annotated heatmaps.
% x: IDS coverage; y: covered-device detection probability, increasing upward.
% Each cell is the supplied trial mean, multiplied by 100 for readability.
% Text annotations use exactly one decimal; colors use full precision.
% This rescaling is not a percentage interpretation of ARI/NMI/F1.
% Missing settings remain gray with a dash. Negative ARI is never clipped.
% 默认仅绘制覆盖率、检测率0.1:0.1:1的已有结果，不插值或重新计算。
% PlotCoverageValues/PlotDetectionValues可指定显示网格；设为空则显示全部。
if nargin<3||isempty(opt),opt=struct;end
if nargin<2||isempty(out),out=fullfile(pwd,'CoverageDetectionFigures');end
if ~isfield(opt,'FontName'),opt.FontName='Times New Roman';end
if ~isfield(opt,'PlotVisible'),opt.PlotVisible=false;end
if ~isfield(opt,'ExportFormats'),opt.ExportFormats={'pdf','svg','fig','png'};end
if ~isfield(opt,'PlotCoverageValues'),opt.PlotCoverageValues=.1:.1:1;end
if ~isfield(opt,'PlotDetectionValues'),opt.PlotDetectionValues=.1:.1:1;end
assert(isstruct(R)&&isfield(R,'Summary')&&istable(R.Summary), ...
    'APT:CoverageHeatmap','R.Summary must be a table.');
S=R.Summary;
required={'CoverageRate','DetectionRate','Method','MeanKAccuracy','MeanARI', ...
    'MeanNMI','MeanPairwiseF1'};
assert(all(ismember(required,S.Properties.VariableNames)), ...
    'APT:CoverageHeatmap','The summary is missing heatmap columns.');
S=S(string(S.Method)=="Proposed",:);
assert(~isempty(S),'APT:CoverageHeatmap','No Proposed results are available.');
coverage=gridValues(R,'CoverageValues',S.CoverageRate);
detection=gridValues(R,'DetectionValues',S.DetectionRate);
assert(all(isfinite(S.CoverageRate))&&all(isfinite(S.DetectionRate)), ...
    'APT:CoverageHeatmap','Grid coordinates must be finite.');
nx=numel(coverage);ny=numel(detection);
locations=zeros(height(S),2);occupied=false(ny,nx);
for k=1:height(S)
    col=find(abs(coverage-S.CoverageRate(k))<1e-9);
    row=find(abs(detection-S.DetectionRate(k))<1e-9);
    assert(isscalar(col)&&isscalar(row),'APT:CoverageHeatmap', ...
        'A result coordinate does not match the configured grid.');
    assert(~occupied(row,col),'APT:CoverageHeatmap', ...
        'Duplicate coverage/detection setting for Proposed.');
    occupied(row,col)=true;locations(k,:)=[row,col];
end
% 先核对完整结果坐标，再选取显示网格，保证格内数值来自对应参数。
fullGridSize=[ny,nx];
coverageMask=plotGridMask(coverage,opt.PlotCoverageValues,'PlotCoverageValues');
detectionMask=plotGridMask(detection,opt.PlotDetectionValues,'PlotDetectionValues');
coverage=coverage(coverageMask);detection=detection(detectionMask);
nx=numel(coverage);ny=numel(detection);
out=char(string(out));if ~isfolder(out),mkdir(out);end
formats=unique(lower(erase(string(opt.ExportFormats),'.')),'stable');
formats=formats(:);
% Save visible FIG last: showing a tall window can fit it to the screen.
formats=[formats(formats~="fig");formats(formats=="fig")];
assert(~isempty(formats)&&all(ismember(formats,["pdf","svg","fig","png"])), ...
    'APT:CoverageHeatmap','Unsupported export format.');
font=char(string(opt.FontName));visible='off';if opt.PlotVisible,visible='on';end
% Reference layout: larger square cells; all physical font sizes are in pt.
sizes=struct('Ticks',12,'Labels',14,'Title',15, ...
    'Cells',10,'DenseCells',8,'Note',10);
metrics={'KAccuracy','ARI','NMI','PairwiseF1'};
captions={'(a) K_{acc}','(b) ARI','(c) NMI','(d) Pairwise F_1'};
stems={'FigCoverageDetection_01_Kacc','FigCoverageDetection_02_ARI', ...
    'FigCoverageDetection_03_NMI','FigCoverageDetection_04_F1'};
artifacts=table('Size',[0,5], ...
    'VariableTypes',{'string','string','string','logical','string'}, ...
    'VariableNames',{'Figure','Format','Path','Success','Message'});
palette=heatmapPalette();matrices=cell(1,4);limits=zeros(1,4);
for mi=1:4
    Z=nan(fullGridSize);scores=double(S.(['Mean',metrics{mi}]));
    for k=1:height(S),Z(locations(k,1),locations(k,2))=100*scores(k);end
    Z=Z(detectionMask,coverageMask);matrices{mi}=Z;
    finite=Z(isfinite(Z));
    if strcmp(metrics{mi},'ARI')&&~isempty(finite)&&min(finite)<0
        limits(mi)=5*floor(min(finite)/5);
    end
    fig=referenceFigure({Z},coverage,detection,palette,limits(mi),font,sizes,captions(mi),visible);
    artifacts=[artifacts;exportFigure(fig,out,stems{mi},formats,Z,coverage, ...
        detection,palette,limits(mi),font,sizes,captions{mi})]; %#ok<AGROW>
    if ~opt.PlotVisible,close(fig);end
end
% Also provide the reference-style 2-by-2 arrangement with one shared scale.
if ~isfield(opt,'CombinedFigure')||opt.CombinedFigure
    lowerLimit=min(limits);
    fig=referenceFigure(matrices,coverage,detection,palette,lowerLimit,font,sizes,captions,visible);
    artifacts=[artifacts;exportFigure(fig,out,'FigCoverageDetection_combined', ...
        formats,matrices,coverage,detection,palette,lowerLimit,font,sizes,captions)]; %#ok<AGROW>
    if ~opt.PlotVisible,close(fig);end
end
end

function fig=referenceFigure(matrices,coverage,detection,palette,lowerLimit,font,sizes,captions,visible)
[ny,nx]=size(matrices{1});L=clustering_heatmap_figure_layout(numel(matrices),nx,ny);
fig=figure('Visible',visible,'Color','w','Units','centimeters', ...
    'Position',[2 2 L.WidthCm L.HeightCm]);
for panel=1:numel(matrices)
    r=L.HeatRects(panel,:);
    ax=axes(fig,'Units','points','Position',[r(1),L.H-r(2)-r(4),r(3:4)], ...
        'Tag',sprintf('CoverageHeatmapPanel%d',panel));
    set(ax,'Color',[.90 .90 .90],'FontName',font,'FontSize',sizes.Ticks, ...
        'LineWidth',.65,'Box','on','TickDir','out','Layer','top', ...
        'XColor','k','YColor','k','TickLabelInterpreter','none', ...
        'XTickLabelRotation',0,'TickLength',[.004 .004]);
    Z=matrices{panel};drawCells(ax,Z);set(ax,'YDir','normal');
    axis(ax,'image');xlim(ax,[.5 nx+.5]);ylim(ax,[.5 ny+.5]);
    xt=displayTicks(nx);yt=displayTicks(ny);
    set(ax,'XTick',xt,'XTickLabel',cellstr(compose('%g',coverage(xt))), ...
        'YTick',yt,'YTickLabel',cellstr(compose('%g',detection(yt))));
    colormap(ax,palette);clim(ax,[lowerLimit 100]);
    xlabel(ax,'IDS coverage rate','FontName',font,'FontSize',sizes.Labels, ...
        'Interpreter','none');
    ylabel(ax,'IDS detection probability','FontName',font,'FontSize',sizes.Labels, ...
        'Interpreter','none');
    title(ax,'');
    text(ax,.5,-.14,captions{panel},'Units','normalized', ...
        'HorizontalAlignment','center','VerticalAlignment','middle', ...
        'FontName',font,'FontSize',sizes.Title,'FontWeight','bold', ...
        'Color','k','Interpreter','tex','Clipping','off','Tag','HeatmapMetricCaption');
    hold(ax,'on');cellFont=sizes.Cells;
    if max(nx,ny)>10,cellFont=sizes.DenseCells;end
    for row=1:ny
        for col=1:nx
            if isfinite(Z(row,col)),label=sprintf('%.1f',Z(row,col));else,label='–';end
            h=text(ax,col,row,label,'HorizontalAlignment','center', ...
                'VerticalAlignment','middle','FontName',font,'FontSize',cellFont, ...
                'FontWeight','normal','Color','k','Interpreter','none', ...
                'Clipping','on','Tag','HeatmapCellLabel');
            h.UserData=[row,col,Z(row,col)];
        end
    end
end
vectorColorbar(fig,palette,lowerLimit,font,sizes,L);
drawnow;
end

function artifacts=exportFigure(fig,out,stem,formats,Z,coverage,detection,palette,lowerLimit,font,sizes,caption)
artifacts=table('Size',[0,5], ...
    'VariableTypes',{'string','string','string','logical','string'}, ...
    'VariableNames',{'Figure','Format','Path','Success','Message'});
for fi=1:numel(formats)
    format=char(formats(fi));file=fullfile(out,[stem,'.',format]);success=false;message="";
    try
        switch format
            case 'fig',saveReferenceFigure(fig,file);
            case 'svg'
                export_clustering_heatmap_svg(file,Z,coverage,detection, ...
                    palette,lowerLimit,font,sizes,caption);
            case 'pdf'
                try,exportgraphics(fig,file,'ContentType','vector','BackgroundColor','white','Padding','figure');
                catch,print(fig,file,'-dpdf','-vector');end
            case 'png',exportgraphics(fig,file,'Resolution',300,'BackgroundColor','white','Padding','figure');
        end
        success=isfile(file);if ~success,error('The export did not create the requested file.');end
    catch failure
        message=string(failure.message);
        warning('APT:CoverageHeatmapExport','Could not export %s: %s',file,failure.message);
    end
    artifacts=[artifacts;table(string(stem),string(format),string(file), ...
        success,message,'VariableNames',artifacts.Properties.VariableNames)]; %#ok<AGROW>
end
end


function saveReferenceFigure(fig,file)
% Visible FIG saving can fit a tall window to the screen. Save axes in
% normalized units so every panel remains visible when the FIG is reopened,
% then restore the hidden canvas geometry before subsequent PNG export.
figureUnits=fig.Units;figurePosition=fig.Position;
axesHandles=findall(fig,'Type','axes');axesUnits=cell(numel(axesHandles),1);
for k=1:numel(axesHandles)
    axesUnits{k}=axesHandles(k).Units;axesHandles(k).Units='normalized';
end
cleanup=onCleanup(@()restoreReferenceGeometry(fig,figureUnits,figurePosition,axesHandles,axesUnits)); %#ok<NASGU>
save_APT_visible_fig(fig,file);
end

function restoreReferenceGeometry(fig,figureUnits,figurePosition,axesHandles,axesUnits)
if ~isgraphics(fig,'figure'),return;end
fig.Units=figureUnits;fig.Position=figurePosition;
for k=1:numel(axesHandles)
    if isgraphics(axesHandles(k)),axesHandles(k).Units=axesUnits{k};end
end
end

function values=gridValues(R,name,observed)
if isfield(R,'Configuration')&&isfield(R.Configuration,name)
    values=double(R.Configuration.(name)(:));
else
    values=unique(double(observed(:)));
end
values=sort(values);
assert(~isempty(values)&&all(isfinite(values))&&all(values>=0&values<=1)&& ...
    numel(unique(values))==numel(values),'APT:CoverageHeatmap','Invalid %s.',name);
end

function mask=plotGridMask(values,requested,name)
if isempty(requested),mask=true(size(values));return;end
validateattributes(requested,{'numeric'}, ...
    {'vector','finite','>=',0,'<=',1},mfilename,name);
mask=any(abs(values(:)-reshape(double(requested),1,[]))<1e-9,2);
assert(any(mask),'APT:CoverageHeatmap', ...
    'No stored grid coordinates match %s.',name);
end

function ticks=displayTicks(n)
if n<=10,ticks=1:n;else,ticks=unique([1:2:n,n]);end
end

function colors=heatmapPalette()
% Reference-inspired sequential palette: teal -> pale yellow -> orange-red.
anchors=[42 157 143;128 184 151;255 220 128;247 159 98;230 101 76]/255;
colors=interp1(linspace(0,1,size(anchors,1)),anchors,linspace(0,1,256),'linear');
end

function drawCells(ax,Z)
[row,col]=find(isfinite(Z));row=row(:);col=col(:);n=numel(row);
if n==0,return;end
vertices=zeros(4*n,2);
vertices(1:4:end,:)=[col-.5,row-.5];
vertices(2:4:end,:)=[col+.5,row-.5];
vertices(3:4:end,:)=[col+.5,row+.5];
vertices(4:4:end,:)=[col-.5,row+.5];
faces=reshape(1:4*n,4,n)';
patch(ax,'Faces',faces,'Vertices',vertices, ...
    'FaceVertexCData',reshape(Z(sub2ind(size(Z),row,col)),[],1), ...
    'FaceColor','flat','EdgeColor','none','CDataMapping','scaled');
end

function vectorColorbar(fig,palette,lowerLimit,font,sizes,L)
% Shared horizontal vector strip, with high scores on the left as in reference.
r=L.BarRect;
ax=axes(fig,'Units','points','Position',[r(1),L.H-r(2)-r(4),r(3:4)], ...
    'Tag','HeatmapVectorColorbar');
drawCells(ax,linspace(lowerLimit,100,256));colormap(ax,palette);clim(ax,[lowerLimit 100]);
ticks=unique([lowerLimit,0:20:100]);positions=.5+256*(ticks-lowerLimit)/(100-lowerLimit);
set(ax,'XLim',[.5 256.5],'YLim',[.5 1.5],'XDir','reverse', ...
    'XTick',positions,'XTickLabel',[],'YTick',[], ...
    'XAxisLocation','top','FontName',font,'FontSize',sizes.Ticks, ...
    'LineWidth',.65,'Box','on','TickDir','out','TickLength',[.005 .005], ...
    'XColor','k','YColor','k','TickLabelInterpreter','none','Layer','top');
% Explicit labels avoid renderer-dependent tick text overlapping a thin bar.
for k=1:numel(ticks)
    h=text(ax,positions(k),2,sprintf('%g',ticks(k)), ...
        'FontName',font,'FontSize',sizes.Ticks,'FontWeight','normal', ...
        'HorizontalAlignment','center','VerticalAlignment','bottom', ...
        'Interpreter','none','Color','k','Clipping','off','Tag','HeatmapColorbarTickLabel');
    h.UserData=ticks(k);
end
end
