<!-- >>> Claude 2026-11-20 start  new file -->
# Reading KinFert output in R

These scripts read the individual kinship file of KinFert (the "ego genealogy" file, `<name>_EgoGenealogy.csv`), compute ego's heirs and ego's decedents from it, check the inheritance results by applying the rules of succession a second time, and gather many runs into the large data frames used for the analyses and the plots.

They need R and the package `data.table`. The examples also use `ggplot2`, and the app `shiny` (with `DT` for its tables when it is installed).

## The files

| File | What it does |
|---|---|
| `kinfert_read.R` | Reads the file, whatever kin types and fields the run wrote, in the current format or in the older ones, zipped or not, in pieces when the file is large. The comments at the top describe every column of the file. |
| `kinfert_inheritance.R` | Ego's heirs and ego's decedents: one row per ego and heir, one row per ego and decedent, summaries per ego, and the checks of the file against itself. |
| `kinfert_validate.R` | Applies the Spanish or the Catalan rules of succession again, in R, to the network written in the file, and compares the heirs, the decedents and the shares with those KinFert wrote. |
| `kinfert_cohorts.R` | Many runs at once (one per birth cohort): each file read once and reduced to small tables, then bound into big data frames. |
<!-- >>> Claude 2026-11-24 start -->
| `kinfert_parquet.R` | The genealogy files of many runs as one big table: each file converted once to Parquet (about a fifth of its size), then read together with DuckDB, which answers queries on files larger than the memory. |
| `kinfert_coherence.R` | Whether a series of runs is coherent: the status of each run, the inputs of the cohort file against what the egos did, the relatives per ego, the rows that contradict others, and the big tables of the inheritance analysis (one row per ego, one row per ego and decedent). |
<!-- >>> Claude 2026-11-30 start  kept out of the repository with the applications (see .gitignore) -->
<!--
| `examples/03_coherence.R` | From the run folders to the big table, the coherence tables and their plots. |
| `kinfert_legacy_tables.R` | The two tables the older plotting scripts read, `mEgoInheritsAll` and `bigEgosAllKinsCount`, made from the big table and saved as `.Rdat` in their data folder (`kf_save_legacy_tables`). |
-->
<!-- <<< Claude 2026-11-30 end -->
<!-- <<< Claude 2026-11-24 end -->
| `app/app.R` | A Shiny app for inheritance: ego's heirs and ego's decedents by cohort, sex or run, one family at a time, and the validation. Start it with `shiny::runApp("app")`. |
| `examples/01_first_steps.R` | A first look at one run, step by step. |
| `examples/02_many_cohorts.R` | From a folder of runs to the cohort series and a first plot. |
<!-- >>> Claude 2026-11-30 start  kept out of the repository with the applications (see .gitignore) -->
<!--
| `legacy/` | The scripts used before November 2026, kept for reference (see the end of this page). |
-->
<!-- <<< Claude 2026-11-30 end -->

Load them in this order:

```r
library(data.table)
source("kinfert_read.R")
source("kinfert_inheritance.R")
source("kinfert_validate.R")     # only to check the inheritance results
source("kinfert_cohorts.R")      # only for many runs
```

<!-- >>> Claude 2026-11-24 start -->
## Many large runs: the big table

A genealogy file of a run of 20,000 egos with the 25 kin types has about 60 million rows and takes about 10 GB, so it does not fit in memory. `kinfert_parquet.R` converts each file once into a Parquet file, and `kf_connect` reads all of them together as one table with DuckDB: a query (in SQL, or through the functions of `kinfert_coherence.R`) runs on the files, and only its result comes into R. It needs the packages `duckdb` and `DBI`:

```r
install.packages(c("data.table", "duckdb", "DBI", "ggplot2"))
runs <- kf_find_runs("/Volumes/dani_4TB/KinFert/TestFW/inheritance")
kf_runs_to_parquet(runs, parquetDir = "/Volumes/dani_4TB/KinFert/parquet",
                   tmpDir = "/Volumes/dani_4TB/KinFert/tmp")
con <- kf_connect("/Volumes/dani_4TB/KinFert/parquet")
kf_query(con, "SELECT run, count(*) AS egos FROM egos GROUP BY run")
```

A zipped file is extracted into `tmpDir` (about 12 GB free) and deleted after its conversion; a run converted already is skipped, so the conversion can be stopped and started again, and new runs added later. `examples/03_coherence.R` goes from the run folders to the coherence tables and plots, and to the tables `egos` and `decedents` of the analysis.

The coherence checks were tested on small runs of November 2026: every count of `kf_coh_consistency` was 0 once the tolerance for the births after the death of the father was set to eleven months.
<!-- <<< Claude 2026-11-24 end -->

## Which settings to use in KinFert

The ego genealogy file is written with `OUTPUT_INDIVIDUAL_KINSHIP_INFO=ON` and `KINSHIP_INDIV_FORMAT=0`. Every column after `idPartners` is optional and chosen with `OUTPUT_FIELDS`; the functions use what is there and say what is missing.

For inheritance studies, the settings files `tools/verif/RVS.txt` (Spanish rules) and `tools/verif/RVC.txt` (Catalan rules) write everything the scripts can use: the 25 kin types, the dates of birth and death as decimal years, the union ages and causes, and the eight inheritance fields. The validation needs at least `Year birth float`, `Year death float` and `cause end union`; with `age at union` and `age end union` as well, more decedents can be checked.

## The app

`app/app.R` opens either the individual kinship file of one run or a folder of runs processed by `kf_process_runs`, and shows:

- **Ego's heirs**: the branch that takes the estate, the closest heir, the number of heirs and of potential heirs, egos without heir, the degree of the heirs, the share of the estates by kin type, the age of the heirs at ego's death;
- **Ego's decedents**: the number of inheritances and of potential decedents, the shares received, the inheritances by kin type, ego's age at inheritance, the inheritances by ego's age, egos who inherit nothing;
- **One family**: ego's heirs and decedents with their shares, and every relative of the file;
- **Validation**: `kf_validate` on a sample of families.

Each plot can compare the birth cohorts, the two sexes or the runs, and shows the numbers behind it in a table.

## Index of the functions

### Reading (`kinfert_read.R`)

| Function | Returns |
|---|---|
| `kf_read(file, kinTypes, columns, families, keepDebug, chunkRows, FUN)` | The file as a data.table, one row per person. Filters by kin type, column and family while reading. With `FUN`, a summary built piece by piece instead of the rows. |
| `kf_split(x, as)` | A list column ("3;4;5") unpacked into an R list of vectors. |
| `kf_count_items(x)`, `kf_last_item(x)` | The number of items, and the last item, of each cell of a list column. |
| `kf_egos(kin)` | One row per ego, with the cohort. |
| `kf_unions(kin)` | One row per union: partner, ages and years of start and end, cause of the end. |
| `kf_add_last_union(kin)` | Adds the last partner and the end of the last union of each person. |
| `kf_add_ego_dates(kin)` | Adds ego's dates to every row, and whether each relative was alive at ego's death, died while ego was alive, or lived at the same time. |
| `kf_kin_counts(kin, state, wide)` | Number of relatives of each kin type per ego: born, alive at ego's death, dead while ego was alive. |
| `KF_KIN_TYPES` | The 25 kin types, with their names without spaces, generation, civil degree and line. |

### Inheritance (`kinfert_inheritance.R`)

| Function | Returns |
|---|---|
| `kf_heirs(kin)` | One row per ego and heir: share, kin type, branch, degree, age of the heir at ego's death. |
| `kf_decedents(kin)` | One row per ego and decedent: share ego takes, kin type, line, degree, year of the death, ego's age then. |
| `kf_heirs_by_ego(kin, heirs)` | One row per ego: number of heirs, the branch that takes the estate, the closest kin type, degrees and shares. |
| `kf_decedents_by_ego(kin, decedents)` | One row per ego: number of inheritances, shares added up, by line, ego's age at the first and the last. |
| `kf_check_inheritance(kin)` | The checks that need no rule: counts, sums of shares, heirs and decedents present in the file, kin types, and dates (an heir alive at the death, ego alive at the decedent's death). |
| `KF_HEIR_BRANCH`, `KF_BRANCH_ORDER`, `KF_POSSIBLE_DECEDENTS` | The branches of the order of succession, and the kin types ego can inherit from. |

### Validation (`kinfert_validate.R`)

| Function | Returns |
|---|---|
| `kf_validate(kin, rules, what, families)` | The comparison: one row per ego for the heirs, one row per ego and decedent for the decedents, and a summary. Each case is "agree", a kind of difference, or "not checkable". |
| `kf_heirs_of(net, d, rules)` | The heirs, and their shares, of one person of a family network, by the rules of succession. |
| `kf_family_network(fam, unions)` | One family in the form the rules need: parents, children, last partners. |
| `kf_can_inherit(net, d, i)` | Whether a person can inherit from another: alive at the death, or conceived before it. |

### Many runs (`kinfert_cohorts.R`)

| Function | Returns |
|---|---|
| `kf_find_runs(root)` | The individual kinship files under a folder, one per run. |
| `kf_process_run(file, outDir)`, `kf_process_runs(files, outDir)` | Each file read once and saved as `<run>.rds`: egos, heirs, decedents, kin counts, checks. |
| `kf_bind_runs(outDir, table)` | One table of every run bound into one big data.table, with the column `run`. |
| `kf_runs_checks(outDir)` | The checks of every run in one table. |
| `kf_counts_wide(kinCounts, state)` | Kin counts with one column per kin type. |
| `kf_as_mEgoInheritsAll(egos, decedents)` | The decedents in the layout of the older table `mEgoInheritsAll`, for the plots of `legacy/KinFertPlots.R`. |

## What the validation shows

`kf_validate` does not read the inheritance columns to find the heirs: it applies the rules to the parents, children, partners and dates written in the file, and then compares. It is a second implementation of the rules, in another language and with its own structure, so that an error in one is unlikely to be repeated in the other.

On the test runs of November 2026 (6,000 egos: Spanish and Catalan rules, normal and high mortality), every heir of every ego, and every decedent that could be checked, agreed with KinFert, share included. Applied to a Catalan run with the Spanish rules, the same function reports differences, which shows that it does detect them.

Some decedents cannot be checked from the file. KinFert keeps in memory people it does not write: the partners of ego's relatives and the ascendants of ego's partner. When the estate of a relative depends on whether one of them was alive (the father, not a blood relative of ego, of a first cousin who died without children, for instance), the case is reported as "not checkable". In the test runs this concerned between one decedent in sixteen and one in eight, and every one of them stopped at the ascendants' branch.

The shares are written by KinFert with three decimals, so a share of one third reads 0.333 and the shares of an estate add up to 1 only within that rounding. The checks allow for it.

<!-- >>> Claude 2026-11-30 start  kept out of the repository with the applications (see .gitignore) -->
<!--
## The older scripts

`legacy/` keeps the scripts used before November 2026, unchanged: `KinFert.R` (the driver), `KinFertLib.R` (reading and counting), `KinFertHeirs.R` and `KinFertPlots.R` (the plots), and `.RProfile`. They read the files of that time: `readBigKinFertFileEnv` deletes every column from `nHeirs` onwards, which in the current files removes all the inheritance columns, and `egoInheritanceFromDecedents` reads a column `decedents` that is now `id decedents`. Use the new functions to read the files, and `kf_as_mEgoInheritsAll` to feed the older plots.

| Older function (`KinFertLib.R`) | What replaces it |
|---|---|
| `readBigKinFertFileEnv`, `readKinFertFileHelper` | `kf_read`, `kf_process_run` |
| `convertUnions`, last partner columns | `kf_unions`, `kf_add_last_union` |
| `egoKinsAlive` | `kf_add_ego_dates` |
| `egoKinsCount`, `saveEgosAllKinsCount`, `bindEgosAllKinsCount` | `kf_kin_counts`, `kf_process_runs`, `kf_bind_runs` |
| `unpackHeirInfo`, `granularHeirs`, `egoHeirs_degrees` | `kf_heirs`, `kf_heirs_by_ego` |
| `egoInheritanceFromDecedents`, `processInheritance` | `kf_decedents`, `kf_decedents_by_ego`, `kf_as_mEgoInheritsAll` |
| the check of `typeKin` in `unpackHeirInfo` | `kf_check_inheritance`, `kf_validate` |

The other functions of `KinFertLib.R` (the DemoKin conversion, the fertility and union life tables, the rates by kin type) and the plotting functions of `KinFertPlots.R` (`plotKins`, `createQuantileLines`, `pivotInherit`, `calcTIR`, `plotTIR`, `plotDistribution`, `meanShare`, `computeProbaInheritance`) have no counterpart yet.
-->
<!-- <<< Claude 2026-11-30 end -->
<!-- <<< Claude 2026-11-20 end -->
