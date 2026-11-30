function artifacts=plot_robustness_hidden_risk_loss(R,out)
% Plot hidden-risk loss for each IDS deployment policy across six networks.
% Font sizes (pt): ticks 11, axis/panel labels 13, legend 14.
% Per-panel boxed legends: 55% white opacity (45% transparency).
if nargin<2||isempty(out)
    out=fileparts(mfilename('fullpath'));
end
if ~isfield(R,'Summary')||~istable(R.Summary)
    error('APT:HiddenRiskPlot:Summary','R.Summary must be a summary table.');
end
S=R.Summary;
required={'Dataset','CoveragePolicy','P','Method','MeanTotalHiddenRiskLoss', ...
    'CI95TotalHiddenRiskLoss'};
if ~all(ismember(required,S.Properties.VariableNames))
    error('APT:HiddenRiskPlot:Columns','Summary is missing required result columns.');
end
policies={'Uniform','Degree','Betweenness','Attractiveness'};
methods={'RWR','LGC','BAGPF','SBI'};
displayMethods={'RWR','LGC','BAG','SBI'};
palette=[213 94 0;183 149 0;142 68 173;22 138 69]/255;
markers={'s','^','d','v'};
lineStyles={'--','-.',':','-'};
datasets={'LIoT','Flex','UOS','Inspector','Synthetic','GHOST'};
panelLabels={'(a)LIoT','(b)Flex','(c)UOS','(d)Inspector','(e)Synthetic','(f)GHOST'};
artifacts=table('Size',[0 4], ...
    'VariableTypes',{'string','string','string','logical'}, ...
    'VariableNames',{'CoveragePolicy','Format','File','Success'});

for ip=1:numel(policies)
    policy=policies{ip};
    Q=S(string(S.CoveragePolicy)==policy,:);
    Q.Method=string(Q.Method);
    Q.Method(Q.Method=="BAG")="BAGPF";
    fig=figure('Visible','off','Color','w','InvertHardcopy','off','Units','centimeters', ...
        'Position',[2 2 28 17.5]);
    layout=tiledlayout(fig,2,3,'Padding','compact','TileSpacing','compact');
    panelAxes=gobjects(numel(datasets),1);
    panelLegends=gobjects(numel(datasets),1);
    for id=1:numel(datasets)
        ax=nexttile(layout,id);hold(ax,'on');
        panelAxes(id)=ax;
        legendHandles=gobjects(numel(methods),1);
        ax.Color='w';ax.FontName='Times New Roman';ax.FontSize=11;
        ax.TickLabelInterpreter='tex';
        ax.XColor=[.15 .15 .15];ax.YColor=[.15 .15 .15];
        ax.LineWidth=.8;ax.TickDir='in';ax.Box='off';
        ax.XGrid='on';ax.YGrid='on';ax.GridColor=[.82 .82 .82];
        ax.GridAlpha=.55;ax.GridLineStyle=':';
        D=Q(string(Q.Dataset)==datasets{id},:);
        if isempty(D)
            text(ax,.5,.5,'No results','Units','normalized', ...
                'HorizontalAlignment','center','FontName','Times New Roman', ...
                'Color',[.15 .15 .15]);
        else
            % Draw every confidence band first so none can cover another method's curve.
            for im=1:numel(methods)
                A=D(D.Method==methods{im},:);
                if isempty(A),continue;end
                A=sortrows(A,'P');
                x=double(A.P(:));y=double(A.MeanTotalHiddenRiskLoss(:));
                ci=double(A.CI95TotalHiddenRiskLoss(:));
                valid=isfinite(x)&isfinite(y)&isfinite(ci);
                lower=max(0,y-max(ci,0));upper=y+max(ci,0);
                transitions=diff([false;valid;false]);
                starts=find(transitions==1);stops=find(transitions==-1)-1;
                for run=1:numel(starts)
                    ix=(starts(run):stops(run))';
                    if numel(ix)>1
                        patch(ax,[x(ix);flipud(x(ix))], ...
                            [lower(ix);flipud(upper(ix))],palette(im,:), ...
                            'FaceAlpha',.07,'EdgeColor','none', ...
                            'HandleVisibility','off');
                    elseif numel(ix)==1
                        errorbar(ax,x(ix),y(ix),y(ix)-lower(ix), ...
                            upper(ix)-y(ix),'LineStyle','none', ...
                            'Color',.5*palette(im,:)+.5*[1 1 1], ...
                            'CapSize',2,'HandleVisibility','off');
                    end
                end
            end
            for im=1:numel(methods)
                A=D(D.Method==methods{im},:);
                if isempty(A),continue;end
                A=sortrows(A,'P');
                x=double(A.P(:));y=double(A.MeanTotalHiddenRiskLoss(:));
                h=plot(ax,x,y,'Color',palette(im,:), ...
                    'LineStyle',lineStyles{im},'LineWidth',1.15, ...
                    'Marker',markers{im},'MarkerSize',4.2, ...
                    'MarkerFaceColor','w','MarkerEdgeColor',palette(im,:), ...
                    'DisplayName',displayMethods{im});
                legendHandles(im)=h;
            end
        end
        xlabel(ax,{'Non-rational probability, {\it p}_{I}', ...
            ['{\bf ' panelLabels{id} '}']}, ...
            'Interpreter','tex','FontName','Times New Roman','FontSize',13,'Color',[.15 .15 .15]);
        ylabel(ax,'Risk loss {\it L}','Interpreter','tex', ...
            'FontName','Times New Roman','FontSize',13,'Color',[.15 .15 .15]);
        xlim(ax,[0 1]);xticks(ax,0:.2:1);
        hold(ax,'off');
        keep=isgraphics(legendHandles);
        if any(keep)
            lgd=legend(ax,legendHandles(keep),displayMethods(keep), ...
                'Orientation','horizontal','Location','best','NumColumns',2, ...
                'Box','on','Color','w','EdgeColor',[.35 .35 .35], ...
                'LineWidth',.6,'TextColor',[.15 .15 .15], ...
                'FontSize',14,'FontName','Times New Roman','Interpreter','tex','AutoUpdate','off');
            lgd.ItemTokenSize=[20 12];
            panelLegends(id)=lgd;
        end
    end
    drawnow;
    % A translucent patch survives FIG reopening; MATLAB resets legend fill alpha.
    for id=1:numel(datasets)
        if ~isgraphics(panelLegends(id)),continue;end
        lgd=panelLegends(id); ax=panelAxes(id);
        lgd.Units='normalized'; ax.Units='normalized';
        lp=lgd.Position; ap=ax.Position;
        lgd.Position=lp; % Freeze its chosen in-panel position before adding the fill.
        lgd.Color='none';
        xr=xlim(ax); yr=ylim(ax);
        u=(lp(1)-ap(1))/ap(3); v=(lp(2)-ap(2))/ap(4);
        w=lp(3)/ap(3); h=lp(4)/ap(4);
        x=xr(1)+[u u+w u+w u]*diff(xr);
        y=yr(1)+[v v v+h v+h]*diff(yr);
        xlim(ax,xr);ylim(ax,yr);
        hold(ax,'on');
        patch(ax,x,y,'w','FaceAlpha',.55,'EdgeColor','none', ...
            'HandleVisibility','off','HitTest','off','PickableParts','none', ...
            'Tag','HiddenRiskLegendBackground');
        hold(ax,'off');
    end
    drawnow;
    stem=['FigHiddenRiskLoss_' policy];
    formats={'png','pdf','fig'};
    for jf=1:numel(formats)
        file=fullfile(out,[stem '.' formats{jf}]);success=false;
        try
            switch formats{jf}
                case 'png'
                    exportgraphics(fig,file,'Resolution',300,'BackgroundColor','white');
                case 'pdf'
                    exportgraphics(fig,file,'ContentType','vector','BackgroundColor','white');
                case 'fig'
                    savefig(fig,file);
            end
            success=isfile(file);
        catch failure
            warning('APT:HiddenRiskPlot:Export','Could not export %s: %s', ...
                file,failure.message);
        end
        artifacts=[artifacts;table(string(policy),string(formats{jf}), ...
            string(file),success,'VariableNames',artifacts.Properties.VariableNames)]; %#ok<AGROW>
    end
    close(fig);
end
end
