function T=apt_sensitive_append_rows(T,U)
%APT_SENSITIVE_APPEND_ROWS Append compatible trial tables with schema union.
% Existing values and column order are retained. New columns follow in U's
% order; absent metrics are NaN, text is empty, and logical flags are false.
assert(istable(T)&&istable(U),'APT:SensitivityTrialTables','Both inputs must be tables.');
if width(T)==0,T=U;return;end
if width(U)==0,return;end
left=T.Properties.VariableNames;right=U.Properties.VariableNames;
for name=setdiff(right,left,'stable')
 T.(name{1})=missingColumn(U.(name{1}),height(T));
end
for name=setdiff(left,right,'stable')
 U.(name{1})=missingColumn(T.(name{1}),height(U));
end
U=U(:,T.Properties.VariableNames);
% Text columns such as Setting may originate as cellstr or string.
for name=T.Properties.VariableNames
 a=T.(name{1});b=U.(name{1});
 if (isstring(a)&&iscellstr(b))||(iscellstr(a)&&isstring(b))
  T.(name{1})=string(a);U.(name{1})=string(b);
 end
end
T=[T;U];
end

function value=missingColumn(example,n)
sz=size(example);sz(1)=n;
if isnumeric(example)
 assert(isfloat(example),'APT:SensitivityTrialColumn','Numeric trial columns must support NaN.');
 value=nan(sz,'like',example);
elseif islogical(example)
 value=false(sz);
elseif isstring(example)
 value=strings(sz);
elseif iscellstr(example)
 value=repmat({''},sz);
else
 error('APT:SensitivityTrialColumn','Unsupported trial column type: %s.',class(example));
end
end
