function T=apt_sensitive_settings(c)
% 将四个敏感性实验的参数网格展开为逐设置记录，SettingID全局唯一。
% 实验1：误报概率与五方法MSE；实验2：四部署×嵌套受损比例与隐藏风险损失；
% 实验3：(a)Synthetic网络规模；(b)固定节点数、增删边后的平均度与五方法MSE。
% 两者共享Experiment=network_size；(b)由CoreSweep=mean_degree区分。
rows={};
names={'false_alarms','risk_loss_fraction','network_size','hidden_core_sweeps'};
for ei=1:numel(names)
 ex=string(names{ei});
 switch ex
 case "false_alarms"
  for x=c.FalseAlarmValues
   r=base(ex,c);r.FalseAlarmRate=x;r.X=x;put(r);
  end
 case "risk_loss_fraction"
  for policy=string(c.CoveragePolicies)
   for x=c.LossFractionValues
    r=base(ex,c);r.CoveragePolicy=policy;r.Fraction=x;r.X=x;
    r.Rate=.7;r.Theta=.9;r.FalseAlarmRate=0;put(r);
   end
  end
 case "network_size"
  for n=c.NetworkSizes
   r=base(ex,c);r.NetworkSize=n;r.X=n;put(r);
  end
  if c.IncludeDegreeSweep
   for delta=c.EdgeDeltas
    r=base(ex,c);r.CoreSweep="mean_degree";r.NetworkSize=c.DegreeNetworkSize;
    r.EdgeDelta=delta;r.X=nan;r.Y=delta;put(r);
   end
  end
 case "hidden_core_sweeps"
  % FigSensitivity04(a)：只改变单活动受损比例，gamma=.7、theta=.9。
  for x=c.CoreFractionValues
   r=base(ex,c);r.CoreSweep="fraction";r.Fraction=x;r.X=x;put(r);
  end
  % FigSensitivity04(b)：只改变IDS覆盖率，受损比例=.2、theta=.9。
  for x=c.CoreCoverageValues
   r=base(ex,c);r.CoreSweep="coverage";r.Fraction=c.CoreBaseFraction;
   r.Rate=x;r.X=x;put(r);
  end
  % FigSensitivity04(c)：只改变IDS检测率，受损比例=.2、gamma=.7。
  for x=c.CoreDetectionValues
   r=base(ex,c);r.CoreSweep="detection";r.Fraction=c.CoreBaseFraction;
   r.Theta=x;r.X=x;put(r);
  end
 end
end
T=struct2table(vertcat(rows{:}));
T=T(ismember(T.Experiment,string(c.Experiments)),:);
 function put(r)
  r.ExperimentID=ei;r.SettingID=numel(rows)+1;
  r.Setting=sprintf('%s | sweep=%s | policy=%s | x=%.6g', ...
   char(r.Experiment),char(r.CoreSweep),char(r.CoveragePolicy),r.X);
  rows{end+1}=r; %#ok<AGROW>
 end
end
function r=base(ex,c)
r=struct('Experiment',ex,'ExperimentID',0,'SettingID',0,'Setting',"", ...
 'Variant',"SBI",'CoveragePolicy',"Uniform",'X',0,'Y',0, ...
 'Rate',c.Rate,'Theta',c.Theta,'Fraction',c.Fraction,'K',1, ...
 'NetworkSize',0,'FalseAlarmRate',0,'CoreSweep',"", ...
 'EdgeDelta',nan,'NetworkEdges',nan,'MeanDegree',nan,'GraphSeed',nan);
end
