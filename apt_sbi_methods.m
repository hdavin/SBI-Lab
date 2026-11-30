function R=apt_sbi_methods(R)
% Adapt old saved tables in memory only; source Results.mat remains unchanged.
for field={'Exp4Trials','Exp4Summary','ReliabilityBins','ReliabilitySummary','RuntimeTrials','RuntimeSummary','MSEComparison'}
 f=field{1};if ~isfield(R,f)||isempty(R.(f))||~ismember('Method',R.(f).Properties.VariableNames),continue;end
 T=R.(f);T.Method=string(T.Method);T=T(T.Method~="CoreOnly",:);T.Method(T.Method=="Full")="SBI";R.(f)=T;
end
if isfield(R.Configuration,'ScopeComparisonMethods')
 m=string(R.Configuration.ScopeComparisonMethods);m=m(m~="CoreOnly");m(m=="Full")="SBI";R.Configuration.ScopeComparisonMethods=cellstr(m);
end
end
