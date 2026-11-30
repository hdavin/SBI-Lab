function value=apt_mse_schema(value)
% Rename legacy Brier fields/columns to MSE without changing any values.
% Used at result-loading and reporting boundaries; never edits source MAT files.
if istable(value)
 names=value.Properties.VariableNames;
 for j=1:numel(names)
  old=names{j};new=strrep(old,'Brier','MSE');
  if strcmp(old,new),continue;end
  if ismember(new,value.Properties.VariableNames)
   assert(isequaln(value.(old),value.(new)),'APT:MetricConflict', ...
    'Both %s and %s exist with different values; refusing to overwrite.',old,new);
   value.(old)=[];
  else
   value.Properties.VariableNames{strcmp(value.Properties.VariableNames,old)}=new;
  end
 end
elseif isstruct(value)&&~isempty(value)
 shape=size(value);parts=cell(numel(value),1);
 for k=1:numel(value)
  s=value(k);names=fieldnames(s);
  for j=1:numel(names)
   old=names{j};new=strrep(old,'Brier','MSE');v=apt_mse_schema(s.(old));
   if ~strcmp(old,new)
    if isfield(s,new)
     assert(isequaln(v,apt_mse_schema(s.(new))),'APT:MetricConflict', ...
      'Both %s and %s exist with different values.',old,new);
    end
    s=rmfield(s,old);
   end
   s.(new)=v;
  end
  parts{k}=s;
 end
 value=reshape(vertcat(parts{:}),shape);
elseif iscell(value)
 for k=1:numel(value),value{k}=apt_mse_schema(value{k});end
end
end
