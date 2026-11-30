function L=clustering_heatmap_figure_layout(panelCount,nx,ny)
%CLUSTERING_HEATMAP_FIGURE_LAYOUT Shared MATLAB/SVG geometry in points.
% HeatRects and BarRect use top-left coordinates; y increases downward.
validateattributes(panelCount,{'numeric'},{'scalar','integer','positive'});
assert(ismember(panelCount,[1 4]),'APT:HeatmapLayout','Use one or four panels.');
if panelCount==1
    L.WidthCm=22;L.HeightCm=23;area=480;origins=[68 70];
else
    L.WidthCm=36;L.HeightCm=38.5;area=400;
    origins=[68 78;578 78;68 580;578 580];
end
L.W=L.WidthCm*10*72/25.4;L.H=L.HeightCm*10*72/25.4;
w=area*nx/max(nx,ny);h=area*ny/max(nx,ny);
L.HeatRects=[origins+repmat([(area-w)/2,(area-h)/2],panelCount,1), ...
    repmat([w h],panelCount,1)];
L.BarRect=[L.W/2-150,30,300,8];
end
