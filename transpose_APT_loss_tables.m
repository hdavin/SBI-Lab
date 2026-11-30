function All=transpose_APT_loss_tables(resultsFolder)
% Rows: methods; columns: datasets. One CSV per coverage policy.
if nargin<1||isempty(resultsFolder)
 resultsFolder=uigetdir(pwd,'Select total-loss result folder');
 if isequal(resultsFolder,0),All=table;return;end
end
S=readtable(fullfile(resultsFolder,'TotalIdentifiedLossSummary.csv'),'TextType','string');
S.Method(S.Method=="BAGPF")="BAG";
methods=["BAG";"IDSOnly";"RWR";"LGC";"SBI"];
datasets=["LIoT","Flex","UOS","Inspector","Synthetic","GHOST"];
datasets=datasets(ismember(datasets,S.Dataset));
policies=["Uniform","Degree","Betweenness","Attractiveness"];All=table;
for policy=policies
 U=S(S.CoveragePolicy==policy,:);if isempty(U),continue;end
 values=nan(numel(methods),numel(datasets));
 for i=1:numel(methods)
  for j=1:numel(datasets)
   idx=U.Method==methods(i)&U.Dataset==datasets(j);
   assert(nnz(idx)<=1,'Duplicate method/dataset records.');
   if any(idx),values(i,j)=U.MeanTotalIdentifiedLoss(idx);end
  end
 end
 T=array2table(values,'VariableNames',cellstr(datasets));
 T=addvars(T,methods,'Before',1,'NewVariableNames','Method');
 writetable(T,fullfile(resultsFolder,['TotalIdentifiedLoss_' char(policy) '.csv']));
 fprintf('\n%s: total effectively identified risk loss (trial mean)\n',policy);disp(T);
 T=addvars(T,repmat(policy,height(T),1),'Before',1,'NewVariableNames','CoveragePolicy');
 All=[All;T]; %#ok<AGROW>
end
writetable(All,fullfile(resultsFolder,'TotalIdentifiedLossComparison.csv'));
end
