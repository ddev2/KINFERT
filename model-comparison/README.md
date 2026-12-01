<!-- >>> Claude 2026-12-01 start  new file -->
# KinFert, DemoKin and Socsim on the same rates

This folder contains everything needed to repeat the comparison of chapter 15 of the manual,
[Comparing KinFert counts of kin with DemoKin and Socsim](../docs/KinFert-Manual.md#15-comparing-kinfert-counts-of-kin-with-demokin-and-socsim):
the KinFert settings files, the R script that compares the three models, and, for reference, the
DemoKin and Socsim scripts and supervisory files that KinFert wrote for the runs of the manual. It
contains no results: all of them are made again by the steps below.

## Contents

| File | What it is |
| --- | --- |
| `COLLECTION_KDS_TFR5to1.TXT` | The collection of the manual: five runs, from a total fertility of 5 to one of 1.2 (cohorts 1740, 1867, 1898, 1954 and 2100). |
| `COLLECTION_KDS.TXT` | A longer collection of ten runs (cohorts 1720 to 2100), on the same principle. |
| `KDS_<cohort>_CONFIG.TXT` | One settings file per run: the demographic regime of that cohort, a stable population (no cohort file), 21,000 egos, and the DemoKin and Socsim files asked for (`DEMOKIN_INPUT=ON`, `SOCSIM_INPUT=ON`). |
| `compare_kin_models.R` | Reads the results of the three models and draws, for each run, the living kin and the kin ever born by age of ego. |
| `demokin-socsim/KDS_<cohort>/` | For the five runs of the manual, the scripts `run_demokin.R` and `run_socsim.R` and the Socsim supervisory files `KDS_<cohort>.sup` and `KDS_<cohort>_het.sup`, as used for the plots of the manual. KinFert writes them again in every run (step 1); they are here so that they can be read without running anything. |

The settings files have no `OUTPUT_DIRECTORY`: the results of each run go to a folder
`KDS_<cohort>_results` next to the settings file. These folders are not part of the repository.

## Steps

1. **KinFert.** Open `COLLECTION_KDS_TFR5to1.TXT` in KinFert (or run
   `kinfertcli COLLECTION_KDS_TFR5to1.TXT`) and run it. Each run writes, in its results folder,
   the individual kinship file `KDS_<cohort>_EgoGenealogy.csv.zip`, and the two archives
   `KDS_<cohort>_DemoKin.zip` and `KDS_<cohort>_Socsim.zip`, with the rates of the run and the
   script of each model (manual, section 14.14).
2. **DemoKin.** Extract `KDS_<cohort>_DemoKin.zip` into `KDS_<cohort>_results/KDS_<cohort>_DemoKin/`
   and run `run_demokin.R` from that folder. It needs the R package `DemoKin`.
3. **Socsim.** Extract `KDS_<cohort>_Socsim.zip` into `KDS_<cohort>_results/KDS_<cohort>_Socsim/`
   and run `run_socsim.R` from that folder. It needs the R package `rsocsim` (version 1.9.18 was
   used) and can take several minutes per run, since it simulates 300 years twice.
   When these folders are missing, `compare_kin_models.R` extracts the archives itself and says
   which models it left out; the two scripts can then be run and the comparison run again.
4. **Comparison.** From this folder, run

   ```sh
   Rscript compare_kin_models.R
   ```

   or source it in RStudio. It treats every `*_results` folder it finds (folders can also be named
   on the command line) and writes, in each, `KDS_<cohort>_kin_living.pdf`,
   `KDS_<cohort>_kin_everborn.pdf` and `KDS_<cohort>_kin_models.csv`. It asks whether to add
   DemoKin's age by parity model to the living kin plots; `--parity` or `--no-parity` answers in
   advance. It needs the R packages `data.table` and `ggplot2`.

KinFert and Socsim are stochastic, so a new series of runs gives curves that differ from those of
the manual by the sampling error of about 10,000 female egos per model. DemoKin, which is
deterministic, changes only through the rates of the new KinFert run.
<!-- <<< Claude 2026-12-01 end -->
