function outputDir = plot_synthetic_hidden_probability_panels(sourceDir,outputDir,datasetFilter)
% Render probability-distribution figures from saved node probabilities.

if nargin < 2 || isempty(outputDir), outputDir = sourceDir; end
if nargin < 3, datasetFilter = []; end
if ~isfolder(outputDir), mkdir(outputDir); end
inputFile = fullfile(sourceDir,'HiddenNodeProbabilities.csv');
assert(isfile(inputFile),'Missing probability table: %s',inputFile);
data = readtable(inputFile);
required = {'CoveragePolicy','Method','Trial','EstimatedProbability'};
assert(all(ismember(required,data.Properties.VariableNames)), ...
    'Probability table is missing required columns.');

policies = {'Uniform','Degree','Betweenness','Attractiveness'};
methods = {'RWR','LGC','BAGPF','SBI'};
displayMethods = {'RWR','LGC','BAG','SBI'};
if ismember('Dataset',data.Properties.VariableNames)
    datasets = unique(string(data.Dataset),'stable');
else
    datasets = "Synthetic";
    data.Dataset = repmat("Synthetic",height(data),1);
end
if ~isempty(datasetFilter)
    requested = string(datasetFilter);
    requested = requested(:);
    missing = setdiff(requested,datasets);
    assert(isempty(missing),'Requested dataset(s) not found: %s.',strjoin(missing,', '));
    datasets = requested;
end
data = data(ismember(string(data.Dataset),datasets),:);
panelLabels = {'(a)','(b)','(c)','(d)'};
% Match the method palette in plot_sensitive_analysis.m (BAGPF maps to BAG).
colors = [213 94 0; 183 149 0; 142 68 173; 22 138 69]/255;
edges = 0:0.02:1;
centers = edges(1:end-1) + diff(edges)/2;
probabilities = double(data.EstimatedProbability);
assert(all(isfinite(probabilities) & probabilities >= 0 & probabilities <= 1), ...
    'Estimated probabilities must be finite and within [0,1].');

histogramPercent = zeros(numel(datasets),numel(policies),numel(methods),numel(centers));
sampleCount = zeros(numel(datasets),numel(policies),numel(methods));
policyValues = string(data.CoveragePolicy);
methodValues = string(data.Method);
methodValues(methodValues == "BAG") = "BAGPF";
datasetValues = string(data.Dataset);
for d = 1:numel(datasets)
    for p = 1:numel(policies)
        for m = 1:numel(methods)
            selected = probabilities(datasetValues == datasets(d) & ...
                policyValues == policies{p} & methodValues == methods{m});
            assert(~isempty(selected),'No observations for %s / %s / %s.', ...
                datasets(d),policies{p},methods{m});
            sampleCount(d,p,m) = numel(selected);
            histogramPercent(d,p,m,:) = 100*histcounts(selected,edges)/numel(selected);
        end
        assert(all(sampleCount(d,p,:) == sampleCount(d,p,1)), ...
            'Method sample counts differ for %s / %s.',datasets(d),policies{p});
    end
end

% Keep one y-axis limit per dataset and method across IDS strategies.
methodYMax = zeros(numel(datasets),numel(methods));
for d = 1:numel(datasets)
for m = 1:numel(methods)
    peak = max(histogramPercent(d,:,m,:),[],'all');
    if peak <= 5
        step = 1;
    elseif peak <= 15
        step = 2;
    elseif peak <= 40
        step = 5;
    else
        step = 10;
    end
    methodYMax(d,m) = max(step,ceil(1.02*peak/step)*step);
end
end

for d = 1:numel(datasets)
trialCount = numel(unique(data.Trial(datasetValues == datasets(d))));
for p = 1:numel(policies)
    policy = policies{p};
    fig = figure('Visible','off','Color','w','Units','inches', ...
        'Position',[1 1 7.16 5.55]);
    layout = tiledlayout(fig,2,2,'TileSpacing','compact','Padding','compact');
    layout.Position = [0.105 0.135 0.87 0.75];
    for m = 1:numel(methods)
        ax = nexttile(layout,m);
        heights = reshape(histogramPercent(d,p,m,:),1,[]);
        bar(ax,centers,heights,0.9,'FaceColor',colors(m,:), ...
            'EdgeColor','none');
        xlim(ax,[0 1]);
        ylim(ax,[0 methodYMax(d,m)]);
        xticks(ax,0:0.25:1);
        xticklabels(ax,{'0','0.25','0.5','0.75','1'});
        ax.YGrid = 'on';
        ax.XGrid = 'off';
        ax.GridColor = [0.84 0.84 0.84];
        ax.GridAlpha = 0.65;
        ax.Layer = 'bottom';
        ax.Box = 'off';
        ax.TickDir = 'out';
        ax.TickLength = [0.012 0.012];
        ax.LineWidth = 0.6;
        ax.FontName = 'Times New Roman';
        ax.FontSize = 8;
        ax.XColor = [0.2 0.2 0.2];
        ax.YColor = [0.2 0.2 0.2];
        title(ax,sprintf('%s %s',panelLabels{m},displayMethods{m}), ...
            'Color',colors(m,:),'FontName','Times New Roman', ...
            'FontSize',9.5,'FontWeight','bold');
        if m == 3
            text(ax,0.97,0.91,sprintf('%.1f%% in [0, 0.02)',heights(1)), ...
                'Units','normalized','HorizontalAlignment','right', ...
                'VerticalAlignment','top','FontName','Times New Roman', ...
                'FontSize',8,'Color',[0.3 0.3 0.3]);
        end
    end
    title(layout,sprintf('%s IDS deployment | %s | %d trials | n = %d', ...
        policy,datasets(d),trialCount,sampleCount(d,p,1)), ...
        'FontName','Times New Roman','FontSize',10,'FontWeight','bold');
    xlabel(layout,'Estimated compromise probability', ...
        'FontName','Times New Roman','FontSize',9);
    ylabel(layout,'Hidden compromised nodes per bin (%)', ...
        'FontName','Times New Roman','FontSize',9);
    annotation(fig,'textbox',[0.13 0.012 0.78 0.032], ...
        'String','Bin width = 0.02; y-axis limits differ by method and are fixed across deployments.', ...
        'EdgeColor','none','HorizontalAlignment','center', ...
        'FontName','Times New Roman','FontSize',7,'Color',[0.4 0.4 0.4]);
    drawnow;

    stem = fullfile(outputDir,[char(datasets(d)) '_HiddenProbability_' policy]);
    exportgraphics(fig,[stem '.png'],'Resolution',600, ...
        'BackgroundColor','white','Padding','figure');
    exportgraphics(fig,[stem '.pdf'],'ContentType','vector', ...
        'BackgroundColor','white','Padding','figure');
    savefig(fig,[stem '.fig']);
    close(fig);
end
end
fprintf('Styled probability figures saved in: %s\n',outputDir);
end
