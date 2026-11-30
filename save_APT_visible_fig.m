function save_APT_visible_fig(fig,file)
% Save a FIG that opens visibly, while preserving batch plotting visibility.
% savefig otherwise preserves Visible='off', making a valid FIG look unopened.
assert(isgraphics(fig,'figure'),'APT:FigureHandle','Expected a valid figure.');
originalVisibility=fig.Visible;
try
    fig.Visible='on';
    savefig(fig,file);
catch failure
    restoreVisibility(fig,originalVisibility);
    rethrow(failure);
end
restoreVisibility(fig,originalVisibility);
end

function restoreVisibility(fig,visibility)
if isgraphics(fig,'figure'),fig.Visible=visibility;end
end
