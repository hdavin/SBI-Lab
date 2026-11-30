function set_APT_figure_fonts(f,options)
% Change fonts of all subplots in an open FIG without recreating its data.
% Example: set_APT_figure_fonts(gcf,struct('TickSize',10,'LabelSize',12));
if nargin<1||isempty(f),f=gcf;end
if nargin<2,options=struct;end
preset=apt_scientific_style();style=preset.Fonts;
for field=fieldnames(options)'
 assert(isfield(style,field{1}),'Unknown font option: %s',field{1});style.(field{1})=options.(field{1});
end
for field={'TickSize','LabelSize','TitleSize','LegendSize'}
 validateattributes(style.(field{1}),{'numeric'},{'scalar','real','finite','positive'});
end
for ax=reshape(findall(f,'Type','axes'),1,[])
 set(ax,'FontUnits','points','FontName',style.FontName,'FontSize',style.TickSize);
 % Set rulers too, including manually formatted X/Y tick labels.
 set(ax.XAxis,'FontSize',style.TickSize);set(ax.YAxis,'FontSize',style.TickSize);
 for label=[ax.XLabel ax.YLabel ax.ZLabel]
  set(label,'FontUnits','points','FontName',style.FontName,'FontSize',style.LabelSize);
 end
 set(ax.Title,'FontUnits','points','FontName',style.FontName,'FontSize',style.TitleSize);
end
set(findall(f,'Type','legend'),'FontName',style.FontName,'FontSize',style.LegendSize);
for t=reshape(findall(f,'Type','textboxshape'),1,[])
 set(t,'FontName',style.FontName,'FontSize',style.TitleSize);
end
% Colorbars are separate graphics objects; match their fonts to axes ticks.
set(findall(f,'Type','colorbar'),'FontName',style.FontName,'FontSize',style.TickSize);
drawnow;
end
