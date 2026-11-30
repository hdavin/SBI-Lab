function s=apt_scientific_style()
% MATLAB adaptation of scientific-figure-making / figures4papers.
% Point sizes are scaled to the final IEEE single/double-column canvas.
% No root defaults are changed; styling is confined to APT figures.
s.Fonts=struct('FontName','Times New Roman','TickSize',8,'LabelSize',9, ...
    'TitleSize',9,'LegendSize',8);
s.AxisWidth=.8;
s.LineWidth=1.3;
s.MarkerSize=4.2;
% Stable network encoding across all trend plots. Markers and dashes provide
% a second encoding for grayscale printing, independent of fill colors.
s.NetworkColors=[15 77 146;182 67 66;75 145 85;154 77 142;77 77 77;66 148 158]/255;
s.ClassColors=[182 67 66;15 77 146]/255; % compromised red / benign blue
s.MethodColors=[207 206 206;15 77 146]/255; % IDSOnly gray / SBI blue
% Figure 1 keeps the colormap and color limits in the supplied plot code.
% This preset deliberately does not define or override a 3-D colormap.
end
