## 🌐 Important Notice: Online Access to SBI Lab

The APT detection platform **SBI Lab** is available through two access points. Please select the appropriate URL based on your network location.

| Users | Access URL |
|---|---|
| 🇨🇳 Users in Mainland China | [https://apt-detection.iepose.cn](https://apt-detection.iepose.cn) |
| 🌍 Global Users | [https://23.83.225.216:8443](https://23.83.225.216:8443) |

> [!WARNING]
> Users accessing SBI Lab from outside Mainland China may encounter an
> **HTTP 404 – Page Not Found** error when visiting the original domain.
> If you experience this issue, please use the following global access URL:
>
> **🌍 [https://23.83.225.216:8443](https://23.83.225.216:8443)**
>
> Please ensure that the `https://` prefix and port `8443` are included.

### Regional Access Restrictions

The original network tunneling service provider imposes geographical access restrictions on connections originating outside Mainland China. Consequently, international users may be unable to access the original domain, even when SBI Lab is operating normally.

### Global Access Solution

To ensure reliable access for international researchers, reviewers, and other users, we have deployed an independent HTTPS reverse proxy on a public server. The proxy connects to the original application server through an encrypted private network.

Both access points connect to the same SBI Lab instance and provide identical application functionality, experimental environments, and computational resources.

- **No additional installation:** Access SBI Lab directly through a web browser without installing additional software or a VPN.
- **Secure communication:** Both access points support HTTPS encryption.
- **Unified user accounts:** Existing users can sign in with the same credentials through either access point.
- **Consistent experimental environment:** Both access points share the same algorithms, datasets, experimental records, and computational resources.

> [!NOTE]
> The global access URL is provided as an alternative entry point to the
> original SBI Lab platform. Switching between the two URLs does not affect
> existing user accounts, experimental configurations, or previously generated results.

---

## 🧪 Experimental Code and Reproducibility

This GitHub repository contains the source code for the experimental component of our research on Advanced Persistent Threat (APT) source detection and inference.

The repository is intended to facilitate experimental reproduction, algorithmic evaluation, and further research. It provides the implementations and supporting materials used to conduct the experiments reported in our paper.

## Experiments in manuscript order

The document IDs E1–E10 follow the supplied manuscript tables and figures. They are **not** MATLAB `Experiments` values: the main and sensitivity engines retain separate legacy selectors. Existing output filenames also retain their old numbers, which need not match the manuscript figure numbers.

| Document ID | Manuscript location | Experiment | Actual entry / legacy selector | Key existing output stem |
| --- | --- | --- | --- | --- |
| <a id="e1"></a>**E1** | Table II | Alarm-community method comparison at K = 3 | `main_compare_clustering.m`; select `communityValues = 3` or saved rows with `TrueK == 3` | `APT_clustering_all_results_summary` |
| <a id="e2"></a>**E2** | Fig. 4 | LIoT coverage × detection heatmaps | `main_clustering_coverage_heatmaps.m` → `clustering_coverage_heatmaps.m` | `FigCoverageDetection_01_Kacc`, `02_ARI`, `03_NMI`, `04_F1`, `combined` |
| <a id="e3"></a>**E3** | Fig. 5 | Hidden-core size versus attack extent, IDS coverage and detection probability | `sensitive_analysis.m`; sensitivity selector `4` / `hidden_core_sweeps` | `FigSensitivity04_hidden_core_sweeps_CoreCount` |
| <a id="e4"></a>**E4** | Fig. 6 | Hidden-core stability under alarm-community label errors | `main_APT_compare.m`; main selector `3` | `Fig4_core_robustness` |
| <a id="e5"></a>**E5** | Fig. 7 | Five-method compromise-probability MSE comparison | `main_APT_compare.m`; main selector `4` | `Fig5_uniform_comparison_MSEAll` |
| <a id="e6"></a>**E6** | Fig. 8 | False-alarm sensitivity | `main_sensitive_false_alarms.m`, or `sensitive_analysis.m` with sensitivity selector `1` / `false_alarms` | `FigSensitivity01_false_alarms_MSEAll` |
| <a id="e7"></a>**E7** | Fig. 9 | Synthetic network size and density | `sensitive_analysis.m`; sensitivity selector `3` / `network_size`; `main_sensitive_synthetic.m` appends E7(b) to saved size results | `FigSensitivity03_Synthetic_MSEAll` |
| <a id="e8"></a>**E8** | Fig. 10 | Estimated probabilities for unreported, truly compromised devices on Synthetic under Uniform deployment | `Supplementar_Materia_plot_hidden_probability_distributions.m` → `plot_synthetic_hidden_probability_panels.m` | `Synthetic_HiddenProbability_Uniform` |
| <a id="e9"></a>**E9** | Fig. 11 | Identified hidden risk loss versus compromised fraction under Uniform deployment | `sensitive_analysis.m`; sensitivity selector `2` / `risk_loss_fraction` | `FigSensitivity02_risk_loss_fraction_HiddenIdentifiedRiskLoss_uniform` |
| <a id="e10"></a>**E10** | Fig. 12 | Random target-selection robustness under Uniform deployment | `main_robustness_hidden_risk_loss.m` | `FigHiddenRiskLoss_Uniform` |

**Manuscript/code consistency notes:**

- The supplied Fig. 5 caption refers to misclassification and Jaccard similarity, but its three panels and the [E3](#e3) code use `MeanCoreCount` versus compromised fraction, IDS coverage and detection probability. The Jaccard experiment is [E4](#e4).
- The supplied Fig. 7 caption says “over all unreported devices,” whereas the current [E5](#e5) plot explicitly uses `MSEAll` over **all devices**. The legacy unreported-device `MSE` column remains separate. This README records the discrepancy without changing the calculation or the supplied figure.
- [E9](#e9) tests compromised fractions from **2% to 20%**; **5%** is the independent training fraction, not the fixed test fraction.

The code is organized below by the eight existing `main*.m` entry points, followed by other executable tools and shared code. These entry headings are not experiment numbers. Tree indentation represents project-file dependencies. Important indirect dependencies are expanded; MATLAB built-ins and most local functions are omitted. A local function belongs to its containing file and is not a separate `.m` file. Conditional calls are marked explicitly. Shared files may appear in several trees.

## Main entry points and experiment references

### `main_compare_clustering.m` — E1 alarm-community comparison

This script produces [E1](#e1). Its current batch covers K = 2, 3 and 4; Table II uses the K = 3 subset (`TrueK == 3` in the global summary). Set `communityValues = 3` to compute only that subset.

**Type:** script; edit its configuration section. **Output:** `Clustering_<timestamp>/`, grouped by dataset, detection-vector row and community count, with global comparison summaries.

```text
main_compare_clustering.m                 Compare alarm-community decomposition methods [E1]
├── clustering_parallel_config.m          Set the shared process-worker policy
├── exp_parallel_workers.m                Select/reuse workers with serial fallback
├── validate_Proposed.m                   Simulate trials and run the proposed decomposition
│   └── exp_parallel_workers.m            Resolve trial workers
└── compare_APT_clustering_methods.m      Run K-means, Louvain, Girvan-Newman and Spectral
    ├── clustering_parallel_config.m      Supply defaults if configuration is omitted
    ├── exp_parallel_workers.m            Select baseline trial workers
    └── exp_parallel_progress.m           Report baseline trial completion
```

The script uses local dataset loaders and local output-management functions. It does **not** load its data through `apt_load_dataset.m`, and `validate_Proposed.m` retains its own simulation/decomposition implementation rather than calling `apt_community.m`.

Current settings use K = 2, 3 and 4, with 100 trials per setting. Approximately 70% of devices are covered; covered-device detection probabilities are sampled from [0.8, 1.0]. K-means receives the true K, so its count accuracy is not evidence of independently estimating K.

### `main_clustering_coverage_heatmaps.m` — E2 coverage/detection heatmaps

This script configures [E2](#e2); it has no main/sensitivity `Experiments` selector.

**Type:** script. **Intended output:** `Heatmaps_<timestamp>/Results_clustering_coverage_heatmaps.mat` and four annotated heatmaps for K accuracy, ARI, NMI and pairwise F1.

```text
main_clustering_coverage_heatmaps.m         Configure the LIoT coverage/detection grid [E2]
├── clustering_parallel_config.m          Set worker options
└── clustering_coverage_heatmaps.m         Coordinate paired historical/test grid trials
    ├── clustering_coverage_heatmap_config.m  Validate heatmap settings
    │   └── clustering_parallel_config.m
    ├── clustering_parallel_config.m
    ├── exp_parallel_workers.m            Select process workers
    ├── exp_parallel_progress.m           Report history/grid trial progress
    ├── exp_parallel_store.m              Store worker-side shared objects
    ├── exp_parallel_value.m              Retrieve worker-side shared objects
    ├── validate_Proposed.m               Requested fa_* action API; incompatible currently
    ├── apt_clustering_grid_snapshot.m    Rebuild paired observations for each grid cell
    ├── apt_clustering_partition_metrics.m  Score the inferred alarm partition
    └── plot_clustering_coverage_heatmaps.m  Draw saved grid summaries when Plot is enabled
        ├── clustering_heatmap_figure_layout.m  Set physical layout and figure dimensions
        ├── export_clustering_heatmap_svg.m    Export editable SVG annotations
        │   └── clustering_heatmap_figure_layout.m
        └── save_APT_visible_fig.m         Save the editable MATLAB figure
```

**Current interface limitation:** the heatmap engine requests `validate_Proposed('fa_prepare', ...)`, `fa_simulate`, `fa_prior` and `fa_infer`. The supplied `validate_Proposed.m` exposes a numeric-input interface and does not implement these actions. Fresh computation needs an interface repair. Its numeric interface remains used by the independent community comparison and should be retained. Replotting existing heatmap MAT results is a separate operation.

The script sets 500 trials per cell; the configuration function alone defaults to 100. Coverage and detection each range over `0.10:0.05:1`. Four plotting annotations scale scores by 100 for readability; ARI/NMI/F1 are not percentage measures.

### `main_APT_compare.m` — E4 and E5

Runs [E4](#e4) and [E5](#e5), selected with legacy main `Experiments = 3` and `4`, respectively.

**Type:** function. **Input:** dataset root and an optional configuration structure. **Output:** `Coverage_<timestamp>/Results.mat`, training records, trial/summary CSVs, the old stems `Fig4_core_robustness` / `Fig5_uniform_comparison_MSEAll`, and four-policy risk-loss tables.

```text
main_APT_compare.m                         Run E4 and E5 (legacy main selectors 3 and 4)
├── apt_config.m                          Define and validate experiment settings
│   └── apt_training_grid.m               Validate beta/lambda grids [E5]
├── apt_start_parallel.m                  Start/reuse process workers or fall back to serial
├── apt_load_dataset.m                    Load adjacency, value and exploitability
├── apt_community.m                       Prepare networks and simulate APT activities
├── apt_core.m                            Identify structurally necessary hidden devices
├── apt_scope_graph.m                     Prepare posterior graph data [E5]
├── apt_coverage_order.m                  Rank IDS deployment policies [E5]
├── apt_observe_coverage.m                Generate coverage and detection observations
├── apt_training_grid.m                   Expand beta/lambda candidates [E5]
├── apt_scope_posterior.m                 Train/test scope inference [E5]
├── apt_fit_scope_baselines.m             Fit BAG on independent attacks [E5]
│   └── apt_scope_baseline.m              Evaluate the baseline candidates
├── apt_scope_baseline.m                  Run RWR, LGC and BAG [E5]
├── apt_metrics.m                         Score probabilities/classifications [E5]
├── apt_parallel_progress.m               Report parallel trial/training progress
├── report_APT_revised.m                  Aggregate trials and save reports
│   ├── apt_mse_schema.m                  Adapt legacy probability-error field names
│   ├── apt_sbi_methods.m                 Adapt legacy method names/comparison rows
│   ├── apt_mse_comparison.m              Compare methods on common valid snapshots
│   └── plot_APT_IEEE.m                   Draw E4/E5 using their old output stems when Plot is enabled
└── export_APT_total_identified_loss.m     Export total risk-loss tables [E5]
    ├── apt_expected_loss.m               Read/recover method-specific risk quantities
    ├── apt_mse_comparison.m              Aggregate paired method comparisons
    └── transpose_APT_loss_tables.m       Arrange methods as rows and datasets as columns
```

[E4](#e4) perturbs alarm-community labels and evaluates hidden-core stability. [E5](#e5) independently fits and compares five probability-estimation methods; IDSOnly probabilities are calculated directly as the alarm indicators in the local trial code, not by `apt_scope_baseline.m`. The main selectors remain `[3 4]`; neither these selectors nor the independent sensitivity selectors are document IDs. Training, validation and test attacks are separate. The risk-loss tables produced with [E5](#e5) cover **all truly compromised devices**.

### `main_sensitive_false_alarms.m` — E6 false-alarm sensitivity

Runs only [E6](#e6), using legacy sensitivity selector `1`.

**Type:** script. **Output:** a new `Sensitivity_<timestamp>/` run containing `false_alarms` results.

```text
main_sensitive_false_alarms.m              Select only E6 (legacy sensitivity selector 1)
└── sensitive_analysis.m                  Execute the selected sensitivity protocol
    ├── sensitive_analysis_config.m       Validate experiments, grids and sampling settings
    ├── apt_sensitive_fit.m               Fit parameters on independent noisy train/validation data
    ├── apt_fit_scope_baselines.m         Fit baseline parameters on the same training cases
    ├── apt_sensitive_trial.m             Evaluate five methods on paired test snapshots
    ├── apt_sensitive_append_rows.m       Append consistent trial-table schemas
    ├── apt_sensitive_report.m            Produce summaries and validity statistics
    └── plot_sensitive_analysis.m         Export the false-alarm MSE figure
```

The full shared dependencies and other sensitivity branches are listed under **Other code → `sensitive_analysis.m`** below. This wrapper fixes one activity, 5% compromised devices, coverage 0.7 and detection 0.9; it scans false-alarm probabilities `0.01:0.01:0.10`, with 20 test trials per setting. False alarms are generated independently on covered benign devices. The known-false-alarm posterior is used by default.

### `main_sensitive_synthetic.m` — E7(b) Synthetic density extension

This is an extension of [E7](#e7), not an additional experiment: it appends the density panel E7(b) to previously saved size results E7(a). The full size/density protocol is also available through `sensitive_analysis.m` with legacy sensitivity selector `3`.

**Type:** function. **Input:** an existing `Results_sensitive.mat` and optional options. **Output:** a separate `SensitivitySynthetic_<timestamp>/` run and a combined size/density figure.

```text
main_sensitive_synthetic.m                Append density trials E7(b) to saved size results E7(a)
├── sensitive_analysis_config.m           Configure the density extension
├── apt_sensitive_settings.m              Build the mean-degree settings table
├── apt_load_dataset.m                    Load the Synthetic attribute population
├── apt_sensitive_seed.m                  Derive stable experiment seeds
├── apt_start_parallel.m                  Select process workers
├── apt_sensitive_degree_sweep.m          Run the fixed-N edge-count sweep
│   ├── apt_sensitive_network.m           Generate the fixed connected baseline graph
│   ├── apt_sensitive_degree_network.m    Add/remove edges while retaining connectivity
│   ├── apt_sensitive_trial.m             Evaluate attacks on each edited true graph
│   ├── apt_sensitive_append_rows.m       Append new trial rows
│   ├── apt_sensitive_report.m            Summarize the density experiment
│   └── apt_parallel_progress.m           Report completed trials
├── apt_sensitive_report.m                Combine old/new summary information
└── plot_sensitive_analysis.m             Export FigSensitivity03_Synthetic_MSEAll
```

**Data dependency, not a function call:** the source MAT file must already contain `R.Fits.Synthetic`, the original size summaries and compatible metadata. This entry reuses those models and size results; it does not retrain or recompute the left-hand size panel. The added experiment uses 2000 nodes, edge changes `-3500:500:0`, and 20 trials per setting. Outputs do not overwrite the source MAT file.

### `main_robustness_hidden_risk_loss.m` — E10 random-target robustness

[E10](#e10) is the Uniform-deployment output. The same entry also produces Degree, Betweenness and Attractiveness deployment outputs for additional comparisons.

**Type:** function. **Input:** optional output directory plus an existing fit file specified inside the code. **Output:** `Robustness_HiddenRiskLoss_<date>/`, hidden-risk trial/summary tables, cached inference and four-policy figures.

```text
main_robustness_hidden_risk_loss.m          Sweep random target-selection probability [E10 and other policies]
├── apt_config.m                          Obtain shared model and sampling defaults
├── apt_load_dataset.m                    Read the six networks and attributes
├── apt_community.m                       Generate attacks under the changed target policy
├── apt_scope_graph.m                     Prepare posterior graph data
├── apt_coverage_order.m                  Construct four IDS deployment rankings
├── apt_observe_coverage.m                Generate observations for each policy
├── apt_scope_posterior.m                 Estimate SBI compromise probabilities
├── apt_scope_baseline.m                  Run RWR, LGC and BAG
├── apt_start_parallel.m                  Select process workers
└── plot_robustness_hidden_risk_loss.m     Draw the deployment-specific robustness figures
```

The fit source is currently fixed to `Sensitivity_20261031_195249_370/Results_sensitive.mat`. Changing the output argument does not change this data dependency. The experiment evaluates **unreported and truly compromised** devices, excluding IDSOnly. A probability `p` selects an eligible neighbor uniformly; the complementary branch retains the original utility-based stochastic growth rule, rather than a deterministic greedy maximum.

### `main_runtime_comparison.m` — auxiliary inference-time scaling

This is an auxiliary experiment with no E1–E10 assignment in the supplied manuscript figure sequence.

**Type:** function. **Input:** dataset root and optional options. **Output:** `Runtime_<timestamp>/Results_runtime.mat`, timing/MSE CSVs, environment records and a scaling figure.

```text
main_runtime_comparison.m                 Compare inference runtime across Synthetic sizes
├── runtime_comparison_config.m           Define graph sizes and the timing protocol
│   ├── apt_config.m                      Obtain shared defaults
│   └── apt_training_grid.m               Validate the reference-network parameter grid
├── apt_load_dataset.m                    Load source Synthetic attributes
├── apt_runtime_network.m                 Generate new connected geometric networks
│   └── apt_community.m                   Prepare generated network/simulation data
├── apt_runtime_fit.m                     Train once on an independent reference network
│   ├── apt_scope_graph.m                 Prepare the reference inference graph
│   ├── apt_community.m                   Simulate independent training attacks
│   ├── apt_observe_coverage.m            Create training observations
│   ├── apt_training_grid.m               Expand beta/lambda candidates
│   ├── apt_scope_posterior.m             Score SBI candidates
│   ├── apt_fit_scope_baselines.m         Fit reference baseline parameters
│   └── apt_parallel_progress.m           Report training progress
├── apt_community.m                       Generate warm-up and test attacks
├── apt_observe_coverage.m                Construct test IDS observations
├── apt_scope_posterior.m                 Time SBI posterior inference
├── apt_scope_baseline.m                  Time the baseline methods
├── apt_runtime_seed.m                    Namespace seeds by role, size and trial
│   └── apt_sensitive_seed.m              Calculate stable tagged seeds
├── apt_start_parallel.m                  Select workers for reference training
└── plot_runtime_comparison.m             Export inference-time scaling figures
```

Full defaults are `100:100:10000` nodes and ten test trials per size, with a 1000-node reference network. Training may run in parallel. Measured inference runs serially with one compute thread, excludes training/generation/scoring, and includes each method's input conversion and graph preprocessing. Precomputing that graph data outside the timer would change the timing protocol.

### `main_plot_APT_IEEE.m` — replot E4 and E5

This entry redraws [E4](#e4) and [E5](#e5) from saved results. It does not define an additional experiment.

**Type:** function. **Input:** an existing main-experiment `Results.mat`, optional destination and font options. **Output:** a separate `Results_figures_<timestamp>/` directory by default.

```text
main_plot_APT_IEEE.m                      Redraw existing E4/E5 results
├── apt_mse_schema.m                      Adapt legacy probability-error fields in memory
├── report_APT_revised.m                  Rebuild summaries only when they are missing
│   ├── apt_mse_schema.m                  Normalize legacy metric fields
│   ├── apt_sbi_methods.m                 Normalize legacy method names
│   └── apt_mse_comparison.m              Reconstruct paired comparison summaries
└── plot_APT_IEEE.m                       Draw E4/E5 with old Fig4/Fig5 output stems
    ├── apt_mse_schema.m                  Normalize legacy metric fields
    ├── apt_sbi_methods.m                 Normalize legacy method names
    ├── apt_mse_comparison.m              Obtain common-valid-snapshot comparisons
    ├── apt_scientific_style.m            Set shared publication styling
    └── set_APT_figure_fonts.m            Apply figure-wide fonts
        └── apt_scientific_style.m        Supply default font/style values
```

## Other code

### A. `sensitive_analysis.m` — E3, E6, E7 and E9

Despite lacking a `main` prefix, this is the independent orchestrator for [E3](#e3), [E6](#e6), [E7](#e7) and [E9](#e9). It can be called directly, independently of `main_sensitive_false_alarms.m`. The branches below follow manuscript order; their legacy sensitivity selectors are **4, 1, 3 and 2**, respectively. Passing `Experiments = 1:4` runs all four branches; it does not select document E1–E4.

```text
sensitive_analysis.m                     Coordinate E3/E6/E7/E9 using legacy sensitivity selectors
├── sensitive_analysis_config.m          Validate run settings; uses apt_config.m
├── apt_sensitive_settings.m             Expand selected parameter settings
├── apt_load_dataset.m                   Load raw network inputs
├── apt_community.m                      Prepare networks and simulate attacks
├── apt_scope_graph.m                    Prepare posterior graph data when needed
├── apt_coverage_order.m                 Prepare policy-specific coverage orderings
├── apt_sensitive_fit.m                  Independent parameter learning and validation
│   ├── apt_community.m                  Generate independent training/validation attacks
│   ├── apt_observe_coverage.m           Produce their IDS observations
│   ├── apt_training_grid.m              Build beta/lambda candidates
│   ├── apt_scope_posterior.m            Evaluate posterior probabilities
│   │   └── apt_scope_posterior_fp.m     Conditional: positive known false-alarm probability
│   ├── apt_metrics.m                    Score validation classifications
│   └── apt_parallel_progress.m          Report progress
├── apt_fit_scope_baselines.m            Select baseline parameters on training cases
│   └── apt_scope_baseline.m
├── E3: hidden_core_sweeps [legacy sensitivity selector 4]
│   ├── apt_core.m                       Prepare structural-core computation
│   └── apt_sensitive_trial.m            Use the local core-only trial path
├── E6: false_alarms [legacy sensitivity selector 1]
│   └── apt_sensitive_trial.m            Five-method all-device MSE under false alarms
├── E7: network_size [legacy sensitivity selector 3]
│   ├── apt_sensitive_network.m          Generate connected geometric size-test networks
│   ├── apt_sensitive_trial.m            Compare methods at each size
│   └── apt_sensitive_degree_sweep.m     Run E7(b); see main_sensitive_synthetic.m
├── E9: risk_loss_fraction [legacy sensitivity selector 2]
│   └── apt_sensitive_nested_risk_sweep.m Run paired nested-attack trajectories
│       ├── apt_community.m              Generate maximum-size connected attack trajectories
│       ├── apt_nested_risk_snapshot.m   Extract connected growth-order prefixes
│       ├── apt_nested_risk_case.m       Evaluate four methods on a prefix snapshot
│       │   ├── apt_nested_risk_snapshot.m
│       │   ├── apt_observe_coverage.m
│       │   ├── apt_scope_posterior.m
│       │   └── apt_scope_baseline.m
│       ├── apt_sensitive_append_rows.m  Append consistent trial rows
│       └── apt_sensitive_report.m       Save partial and complete summaries
├── apt_sensitive_append_rows.m          Reconcile trial-table columns
├── apt_sensitive_report.m               Write trial/summary/validity tables
├── plot_sensitive_analysis.m            Export the selected sensitivity figures
│   ├── apt_scientific_style.m           Supply shared figure styling
│   └── save_APT_visible_fig.m           Save editable FIG output
├── apt_sensitive_seed.m                 Derive reproducible tagged seeds
├── apt_start_parallel.m                 Select workers
└── apt_parallel_progress.m              Report completed test trials
```

[E3](#e3) sweeps compromised fraction, IDS coverage and detection probability, with 100 trials per setting; it does not require beta/lambda fitting. [E6](#e6) compares all-device MSE under false alarms. [E7](#e7) uses sizes `1000:200:3000` and the fixed-2000-node density branch. E6 and E7 default to 20 test trials per setting.

[E9](#e9) uses 100 independent maximum-20% attack trajectories per network. Test fractions `0.02:0.02:0.20` are connected prefixes of each trajectory, with coverage and detection random draws fixed within a trajectory. Independent parameter training uses 5% attacks. Four methods are compared without IDSOnly; the primary risk-loss metric includes only unreported, truly compromised devices. Other diagnostic metrics are also saved. The Uniform output corresponds to Fig. 11; the same branch also produces the other three IDS deployment outputs. This branch bypasses the old independent-attack trial route.

Common settings, loaders and output helpers are reused across these families, but branches execute only when selected.

### B. Dataset-generation and E8 probability-distribution tools

Despite its `Supplementar_Materia_` prefix, the probability-distribution tool below supplies the main-manuscript [E8](#e8). It uses the saved [E5](#e5) attacks and fits; the Synthetic/Uniform panel is Fig. 10. Other network/policy panels are additional outputs, not new E-numbered experiments.

```text
Supplementar_Materia_Generate_APT_Dataset.m
└── Local loading, activity-growth and event-generation functions (not separate .m files)
    Generate simulated event CSVs; no IDS sampling or SBI inference

Supplementar_Materia_plot_hidden_probability_distributions.m  Prepare probabilities [E8 and other panels]
├── apt_config.m                         Obtain method/sampler settings
├── apt_load_dataset.m                   Load networks and attributes
├── apt_community.m                      Prepare network utilities
├── apt_scope_graph.m                    Prepare graph data
├── apt_scope_posterior.m                Recover SBI probabilities when not cached
├── apt_scope_baseline.m                 Recover baseline probabilities when not cached
└── plot_synthetic_hidden_probability_panels.m
    Draw distributions from HiddenNodeProbabilities.csv [E8: Synthetic / Uniform]
```

The [E8](#e8) probability-distribution tool requires a complete saved [E5](#e5) run with fits and test snapshots; it may perform inference rather than only redraw figures. It evaluates only **unreported, truly compromised devices** and compares RWR, LGC, BAG and SBI. For a saved probability table, `plot_synthetic_hidden_probability_panels.m` can redraw the Synthetic panels without inference; its optional dataset filter is `'Synthetic'`, and its `Synthetic_HiddenProbability_Uniform` output is the E8 panel.

### C. Manual reporting, migration and export tools

These are user-invoked tools, not dependencies automatically run by every main entry.

| File | Purpose and relationship |
| --- | --- |
| `resume_APT_postprocessing.m` | Rebuild [E4](#e4)/[E5](#e5) reports and the E5-associated risk tables through `report_APT_revised.m` and `export_APT_total_identified_loss.m`. |
| `replot_sensitive_all_devices.m` | Select saved [E3](#e3)/[E6](#e6)/[E7](#e7)/[E9](#e9) results and call `plot_sensitive_analysis.m` with an explicit false-alarm display grid. |
| `merge_sensitive_nested_results.m` | Migrate [E9](#e9) (legacy sensitivity selector 2) from a specific historical independent batch, then regenerate reports/plots; not a generic current-run merger. |
| `export_APT_parameter_brier.m` | Export saved beta/lambda training MSE without new inference. Its old single-level fit-file discovery needs adaptation for current dataset/policy output directories. |
| `transpose_APT_loss_tables.m` | Rearrange existing total-loss summary CSVs; also called by the main risk-table exporter. |
| `apt_expected_loss.m` | Read recorded method risks or recover them from old snapshots, then summarize common valid comparisons. |


### D. Shared inference, data and infrastructure

These files appear in the trees above; this index summarizes their reusable roles.

| File | Responsibility |
| --- | --- |
| `apt_config.m` | Main MATLAB defaults and option validation. |
| `apt_load_dataset.m` | Load raw adjacency and matching phi/psi vectors; make the graph undirected/binary and remove self-loops. |
| `apt_community.m` | Action-based graph preparation, competitive activity simulation and community inference. |
| `apt_core.m` | Structural necessity on the full graph using connectivity after device removal. |
| `apt_scope_graph.m` | Reusable graph preprocessing for scope inference. |
| `apt_scope_posterior.m` | Hard/genuine-alarm connected-scope inference, with exact/MCMC computation and leaf marginalization. |
| `apt_scope_posterior_fp.m` | Known-false-alarm likelihood for a nonempty connected single-activity scope. Positive-false-alarm multi-activity inputs are rejected. |
| `apt_scope_baseline.m` | RWR, LGC and BAG particle estimates; some saved records call BAG `BAGPF`. IDSOnly is computed directly in the trial/timing code. |
| `apt_fit_scope_baselines.m` | Select BAG parameters from independent training cases; RWR/LGC diffusion parameters remain fixed. |
| `apt_training_grid.m` | Expand dataset-specific beta/lambda candidate pairs. |
| `apt_observe_coverage.m` | Produce coverage and device detection observations. |
| `apt_coverage_order.m` | Uniform, degree, betweenness and target-attractiveness deployment orderings. |
| `apt_metrics.m` | Partition, binary classification, probability-error and calibration metrics. |
| `apt_mse_schema.m`, `apt_sbi_methods.m` | Compatibility adapters for legacy result fields and method names. |
| `apt_start_parallel.m`, `apt_parallel_progress.m` | Process-pool setup/serial fallback and progress messages. |
| `clustering_parallel_config.m`, `exp_parallel_workers.m` | Shared process-worker configuration for community/grid experiments. |
| `exp_parallel_store.m`, `exp_parallel_value.m`, `exp_parallel_progress.m` | Worker data access and community/grid progress utilities. |
| `apt_scientific_style.m`, `set_APT_figure_fonts.m`, `save_APT_visible_fig.m` | Shared plotting style, figure-wide fonts and editable FIG saving. |

### E. Verification code

| File | Purpose / current limitation |
| --- | --- |
| `verify_clustering_partition_metrics.m` | Check ARI/NMI/F1 on small partitions and edge cases. |
| `verify_clustering_grid_snapshot.m` | Check paired observation construction across coverage/detection settings. |
| `verify_clustering_output_layout.m` | Check separate run folders, failure cleanup and preservation of source inputs. |
| `verify_clustering_coverage_heatmaps.m` | Small heatmap integration check; depends on the currently incompatible `fa_*` interface. |
| `verify_known_false_alarm_posterior.m` | Compare exact/MCMC inference with an independent small-graph oracle. |
| `verify_three_main_parallel.m` | Check serial/parallel agreement; currently references missing `main_clustering_false_alarms` and the incompatible heatmap interface. |


## Data directories and saved results

The six input directories are `LIoT/`, `Flex/`, `UOS/`, `Inspector/`, `Synthetic/` and `GHOST/`. The standard input contract is:

```text
<Dataset>/
├── <Dataset>_A.mat                       N-by-N adjacency matrix
├── <Dataset>_phi.mat                     N-element nonnegative device-value vector
└── <Dataset>_psi.mat                     N-element exploitability vector, normally [0,1]
```

All inputs must use the same device ordering. Generated `Coverage_*`, `Clustering_*`, `Heatmaps_*`, `Sensitivity_*`, `SensitivitySynthetic_*`, `Runtime_*`, `Robustness_HiddenRiskLoss_*`, `APT_data_*` and `HiddenProbability_Distributions_*` directories are result/data products, not additional source modules. Reading a saved fit or result is a data dependency, not a call to the entry that originally created it.

## Minimal usage and interpretation

Set MATLAB's current folder to this directory:

```matlab
projectRoot = pwd;
addpath(projectRoot, '-begin');

% E4 and E5: legacy main selectors 3 and 4; full training can be expensive.
R = main_APT_compare(projectRoot, struct('Experiments', [3 4]));

% E1: independent community comparison; edit settings or select TrueK == 3.
% main_compare_clustering

% Small sensitivity integration check, not publication-quality estimates.
% Rquick = sensitive_analysis(projectRoot, struct('Profile','quick','Plot',false));

% E3/E6/E7/E9: all legacy sensitivity selectors, NOT document E1-E4.
% Rsens = sensitive_analysis(projectRoot, struct('Experiments',1:4));

% Replot saved E4/E5 results without retraining.
% main_plot_APT_IEEE(fullfile(runDirectory, 'Results.mat'));
```

The project uses MATLAB graph/table/export functions and Java-based hashing/path helpers. K-means-based comparisons require Statistics and Machine Learning Toolbox. Parallel Computing Toolbox is optional for supported serial-fallback paths. No uniform minimum MATLAB release is declared.

Beta and lambda each use `linspace(2,9,9)`; general posterior sampling uses burn-in 2000, 1000 retained samples per chain, thinning 3 and two chains. [E6](#e6) known-false-alarm test sampling uses burn-in 4000, 2000 retained samples per chain and four chains.

`MSEAll` evaluates all devices; the main legacy `MSE` field evaluates unreported devices. [E5](#e5)-associated `TotalIdentifiedRiskLoss` covers all truly compromised devices, whereas `HiddenIdentifiedRiskLoss` in [E9](#e9) and the corresponding metric in [E10](#e10) cover only truly compromised devices without alarms. [E8](#e8) also restricts its probability distributions to that hidden-compromised subset.

## Authors and Contact

**Da-Wen Huang**, Ph.D., Associate Professor, 
College of Computer Science, Sichuan Normal University, China  
Email: [hdawen@sicnu.edu.cn](mailto:hdawen@sicnu.edu.cn)
