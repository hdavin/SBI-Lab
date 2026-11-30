% 新增实验入口：LIoT、Proposed、K=3、每活动约妥协5%、误报率0。
% 横轴覆盖率0.10:0.05:1.00，纵轴检测率0.10:0.05:1.00。
% 每组500次；四张热力图为Kacc、ARI、NMI和pairwise F1。
clear;clc;close all;
rootDirectory=fileparts(mfilename('fullpath'));addpath(rootDirectory,'-begin');
cfg=struct;
cfg.Trials=500;
cfg.CoverageValues=.10:.05:1;
cfg.DetectionValues=.10:.05:1;
cfg.FalseAlarmRate=0;
p=clustering_parallel_config;
cfg.UseParallel=p.enable;
cfg.ParallelWorkers=p.maximumWorkers;
ResultsCoverageHeatmaps=clustering_coverage_heatmaps(rootDirectory,cfg);
