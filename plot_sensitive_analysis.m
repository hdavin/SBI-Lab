function artifacts = plot_sensitive_analysis(R,out,c)
%PLOT_SENSITIVE_ANALYSIS 绘制四个敏感性分析实验。
% 实验1：误报概率-五方法全设备MSE；2：四种部署下未报警且真实受损设备的总风险损失；
% 3：Synthetic规模-五方法全设备MSE；4：一张含(a)--(c)的结构核心敏感性图。
% 所有MSE曲线/置信区间分别读取MeanMSEAll/CI95MSEAll；重画时排除误报率0。
% 实验2仅用MeanHiddenIdentifiedRiskLoss/CI95HiddenIdentifiedRiskLoss，逐次求和后取均值。
% 未报警包括未覆盖与已覆盖但漏检；实验2仅比较RWR、LGC、BAG、SBI。
% 实验4每条网络曲线绘制100次试验的MeanCoreCount；置信区间保存在
% Summary.csv中，三联图为避免六曲线×密集参数网格互相遮挡而只绘均值。
% FigSensitivity01--03共用最终样式，主程序/重绘入口自动使用：
%   1) 五种方法采用蓝、橙红、金黄、紫、绿；颜色在 local_show2know_trend 调整。
%   2) 对比方法线宽1.05 pt、SBI线宽1.20 pt；标记及线型独立区分。
%   3) 使用指标对应的已有CI95字段绘制淡色置信带，不重新计算均值或置信区间。
%   4) 每幅均保留对应实验的横纵轴含义，数据集名位于xlabel第二行。
%   5) 每幅左上角方法图例单列（Fig02四项，其余五项）、细方框、20%透明白底，无上方标题。
%   6) Times New Roman；刻度12 pt、轴标签14 pt、图例12 pt；数据集标识加粗。
%   7) Fig01采用共同MSE纵轴；Fig02按各网络原有风险损失量级独立设置纵轴。
% The optional output records every export attempt, including failures.

if nargin < 3 || isempty(c), c = struct(); end
if nargin < 2 || isempty(out), out = fullfile(pwd,'sensitivity_figures'); end
if ~isfield(c,'PlotVisible'), c.PlotVisible = false; end
if ~isfield(c,'FontName'), c.FontName = 'Times New Roman'; end
if ~isfield(c,'ExportFormats'), c.ExportFormats = {'pdf','svg','fig','png'}; end
if ~isfield(c,'FalseAlarmValues'),c.FalseAlarmValues=.01:.01:.10;end
plotFalseAlarms=double(c.FalseAlarmValues(:));
plotFalseAlarms=plotFalseAlarms(isfinite(plotFalseAlarms)&plotFalseAlarms>0);
style = apt_scientific_style();
style.Fonts.FontName = char(string(c.FontName));
style.Fonts.TickSize = 8;
style.Fonts.LabelSize = 9;
style.Fonts.TitleSize = 10;
style.Fonts.LegendSize = 8;
style.LineWidth = 1.55;
style.MarkerSize = 4.8;
if ~isfield(R,'Summary') || ~istable(R.Summary) || ...
        ~isfield(R,'ValidRates') || ~istable(R.ValidRates)
    R = apt_sensitive_report(R,[]);
end
S = local_filter_false_alarms(R.Summary,plotFalseAlarms);
V = local_filter_false_alarms(R.ValidRates,plotFalseAlarms);
out = char(string(out));
if ~isfolder(out), mkdir(out); end
artifacts = table('Size',[0,6], ...
    'VariableTypes',{'string','string','string','string','logical','string'}, ...
    'VariableNames',{'Experiment','Figure','Format','Path','Success','Message'});
if isempty(S), return; end
mseFamilies=ismember(string(S.Experiment),["false_alarms","network_size"]);
assert(~any(mseFamilies)||ismember('MeanMSEAll',S.Properties.VariableNames), ...
    'APT:SensitivityAllDeviceMSE', ...
    'All-device MSE plots require MeanMSEAll; rebuild the summary from Trials.MSEAll.');
families = ["false_alarms","risk_loss_fraction","network_size", ...
    "hidden_core_sweeps"];
present = unique(string(S.Experiment),'stable');
families = families(ismember(families,present));
if isempty(families), return; end
available = unique(string(S.Dataset),'stable');
canonical = ["LIoT";"Flex";"UOS";"Inspector";"Synthetic";"GHOST"];
datasets = canonical(ismember(canonical,available));
extraDatasets = setdiff(available,canonical,'stable');
datasets = [datasets;extraDatasets];

for j = 1:numel(families)
    family = families(j);
    Q = S(string(S.Experiment) == family,:);
    if family=="hidden_core_sweeps"
        fig=local_core_figure(Q,c,style,datasets);
        artifacts=[artifacts;local_export(fig,out, ...
            local_stem(family,'CoreCount',1),family,c)]; %#ok<AGROW>
        if ~c.PlotVisible,close(fig);end
        continue;
    end
    if family=="network_size"
        hasDegree=ismember('CoreSweep',Q.Properties.VariableNames) && ...
            any(string(Q.CoreSweep)=="mean_degree");
        if hasDegree
            fig=local_synthetic_figure(Q,c,style);
            stem='FigSensitivity03_Synthetic_MSEAll';
        else
            fig=local_size_figure(Q,c,style);
            stem=local_stem(family,'MSEAll',1);
        end
        artifacts=[artifacts;local_export(fig,out,stem,family,c)]; %#ok<AGROW>
        if ~c.PlotVisible,close(fig);end
        continue;
    end
    if family=="risk_loss_fraction"
        riskMetric='HiddenIdentifiedRiskLoss';
        assert(all(ismember({'MeanHiddenIdentifiedRiskLoss', ...
            'CI95HiddenIdentifiedRiskLoss'},Q.Properties.VariableNames)), ...
            'APT:SensitivityHiddenRiskLoss', ...
            'Hidden-risk figures require MeanHiddenIdentifiedRiskLoss and CI95HiddenIdentifiedRiskLoss.');
        for policy=string(c.CoveragePolicies)
            P=Q(string(Q.CoveragePolicy)==policy & string(Q.Variant)~="IDSOnly",:);
            if isempty(P),continue;end
            for page=1:ceil(numel(datasets)/6)
                names=datasets((page-1)*6+1:min(page*6,numel(datasets)));
                [fig,~]=local_metric_figure(P,names,family,riskMetric,c,style);
                stem=[local_stem(family,riskMetric,page),'_',lower(char(policy))];
                artifacts=[artifacts;local_export(fig,out,stem,family,c)]; %#ok<AGROW>
                if ~c.PlotVisible,close(fig);end
            end
        end
        continue;
    end
    for page = 1:ceil(numel(datasets)/6)
        names = datasets((page-1)*6+1:min(page*6,numel(datasets)));
        [fig,~] = local_metric_figure(Q,names,family,'MSEAll',c,style);
        stem = local_stem(family,'MSEAll',page);
        artifacts = [artifacts;local_export(fig,out,stem,family,c)]; %#ok<AGROW>
        if ~c.PlotVisible, close(fig); end
    end
end
% Selected-experiment replotters may intentionally omit validity-rate panels.
if isempty(V),return;end
for page = 1:ceil(numel(datasets)/6)
    names = datasets((page-1)*6+1:min(page*6,numel(datasets)));
    fig = local_validity_figure(V,names,families,c,style);
    artifacts = [artifacts;local_export(fig,out, ...
        local_stem('all','ValidRates',page),"all",c)]; %#ok<AGROW>
    if ~c.PlotVisible, close(fig); end
end
end

function T=local_filter_false_alarms(T,values)
% Only filter local plotting tables; the saved observations/scores are intact.
if isempty(T),return;end
isFalseAlarm=string(T.Experiment)=="false_alarms";
if ~any(isFalseAlarm),return;end
assert(ismember('X',T.Properties.VariableNames),'APT:SensitivityFalseAlarmGrid', ...
    'The false-alarm summary must include its numeric X coordinate.');
matches=any(abs(double(T.X(:))-values(:)')<1e-9,2);
T=T(~isFalseAlarm|(T.X>0&matches),:);
end

function fig=local_size_figure(Q,c,style)
% Fig03 shares the method colors, lines, CI bands and typography of Fig01.
style.Fonts.TickSize=12;style.Fonts.LabelSize=14;style.Fonts.LegendSize=12;
style.LineWidth=1.05;style.MarkerSize=4.8;
fig=figure('Visible',local_visible(c),'Color','w','Units','centimeters', ...
    'Position',[2 2 18 10]);
layout=tiledlayout(fig,1,1,'Padding','compact','TileSpacing','compact');
ax=nexttile(layout);local_axes(ax,style);
set(ax,'LineWidth',.8,'TickDir','in','TickLength',[.015 .015], ...
    'GridColor',[.78 .81 .85],'GridAlpha',.32,'GridLineStyle',':');
D=Q(string(Q.Dataset)=="Synthetic",:);
handles=local_show2know_trend(ax,D,style,'MSEAll',"network_size");
xlabel(ax,{'Number of devices';'{\bf Synthetic}'}, ...
    'FontName',style.Fonts.FontName,'FontSize',style.Fonts.LabelSize, ...
    'FontWeight','normal','Interpreter','tex','Tag','NetworkSizePanelLabel');
ylabel(ax,'MSE','FontName',style.Fonts.FontName,'FontSize',style.Fonts.LabelSize, ...
    'Interpreter','none');
% Reserve clear space for the five-entry legend while displaying every CI.
upper=double(D.MeanMSEAll);
if ismember('CI95MSEAll',D.Properties.VariableNames)
    errors=double(D.CI95MSEAll);errors(~isfinite(errors))=0;
    upper=upper+max(errors,0);
end
upper=upper(isfinite(upper));ymax=.04;
if ~isempty(upper),ymax=max(ymax,1.10*max(upper));end
ylim(ax,[0 ymax]);if ymax==.04,yticks(ax,0:.01:.04);end
if ~isempty(handles)
    names=string(get(handles,'DisplayName'));
    lg=legend(ax,handles,cellstr(names),'Location','northwest', ...
        'Orientation','vertical','NumColumns',1,'Box','on','Color','w', ...
        'BackgroundAlpha',.8,'EdgeColor',[.25 .25 .25],'LineWidth',.6, ...
        'TextColor','k','FontName',style.Fonts.FontName, ...
        'FontSize',style.Fonts.LegendSize,'Interpreter','none');
    lg.ItemTokenSize=[18,10];
end
local_fonts(fig,style);
set(findall(fig,'Tag','NetworkSizePanelLabel'),'Interpreter','tex');
drawnow;
legendShiftUpPt=3;
for lg=reshape(findall(fig,'Type','legend'),1,[])
    previousUnits=lg.Units;lg.Units='points';position=lg.Position;
    position(2)=position(2)+legendShiftUpPt;lg.Position=position;lg.Units=previousUnits;
end
end

function fig=local_synthetic_figure(Q,c,style)
% Fig03(a) retains the saved size experiment; Fig03(b) varies actual mean degree.
% CoreSweep distinguishes the two arms without creating another experiment ID.
% 双子图画布28×13 cm，缩短横向比例，保留并排布局。
% 双子图字体：刻度14 pt、坐标轴标签及子图名称16 pt；图例保持12 pt。
style.Fonts.TickSize=14;style.Fonts.LabelSize=16;style.Fonts.LegendSize=12;
style.LineWidth=1.05;style.MarkerSize=4.8;
Q=Q(string(Q.Dataset)=="Synthetic",:);
isDegree=string(Q.CoreSweep)=="mean_degree";
parts={Q(~isDegree,:),Q(isDegree,:)};
families=["network_size","mean_degree"];
xlabels={'Number of devices','Average degree'};
captions={'{\bf (a) Network size}','{\bf (b) Network density}'};
fig=figure('Visible',local_visible(c),'Color','w','Units','centimeters', ...
    'Position',[2 2 28 13]);
layout=tiledlayout(fig,1,2,'Padding','compact','TileSpacing','compact');
% A common scale makes prediction error directly comparable across both arms.
upper=double(Q.MeanMSEAll);
if ismember('CI95MSEAll',Q.Properties.VariableNames)
    errors=double(Q.CI95MSEAll);errors(~isfinite(errors))=0;
    upper=upper+max(errors,0);
end
upper=upper(isfinite(upper));ymax=.04;
if ~isempty(upper),ymax=max(ymax,1.10*max(upper));end
for panel=1:2
    ax=nexttile(layout,panel);local_axes(ax,style);
    ax.Tag=char("SyntheticMSE_"+families(panel));
    set(ax,'LineWidth',.8,'TickDir','in','TickLength',[.015 .015], ...
        'GridColor',[.78 .81 .85],'GridAlpha',.32,'GridLineStyle',':');
    D=parts{panel};handles=gobjects(0,1);
    if isempty(D)
        local_empty(ax,'No saved results for this arm');
    else
        handles=local_show2know_trend(ax,D,style,'MSEAll',families(panel));
    end
    xlabel(ax,{xlabels{panel};captions{panel}}, ...
        'FontName',style.Fonts.FontName,'FontSize',style.Fonts.LabelSize, ...
        'FontWeight','normal','Interpreter','tex','Tag','SyntheticComparisonPanelLabel');
    ylabel(ax,'MSE','FontName',style.Fonts.FontName,'FontSize',style.Fonts.LabelSize, ...
        'Interpreter','none');
    ylim(ax,[0 ymax]);if ymax==.04,yticks(ax,0:.01:.04);end
    if ~isempty(handles)
        names=string(get(handles,'DisplayName'));
        lg=legend(ax,handles,cellstr(names),'Location','northwest', ...
            'Orientation','vertical','NumColumns',1,'Box','on','Color','w', ...
            'BackgroundAlpha',.8,'EdgeColor',[.25 .25 .25],'LineWidth',.6, ...
            'TextColor','k','FontName',style.Fonts.FontName, ...
            'FontSize',style.Fonts.LegendSize,'Interpreter','none');
        lg.ItemTokenSize=[18,10];
    end
end
local_fonts(fig,style);
set(findall(fig,'Tag','SyntheticComparisonPanelLabel'),'Interpreter','tex');
drawnow;
legendShiftUpPt=3;
for lg=reshape(findall(fig,'Type','legend'),1,[])
    previousUnits=lg.Units;lg.Units='points';position=lg.Position;
    position(2)=position(2)+legendShiftUpPt;lg.Position=position;lg.Units=previousUnits;
end
end

function fig=local_core_figure(Q,c,style,datasets)
% FigSensitivity04: reference-style three-panel structural-core sensitivity.
% Times New Roman: ticks 16 pt, axis labels/panel captions 18 pt, legends 14 pt.
% Legends stay INSIDE each plot: (a) NW opaque, (b,c) NE with 20% transparency.
style.Fonts.TickSize=16;style.Fonts.LabelSize=18;style.Fonts.LegendSize=14;
style.LineWidth=1.6;style.MarkerSize=6;
fig=figure('Visible',local_visible(c),'Color','w','Units','centimeters', ...
    'Position',[2 2 32 10.5]);
layout=tiledlayout(fig,1,3,'Padding','compact','TileSpacing','compact');
sweeps=["fraction","coverage","detection"];
panelCaptions={'{\bf (a) Attack scale}','{\bf (b) IDS coverage}', ...
    '{\bf (c) Detection probability}'};
xLabels={'Compromised devices','IDS coverage rate','IDS detection probability'};
% Stable network encodings, matching the supplied reference figure.
networkNames=["LIoT","Flex","UOS","Inspector","Synthetic","GHOST"];
markers={'^','x','p','o','d','s'};
lineStyles={'--','--','-','-','-','-'};
for panel=1:3
    ax=nexttile(layout,panel);local_axes(ax,style);
    ax.Tag=char("CoreSensitivity_"+sweeps(panel));
    set(ax,'Box','on','LineWidth',.8,'TickDir','in','TickLength',[.012 .012], ...
        'XMinorTick','on','YMinorTick','on','XGrid','on','YGrid','on', ...
        'GridColor',[.76 .79 .82],'GridAlpha',.22,'GridLineStyle','--', ...
        'XMinorGrid','off','YMinorGrid','off');
    ymax=0;hasData=false;handles=gobjects(0,1);
    for di=1:numel(datasets)
        D=Q(string(Q.CoreSweep)==sweeps(panel) & ...
            string(Q.Dataset)==datasets(di),:);
        if isempty(D),continue;end
        [~,order]=sort(D.X);D=D(order,:);
        x=D.X;y=D.MeanCoreCount;
        finite=isfinite(x)&isfinite(y);
        if ~any(finite),continue;end
        index=find(networkNames==datasets(di),1);
        if isempty(index),index=mod(di-1,numel(markers))+1;end
        color=style.NetworkColors(index,:);
        indices=1:max(1,ceil(nnz(finite)/7)):nnz(finite);
        face='w';markerSize=style.MarkerSize;
        if datasets(di)=="UOS",face=color;markerSize=7.5;end
        h=plot(ax,x(finite),y(finite),'Color',color, ...
            'LineStyle',lineStyles{index},'LineWidth',style.LineWidth, ...
            'Marker',markers{index},'MarkerIndices',indices, ...
            'MarkerSize',markerSize,'MarkerFaceColor',face, ...
            'MarkerEdgeColor',color,'DisplayName',char(datasets(di)), ...
            'Tag','CoreSensitivity_MeanCoreCount');
        handles(end+1,1)=h; %#ok<AGROW>
        ymax=max(ymax,max(y(finite)));hasData=true;
    end
    values=unique(Q.X(string(Q.CoreSweep)==sweeps(panel) & isfinite(Q.X)));
    if ~isempty(values),local_x_ticks(ax,values,"hidden_core_sweeps");end
    if hasData,ylim(ax,[0,max(1,1.08*ymax)]);
    else,local_empty(ax,'No finite core estimates');end
    if hasData
        if ymax>10,yticks(ax,0:5:floor(ax.YLim(2)/5)*5);
        else,yticks(ax,0:2:floor(ax.YLim(2)/2)*2);end
    end
    xlabel(ax,{xLabels{panel};panelCaptions{panel}}, ...
        'FontName',style.Fonts.FontName,'FontSize',style.Fonts.LabelSize, ...
        'Interpreter','tex','Tag','CoreSensitivityPanelLabel');
    if panel==1
        ylabel(ax,'Mean hidden-core size','FontName',style.Fonts.FontName, ...
            'FontSize',style.Fonts.LabelSize,'Interpreter','none');
    end
    if ~isempty(handles)
        location='northeast';alpha=.8;
        if panel==1,location='northwest';alpha=1;end
        lg=legend(ax,handles,cellstr(string(get(handles,'DisplayName'))), ...
            'Location',location,'Orientation','vertical','NumColumns',1, ...
            'Box','on','Color','w','BackgroundAlpha',alpha, ...
            'EdgeColor',[.2 .2 .2],'LineWidth',.65,'TextColor','k', ...
            'FontName',style.Fonts.FontName,'FontSize',style.Fonts.LegendSize, ...
            'Interpreter','none','Tag',char("CoreSensitivityLegend_"+sweeps(panel)));
        lg.ItemTokenSize=[20,10];
        % Native NW/NE anchoring keeps the legend inside when the figure resizes.
    end
end
local_fonts(fig,style);
set(findall(fig,'Tag','CoreSensitivityPanelLabel'),'Interpreter','tex');
drawnow;
end

function [fig,layout] = local_metric_figure(Q,datasets,family,metric,c,style)
% Shared style for the false-alarm MSE and deployment-specific risk figures.
% Show2Know-inspired CI/line layout; user-requested high-contrast colors.
isFalseAlarmMSE = string(family)=="false_alarms" && string(metric)=="MSEAll";
isRiskLoss = string(family)=="risk_loss_fraction" && string(metric)=="HiddenIdentifiedRiskLoss";
isStyledComparison=isFalseAlarmMSE||isRiskLoss;
labelTag='FalseAlarmPanelLabel';if isRiskLoss,labelTag='RiskLossPanelLabel';end
if isStyledComparison
    style.Fonts.TickSize=12;style.Fonts.LabelSize=14;
    % 此处调整图例字号、普通方法线宽(pt)及标记尺寸。
    style.Fonts.LegendSize=12;style.LineWidth=1.05;style.MarkerSize=4.8;
end
[fig,layout] = local_canvas(c,style,numel(datasets));
if isStyledComparison && numel(datasets)>3
    fig.Position(3:4)=[26.4,16.2];
end
sharedHandles=gobjects(0,1);
columns=min(3,numel(datasets));
for k = 1:numel(datasets)
    ax = nexttile(layout,k);
    D = Q(string(Q.Dataset) == datasets(k),:);
    local_axes(ax,style);
    if isStyledComparison
        set(ax,'LineWidth',.8,'TickDir','in','TickLength',[.015 .015], ...
            'GridColor',[.78 .81 .85],'GridAlpha',.32,'GridLineStyle',':');
    end
    panelName=sprintf('(%s) %s',char('a'+k-1),char(datasets(k)));
    if ~isStyledComparison
        title(ax,panelName,'Interpreter','none','FontWeight','normal');
    end
    handles=gobjects(0,1);
    if isempty(D)
        local_empty(ax,'No trials');
    else
        if isStyledComparison
            handles=local_show2know_trend(ax,D,style,metric,family);
        else
            handles=local_trend(ax,D,family,metric,style);
        end
        if isempty(sharedHandles)&&~isempty(handles),sharedHandles=handles;end
    end
    if isStyledComparison
        xlabel(ax,{local_x_label(family);['{\bf ' panelName '}']}, ...
            'Interpreter','tex','FontSize',style.Fonts.LabelSize, ...
            'FontWeight','normal','Tag',labelTag);
        if isFalseAlarmMSE,yLabel='MSE';else,yLabel='Risk loss';end
        ylabel(ax,yLabel,'Interpreter','none','FontSize',style.Fonts.LabelSize);
        if ~isempty(handles)
            names=string(get(handles,'DisplayName'));
            lg=legend(ax,handles,cellstr(names),'Location','northwest', ...
                'Orientation','vertical','NumColumns',1,'Box','on','Color','w', ...
                'BackgroundAlpha',.8, ... % 1为不透明，0为全透明；此处为20%透明。
                'EdgeColor',[.25 .25 .25],'LineWidth',.6, ...
                'TextColor','k','FontName',style.Fonts.FontName, ...
                'FontSize',style.Fonts.LegendSize,'Interpreter','none');
            lg.ItemTokenSize=[18,10];
        end
    else
        if k<=numel(datasets)-columns,xlabel(ax,'');end
        if mod(k-1,columns)~=0,ylabel(ax,'');end
    end
end
if isFalseAlarmMSE
    % Common linear limits make the six networks directly comparable.
    means=double(Q.MeanMSEAll);upper=means;
    if ismember('CI95MSEAll',Q.Properties.VariableNames)
        errors=double(Q.CI95MSEAll);errors(~isfinite(errors))=0;
        upper=means+max(errors,0);
    end
    upper=upper(isfinite(upper));
    if ~isempty(upper) && max(upper)>0
        requested=1.08*max(upper);power=10^floor(log10(requested));
        steps=[1 2 2.5 5 10];index=find(steps>=requested/power,1);
        ceiling=steps(index)*power;
        for ax=reshape(findall(fig,'Type','axes'),1,[])
            ylim(ax,[0 ceiling]);yticks(ax,linspace(0,ceiling,6));
        end
    end
end
if ~isStyledComparison
    heading = local_family_label(family);
    if family=="risk_loss_fraction"
        heading=sprintf('%s IDS deployment',char(string(Q.CoveragePolicy(1))));
    end
    local_heading(layout,heading,style);
    if ~isempty(sharedHandles)
        local_legend(sharedHandles(1).Parent,sharedHandles,style,false);
    end
end
local_fonts(fig,style);
if isStyledComparison
    % local_fonts uses plain text globally; restore TeX only for this two-line
    % label so only the dataset caption is bold, while the x-axis label stays normal.
    set(findall(fig,'Tag',labelTag),'Interpreter','tex');
    drawnow; % Finalize fonts and tiled layout before positioning the legends.
    if isRiskLoss
        % Tiled-layout export can reset MATLAB's automatic exponent display.
        % Scale each panel's ticks explicitly so all six panels stay consistent.
        for ax=reshape(findall(fig,'Type','axes'),1,[])
            magnitude=max(abs(ylim(ax)));
            if ~isfinite(magnitude)||magnitude<=0,continue;end
            exponent=floor(log10(magnitude));
            scale=10^exponent;
            ticks=yticks(ax);
            ax.YAxis.Exponent=0;
            ax.YTickLabelMode='manual';
            ax.YTickLabel=cellstr(compose('%.3g',ticks/scale));
            delete(findall(ax,'Tag','RiskLossExponentLabel'));
            text(ax,0,1.015,sprintf('\\times10^{%d}',exponent), ...
                'Units','normalized','HorizontalAlignment','left', ...
                'VerticalAlignment','bottom','Clipping','off', ...
                'Interpreter','tex','FontName',style.Fonts.FontName, ...
                'FontSize',style.Fonts.TickSize,'Color','k', ...
                'Tag','RiskLossExponentLabel');
        end
        drawnow;
    end
    legendShiftUpPt=3; % 图例上移距离（pt）；增大该值可继续上移。
    for lg=reshape(findall(fig,'Type','legend'),1,[])
        previousUnits=lg.Units;lg.Units='points';
        position=lg.Position;position(2)=position(2)+legendShiftUpPt;
        lg.Position=position;lg.Units=previousUnits;
    end
end
end

function handles=local_show2know_trend(ax,D,style,metric,family)
% Native MATLAB adaptation of Show2Know's line/fill visual examples.
% Styling references (no source/statistical code copied):
% https://github.com/Winn1y/Show2Know/blob/main/0%20Collection%20and%20Color/Color/PaperColorTemple.md
% https://github.com/Winn1y/Show2Know/blob/main/2%20Line%20Plot/95ConfidenceInterval/draw_95_CI.py
% Only existing Mean<metric> / CI95<metric> are displayed; nothing is recomputed.
if nargin<4,metric='MSEAll';end
if nargin<5,family="false_alarms";end
meanName=['Mean',char(metric)];ciName=['CI95',char(metric)];
variants=local_variants(D.Variant);handles=gobjects(0,1);
% 最终绘图配色（RGB 0--255；顺序必须与preferred保持一致）。
palette=[ ...
      0 114 178;  % IDSOnly：蓝色   #0072B2
    213  94   0;  % RWR：橙红色     #D55E00
    183 149   0;  % LGC：金黄色     #B79500
    142  68 173;  % BAG：紫色       #8E44AD
     22 138  69]/255; % SBI：绿色   #168A45
preferred=["IDSOnly";"RWR";"LGC";"BAG";"SBI"];
markers={'o','s','^','d','v'};lineStyles={'-','--','-.',':','-'};
series=cell(numel(variants),1);colors=zeros(numel(variants),3);upperBounds=[];
for k=1:numel(variants)
    index=find(preferred==variants(k),1);
    if isempty(index),index=mod(k-1,size(palette,1))+1;end
    colors(k,:)=palette(index,:);
    A=D(string(D.Variant)==variants(k),:);
    [~,order]=sortrows([A.X,A.SettingID],[1,2]);A=A(order,:);
    x=double(A.X(:));y=double(A.(meanName)(:));
    if ismember(ciName,A.Properties.VariableNames)
        err=double(A.(ciName)(:));
    else
        err=nan(size(y));
    end
    series{k}=struct('x',x,'y',y,'index',index);
    finite=isfinite(x)&isfinite(y)&isfinite(err);
    upperBounds=[upperBounds;y(isfinite(y));y(finite)+max(err(finite),0)]; %#ok<AGROW>
    % Split at absent CIs; do not invent a ribbon across missing observations.
    transitions=diff([false;finite;false]);starts=find(transitions==1);stops=find(transitions==-1)-1;
    for run=1:numel(starts)
        ids=(starts(run):stops(run))';
        lower=max(0,y(ids)-max(err(ids),0));upper=y(ids)+max(err(ids),0);
        if numel(ids)>1
            % Preblend against white rather than alpha-rasterizing PDF export.
            % 16%方法颜色与84%白色混合，保留矢量导出。
            bandColor=.16*colors(k,:)+.84*[1 1 1];
            patch(ax,[x(ids);flipud(x(ids))],[lower;flipud(upper)],bandColor, ...
                'EdgeColor','none','HandleVisibility','off', ...
                'Tag','Show2Know_CI95','DisplayName',char(variants(k)));
        else
            errorbar(ax,x(ids),y(ids),y(ids)-lower,upper-y(ids), ...
                'LineStyle','none','Color',.5*colors(k,:)+.5*[1 1 1], ...
                'CapSize',2,'HandleVisibility','off');
        end
    end
end
% All uncertainty bands precede every line, keeping the means in front.
for k=1:numel(variants)
    A=series{k};if all(~isfinite(A.x)|~isfinite(A.y)),continue;end
    % SBI保持轻微强调；此处调整SBI专用线宽(pt)。
    width=style.LineWidth;if variants(k)=="SBI",width=1.20;end
    index=A.index;
    h=plot(ax,A.x,A.y,'Color',colors(k,:), ...
        'LineStyle',lineStyles{index},'LineWidth',width, ...
        'Marker',markers{index},'MarkerSize',style.MarkerSize, ...
        'MarkerFaceColor','w','MarkerEdgeColor',colors(k,:), ...
        'DisplayName',char(variants(k)),'Tag',['Show2Know_Mean',char(metric)]);
    handles(end+1,1)=h; %#ok<AGROW>
end
values=unique(D.X(isfinite(D.X)));
if ~isempty(values),local_x_ticks(ax,values,family);end
if family=="risk_loss_fraction"&&~isempty(upperBounds)&&max(upperBounds)>0
    ylim(ax,[0,1.10*max(upperBounds)]);
end
end

function [fig,layout] = local_canvas(c,style,n)
if n==1,rows=1;columns=1;width=18;height=10;
elseif n<=3,rows=1;columns=n;width=8*n+1;height=8.2;
else,rows=2;columns=3;width=25.5;height=15.0;end
fig = figure('Visible',local_visible(c),'Color','w','Units','centimeters', ...
    'Position',[2,2,width,height]);
layout = tiledlayout(fig,rows,columns,'Padding','compact','TileSpacing','compact');
set(fig,'DefaultAxesFontName',style.Fonts.FontName, ...
    'DefaultAxesColor','w','DefaultAxesXColor','k','DefaultAxesYColor','k', ...
    'DefaultTextFontName',style.Fonts.FontName,'DefaultTextColor','k', ...
    'DefaultTextInterpreter','none','DefaultAxesTickLabelInterpreter','none', ...
    'DefaultLegendInterpreter','none');
end

function visible=local_visible(c)
visible='off';
if (islogical(c.PlotVisible)||isnumeric(c.PlotVisible))&&c.PlotVisible
    visible='on';
elseif ischar(c.PlotVisible)||isstring(c.PlotVisible)
    visible=char(string(c.PlotVisible));
end
end

function local_axes(ax,style)
set(ax,'Color','w','XColor',[.15 .15 .15],'YColor',[.15 .15 .15], ...
    'GridColor',[.84 .84 .84], ...
    'FontName',style.Fonts.FontName,'FontSize',style.Fonts.TickSize, ...
    'LineWidth',style.AxisWidth,'Box','off','TickDir','out', ...
    'XTickLabelRotation',0,'TickLabelInterpreter','none','Layer','top');
hold(ax,'on');
ax.YGrid='on';ax.XGrid='off';ax.GridAlpha=.45;
end

function handles=local_trend(ax,D,family,metric,style)
handles=gobjects(0,1);
meanName = ['Mean',char(metric)];
ciName = ['CI95',char(metric)];
if isempty(D) || ~ismember(meanName,D.Properties.VariableNames)
    local_empty(ax,'No applicable results'); return;
end
variants = local_variants(D.Variant);
colors = local_variant_colors(variants);
markers = {'o','s','^','d','v','>','<','p'};
upperBounds=[];
for k = 1:numel(variants)
    A = D(string(D.Variant) == variants(k),:);
    [~,order] = sortrows([A.X,A.SettingID],[1,2]); A = A(order,:);
    x = A.X; y = A.(meanName);
    if all(~isfinite(x) | ~isfinite(y)), continue; end
    if ismember(ciName,A.Properties.VariableNames),err=A.(ciName);else,err=nan(size(y));end
    finite = isfinite(x) & isfinite(y) & isfinite(err);
    if any(finite)
        ciColor=.48*colors(k,:)+.52*[1 1 1];
        lo=min(max(y(finite),0),max(err(finite),0));
        hi=max(err(finite),0);
        errorbar(ax,x(finite),y(finite),lo,hi,'LineStyle','none', ...
            'Color',ciColor,'LineWidth',.75,'CapSize',2,'HandleVisibility','off');
        upperBounds=[upperBounds;y(finite)+hi]; %#ok<AGROW>
    end
    handles(end+1,1)=plot(ax,x,y,'-', ...
        'Color',colors(k,:),'LineWidth',style.LineWidth, ...
        'Marker',markers{mod(k-1,numel(markers))+1},'MarkerSize',style.MarkerSize, ...
        'MarkerFaceColor','w','DisplayName',char(variants(k))); %#ok<AGROW>
    upperBounds=[upperBounds;y(isfinite(y))]; %#ok<AGROW>
end
xlabel(ax,local_x_label(family),'Interpreter','none','FontSize',style.Fonts.LabelSize);
ylabel(ax,local_metric_label(metric),'Interpreter','none','FontSize',style.Fonts.LabelSize);
values = unique(D.X(isfinite(D.X)));
if ~isempty(values)
    local_x_ticks(ax,values,family);
end
if ~isempty(upperBounds)
    ymax=max(upperBounds);
    if ymax>0,ylim(ax,[0,1.10*ymax]);end
else
    local_empty(ax,'No finite valid estimates');
end
end

function local_x_ticks(ax,values,family)
% 按数值范围等分刻度，避免对数据点索引取整造成刻度间距不均。
% 所有曲线仍使用原始实验参数作为横坐标，不改变数据位置。
values=unique(values(isfinite(values)));
if isempty(values),return;end
set(ax,'XScale','linear','XTickLabelRotation',0);
if isscalar(values)
    padding=max(.05,abs(values)*.05);xlim(ax,values+[-padding,padding]);
    ticks=values;
else
    delta=max(values)-min(values);paddingFactor=.035;
    if family=="mean_degree",paddingFactor=.06;end
    xlim(ax,[min(values)-paddingFactor*delta,max(values)+paddingFactor*delta]);
    tickCount=min(6,numel(values));
    if family=="risk_loss_fraction",tickCount=min(5,numel(values));end
    if family=="mean_degree" && numel(values)<=10
        ticks=values; % Exact 2M/N values, not edge-delta labels or interpolated results.
    else
        ticks=linspace(min(values),max(values),tickCount);
    end
end
xticks(ax,ticks);
if ismember(string(family),["network_size","mean_degree"])
    xticklabels(ax,compose('%g',ticks));
else
    xticklabels(ax,compose('%g%%',100*ticks));
end
end

function local_legend(ax,handles,style,singlePanel)
if isempty(handles),return;end
names=string(get(handles,'DisplayName'));
lg=legend(ax,handles,cellstr(names),'Orientation','horizontal', ...
    'NumColumns',numel(handles),'Box','off','Color','w', ...
    'TextColor','k','FontName',style.Fonts.FontName, ...
    'FontSize',style.Fonts.LegendSize,'Interpreter','none');
if singlePanel,lg.Location='southoutside';
else,lg.Layout.Tile='south';end
end

function fig = local_validity_figure(V,datasets,families,c,style)
[fig,layout] = local_canvas(c,style,numel(datasets));
columns=min(3,numel(datasets));
barColors=[42 116 166;188 90 45;36 133 99;125 71 178]/255;
for k = 1:numel(datasets)
    ax = nexttile(layout,k); local_axes(ax,style);
    title(ax,sprintf('(%s) %s',char('a'+k-1),char(datasets(k))), ...
        'Interpreter','none','FontWeight','normal');
    D = V(string(V.Dataset) == datasets(k),:);
    rates = nan(numel(families),1);
    for j = 1:numel(families)
        rows = string(D.Experiment) == families(j);
        attempted = sum(D.Attempted(rows));
        if attempted > 0, rates(j) = sum(D.ValidCount(rows))/attempted; end
    end
    for j=1:numel(families)
        if isfinite(rates(j))
            bar(ax,j,rates(j),.62,'FaceColor',barColors(j,:), ...
                'EdgeColor','none');
            text(ax,j,min(1.025,rates(j)+.025),sprintf('%.0f%%',100*rates(j)), ...
                'HorizontalAlignment','center','FontSize',7, ...
                'Color',[.2 .2 .2],'Interpreter','none');
        end
    end
    labels=replace(families,["false_alarms","risk_loss_fraction", ...
        "network_size","hidden_core_sweeps"], ...
        ["False alarms","Risk loss","Network size","Hidden core"]);
    set(ax,'XTick',1:numel(families),'XTickLabel',cellstr(labels), ...
        'XTickLabelRotation',0);
    xlim(ax,[.4,numel(families)+.6]); ylim(ax,[0,1.05]);
    ylabel(ax,'Valid trial rate','Interpreter','none');
    if mod(k-1,columns)~=0,ylabel(ax,'');end
    if isempty(D), local_empty(ax,'No trials'); end
end
local_heading(layout,'Valid trial rate by experiment',style);
local_fonts(fig,style);
end

function variants = local_variants(values)
variants = unique(string(values),'stable');
preferred = ["IDSOnly";"RWR";"LGC";"BAG";"SBI"];
variants = [preferred(ismember(preferred,variants));setdiff(variants,preferred,'stable')];
end

function colors = local_variant_colors(variants)
colors = lines(max(2,numel(variants)));
colors = colors(1:numel(variants),:);
for j = 1:numel(variants)
    switch variants(j)
        case "IDSOnly",colors(j,:)=[0 105 166]/255;
        case "RWR",colors(j,:)=[194 77 18]/255;
        case "LGC",colors(j,:)=[169 125 0]/255;
        case "BAG",colors(j,:)=[125 71 178]/255;
        case "SBI",colors(j,:)=[0 125 88]/255;
    end
end
end

function local_heading(layout,label,style)
title(layout,label,'Interpreter','none','FontName',style.Fonts.FontName, ...
    'FontSize',style.Fonts.TitleSize+1,'FontWeight','normal','Color','k');
end

function local_fonts(fig,style)
objects = findall(fig,'-property','FontName');
for k = 1:numel(objects), objects(k).FontName = style.Fonts.FontName; end
objects = findall(fig,'-property','Interpreter');
for k = 1:numel(objects), objects(k).Interpreter = 'none'; end
objects = findall(fig,'-property','TickLabelInterpreter');
for k = 1:numel(objects), objects(k).TickLabelInterpreter = 'none'; end
objects = findall(fig,'-property','XTickLabelRotation');
for k = 1:numel(objects), objects(k).XTickLabelRotation = 0; end
objects = findall(fig,'Type','text');
for k = 1:numel(objects), objects(k).Color = 'k'; end
end

function local_empty(ax,label)
text(ax,.5,.5,label,'Units','normalized','HorizontalAlignment','center', ...
    'Interpreter','none','FontSize',8);
set(ax,'XTick',[],'YTick',[]);
end

function label = local_family_label(family)
switch char(string(family))
    case 'false_alarms',label='False-alarm sensitivity: all-device MSE';
    case 'risk_loss_fraction',label='Attack-size sensitivity';
    case 'network_size',label='Network-size sensitivity';
    case 'hidden_core_sweeps',label='Structural hidden-core sensitivity';
    otherwise,label=strrep(char(string(family)),'_',' ');
end
end

function label = local_x_label(family)
switch char(string(family))
    case 'network_size', label = 'Number of devices';
    case 'risk_loss_fraction', label = 'Compromised devices';
    case 'false_alarms', label = 'False-alarm probability';
    otherwise, label = 'Condition value';
end
end

function label = local_metric_label(metric)
switch char(string(metric))
    case 'MSE', label = 'MSE';
    case 'MSEAll', label = 'MSE (all devices)';
    case 'AP', label = 'Average precision';
    case 'CorePrecision', label = 'Core precision';
    case 'CoreJaccard', label = 'Core Jaccard similarity';
    case 'HiddenIdentifiedRiskLoss', label = 'Risk loss';
    case 'TotalIdentifiedRiskLoss', label = 'Effectively identified risk loss';
    otherwise, label = char(string(metric));
end
end

function id = local_family_id(family)
names = ["false_alarms","risk_loss_fraction","network_size", ...
    "hidden_core_sweeps"];
ids = 1:4;
index = find(names == string(family),1);
if isempty(index)
    error('plot_sensitive_analysis:Experiment','Unsupported experiment: %s.',family);
else
    id = ids(index);
end
end

function stem = local_stem(family,metric,page)
if string(family) == "all"
    stem = 'FigSensitivity_valid_rates';
else
    stem = sprintf('FigSensitivity%02d_%s_%s',local_family_id(family), ...
        char(string(family)),char(string(metric)));
end
if page > 1, stem = [stem,'_page',num2str(page)]; end
stem = regexprep(stem,'[^A-Za-z0-9_-]','_');
end

function A = local_export(fig,out,stem,family,c)
formats = unique(lower(erase(string(c.ExportFormats),'.')),'stable');
formats = formats(:);
% Save visible FIG last so its UI layout refresh cannot affect raster exports.
if ismember(string(family),["risk_loss_fraction","network_size","hidden_core_sweeps"])
    formats=[formats(formats~="fig");formats(formats=="fig")];
end
% Retain figure padding for styled risk/size figures; Fig01 exports stay unchanged.
exportPadding={};
if ismember(string(family),["risk_loss_fraction","network_size","hidden_core_sweeps"]),exportPadding={'Padding','figure'};end
A = table(repmat(string(family),numel(formats),1), ...
    repmat(string(stem),numel(formats),1),formats,strings(numel(formats),1), ...
    false(numel(formats),1),strings(numel(formats),1), ...
    'VariableNames',{'Experiment','Figure','Format','Path','Success','Message'});
drawnow;
set(fig,'Color','w','PaperPositionMode','auto');
for ax = reshape(findall(fig,'Type','axes'),1,[])
    set(ax,'Color','w','XColor','k','YColor','k');
end
for j = 1:numel(formats)
    format = char(formats(j));
    file = fullfile(out,[stem,'.',format]); A.Path(j) = string(file);
    try
        switch format
            case 'fig'
                save_APT_visible_fig(fig,file);
            case {'pdf','svg'}
                try
                    exportgraphics(fig,file,'ContentType','vector','BackgroundColor','white',exportPadding{:});
                catch
                    print(fig,file,['-d',format],'-vector');
                end
            case 'png'
                try
                    exportgraphics(fig,file,'Resolution',300,'BackgroundColor','white',exportPadding{:});
                catch
                    print(fig,file,'-dpng','-r300');
                end
            otherwise
                error('plot_sensitive_analysis:ExportFormat','Unsupported export format: %s.',format);
        end
        A.Success(j) = isfile(file);
        if ~A.Success(j), error('plot_sensitive_analysis:MissingExport','Export did not create %s.',file); end
    catch failure
        A.Message(j) = string(failure.message);
        warning('plot_sensitive_analysis:Export','Could not export %s: %s',file,failure.message);
    end
end
end
