function R=verify_clustering_coverage_heatmaps(out)
% 缩小配置只验证实现，不可作为每格100次的正式实验结果。
if nargin<1,out=tempname;end
root=fileparts(mfilename('fullpath'));addpath(root,'-begin');
verify_clustering_partition_metrics;verify_clustering_grid_snapshot;
full=clustering_coverage_heatmap_config;
assert(full.Trials==100&&numel(full.CoverageValues)==19&&numel(full.DetectionValues)==19);
c=struct('Trials',3,'HistoricalTrials',12,'ProposedRestarts',1, ...
    'CoverageValues',[.1 .7 1],'DetectionValues',[.1 .9 1], ...
    'UseParallel',false,'OutputRoot',out,'ExportFormats',{{'png','pdf','svg'}});
R=clustering_coverage_heatmaps(root,c);
assert(height(R.Trials)==27&&height(R.Summary)==9);
assert(all(R.Summary.Trials==3)&&all(R.Trials.Status=="OK"));
assert(all(R.FigureArtifacts.Success)&&all(R.Trials.FalseAlarmRate==0));
assert(isequal(size(R.Matrices.KAccuracy),[3 3]));
assert(all(cellfun(@(s)s.SimulationBaseSeed,R.HistorySimulation)~= ...
    R.Simulation{1}.SimulationBaseSeed));
for q=1:3
    S=R.Simulation{q};previousCoverage=zeros(0,1);
    for xi=1:3
        previousDetection=zeros(0,1);
        for yi=1:3
            O=apt_clustering_grid_snapshot(S,c.CoverageValues(xi),c.DetectionValues(yi));
            D=R.Inference{xi}{q}{yi};
            assert(isequal(O.ObservedNodes,D.ObservedNodes));
            assert(all(O.TrueLabels>0)&&O.FalseAlarmCount==0);
            assert(all(ismember(previousDetection,O.ObservedNodes)));
            previousDetection=O.ObservedNodes;
            row=R.Trials.Trial==q & abs(R.Trials.CoverageRate-c.CoverageValues(xi))<1e-9 & ...
                abs(R.Trials.DetectionRate-c.DetectionValues(yi))<1e-9;
            M=apt_clustering_partition_metrics(O.TrueLabels,D.EstimatedLabels);
            for name={'ARI','NMI','PairwiseF1'}
                actual=R.Trials.(['Raw' name{1}])(row);
                assert(isequaln(actual,M.(name{1})));
                if ~isfinite(actual),assert(R.Trials.(name{1})(row)==0);end
            end
        end
        assert(all(ismember(previousCoverage,previousDetection)));
        previousCoverage=previousDetection;
    end
    assert(isequal(previousCoverage,find(S.TrueMask)));
end
% Matrix rows are detection probabilities; columns are coverage rates.
for k=1:height(R.Summary)
    [~,xi]=min(abs(c.CoverageValues-R.Summary.CoverageRate(k)));
    [~,yi]=min(abs(c.DetectionValues-R.Summary.DetectionRate(k)));
    assert(R.Matrices.ARI(yi,xi)==R.Summary.MeanARI(k));
end
% Resume reuses completed coverage columns and does not duplicate trial rows.
c.Plot=false;R2=clustering_coverage_heatmaps(root,c);
assert(isequaln(R.Trials,R2.Trials)&&height(R2.Summary)==9);
fprintf('Coverage/detection grid integration checks passed: %s\n',out);
end
