function grid=apt_training_grid(cfg,dataset)
% One source of truth for per-dataset training grids. Column 1 beta; 2 lambda.
name=char(string(dataset));
assert(isfield(cfg.DatasetTraining,name),'APT:MissingTrainingGrid', ...
 'Specify cfg.DatasetTraining.%s with BetaValues and LambdaValues.',name);
p=cfg.DatasetTraining.(name);
assert(isstruct(p)&&isscalar(p)&&all(isfield(p,{'BetaValues','LambdaValues'})), ...
 'APT:TrainingGrid','%s requires BetaValues and LambdaValues.',name);
assert(all(ismember(fieldnames(p),{'BetaValues';'LambdaValues'})), ...
 'APT:TrainingGrid','Unknown training option for %s.',name);
validateattributes(p.BetaValues,{'numeric'},{'real','vector','nonempty','finite','nonnegative'});
validateattributes(p.LambdaValues,{'numeric'},{'real','vector','nonempty','finite','nonnegative'});
b=unique(p.BetaValues(:),'stable');l=unique(p.LambdaValues(:),'stable');
[beta,lambda]=ndgrid(b,l);grid=[beta(:),lambda(:)];
end
