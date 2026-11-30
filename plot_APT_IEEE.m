function plot_APT_IEEE(R,out,fonts)
R=apt_mse_schema(R);R=apt_sbi_methods(R); % Rename legacy Full rows and omit CoreOnly comparisons.
% Publication-style plots; does not change results or their statistical meaning.
% Retained main experiments: original IDs3/4, output Figures4/5.
% Experiment4 displays all-device MSEAll on common valid snapshots.
if nargin<3,fonts=struct;end % TickSize/LabelSize/TitleSize/LegendSize/FontName
style=apt_scientific_style();
for key=fieldnames(style.Fonts)'
    if ~isfield(fonts,key{1}),fonts.(key{1})=style.Fonts.(key{1});end
end
if nargin<2||isempty(out),out=R.Configuration.OutputRoot;end
if ~isfolder(out),mkdir(out);end
c=R.Configuration;
if isfield(R,'Exp3Summary')&&~isempty(R.Exp3Summary)
    S=R.Exp3Summary;f=newfigure(3.5,2.65);tl=tiledlayout(f,1,1,'TileSpacing','compact','Padding','compact');
    ax=nexttile(tl);h=networkcurves(ax,S,'Errors','Jaccard',false);
    xlabel(ax,'Number of mislabeled alarms');ylabel(ax,'Core Jaccard similarity');
    xticks(ax,unique(S.Errors));xlim(ax,[min(S.Errors)-.25 max(S.Errors)+.25]);ylim(ax,[-.03 1.05]);yticks(ax,0:.2:1);
    lg=legend(h,'Location','south','NumColumns',3,'Box','off');legendstyle(lg);
    finish(f,out,'Fig4_core_robustness',fonts);
end
if isfield(R,'Exp4Trials')&&~isempty(R.Exp4Trials)
    T=R.Exp4Trials;
    if ~ismember('CoveragePolicy',T.Properties.VariableNames)
        T.CoveragePolicy=repmat("Uniform",height(T),1);
    end
    U=T(T.CoveragePolicy=="Uniform",:);
    if ~isempty(U)
        [B,P]=apt_mse_comparison(U,c.ScopeDatasets,c.ComparisonRate,c.Theta,'MSEAll');
        f=newfigure(7.16,3.5);ax=axes(f);axesstyle(ax);
        v=B.MSE(isfinite(B.MSE));upper=1;lower=0.005;
        if ~isempty(v)&&max(v)>0,upper=max(v);end
        if upper<=lower,lower=0;end
        ylim(ax,[lower upper]);ax.Tag='MSEComparisonAxes';
        hatchedbars(ax,B,c.ScopeDatasets);
        xlabel(ax,'Network');ylabel(ax,'MSE (all devices)');
        figureFonts=fonts;figureFonts.TickSize=10;figureFonts.LabelSize=12;figureFonts.LegendSize=9;
        finish(f,out,'Fig5_uniform_comparison_MSEAll',figureFonts);
        writetable(B,fullfile(out,'Fig5_uniform_comparison_MSEAll.csv'));
        writetable(P,fullfile(out,'Fig5_uniform_comparison_MSEAll_pairs.csv'));
    end
end
end
function f=newfigure(w,h)
style=apt_scientific_style();
f=figure('Color','w','Units','inches','Position',[1 1 w h], ...
    'PaperUnits','inches','PaperPosition',[0 0 w h],'PaperSize',[w h]);
set(f,'DefaultAxesFontName',style.Fonts.FontName,'DefaultTextFontName',style.Fonts.FontName, ...
    'DefaultAxesFontSize',style.Fonts.TickSize,'DefaultTextFontSize',style.Fonts.LabelSize, ...
    'DefaultAxesTitleFontWeight','normal','DefaultTextInterpreter','tex');
end
function h=networkcurves(ax,S,x,y,withError)
style=apt_scientific_style();
hold(ax,'on');names=orderednames(S.Dataset);h=gobjects(numel(names),1);
for j=1:numel(names)
    T=sortrows(S(S.Dataset==names(j),:),x);[color,marker,lineStyle]=appearance(names(j));
    args={'Color',color,'Marker',marker,'LineStyle',lineStyle,'LineWidth',style.LineWidth, ...
        'MarkerSize',style.MarkerSize,'MarkerFaceColor','w','DisplayName',char(names(j))};
    if withError
        % Keep actual SD even when intervals cross the theoretical metric bounds.
        h(j)=errorbar(ax,T.(x),T.(y),T.([y 'SD']),'CapSize',3,args{:});
    else,h(j)=plot(ax,T.(x),T.(y),args{:});
    end
end
axesstyle(ax);
end
function names=orderednames(input)
order=["LIoT","Flex","UOS","Inspector","GHOST","Synthetic"]';
names=[order(ismember(order,input));setdiff(unique(input,'stable'),order,'stable')];
end
function [color,marker,style]=appearance(name)
order=["LIoT","Flex","UOS","Inspector","GHOST","Synthetic"];
i=find(order==name,1);if isempty(i),i=1;end
s=apt_scientific_style();colors=s.NetworkColors;
markers={'o','s','^','d','v','>'};styles={'-','--','-.',':','--','-.'};
color=colors(i,:);marker=markers{i};style=styles{i};
end
function axesstyle(ax)
s=apt_scientific_style();
set(ax,'FontName',s.Fonts.FontName,'FontSize',s.Fonts.TickSize,'LineWidth',s.AxisWidth, ...
    'Color','w','XColor','k','YColor','k','Box','off','TickDir','out', ...
    'TickLength',[.012 .012],'XMinorTick','off','YMinorTick','off', ...
    'XGrid','off','YGrid','off','GridColor',[.75 .75 .75],'GridAlpha',.3, ...
    'GridLineStyle',':','Layer','top','TitleFontWeight','normal', ...
    'LabelFontSizeMultiplier',1.1,'TitleFontSizeMultiplier',1.1);
end
function legendstyle(lg)
set(lg,'FontName','Times New Roman','FontSize',10,'TextColor','k','Color','w', ...
    'Interpreter','none','AutoUpdate','off','ItemTokenSize',[20 9]);
end
function finish(f,out,name,fonts)
set_APT_figure_fonts(f,fonts);
set(findall(f,'Type','text'),'Color','k','FontName',fonts.FontName);drawnow;
% 字体和布局确定后绘制条纹及图例，确保导出的符号与柱形一致。
for ax=reshape(findall(f,'Tag','MSEComparisonAxes'),1,[])
    MSEdecorations(ax,fonts);
end
drawnow;
% Both retained figures use the regular vector export path.
print(f,fullfile(out,[name '.pdf']),'-dpdf','-vector');
print(f,fullfile(out,[name '.svg']),'-dsvg','-vector');
print(f,fullfile(out,[name '.png']),'-dpng','-r600');
savefig(f,fullfile(out,[name '.fig']));
end

function hatchedbars(ax,B,names)
% 各柱先画彩色patch，再在矩形内部画斜线；FIG/PDF中都保持可编辑矢量。
hold(ax,'on');n=numel(names);xlim(ax,[.4 n+.6]);xticks(ax,1:n);
xticklabels(ax,names);xtickangle(ax,0);
% 每组从左到右：BAG、IDSOnly、RWR、LGC、SBI。
methodOrder = ["BAGPF","IDSOnly","RWR","LGC","SBI"];
% 与误报敏感性分析曲线保持相同的方法配色；柱体和图例共用此色表。
methodColors = [ ...
    142  68 173;  % BAG：紫色       #8E44AD
      0 114 178;  % IDSOnly：蓝色   #0072B2
    213  94   0;  % RWR：橙红色     #D55E00
    183 149   0;  % LGC：金黄色     #B79500
     22 138  69]/255; % SBI：绿色   #168A45
present = ismember(methodOrder,string(B.Method));
methods = methodOrder(present);
colors = methodColors(present,:);
width=.7/numel(methods);offset=((1:numel(methods))-(numel(methods)+1)/2)*width;dy=diff(ylim(ax));
for j=1:n
    for m=1:numel(methods)
        rows=B.Dataset==string(names{j}) & B.Method==methods(m);value=B.MSE(rows);
        x0=j+offset(m)-width/2;x1=x0+width;
        if isempty(value)||~isfinite(value)
            text(ax,j+offset(m),.03*dy,'NA','HorizontalAlignment','center','FontSize',7);
            value=0;
        end
        h=patch(ax,[x0 x1 x1 x0],[0 0 value value],colors(m,:), ...
            'EdgeColor',[.15 .15 .15],'LineWidth',.7,'DisplayName',char(methods(m)), ...
            'Tag','MSEBar');
        h.UserData=m;h.HandleVisibility='off';
    end
end
% 普通legend只复制patch底色，不会复制单独叠加的条纹。
% 使用相同条纹绘制函数生成矢量图例，保留颜色及斜线方向。
setappdata(ax,'MSELegendStyle',struct('Methods',methods,'Colors',colors));
end

function MSEdecorations(ax,fonts)
delete(findall(ax,'Tag','MSEHatch'));
delete(findall(ax,'Tag','MSEHatchedLegend'));
limits = ylim(ax);
for h=reshape(findall(ax,'Tag','MSEBar'),1,[])
    % Hatch only the visible part of each bar, beginning at the axis lower limit.
    bottom = max(min(h.YData), limits(1));
    top = min(max(h.YData), limits(2));
    hatchrectangle(ax,ax,min(h.XData),bottom, ...
        max(h.XData)-min(h.XData),top-bottom, ...
        h.UserData,'MSEHatch',methodink(h.UserData));
end
set(findall(ax,'Tag','MSEHatch'),'Clipping','on');
style=getappdata(ax,'MSELegendStyle');fontSize=8;if isfield(fonts,'LegendSize'),fontSize=fonts.LegendSize;end
xl=xlim(ax);yl=ylim(ax);sx=diff(xl);sy=diff(yl);g=hggroup('Parent',ax,'Tag','MSEHatchedLegend','HandleVisibility','off');
for m=1:numel(style.Methods)
    % 图例位置参数：相对于坐标轴宽度、高度
    legendXOffset = 0;       % 正值右移，负值左移
    legendYOffset = -0.15;   % 正值上移，负值下移
    legendRowSpacing = 0.08; % 两行图例之间的距离
    col = mod(m-1,3);
    row = floor((m-1)/3);
    x = xl(1) + (col/3 + .02 + legendXOffset)*sx;
    y = yl(2) + ((1.5-row)*legendRowSpacing + legendYOffset)*sy;
    patch('Parent',g,'XData',x+[0 .045 .045 0]*sx,'YData',y+[0 0 .04 .04]*sy,'FaceColor',style.Colors(m,:),'EdgeColor','k','Clipping','off');
    text('Parent',g,'Position',[x+.06*sx y+.02*sy 0],'String',strrep(char(style.Methods(m)),'BAGPF','BAG'),'FontSize',fontSize,'Interpreter','none','Clipping','off');
    hatchrectangle(ax,g,x,y,.045*sx,.04*sy,m,'MSELegendHatch',methodink(m));
end
end

function hatchrectangle(ax,parent,x0,y0,width,height,method,tag,ink)
% 柱形和图例共用颜色、线宽、间距及方向：IDSOnly为/，SBI为\。
if nargin<9,ink=[.25 .25 .25];end
if width<=0||height<=0,return;end
box=getpixelposition(ax,true);sx=diff(xlim(ax))/box(3);sy=diff(ylim(ax))/box(4);
wp=width/sx;hp=height/sy;
for b=(-wp+4):7:hp
    xa=max(0,-b);xb=min(wp,hp-b);
    if xb<=xa,continue;end
    xx=[xa xb];yy=xx+b;if mod(method,2)==0,yy=hp-yy;end
    line('Parent',parent,'XData',x0+xx*sx,'YData',y0+yy*sy, ...
        'Color',ink,'LineWidth',.4,'HandleVisibility','off', ...
        'Clipping','off','Tag',tag);
end
end

function ink=methodink(method)
% Identical ink for each method's bars and legend token.
if method==2,ink=[1 1 1];else,ink=[.3 .3 .3];end
end

