# KinFert: User and Reference Manual

*A kinship-network microsimulation program with a detailed fertility module.*

> **Draft status.** This is a **first draft**, reconstructed from the program's
> source code (treated as the specification) and its Lazarus form definitions.
> Sections that describe the *intended* demographic meaning of an option, or the
> exact grammar of a file, are marked **`[TODO: confirm]`** where the code alone
> does not settle the question. These are collected in
> [Appendix F: Open questions](#appendix-f-open-questions-for-the-author).
> Nothing here changes the program; it documents it.
>
> **Verification phase.** The program itself is in its verification phase. An audit that began in
> August 2026 found and corrected a number of defects, several of which affected results, but no
> run should be treated as settled until the verification summarised under Status in the
> [README](../README.md) has been made and answered.

---

## Table of contents

1. [Introduction](#1-introduction)
2. [Installation and building](#2-installation-and-building)
3. [Getting started: the main window](#3-getting-started-the-main-window)
4. [Configuring a simulation: the Config window](#4-configuring-a-simulation-the-config-window)
5. [Low-level (biological) options: the LowLevel window](#5-low-level-biological-options-the-lowlevel-window)
6. [Outputs: the Outputs window](#6-outputs-the-outputs-window)
7. [Graphs](#7-graphs)
8. [The demographic model (methods)](#8-the-demographic-model-methods)
9. [Kin taxonomy reference](#9-kin-taxonomy-reference)
10. [Input file formats](#10-input-file-formats)
11. [Output file formats](#11-output-file-formats)
12. [Tutorial: a first simulation](#12-tutorial-a-first-simulation)
13. [Experimenting with the fertility model](#13-experimenting-with-the-fertility-model)
14. [Working with the kinship model](#14-working-with-the-kinship-model)
15. [Comparing KinFert counts of kin with DemoKin and Socsim](#15-comparing-kinfert-counts-of-kin-with-demokin-and-socsim)
16. [Troubleshooting](#16-troubleshooting)
17. [Appendices](#17-appendices)

---

## 1. Introduction

### 1.1 What KinFert is

**KinFert** is a demographic **microsimulation** program. It simulates the
reproductive life of individual women month by month, taking into account
fecundability, sterility, postpartum amenorrhea, contraceptive behaviour, union
formation and dissolution, and mortality, and from these simulated life
histories it reconstructs the **kinship networks** of selected individuals
(called *egos*). On top of the kin networks it can also resolve **inheritance**:
who the heirs and decedents of an ego are, and what share of an estate each
receives, under selectable succession rules.

The program is written in **Free Pascal** and built with the **Lazarus** IDE
using the LCL widget set and the TAChart charting package. It runs as a desktop
application with a graphical interface on **macOS** and **Windows**.

### 1.2 What it produces

A run can produce any combination of:

- **Aggregate fertility tables**: completed fertility, parity distributions,
  parity progression ratios (PPRs), birth intervals, age at childbearing,
  cohort TFR, proportions single, fertility by union duration and union status,
  and more.
- **Aggregate kinship results**: counts and distributions of kin by type, by
  age of ego, ages of fathers and sons, union life tables, and totals.
- **Inheritance results**: heirs and decedents of egos and their shares.
- **Individual microdata files**: one record per simulated individual
  (fertility) or per kin (kinship), with a configurable set of fields, optionally
  compressed to ZIP.
- **In-application graphs** of selected inputs and outputs.

### 1.3 The modelling approach

KinFert combines two directions of simulation:

- **Forward**: a woman's reproductive life is played out in time from the start
  of her reproductive span, generating her children (with their birth months,
  parities, and intervals) inside her union history.
- **Backward**: to give an ego a complete kin network, the program reconstructs
  ego's ancestors. It works *upward* for two generations: ego's possible
  **mothers** generate ego (and ego's siblings), and the mothers' own possible
  **mothers** (ego's grandmothers) generate the parents' generation. This
  backward reconstruction follows the tradition of the **CAMSIM** and **BACKFOR**
  kinship-microsimulation models; the code retains several variants of these
  backward algorithms (see [§8.6](#86-the-kinship-algorithm)).

Each ego therefore ends up with a genealogical tree spanning descendants
(children, grandchildren, great-grandchildren), ancestors (parents, grandparents,
great-grandparents), and their collateral relatives (siblings, cousins, aunts and
uncles, nieces and nephews, and so on, see [§9](#9-kin-taxonomy-reference)).

### 1.4 Key concepts and terminology

| Term | Meaning in KinFert |
|---|---|
| **Ego** | An individual whose kin network is simulated and reported. |
| **Cohort** | A birth cohort (year of birth). A run simulates one cohort or a range of cohorts (First/Last/Step). |
| **Demographic regime** | The full set of fertility, nuptiality and mortality parameters that govern a cohort. Each cohort can have its own regime; see the cohort data file. |
| **Lunar month** | The internal time step. There are **12 lunar months per year** (constant `kNbLunarMonths`); fertility durations are counted in lunar months. |
| **Parity** | Number of children a woman has had. |
| **PPR** | *Parity progression ratio*: the probability of having another child given current parity. KinFert can take PPRs as a *target* to reproduce. |
| **CTFR / cohort TFR** | Completed (cohort) total fertility, the mean number of children per woman at the end of reproductive life. |
| **Fecundability** | The monthly probability of conception for a non-pregnant, non-sterile woman exposed to risk. |
| **Sterility** | Permanent loss of the ability to conceive; modelled as a function of age (several models are available). |
| **Postpartum amenorrhea** | The non-susceptible period after a birth; modelled with the Lesthaeghe–Page formulation. |
| **Spacing / stopping** | The two contraceptive intentions: lengthening intervals between births (*spacing*) versus ending childbearing (*stopping*). |
| **Nuptiality** | Union formation and dissolution (first union, separation, repartnering, widowhood). |
| **Reference run** | One of the five configurations of `tools/verif/`, run to check that a build or a change leaves the results as they were ([§13.9](#139-repeating-a-run)). |

### 1.5 How to read this manual

Chapters [3](#3-getting-started-the-main-window) to [7](#7-graphs) are a **user
guide**: they walk through every window and every option as it appears on screen,
giving the on-screen label, the internal parameter name, and what the option does.
Chapter [8](#8-the-demographic-model-methods) is a **methods reference** that
explains the underlying demographic model. Chapters
[10](#10-input-file-formats) and [11](#11-output-file-formats) describe the file
formats.

Chapters [13](#13-experimenting-with-the-fertility-model) and
[14](#14-working-with-the-kinship-model) are different in kind. They are the
**guided parts**, written for someone who has a research question and needs to know
what to set, in what order, what to look at, and how to recognise a result that
cannot be trusted. Chapter 13 takes the fertility model on its own, in a single
stable population, which is the setting in which one parameter at a time can be
moved and the effect read off. Chapter 14 takes the kinship model, its options and
its output. Both are being written, and both carry notes marking what is still
missing.
Chapter [15](#15-comparing-kinfert-counts-of-kin-with-demokin-and-socsim) compares the kin
counted by KinFert with those of two other models, DemoKin and Socsim, run on the same rates.

The [appendices](#17-appendices) provide a parameter glossary, the key constants, a
source-module map, and the list of open questions.

---

## 2. Installation and building

### 2.1 Requirements

To build KinFert from source you need:

- **Lazarus** (which bundles the **Free Pascal Compiler, FPC**). The reference build uses
  **Lazarus 4.6 with FPC 3.2.2** on macOS, both installed with fpcupdeluxe. The program
  also compiles with Lazarus 3.0 and FPC 3.2.2 on Linux. *`[TODO: name the Lazarus version
  that builds the Windows binary.]`*

- The **LCL** package (ships with Lazarus).
- The **TAChartLazarusPkg** package (ships with Lazarus; provides the charts on
  the Graphs window).

The project file declares exactly these two required packages
(`TAChartLazarusPkg`, `LCL`).

### 2.2 Getting the source

The repository contains the Pascal units (`*.pas`), the Lazarus form files
(`*.lfm`), and the project files (`kinfert.lpi`, `kinfert.lpr`). Compiled
binaries and build artifacts are **not** stored in the repository; see
[§2.5](#25-running-the-prebuilt-binaries).

### 2.3 Building in the Lazarus IDE

1. Open **`kinfert.lpi`** in Lazarus.
2. Make sure the required packages are installed (Lazarus will prompt if
   `TAChartLazarusPkg` is missing).
3. Choose **Run ▸ Build** (or **Compile**).

The compiler writes unit output to `lib/$(TargetCPU)-$(TargetOS)/` and produces an
executable named **`KinFert`**.

### 2.4 Compiler options used

The project is configured (in `kinfert.lpi`) with:

- Optimisation level **0** and **DWARF 3** debug info, i.e. a *debug* build.
- Range checking (`-Cr`), I/O checking (`-Ci`) and overflow checking
  (`-Co`, `-CO`), and assertions (`-Sa`) **enabled**. These catch many errors at
  run time and are valuable while debugging; a release build would normally turn
  them off for speed.
- The conditional define **`LAZARUS_GUI`**.

The published binaries are built with these same options, so that they are the program
that was tested: in the verification phase a check that stops a run with a message is worth
more than the speed an optimised build would gain. How a release is built, packaged and
checked is set out in the README, under *A release build*.

### 2.5 Running the prebuilt binaries

Two prebuilt programs are attached to each release on GitHub, not kept in the source
repository:

- **macOS on Apple Silicon** (M1 and later, arm64): `KinFert.app`;
- **Windows on Intel or AMD processors** (x86-64): `KinFert.exe`.

Any other system or processor, an Intel Mac, Windows on ARM, Linux or another, needs a
build from the source in Lazarus ([§2.3](#23-building-in-the-lazarus-ide)). On Linux the
program compiles with the GTK2 widgets and the simulation runs, but the windows have not
been tested there, and a run started from the main window may stop with a GTK error; see
the README, under *Binaries*, *Linux*.

### 2.6 Configuration and output directories

On first use you tell KinFert two folders:

- a **configuration directory**, where configuration (command) files are kept, and
- an **output directory**, where results are written.

Both are chosen in the interface, the first by reading a configuration file and the
second with the **Output directory** button on the main window
([§3.1](#31-the-main-window-control-by-control)). KinFert then remembers them from
one session to the next in two small text files of one line each, which it writes
itself, **`ConfigDir`** and **`OutputDir`**, with the extension `.cfg` and the name of
the system in between.

> **These two files are the program's own state.** You do not need to create them,
> and you should not edit them: the program rewrites each one every time the
> corresponding folder is chosen. A fresh installation has neither, which is normal.

Each system keeps them in the folder it sets aside for an application's per-user
state, and the name of each file says which system wrote it. The paths inside are
specific to the machine, so a file written on one system means nothing on another, and
the names keep the two apart even when the folder itself is shared:

| System | Files |
|---|---|
| macOS | `~/Library/Application Support/KinFert/ConfigDir-macOS.cfg` and `OutputDir-macOS.cfg` |
| Windows | `%APPDATA%\KinFert\ConfigDir-Windows.cfg` and `OutputDir-Windows.cfg` |
| other Unix | `$XDG_CONFIG_HOME`, or `~/.config` when it is unset, then `KinFert/ConfigDir-Linux.cfg` and `OutputDir-Linux.cfg` |

Before 1 October 2026 both files sat next to the program instead, under the names
`KinFert ConfigDir.cfg` and `KinFert OutputDir.cfg`, which on macOS put them inside
the application bundle. If you have used an earlier version, its two files are still
there: the first run of a later version reads them, writes the new ones, and from then
on uses only the new ones. You do not have to move anything, and the two old files can
be deleted once you have made one run.

### 2.7 Platform notes

KinFert is developed on macOS (Apple Silicon) and also built for Windows. Paths in
configuration files are platform-specific; a config saved on one OS may need its
paths adjusted on another.

On Linux the program compiles (GTK2 widgets) and has been run without its windows for the
regression test, but the interactive program has not been tried there.

### 2.8 The program without windows: kinfertcli

`kinfertcli` runs a settings file from a terminal. It is built from the same units as KinFert, by
`kinfertcli.lpi` in the project folder, without the windows: it needs the LazUtils package only,
which comes with Lazarus, and it runs on a computer with no screen, a server for instance.

```
lazbuild kinfertcli.lpi                               build it (or open kinfertcli.lpi in Lazarus)
./kinfertcli mysettings.txt                           run a settings file
./kinfertcli mysettings.txt -o ~/runs/today           with the results in that folder
./kinfertcli mysettings.txt -q                        with nothing on the terminal
```

It does what the main window does when a settings file is opened and run:

- the results go to the folder given by `-o`, created if needed; without `-o`, to the folder named
  by `OUTPUT_DIRECTORY` in the file if it exists, and otherwise to the folder of the file, as in the
  main window;
- a file made of `COMMANDFILE` lines is a list of runs: each file it names is run in turn, and the
  first that fails ends the list;
- the log is written to the terminal as the run goes and, with **Save log** (`SAVE_LOG`, on by
  default), saved as `<FILENAME>_LOG.TXT` beside the results.

The exit code is 0 when every run went to its end, 1 when one did not (a settings file with an
error, a run stopped by an error) and 2 when the command line is wrong, so that a script can test
it. A multithreaded run works as in the main window.

The two programs give the same results: the files of a run are identical apart from the line that
gives the date and time, which the regression test checks (`python3 tools/regression.py same`,
[§13.9](#139-repeating-a-run)). What differs is only what surrounds the calculation: the log goes to
the terminal instead of the main window, and with several threads the output files are written
directly, one thread at a time, instead of through the main window. `kinfertcli` replaces
`Simulxcode.pas`, an older program without windows that no longer compiled (KF-153).

---

## 3. Getting started: the main window

When KinFert starts, the **main window** (titled *Kinfert*) is your control
centre. From here you load or edit a configuration, choose where output goes, run
the simulation, and inspect results.

### 3.1 The main window, control by control

![KinFert main window](img/main-window.png)

*The main window: load or build a configuration, choose the output directory, run, and read results.*

| Control | On-screen label | What it does |
|---|---|---|
| `ChooseConfigButton` | **Read config file** | Load a saved configuration (a set of simulation parameters) from a file. The results go to the folder of the file, unless the file gives an `OUTPUT_DIRECTORY` that exists, which is then used; one that does not exist is named in a warning. The chosen file name appears in `ConfigFileName`. |
| `ConfigFileName` | *(label, shows "none")* | The currently loaded configuration file. |
| `OutputDirButton` | **Output directory** | Choose the folder where results are written. Shown in `OutputDirName`. |
| `OutputDirName` | *(label, shows "none")* | The current output directory. |
| `createConfigFile` | **Edit config** | Open the [Config window](#4-configuring-a-simulation-the-config-window) to enter or edit parameters. |
| `runSimul` | **run simulation** | Run the simulation with the current parameters. |
| `status` | **status** | Shows what the program is doing. |
| `Log` | *(memo)* | The running log of the simulation. |
| `GraphsBtn` | **Graphs** | Open the [Graphs window](#7-graphs). |
| `Reset_nRuns` | **Reset run count** | Reset the count of completed simulations (useful before drawing graphs). |
| `SaveOutput` | **Save output log** | Save the contents of the log to a file. |
| `UtilesBtn` | **Debug** | Open the *Utiles* window of debug options (mainly for internal debugging). |
| `errorShape` + `errorStatusLab` | **error status:** | The shape turns **red** if the last run produced errors. |
| `ProgressBar`, `ZipLab` | *(progress bars)* | Run progress and ZIP-compression progress. |
| `VersionString` | *(label)* | The program version. |
| `QuitBtn` | **Quit** | Exit the program. |
| Menu **File** | *Open Config File…*, *Quit* | Same as the buttons above. |

### 3.2 The basic workflow

1. **Read config file** (load an existing configuration) **or** click **Edit
   config** to build one from scratch.
2. Click **Output directory** and choose where results should go.
3. Optionally open **Edit config** to review or change parameters and select
   outputs.
4. Click **run simulation**. Watch **status**, the **Log**, and the progress bar.
5. When it finishes, check the **error status** indicator, open **Graphs**, and/or
   **Save output log**. Results files are written to the output directory.

> **Tip.** If you intend to compare runs on the **Graphs** window, use **Reset run
> count** between independent experiments.

---

## 4. Configuring a simulation: the Config window

The **Config** window is where a simulation is defined. It is organised into
groups; this chapter follows those groups. For each option the tables give the
**label** you see, the **internal name** (useful when reading or editing a
configuration file, see [§10.1](#101-configuration-command-file)), and its
meaning.

![The Config window](img/config-overview.png)

*The Config window, where a simulation is defined.*

### 4.1 Top-level actions

| Button / option | Label | What it does |
|---|---|---|
| `writeConfigFile` | **Save config file** | Save the current parameters to a configuration file. With a cohort file, it then offers to write the cohort file beside the settings file, since the values of the cohorts, including those changed in this window, are kept only there; if you decline and no cohort file of that name is in that folder, the log warns that the settings file cannot be read until one is put there. <!-- Claude 2026-11-16 KF-208 --> |
| `readConfigFile` | **Read config file** | Load parameters from a file. |
| `DefaultValues` | **Reset to default** | Reset every parameter to its built-in default. |
| `Cancel` | **Ok** | Close the window, keeping the current values. |
| `CommentBtn` | **Documentation** | Open the free-text [Documentation](#411-config-info-and-output-file-naming) note stored with the configuration. |
| `WRITE_ONLY_CHANGES` | **Save only non-default values** | When saving, write only the parameters that differ from the defaults (shorter, more readable files). |
| `DUMPALL` | **Write detailed config file** | When saving, write a fully detailed configuration (all values, including internal ones and the biological tables), whatever **Save only non-default values** says. <!-- Claude 2026-11-17 KF-122 --> |
| `NO_CHANGES_SHAPE` | *(indicator)* | Shows whether the configuration differs from the defaults. |

### 4.2 Model type

Two independent switches decide *what* is simulated:

| Option | Label | Meaning |
|---|---|---|
| `FERTILITY` | **Fertility** | Simulate fertility (reproductive life histories). |
| `KINSHIP` | **Kinship** | Simulate kinship networks (requires the fertility machinery underneath). |

### 4.3 Cohorts

![Config window: cohort settings](img/config-cohorts.png)

A run covers either a single birth cohort or a range.

| Option | Label | Meaning |
|---|---|---|
| `FIRST_COHORT` | **First** | First birth cohort (year) simulated. |
| `LAST_COHORT` | **Last** | Last birth cohort simulated. |
| `STEP_COHORT` | **Step** | Step between cohorts (e.g. every 5 years). |
| `COHORTS` | **Cohort** | Selects the cohort whose demographic regime you are currently editing. |
| `ReadCohortFile` | **Read Cohorts** | Read a file giving data for several cohorts (a multi-cohort demographic regime). |
| `CohortsFilename` | *(label)* | The cohort file currently loaded. |
| `CreateCohortFile` | **Create cohort file** | Write a cohort file, in the file chosen, with the cohorts read (not the interpolated ones). <!-- Claude 2026-11-14 KF-051 --> |
| `DUMPALLCOHORTS` | **Write complete cohort file** | Write the full set of cohorts (not only changed values). |
| `DETAILED_COHORT_DATA` | **Write detailed cohort data** | Include detailed per-cohort data in the file. |

When several cohorts are simulated, each can have its own **demographic regime**
(its own fertility, nuptiality and mortality parameters), supplied through the
cohort file. See [§10.2](#102-cohort--demographic-regime-data-file).

### 4.4 Mortality

![Config window: Mortality group](img/config-mortality.png)

| Option | Label | Meaning |
|---|---|---|
| `LIFE_EXPECTANCY_AT_BIRTH_WOMEN` | **e0 women** | Female life expectancy at birth, *e₀*. |
| `LIFE_EXPECTANCY_AT_BIRTH_MEN` | **e0 men** | Male life expectancy at birth, *e₀*. |

Mortality is applied through survival schedules derived from these life
expectancies (see [§8.4](#84-mortality)).

### 4.5 Union fertility (a priori)

![Config window: Union fertility, a priori](img/config-fertility-apriori.png)

This group defines the *target* fertility of a union before contraceptive
behaviour is applied.

| Option | Label | Meaning |
|---|---|---|
| `PPR_TARGET` | **PPR values as target** | Treat the a-priori PPRs as a target the simulation must reproduce (the program iterates to hit them). |
| `APRIORI_PPR` | *(value list)* | The a-priori parity progression ratios by parity. |
| `CTFR` | **CTFR** | Completed total fertility implied/targeted for the union. |
| `NSTEP_CONTRACEPTION` | **Contraception steps** | Number of iteration steps used when fitting contraception to the fertility target. |

### 4.6 Contraception use

![Config window: Contraception use](img/config-contraception.png)

| Option | Label | Meaning |
|---|---|---|
| `EFF_CONTRACEP_BEFORE_UNION` | **Efficacy before first union** | Effectiveness of contraception used before the first union. |
| `CONTRACEP_TIME_AFTER_FIRST_UNION` | **Length of time (years)** | Duration of contraceptive use after the first union (before the first wanted birth). |
| `PROP_CONTRACEP_AFTER_FIRST_UNION` | **Prop. waiting** | Proportion of couples who wait (use contraception) after the first union. |
| `NSTEP_CONTRACEP_BEFORE_FIRST_CHILD` | **NSteps** | Iteration steps for contraception before the first child. |
| `EFF_STOPPING_CONTRACEP` | **STOPPING** *(value list)* | Effectiveness of contraception used to *stop* childbearing, by parity. |
| `PROP_USING_SPACING` | **SPACING** *(value list)* | Proportion of couples using contraception to *space* births, by interval. |
| `WAITING_TIME_SPACING` | **WAITING TIME** *(value list)* | Waiting time associated with spacing, by interval. |

*Spacing* lengthens the interval to the next birth; *stopping* ends childbearing
altogether. See [§8.2](#82-fertility).

### 4.7 Amenorrhea

![Config window: Amenorrhea group](img/config-amenorrhea.png)

Postpartum amenorrhea is modelled with the **Lesthaeghe–Page** formulation.

| Option | Label | Meaning |
|---|---|---|
| `AMENO_ALPHA` | **Alpha (first, last)**, left box | α parameter of the Lesthaeghe and Page model; with a sweep, the α of the first step. <!-- Claude 2026-11-10 --> |
| `AMENO_ALPHA_HIGH` | **Alpha (first, last)**, right box | With a sweep (`NSTEP_AMENORRHEA` above 1), the α of the last step. <!-- Claude 2026-11-10 --> |
| `AMENO_BETA` | **Beta** | β parameter of the Lesthaeghe and Page model. <!-- Claude 2026-11-10 --> |
| `NSTEP_AMENORRHEA` | **NSteps** | Number of steps of a sweep of α, from `AMENO_ALPHA` to `AMENO_ALPHA_HIGH` ([§13.5](#135-sweeping-parameters-over-a-range-of-steps)). <!-- Claude 2026-11-10 --> |
| `FIXED_AMENORRHEA` | **Same duration of amenorrhea for all** | Use a single fixed amenorrhea duration for every woman instead of the model. |
| `ZERO_FIXED_AMENORRHEA_` | **Duration amenorrhea** | The fixed amenorrhea duration (used when the box above is ticked), in lunar months, from 0 to 43. <!-- Claude 2026-11-16 KF-193 --> |

**Choosing α and β.** Lesthaeghe and Page (1980) write the proportion of women still amenorrhoeic
d months after a birth, P(d), as a linear function of a standard schedule Ps(d) on the logit scale:

  logit P(d) = α + β · logit Ps(d), with logit p = ½ ln (p / (1 − p)).

The standard, their Table 2, comes from rural Guatemala (Incap) and has a median of 14.8 months; it
is the table the program uses. α moves the median: negative values shorten the amenorrhea,
positive values lengthen it, and α = 0 with β = 1 is the standard itself. β sets the spread: above
1 the durations are more concentrated around the median, below 1 they are more dispersed. The
median of the model is the duration at which the standard has the logit −α/β.

Their Appendix Table A gives α and β fitted to observed schedules:

| Population | Median of breastfeeding (months) | α | β | Median of amenorrhea (months) |
|---|---|---|---|---|
| Women who did not breastfeed (Boston, England; footnote 23) | 0 | −3.9 to −4.2 | 1.6 to 1.9 | 1.8 to 2.0 |
| Taiwan | 3.5 | −2.065 | 1.287 | 3.1 |
| Thai cities | 8.0 | −1.367 | 1.036 | 4.2 |
| Taiwan | 9.5 | −1.245 | 1.210 | 6.1 |
| Lagos | 12.2 | −0.701 | 0.744 | 6.8 |
| Pikine (Dakar) | 18.4 | −0.303 | 0.636 | 11.2 |
| Incap (the standard) | 19.2 | 0 | 1 | 14.8 |
| Idjwi (Zaire) | 21.8 | 0.183 | 0.763 | 16.4 |
| Mojolama (Java) | 26.5 | 0.568 | 0.680 | 20.9 |
| Matlab (Bangladesh) | | 0.786 | 0.771 | 22.6 |

Across the populations that breastfeed, α runs from about −2.1 to +0.8 and β from about 0.64 to
1.29. The program accepts α from −5 to 1 and β from 0 to 2. The default, α = −1.18 and β = 1,
gives a median of about 5 months, the pattern of a population that breastfeeds for about nine
months. The paper also relates α to the median duration of breastfeeding M, in months:
α = −2.757 + 0.1833 M − 0.00238 M² (page 161), which can serve to choose α when only the
length of breastfeeding is known.

The program's table stops at 44 months, where every woman still amenorrhoeic resumes. For α
above about +0.5 a few per cent of women reach that point.

### 4.8 Nuptiality (unions)

![Config window: Union (nuptiality) group](img/config-nuptiality.png)

**Women: first union**

| Option | Label | Meaning |
|---|---|---|
| `MEAN_AGE_UNION` | **Age first union** | Mean age at first union (women). |
| `STD_DEV_AGE_UNION` | **Std dev** | Standard deviation of age at first union. |
| `EVER_INUNION_PROP` | **Prop. ever in union** | Proportion of women ever entering a union. |
| `MEAN_AGE_UNION_HIGH`, `EVER_INUNION_PROP_HIGH` | **Max value** | Upper values used when a parameter is varied across its range. |

**Men: first union**

| Option | Label | Meaning |
|---|---|---|
| `MEAN_AGE_UNION_MEN` | **Age first union** | Mean age at first union (men). |
| `EVER_INUNION_PROP_MEN` | **Prop. ever in union** | Proportion of men ever entering a union. |

**Separation, second unions, widowhood**

| Option | Label | Meaning |
|---|---|---|
| `SEPARATION` | **Frequency separation** | Frequency (risk) of union separation. |
| `SECOND_SEPARATION_REL_RISK` | **2nd Sep. Rel. Risk** | Relative risk of separation for second and later unions. |
| `SEPARATION_ADJUSTED` | **Iteration value** | The separation frequency after iterative adjustment (an *adjusted value*). |
| `REPARTNERING_WOMEN`, `REPARTNERING_MEN` | **Freq women / Freq men** (Separ.) | Repartnering frequency after **separation**, by sex. |
| `REPARTNERING_WID_WOMEN`, `REPARTNERING_WID_MEN` | **Freq women / Freq men** (Widow.) | Repartnering frequency after **widowhood**, by sex. |

**Switches and iteration steps**

| Option | Label | Meaning |
|---|---|---|
| `FIXED_AGE_UNION` | **Same age at union for all women and all men** | Give everyone the same age at union (disables the age distribution). |
| `SEP_TARGET` | **Separation freq. as target** | Treat the separation frequency as a target to reproduce by iteration. |
| `NSTEP_UNION_MEAN`, `NSTEP_UNION_PROP`, `NSTEP_UNION_STDDEV` | **NSteps** | Iteration steps when varying mean age, proportion ever, and standard deviation. |
| `NSTEP_SEPARATION` | **NSteps** | Iteration steps for separation. |

### 4.9 Egos and sex ratio at birth

| Option | Label | Meaning |
|---|---|---|
| `NEGO` | **Number of Egos in the Kinship model** | How many egos to simulate (the sample size of the kinship study). |
| `PROP_WOMEN_AT_BIRTH` | **P. women at birth** | Proportion of girls among births (the complement of the sex ratio at birth). |

### 4.10 Education

| Option | Label | Meaning |
|---|---|---|
| `EDUCATION` | **EDUCATION** *(combo)* | Selects the education-status model: **None**, **Stochastic**, **Observed by cohort**, **Observed, with family** or **Stochastic, with family**, which are values 0 to 4 in a configuration file. |

The status is one of three levels, **B**, **M** and **A**, from the lowest to the
highest. The mode answers two questions at once, where the level comes from and
whether the family counts; [§8.5](#85-education) sets them out and says what each
mode needs as input. Writing a DemoCare individual file with the mode set to **None**
would leave its status column empty, so the program moves it to **Stochastic, with
family**, the mode that needs no input and still makes the members of a family
resemble one another, and says so in the log.

### 4.11 Config info and output file naming

| Option | Label | Meaning |
|---|---|---|
| `FILENAME` | **Root of output files name** | Base name used for all output files of the run. |
| `DEM_REG_FILENAME` | **File name for cohorts** | Name of the demographic-regime (cohort) file. |
| `DOCUMENTATION` | *(memo, via **Documentation** button)* | A free-text note saved with the configuration. |

The two bootstrap parameters, `BOOTSTRAP_NRUNS` and `OUTPUT_BOOTSTRAP_MULTIPLE_INDIV_FILES`,
were removed in November 2026, with their two fields (which had been hidden). A configuration
file that still carries them is read as before: the two lines are ignored, with a warning when
`BOOTSTRAP_NRUNS` asks for more than one run.

### 4.12 Model options and other options

| Option | Label | Meaning |
|---|---|---|
| `INIT_RANDOM_NUMBERS` | **Same Random Sequence** | Re-seed the generator identically each run, so results are reproducible. |
| `FIXED_FERTILITY` | **Fixed fertility** | Use a fixed fertility level instead of the full model. |
| `FIXED_FERTILITY_VALUE` | *(combo)* | The fixed fertility schedule to use, 1 to 4 (default 3): every woman enters a union at 25 with a man of 27 and has exactly that number of children. The first birth is at 26.5; with two children the second is at 39.5; with three the births are at 26.5, 29.5 and 39.5; with four at 26.5, 29.5, 32.5 and 39.5. <!-- Claude 2026-11-15 KF-218 --> |
| `LowLevelOptions` | **Low Level Options** | Open the [LowLevel window](#5-low-level-biological-options-the-lowlevel-window). |
| `OutputOptions` | **Output Options** | Open the [Outputs window](#6-outputs-the-outputs-window). |

---

## 5. Low-level (biological) options: the LowLevel window

The **LowLevel** window holds the biological and performance options that most
users leave at their defaults. It is reached from **Low Level Options** on the
Config window.

![The LowLevel window](img/lowlevel-window.png)

*The LowLevel window: advanced biological and performance options.*

### 5.1 Fecundability

<!-- >>> Claude 2026-11-15 start KF-218 -->
These choose how *fecundability* (monthly conception probability) varies between
women. They are check boxes and not a radio choice. Two of the low-level options do exclude each
other, `HIGH_LOW_FECUNDABILITY` and `NORMAL_HETEROGENEITY_FECUNDABILITY`, because both define the
fecundability schedule: if a settings file switches both on, the log names them, keeps the last one and
switches the other off. The same rule applies to the two alternative schedules of permanent
sterility of [§5.2](#52-sterility).
<!-- <<< Claude 2026-11-15 end -->

| Option | Label | Meaning |
|---|---|---|
| `HOMOGENEOUS_FECUNDABILITY` | **Homogeneous fecundability** | Every woman has the same fecundability (no heterogeneity). |
| `RESHUFFLED_FECUNDABILITY` | **Relative fecundability level change for each interval** | A woman's relative fecundability is redrawn for each birth interval. |
| `NORMAL_HETEROGENEITY_FECUNDABILITY` | **Relative fecundability level follows a Gauss or a Beta law** | Relative fecundability is drawn from a Gaussian or Beta distribution. |

How the three behave is described in [§8.2.1](#821-fecundability-and-its-heterogeneity).

### 5.2 Sterility

These choose the age pattern of permanent sterility.

| Option | Label | Meaning |
|---|---|---|
| `LERIDON_STERILITY` | **Leridon (2008) Sterility by age model** | Use Leridon's 2008 age schedule of sterility. |
| `KINFERT_STERILITY` | **KINFERT Sterility by age model** | Use KinFert's own age schedule of sterility. |
| `NO_INITIAL_STERILITY` | **Sterility null up to age 25** | Force zero sterility below age 25. |
| `FIXED_DEFINITIVE_STERILITY` | **Sterility constant from its level at age 25 up to age:** | Hold sterility constant at its age-25 level up to the age set below. |
| `AGE_FIXED_DEFINITIVE_STERILITY_` | *(age edit)* | The age up to which sterility is held constant. |

### 5.3 Kinship base numbers

| Option | Label | Meaning |
|---|---|---|
| `NUMBER_WOMEN` | **Number of mothers / brides for the kinship model** | Size of the pool of women (potential mothers/brides) used by the backward kinship algorithm. |
| `MODEGO` | **modEgo (for showing current count of ego trees)** | How often (every *modEgo* egos) the running count of ego trees is reported. |
| `OPTIMAL_TREES` | **Optimal number of trees per thread in multithreading** | Target number of ego trees per worker thread. |

### 5.4 Fertility iteration controls

<!-- >>> Claude 2026-11-13 start  KF-182 -->
| Option | Label | Meaning |
|---|---|---|
| `FORCE_PPR_TARGET` | **Force computation of Fertility PPR target iterations** | Run the PPR search even when the settings or cohort file gives `ADJUSTED_PPR`. Off by default. |
| `PPR_ADJUST_METHOD` | *(settings file only)* | The search for the adjusted PPRs: 0 by total fertility, 1 by parity (default), 2 both, compared, the better kept ([§8.8.1](#881-the-parity-progression-ratio-target)). <!-- Claude 2026-11-17 KF-075 --> |
| `FORCE_SEP_ITER` | **Force computation of separation iterations** | Run the separation search even when the settings or cohort file gives `SEPARATION_ADJUSTED`. Off by default, like `FORCE_PPR_TARGET`, so that the reruns of a settings file written by a run give the same results (see 8.8.3). <!-- Claude 2026-11-16 KF-221: it was on by default --> |
<!-- removed, the option no longer exists: | `USE_ARRAY_CHILDREN` | **use ARRAYCHILDREN data structure** | Use the array-based children data structure (a performance/representation choice). | -->
<!-- <<< Claude 2026-11-13 end -->

---

## 6. Outputs: the Outputs window

The **Outputs** window selects which results are produced. It is reached from
**Output Options** on the Config window. The **All / none** button toggles a
whole section at once.

![The Outputs window](img/outputs-window.png)

*The Outputs window: selects which results are produced.*

### 6.1 Fertility result tables

| Option | Label | Produces |
|---|---|---|
| `GENERAL_FERTILITY` | **General Fertility** | General fertility summary. |
| `INTERVAL_TABLE` | **Interval Table** | Birth-interval table. |
| `INTERVAL_CONCEPTION_UNION_TABLE` | **Intervals conc. union** | Intervals from union to conception. |
| `LAST_BIRTH` | **Last birth** | Distribution of age at last birth. |
| `DURATION_TABLE` | **Duration table** | Durations table (since previous event). |
| `PARITY_AGE_TABLE` | **Parity by age** | Parity distribution by age. |
| `REPARTNERING_STATE_TABLE` | **Repartnering state** | Repartnering states. |
| `COHORT_TFR` | **Cohort TFR** | Completed (cohort) total fertility. |
| `AGE_CHILDBEARING` | **Age at childbearing** | Mean age at childbearing. |
| `COHORT_FERTILITY_TABLE` | **Cohort fertility** | Cohort fertility table. |
| `PROP_CELIBACY` | **Proportion single** | Proportion never in union. |
| `NO_FECUNDATION` | **No fecundation** | Women who wanted but did not achieve a conception within set durations. |
| `DUMP_UNION_TABLE` | **Dump union table** | Raw dump of the union table. |
| `INUNION_STATE_TABLE` | **Union states** | Distribution of union states. |
| `FERTILITY_BY_UNION_DURATION` | **Fertility by union duration** | Fertility rates by union duration. |
| `FERTILITY_BY_UNION_STATUS` | **Fertility by union status** | Fertility rates by union status. |
| `PPRS_BY_UNION_STATUS` | **PPRs by union status** | Parity progression ratios by union status. |
| `PARITY_BY_AGE_AT_UNION` | **Parity by age at first union** | Parity by age at first union. |

### 6.2 Individual fertility microdata

| Option | Label | Meaning |
|---|---|---|
| `OUTPUT_INDIVIDUAL_FERTILITY_INFO` | **Individual results (microdata file)** | Write one record per simulated woman. |
| `OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED` | **Extended file** | Add the extended set of fields. |
| `OUTPUT_EXCLUDE_ABORTION` | **Exclude abortion** | Omit spontaneous abortions/stillbirths from the file. The birth columns then contain the live births only, in order, so `OUTPUT_MAXNUMBIRTHS` counts live births. Otherwise they contain every pregnancy, losses included (order 0). <!-- Claude 2026-11-16 KF-191 --> |
| `OUTPUT_AGGREGATE_FERTILITY` | **Aggregate results for fertility** | Also write aggregate fertility results. |
| `OUTPUT_FERT_SURVEY` | **Fertility survey** | Emit a synthetic "survey" extract; `FERT_SURVEY_MIN`/`FERT_SURVEY_MAX` set the **Age min/max**. Each woman of the individual fertility file gets an interview age drawn between the two, and her record contains only what an interview at that age would learn: the unions begun by then; the separations and deaths before it; the pregnancies ended by then, losses included; the live births in all and in each union counted on those; the age at permanent sterility only if reached; the fecundability of the ages not yet reached written as -1. The column `status50` then gives her union status at the interview. The interview ages have a random sequence of their own, so switching the survey on changes nothing else in the results. <!-- Claude 2026-11-16 KF-194 --> |

### 6.3 General output options

| Option | Label | Meaning |
|---|---|---|
| `OUTPUT_INDIVIDUAL_AGE_FLOAT` | **Ages in individual file show in float** | Write ages as decimals rather than integers. At present it applies to the ages at union and at the end of each union in the kinship file only; the other ages are always written with decimals, and so are shares and the numbers of the log and of verification.txt. <!-- Claude 2026-11-16 KF-217 --> |
| `FLOATING_POINT_PRECISION` | **Numbers: precision** | Floating-point precision in output. |
| `FLOATING_POINT_DIGITS` | **Numbers: digits** | Number of digits shown. |
| `OUTPUT_MAXNUMUNION` | **Output: max unions** | Maximum number of unions written per individual. |
| `OUTPUT_MAXNUMBIRTHS` | **Output: max births** | Maximum number of births written per individual. |
| `ZIP_INDIVIDUAL` | **Compress (ZIP) microdata files** | ZIP the (potentially large) microdata files. |
| `SAVE_LOG` | **Save output log at the end of simul.** | Automatically save the log when the run ends. |
| `WRITE_FOLDER` | **Write results in folder** | Write results into a dedicated sub-folder. |
| `WRITE_ADJUSTED_VALUES` | **Write adjusted values (fert. & sep.)** | Write the iteratively adjusted fertility and separation values: in the settings file of the run, or with a cohort file in `<root>_ALLCOHORTS.TXT` ([§8.8](#88-targets-iteration-and-adjusted-values)). <!-- Claude 2026-11-18 KF-232 --> |

### 6.4 Kinship outputs

| Option | Label | Produces |
|---|---|---|
| `OUTPUT_INDIVIDUAL_KINSHIP_INFO` | **Individual results (microdata file)** | One record per kin; `KINSHIP_INDIV_FORMAT` sets the **File format**: 0 the ego genealogy (CSV, the default), 1 DemoCare (with its link file), 2 GEDCOM. The three are described in [§14.9](#149-the-individual-kinship-file-and-its-three-formats). <!-- Claude 2026-11-15 KF-218 --> |
| `KIN_STATISTICS` | **Kin Statistics** | Summary statistics on kin. |
| `KIN_FATHERS_SONS` | **Ages Fathers and Sons** | Ages of fathers and sons. |
| `KIN_DISTRIBUTION` | **Kin Distribution** | Distribution of kin by type. |
| `KIN_RELATIVE_DISTRIBUTION` | **Kin Relative Distribution** | Relative distribution of kin. |
| `KIN_AGE_DISTRIBUTION` | **Kin Age Distribution** | Distribution of kin by age. |
| `NUM_KIN_AGE` | **Nb of kins by age of ego** | Number of kin by age of ego. |
| `UNION_TABLE` | **Union life table** | Union life table. |
| `KIN_TOTAL_NUMBERS` | **Total number of kins** | Totals across kin types. |
| `OUTPUT_AGGREGATE_KINSHIP` | **Aggregate results by age of Ego** | Aggregate kin results by age of ego. |
| `KinSelectionBtn` | **Select kin to simulate** | Choose which kin types to simulate (see [§9](#9-kin-taxonomy-reference)). |
| `optionalFieldsBtn` | **Select optional fields in output file** | Choose the optional per-kin fields (see [§6.4.1](#641-optional-per-kin-fields)). |

#### 6.4.1 Optional per-kin fields

![Select optional fields dialog](img/kin-output-fields.png)

The **Select optional fields** dialog toggles the columns written for each kin in
the kinship microdata file:

Year of birth (integer), Month of birth, Year of birth (float), Number of
children, Birth order, Age difference with ego, Age at death, Age at union(s), Age
at end of union(s), Cause of end of union(s), Age of mother at childbirth, Age of
father at childbirth, Educational status, Demographic-regime cohort, Mother union
index, Year of death float, and the eight inheritance fields: number heirs, ids heirs,
share heirs, kinType heirs, number decedents, ids decedents, share decedents, kinType
decedents.

<!-- >>> Claude 2026-11-18 start KF-235 -->
**The inheritance fields** are written on ego's row only; on the rows of the other kin the
cells stay empty. **number heirs** (column `nHeirs`) is the number of heirs of ego, **ids
heirs** (`idHeirs`) their identifiers, **share heirs** the share of ego's estate that each of
them receives, and **kinType heirs** (`typeKin heirs`) their kin type with respect to ego. The
three lists are separated by semicolons and come in the same order. **number decedents**
(`nDecedents`), **ids decedents** (`idDecedents`), **share decedents** (`share inheritances`)
and **kinType decedents** (`typeKin decedents`) do the same for the relatives from whom ego
inherits; each share is the share of that relative's estate that ego receives. The heirs
fields need **Find ego's heirs** and the decedents fields **Find ego's decedents**
([§6.5](#65-inheritance)). Before November 2026 the field **Heirs** wrote the identifiers of
the heirs, and the fields were written on the row of every kin.
<!-- <<< Claude 2026-11-18 end -->
<!-- >>> Claude 2026-11-23 start KF-258 -->
The identifiers are part of the fields each option needs: a run with **Find ego's heirs** or **Find
ego's decedents** is refused when **ids heirs** or **ids decedents** is not selected. Their columns were
called `id heirs` and `id decedents` until 23 November 2026, and these two fields were not added
with the others, so the files of that time say how many heirs and decedents ego has, and their
kin types and shares, but not who they are.
<!-- <<< Claude 2026-11-23 end -->

### 6.5 Inheritance

![Outputs window: Inheritance group](img/outputs-inheritance.png)

| Option | Label | Meaning |
|---|---|---|
| `INHERITANCE` | **Inheritance** | Run the inheritance module. At least one of the two options below must be on. <!-- Claude 2026-11-18 KF-235, was Find heirs and decedents --> |
| `FIND_HEIRS` | **Find ego's heirs** | Find who inherits from ego, and in what share (on by default). <!-- Claude 2026-11-18 KF-235, replaces the button Select possible heirs set --> |
| `FIND_DECEDENTS` | **Find ego's decedents** | Find from which relatives ego inherits, and in what share (off by default, since it needs every biological kin type). <!-- Claude 2026-11-19 KF-238, was on by default; 2026-11-18 KF-235, replaces the button Select possible decedents set --> |
| `PARTNER_DECEDENT` | **Egos' partner can be decedent** | Ego's partner is one of the relatives ego can inherit from, so the partner's ancestors are simulated. Active only with **Find ego's decedents**; ticking that box ticks this one, unticking it unticks this one. In a settings file, it is on when `FIND_DECEDENTS=ON` and the file does not give it, and it is ignored without `FIND_DECEDENTS`. <!-- Claude 2026-11-19 KF-238, was: Allow ego's partner to be a decedent. --> |
| `COUNTRY_INHERITANCE_RULES` | **Inheritance rules** | 0 Spain, the common civil code (the default), or 1 Catalonia. The rules decide the order of the heirs and the place of the partner ([§8.7](#87-inheritance)). The two options **Partner first heir** and **Partner full heir** were removed. <!-- Claude 2026-11-18 KF-233, was 0 Spain and 1 Other, which computed nothing --> |
| `NON_BIO_KIN` | **Include non bio kin** | Include non-biological kin. |
| `ALL_EGO_PARTNERS_GENEALOGY` | **Simulate egos' partner genealogy** | Also build the genealogy of ego's partner(s). |

<!-- >>> Claude 2026-11-18 start KF-235 -->
*`[TODO: capture the Inheritance group again: the two buttons of the heirs and decedents sets are now the check boxes Find ego's heirs and Find ego's decedents.]`*

**What a run with inheritance needs.** With **Inheritance** on, the run is refused at its
start, with a message that names what is missing, unless:

- the individual kinship file is written (**Individual results**,
  `OUTPUT_INDIVIDUAL_KINSHIP_INFO`) in the ego genealogy format (`KINSHIP_INDIV_FORMAT=0`),
  since the results go there;
- with **Find ego's heirs**, the kin set includes the 16 kin types that can inherit from ego
  (partner, child, grandchild, great-grandchild, father, mother, sibling, niece-nephew,
  grand-niece-nephew, grandfather, grandmother, aunt-uncle, first cousin, great-grandfather,
  great-grandmother, grand-aunt-uncle), and the fields number heirs, share heirs and kinType
  heirs are selected ([§6.4.1](#641-optional-per-kin-fields));
- with **Find ego's decedents**, the kin set includes every kin type of [§9](#9-kin-taxonomy-reference)
  apart from non-biological kin, and the fields number decedents, share decedents and kinType
  decedents are selected. The set is larger because ego inherits from a relative only if
  nobody closer to that relative is alive, and the kin of the relative who come before ego
  must be simulated to know it.

<!-- >>> Claude 2026-11-19 start KF-238 -->
**The window checks as you tick.** When **Inheritance**, **Find ego's heirs** or **Find ego's
decedents** is ticked, the Outputs window lists what the options ticked need and the settings
do not give yet: the kin types, the fields and the individual file. Three answers are offered:
**Add them now** adds them to the kin set and to the fields (and turns on the individual
kinship file in the ego genealogy format); **Choose them myself** opens the kin and fields
dialogs, then says what is still missing; **Later** leaves the settings as they are. The run
makes the same check at its start.
<!-- <<< Claude 2026-11-19 end -->

A field of the heirs, or of the decedents, selected while the matching option is off stays
empty, and the log says so. The settings keys `HEIRS_KINTYPES` and `DECEDENTS_KINTYPES`, which
chose the possible heirs and decedents until November 2026 through two dialogs, are read and
ignored with a note.
<!-- <<< Claude 2026-11-18 end -->

### 6.6 Multithreading

| Option | Label | Meaning |
|---|---|---|
| `MULTITHREADING` | **MULTITHREADING** | Master switch for parallel execution. |
| `MULTITHREADING_INIT` | **Init DemReg** | Parallelise demographic-regime initialisation. |
| `MULTITHREADING_INITMOTHERHOOD` | **Init Motherhood** | Parallelise the motherhood initialisation. |
| `MULTITHREADING_SIMKIN` | **Simulate kinship** | Parallelise kinship simulation. |
| `MAX_THREADS` | **Max number of threads** | Upper bound on worker threads. |
| `FORCE_NUM_THREADS` | **Force max number of threads** | Always use the maximum rather than auto-detecting. |
| `TALKATIVE` | **More feedback in multithreading** | Verbose progress messages while threaded. |

<!-- >>> Claude 2026-11-15 start KF-218 -->
> **Reproducibility note.** **Same Random Sequence**
> ([§4.12](#412-model-options-and-other-options)) gives identical results from one run to the
> next only when no part of the run draws random numbers from several threads. With
> multithreading on, the option is ignored and the log says so in a warning: each worker thread
> has its own generator, the seeds of the workers start from a base drawn at random at each run,
> and the order in which the threads take their work is not fixed. A threaded run is therefore not
> reproducible, with any number of threads; its results differ from those of a serial run by
> sampling variation only. For a reproducible run, set `MULTITHREADING=OFF`.
<!-- <<< Claude 2026-11-15 end -->

---

## 7. Graphs

The **Graphs** window (opened from the main window) plots inputs and outputs using
TAChart. It is organised into tabs:

![The Graphs window](img/graphs-window.png)

*The Graphs window and its tabs.*

| Tab | Shows |
|---|---|
| **Child / Groom** | What the pre-simulation built for the kinship reconstruction to draw on, and whether it was enough (see below). |
| **Inputs** | The input schedules currently in effect. |
| **Inputs (variation)** | How inputs vary across the simulated range/cohorts. |
| **Outputs: fertility** | Fertility results from the completed run(s). |
| **Outputs: kinship** | Kinship results from the completed run(s). |

Graphs reflect the runs accumulated since the last **Reset run count**. The fertility charts draw the first 40 runs and the kinship charts the last 4; the status line of each tab says so when there are more. <!-- Claude 2026-11-16 KF-216 -->
*`[TODO: detail exactly which series each tab draws, for the four tabs other than
Child / Groom.]`*

### 7.1 The Child / Groom tab

A relative is not simulated out of nothing: the kinship reconstruction asks the
pre-simulation for one. Two indexes answer. A child, or an ascendant of a child,
asks the **birth index** for a woman who gave birth in the child's own year. A man
asks the **bride index** for a woman who entered a union with a man of his cohort,
at his age at union. This tab describes those two indexes and what was asked of
them.

**Unions produced, by groom cohort.** The number of unions the simulation produced
for each birth cohort of grooms, with the bounds of the index drawn as two vertical
lines. A curve that stays well inside them is the sign to look for. The title says
how many unions, if any, fell outside the index and could not be held at all.

**The pool of mothers, as a map** and **the pool of brides, as a map.** The same two
indexes seen cell by cell, a cell being one cohort by one year of age: the age of
the mother at that birth, or the man's age at union. Three colours, chosen so that
nothing is hidden under anything else:

| Colour | Meaning |
|---|---|
| Blue | The index has candidates in this cell and no search ever used them. This is the part of the pool the run paid for and did not need. |
| Green | The index has candidates here and searches drew from them. The shade says how often. |
| Red | A search asked for this cell and found it empty, so the bride had to be taken from a neighbouring age at union. |

The shade within each colour is on a logarithmic scale, so a cell holding one
candidate is still visible beside one holding ten thousand. The mother map has no
red: the birth index is keyed by the year of the birth alone, so a search that
finds nothing moves to a neighbouring cohort rather than to another cell of the
same column, and that move is counted by cohort instead.

**Three further entries** report, by cohort and by generation, the share of searches
that had to be answered from a cell other than the one asked for.

<!-- >>> Claude 2026-11-19 start KF-237 -->
**Grooms born outside the cohorts with brides.** In a run with regimes by cohort, the women
of the pool are born from two generations before the first ego cohort to the last ego cohort
plus the highest age at union of women. That covers the ancestors, but some relatives of the
latest egos are born later: the grand-nephews and grand-nieces of an ego born in 1988, for
instance, can be born around 2070, and they need a partner to have children. At the end of the
pre-simulation the log names the cohorts of grooms that have brides (each has at least a
quarter of the brides of the median cohort, and at least 100). A man born outside them takes his
bride from one of the three nearest of these cohorts, drawn at random. Her date of birth is
computed from his and from the two ages at union, as for any bride, so only her fertility
history comes from another cohort. At the extremes of the range the regimes are a projection or
a retroprojection that changes little from one cohort to the next, so the approximation is a
small one. The log says at the end how many grooms were concerned, and the bride searches are
reported by generation with the mean distance in years. Until November 2026 the run stopped with
the message *no bride for groom cohort* (KF-237).
<!-- <<< Claude 2026-11-19 end -->

> **Only the first entry appears in a released build.** The maps and the three search
> reports describe the machinery rather than the population, so they are offered only
> when the program runs from the Lazarus IDE.

---

## 8. The demographic model (methods)

> This chapter explains *how* KinFert generates its results. It is reconstructed
> from the source and is the part most in need of the author's review; passages
> that infer intent are flagged.

### 8.1 Time, ages and the lunar-month clock

KinFert advances in **lunar months**, 12 per year (`kNbLunarMonths = 12`).
Reproductive events (conception, pregnancy, amenorrhea, intervals) are counted in
lunar months and converted to years for reporting. The age bounds built into the
program are:

| Quantity | Constant | Range |
|---|---|---|
| Life span | `kMinAgeLife … kMaxAgeLife` | 0 – 130 |
| Reproductive ages | `kMinAgeFert … kMaxAgeFert` | 10 – 59 |
| Ages at union | `kMinAgeUnion … kMaxAgeUnion` | 10 – 79 |

(See [Appendix B](#appendix-b-key-constants) for the full list.)

### 8.2 Fertility

A woman's reproductive life is simulated month by month inside her union history.
The core of each interval is a **conception → pregnancy → birth → postpartum
amenorrhea → return to susceptibility** cycle, recorded per child in the
`InfoChildType` structure (month of fecundation, month pregnancy ends, month of
the next ovulation, birth order, ages of mother and father, and, for a
spontaneous abortion or stillbirth, a non-positive age at death).

The biological and behavioural ingredients are:

- **Fecundability**: the monthly conception probability. It can be homogeneous
  across women, vary by drawing a relative level from a Gaussian/Beta law, or be
  reshuffled each interval (the choices in [§5.1](#51-fecundability)). Each woman
  carries an age schedule of fecundability and a relative level
  (`FecundLifeType.levelFecundabilityAge`, `.relativeFecundabilityLevel`).
- **Sterility**: a per-woman age of permanent sterility
  (`FecundLifeType.ageSterile`) drawn from the selected age schedule
  (Leridon 2008, KinFert's own, optionally zero before 25, optionally held
  constant after 25, see [§5.2](#52-sterility)).
- **Postpartum amenorrhea**: the non-susceptible interval after a birth, from the
  **Lesthaeghe–Page** model with parameters α (`AMENO_ALPHA`) and β
  (`AMENO_BETA`), or a single fixed duration.
- **Contraception**: couples may use contraception **before** the first union,
  **after** the first union before the first wanted birth, to **space** births,
  and to **stop** childbearing. Spacing lengthens intervals (with a waiting time);
  stopping ends childbearing once desired family size is reached (the `stopping`
  flag in `FecundLifeType`).

The *a-priori* fertility of a union is built from the **parity progression
ratios** (`APRIORI_PPR`): the program computes an a-priori distribution of
completed family size from the PPRs and the associated **CTFR**. When **PPR values
as target** (`PPR_TARGET`) is set, the program *iterates* (over `NSTEP_…` steps)
on contraceptive parameters until the simulated PPRs reproduce the target; the
fitted values are stored as **adjusted values** (see
[§8.8](#88-targets-iteration-and-adjusted-values)).

*`[TODO: confirm the conception model (e.g. whether intra-uterine mortality and
the waiting-time-to-conception distribution are Erlang/Poisson; the option
"waitingTimeErlangPoisson" exists in the code), and the exact role of the
"spacing/stopping/waiting-time" value lists.]`*

#### 8.2.1 Fecundability and its heterogeneity

Fecundability follows Leridon (2004): an age schedule, the same for all women, multiplied for
each woman by a **relative level** drawn once, when her reproductive life starts. From the age at
which her fecundability begins to fall (12.5 years before her age at permanent sterility, with an
adjustment when that age is below 33) it decreases linearly, and it is zero from the age of
sterility on.

Because the relative level multiplies the whole schedule, the spread between women is the same at
every age when measured relative to the mean: the coefficient of variation of fecundability does
not change with age. This is true by construction, not a result of the simulation.

The relative level is drawn from one of two laws:

- a **beta** law, the default since 9 September 2026, with parameters 2.599 and 8.700, whose mean
  and standard deviation are exactly those of Leridon, 0.23 and 0.12. Fecundability is a
  probability, and the beta law stays within 0 and 1;
- a **normal** law of mean 0.23 and standard deviation 0.12 (`NORMAL_HETEROGENEITY_FECUNDABILITY`
  on), as Leridon writes it. The program draws from a grid that starts at 0, so the part of the
  normal law below 0 is folded back into the rest. The law actually drawn has mean **0.2381** and
  standard deviation **0.1118**, not 0.23 and 0.12. Runs made before 9 September 2026 used this law.

`HOMOGENEOUS_FECUNDABILITY` gives every woman the mean level. `RESHUFFLED_FECUNDABILITY` draws a
new relative level at every cycle instead of once per woman, so the heterogeneity lies within
women rather than between them; the age schedule of each woman, including the decrease before
sterility, is kept.

#### 8.2.2 Infant death and the birth interval

After a live birth the woman is not susceptible during the pregnancy and the postpartum
amenorrhea that follows it, whose length is drawn from the Lesthaeghe and Page schedule. If the
child dies before the amenorrhea would have ended, breastfeeding stops and the amenorrhea ends
one month after the death. The non-susceptible period, counted from conception, is therefore the
shorter of

- the gestation plus the amenorrhea drawn, and
- the gestation plus the age of the child at death, in months, plus one month.

With multiple births the child who dies last is the one that counts. Until August 2026 the age at
death was compared with a period that starts at conception, so a child who died at one month
returned the mother to susceptibility before that child was born; this is corrected.

### 8.3 Nuptiality

Unions are governed by `NuptialitySettings` and `separationSettings`:

- **Entry into first union**: driven by the **mean age at union**, its **standard
  deviation**, and the **proportion ever in union**, separately for women and men.
  Setting **Same age at union for all** (`FIXED_AGE_UNION`) collapses the age
  distribution to a single year of age: the whole part of the mean age, with the exact age spread
  over that year like every other age at union. <!-- Claude 2026-11-16 KF-189 --> The ages at
  union run from 10 to 74 for women and from 14 to 79 for men, and the last age of each schedule
  counts like the others, so the proportion ever in union is the one asked for.
  <!-- Claude 2026-11-16 KF-189: the last age was left out, which lost part of that proportion --> A cross-tabulation
  (`union_women_men` / `union_men_women`) matches the ages of brides and grooms.
<!-- >>> Claude 2026-11-17 start KF-076 KF-077 KF-224 -->
- **The schedule of ages at first union** has the form of Coale and McNeil written with
  the mean and the standard deviation as parameters (Rodriguez and Trussell 1980). When
  `STD_DEV_AGE_UNION` is −1, the default, the standard deviation is computed from the
  mean as √(43.34 (mean − 13.64) / 11.36). This rule gives 6.583 years at a mean of 25
  and 5.43 at a mean of 21.36. It is not the standard deviation of the Coale and McNeil
  standard moved to start at age 10, which is 6.583 at a mean of 21.36: the rule puts
  the standard shape at a mean of 25 years and lets the standard deviation grow with the
  square root of the distance to 13.64, more slowly than the model does at a fixed
  starting age. The schedule built from it has the standard deviation asked for (5.435
  for 5.43).
- **Means above about 31 years.** The schedule is cut at the last age at union (74 for
  women, 79 for men) and rescaled, which lowers its mean and its standard deviation. For
  women the standard deviation falls more than 2 per cent short from a mean of about 31
  years (8.35 for 8.59 at 33) and the mean falls short by 0.26 years at 38. The check
  `ageUnionSchedule` reports it.
- **In the FERTILITY model** the women are not drawn an age at union: the `NWOMEN`
  women are allotted to the whole ages from 10 to 59 in proportion to the schedule, and
  each enters her union at a moment drawn within that year. Until November 2026 each age
  received its share rounded on its own, which dropped every age worth less than half a
  woman and cut both tails of the schedule: with 1,000 women and a mean of 21.36 years
  the standard deviation of the ages simulated was 5.29 for a schedule of 5.41, with 200
  women 4.99. The cumulative schedule is now rounded, so each age is within one woman of
  its share and the tails are kept (KF-224). The women whose first union would come after
  59 are counted with the women never in union, which changes nothing in their fertility;
  the log gives their share (1 per cent at a mean of 33).
- **The checks made at the end of every run** (log and `verification.txt`):
  - `ageUnionSchedule`: each schedule against the mean (within 0.1 year, 0.5 with a fixed
    age at union), the standard deviation (within 2 per cent) and the proportion ever in
    union asked for;
  - `ageUnionRealised`: the ages at first union drawn in the network against the schedule
    they were drawn from, within four standard errors; in the FERTILITY model, the ages
    allotted against the part of the schedule up to 59;
  - `everInUnion`: the proportion ever in union drawn, or allotted, against the schedule;
  - `endUnionOldestAge`: the share of unions ending in the last year of the survival
    tables (130), which must stay below 0.1 per cent. Everybody still alive at that age
    dies in that year, and the model life tables leave at most about 5 in a hundred
    thousand alive, so a larger share means the ends of union pile up against the limit
    of the tables, for instance with a survival table read from a settings file.
<!-- <<< Claude 2026-11-17 end -->
- **Separation**: a monthly separation risk built from a median and shape
  parameter (`separation_median`, `separation_shape`) and an overall frequency
  (`freqSeparation`); second and later unions carry a **relative risk**
  (`SECOND_SEPARATION_REL_RISK`), and the risk also depends on the number of
  children and the union duration.
<!-- >>> Claude 2026-11-17 start KF-223 -->
- **Separation and children.** Each month of a union, the risk of the schedule
  is multiplied by a relative risk that depends on the woman's **living children**:
  their number, in two levels (one child, or two or more), and the age of the
  **youngest living child**, in months.
  - Every living child of the woman counts, whatever the union it was born in, so a
    woman who enters a new union with young children keeps their effect.
  - A child who has died no longer counts, and neither does a pregnancy that ended
    in a loss.
  - A pregnancy in progress counts as a child, at a negative age, from its
    conception (about −9 months) to its end. This is why the table starts before
    the birth.
  - The relative risk is interpolated linearly between these points:

    | Age of the youngest living child (months) | −10 | −6 | 3 | 12 | 24 | 48 | 72 | 105 | later |
    |---|---|---|---|---|---|---|---|---|---|
    | One living child | 1.0 | 0.15 | 0.05 | 0.40 | 0.60 | 1.0 | 1.0 | 1.0 | 1.0 |
    | Two or more | 0.5 | 0.075 | 0.025 | 0.20 | 0.40 | 0.65 | 0.80 | 0.85 | 1.0 at the end of the table |

  - With **Homogeneous separation** (`HOMOGENEOUS_SEPARATION`) the children have no
    effect, and the risk is the schedule alone.
  - Until November 2026 the age of the youngest child was taken from the woman's
    last pregnancy only: after a loss, or the death of her last child, it was taken
    as 0 (the value of a newborn, a relative risk of about 0.08) while older children
    were alive. Only the children of the current union counted.
<!-- <<< Claude 2026-11-17 end -->
- **Repartnering**: after **separation** and after **widowhood**, with
  sex-specific frequencies and a duration profile (`prop_repartnering*`). The code
  notes a log-logistic form. *`[TODO: confirm the repartnering hazard shape and the
  remark in the code that risk depends on age rather than time since
  separation/widowhood.]`*

When **Separation freq. as target** (`SEP_TARGET`) is set, the separation
frequency is fitted by iteration and the result stored as `SEPARATION_ADJUSTED`.

### 8.4 Mortality

Mortality is applied through survival schedules (`mortalitySettings.survival_men`,
`.survival_women`) derived from the life expectancies **e₀ women** and **e₀ men**.
Adult survival over the union ages is held separately for efficiency.

<!-- >>> Claude 2026-11-11 start -->

**The model life tables.** The schedules come from the **General** family of the United
Nations model life tables, as published with *World Population Prospects: The 2012
Revision*. They are stored in `Mortality.pas` for each sex, as survivors at ages 0, 1 and 5,
then every five years up to 130, for life expectancies at birth from 20 to 100 years; the
program extends them with rows of its own up to 112 years. They are not the Coale and Demeny
West tables, which an earlier version of the help texts named.

**From e₀ to a schedule.** A life expectancy between two tabulated levels is interpolated
linearly between the two neighbouring tables, age by age. Survivors at the ages between the
tabulated ones are then interpolated linearly, so deaths are spread evenly within each
five-year interval, and within the interval from age 1 to 5. A value outside 20 to 112 years
is refused in a cohort file; the routine that builds the schedule also brings such a value to
the nearest end of the range and records the check `e0OutOfRange`.

**The age at death.** The year of death is drawn from the schedule, and the age within that
year uniformly, except in the first year of life. There, deaths concentrate in the first days,
and the mean age at death of infants follows the Coale and Demeny values given by Andreev and
Kingkade (2015), with a floor of half a day. A person still alive at 130 dies within the
following year. For a person known to be alive at an exact age that is not a whole number, as
at the start of a union, the draw is conditioned on survival to that exact age.

**What e₀ chooses.** A value of e₀ selects one age profile of mortality. Two populations with
the same e₀ can have quite different infant mortality and survival to old age, and so a
different number of living kin at a given age. For example, at the e₀ of men in the United
States in 2022 (74.7 years), the General table gives about 21 infant deaths per thousand
births, against about 6 in the period life table of the Social Security Administration.

<!-- <<< Claude 2026-11-11 end -->

### 8.5 Education

Each individual receives an **education status**, one of three levels written as a
single letter: **B** for the lowest, **M** for the middle, **A** for the highest.
The letters are the initials of the Spanish words and the mapping is in `eduLevel`
in `EducationalLevel.pas`. The same three letters are used by every mode, so the
status column of an output file means the same thing whichever mode produced it.

**Two questions, asked separately.** The mode is a choice on two axes, and reading it
as one list of four is what makes it hard to remember.

The first question is *where the level comes from*: from the three levels with equal
chances, which needs no input at all, or from the distribution observed for that
person's own birth cohort and sex, which has to be supplied in the cohort file.

The second is *whether the family counts*: either every person is drawn on their own,
so that no two members of a family are related in any way, or a person's level is
drawn in the light of the levels already in the family, so that children resemble
their parents and partners resemble each other.

The four combinations are the four modes:

| | the family does not count | the family counts |
|---|---|---|
| **equal chances** | 1, *Stochastic* | 4, *Stochastic, with family* |
| **observed levels** | 2, *Observed by cohort* | 3, *Observed, with family* |

and 0, *None*, assigns nothing at all. The numbers are what a configuration file
carries, and the order of the list on screen follows them.

| Value | On screen | What it does | What it needs |
|---|---|---|---|
| 0 | **None** | No status is assigned. Every person carries an empty status, and the status column of an individual file is empty. | nothing |
| 1 | **Stochastic** | One of the three levels with probability one third each, drawn independently for every person. | nothing |
| 2 | **Observed by cohort** | The level is drawn from the distribution observed for that person's own birth cohort and sex, independently for every person. | the `EDU_<level>_<sex>` distributions, by cohort, in the cohort file |
| 3 | **Observed, with family** | The same observed distributions, with the family taken into account. A person whose parents are both in the network is drawn from the distribution of children of parents with those two levels; a partner is drawn from the distribution of partners of a person of that level; a person at the top of a line of descent, whose parents the network does not carry, falls back to mode 2. | the `EDU_`, `EDUPARTNER_` and parent-to-child distributions, by cohort, in the cohort file |
| 4 | **Stochastic, with family** | With probability one half a person takes a level already in the family, and otherwise one of the three levels with equal chances. The level taken is the partner's for a partner, and the level of one of the two parents, chosen at random, for a person whose parents are both in the network. | nothing |

Modes 2 and 3 were called *Individual* and *Intrafamily* on screen before 1 October
2026. The values in a configuration file have not changed.

**What mode 4 does and does not claim.** Its marginal distribution is exactly one
third at each level, in every generation and whatever the correlation, since copying
a level that is uniform and drawing one with equal chances both give a uniform level.
It therefore adds association inside families and changes nothing else, and any
departure from a third in the totals of a run is sampling noise. With the correlation
at one half, a child carries the level of one of its parents two times in three,
against one time in three when the draws are independent. The correlation between
partners is weaker than the one between parent and child, because a person's parents
are always given a level before the person while a partner is not: when the partner
is reached first there is nothing to copy and the level is drawn with equal chances.
The strength of the association is the constant `kEduFamilyCorrelation` in
`Declarations.pas`, one half, and it is a constant rather than a parameter because
the mode exists to give a file a plausible family structure rather than to reproduce
a measured association.

#### 8.5.1 Where the observed distributions come from

Modes 2 and 3 read 51 probabilities, in three families, all of them columns of the
**cohort file** ([§10.2](#102-cohort--demographic-regime-data-file)) and therefore
specific to each cohort:

| Columns | How many | What one value is | Read by |
|---|---|---|---|
| `EDU_<level>_<sex>` | 6 | the probability that a person of that sex has that level | modes 2 and 3 |
| `EDUPARTNER_<level>_<sex>_<level>` | 18 | given a person of that sex and that first level, the probability that the partner has that second level | mode 3 |
| `EDUPARTNERCHILDREN_<level>_<level>_<level>` | 27 | given a mother of the first level and a father of the second, the probability that a child has the third | mode 3 |

`<level>` is `LOW`, `MEDIUM` or `HIGH`, in the column name, for the three levels
written `B`, `M` and `A` in the output. `<sex>` is `man` or `woman`. Case does not
matter when the file is read. Every group of three that answers one question has to
sum to one: the three levels of one sex, the three levels of a partner given one
level and sex, and the three levels of a child given the two parental levels. That is
checked for every cohort at the start of a run, and a group that does not sum to one
within a small tolerance is reported as a failed check.

**Every one of the 51 has a value built into the program.** They are a plausible set,
written when the module was made, and they are what modes 2 and 3 use for any value
the cohort file does not supply. This matters more than it first appears: there is no
missing value to trip over, so a run with mode 2 or 3 and a cohort file with no `EDU_`
column produces an output that looks exactly like a run following observed data, and
is not one.

The program therefore checks, at the start of every run in mode 2 or 3, whether the
file supplied each family, and says so:

- **none of a family's columns.** A warning that lights the error indicator and is
  kept in `verification.txt`: the run does not follow observed data, and the message
  names the columns to add.
- **some of a family's columns but not all.** The same kind of warning, and worth
  more attention rather than less: the distribution then mixes two sources and the
  groups no longer sum to one. Supply a whole family or none of it.
- **all of them.** One quiet line saying the distributions are read from the cohort
  file, as the mode asks.

Modes 1 and 4 read none of these columns and need no cohort file at all. Mode 0
assigns nothing.

Status is assigned once the kin network is complete, by `giveEdStatus`, which gives
the parents of a person a status before the person, so that the intrafamily mode
always has the two parental levels in hand.

> **DemoCare files.** The `status` column of a DemoCare individual file is this
> educational level. A run that writes one with `EDUCATION` set to **None** would
> leave the column empty in every row, so the program sets the mode to **Stochastic**
> in that case and says so in the log. A mode you have chosen yourself is never
> overridden.

### 8.6 The kinship algorithm

To give an **ego** a complete kin network, KinFert combines forward and backward
simulation:

1. **Backward (ancestors).** Ego is generated by a **possible mother** drawn from
   a pool of women (`NUMBER_WOMEN`); that mother is in turn generated by a
   **possible grandmother**. The program reconstructs ancestors **upward for two
   generations** (parents and grandparents), as described in the header of
   `Kinship.pas`. Several variants of this backward step exist,
   `gBACKFOR_mode`, `gCAMSIM_1987`, `gCAMSIM_1993` (and an *unbounded* 1993
   variant), reflecting the **BACKFOR** and **CAMSIM** lineages of kinship
   microsimulation.
2. **Forward (descendants).** Each woman's reproductive life (§8.2) produces her
   children; iterating the fertility process over generations yields grandchildren
   and great-grandchildren.
3. **Collaterals.** Siblings, aunts/uncles, cousins, nieces/nephews, etc. are
   obtained from shared ancestors (e.g. ego's grandmother's other descendants).

The result is, per ego, a genealogical tree of `RelativeType` nodes linked by
`father`/`mother` and sibling pointers, each tagged with a `KinTypes` value
(see [§9](#9-kin-taxonomy-reference)). Diagnostic **state arrays**
(`gStateChildren`, `gStateGrooms`) track the span of birth years and grooms' ages
actually accessed, so you can check that the configured year ranges are wide
enough (this is what the **Child/Groom** graph tab shows).

The algorithm that chooses a reference child's mother is selected by
`MOTHER_ALGORITHM`, whose default is KinFert's own; the four alternates exist so
that the five can be run on one configuration and compared. The five are listed in
[§14.6](#146-the-backward-algorithm-and-when-the-choice-matters).

**How the five differ.** All five give the reference child a mother with a complete union and
birth history, from which its siblings and its father follow. <!-- >>> Claude 2026-11-16 start KF-196 -->
When the pool has no mother for the year of the reference child (a distant ancestor born before
the first cohort of the pool, or, with a cohort file, a year with no birth), the family is taken
from the nearest year that has one and moved, siblings included. A sibling who was alive at 4 in
the pool then has the age at death drawn again from the life table of the year moved to, given
survival to 4; deaths before 4 are kept, because they shortened the mother's next birth interval.
In a stable population every year has the same mortality and nothing is drawn again.
<!-- <<< Claude 2026-11-16 end --> They differ in how that mother is
chosen, and so in the fertility of the mothers they select:

- **KINFERT** draws one birth among all the births of the pool in the reference year. A woman
  with several births in that year, or with many births in all, is drawn more often, exactly as a
  child is more likely to have such a mother. Nothing is rejected.
- **BACKFOR** (Le Bras, 1982) draws the mother's age at childbearing from the births of the pool,
  then her age at first union below it, then simulates her fertility forward, with the husband's
  age drawn again at every trial, until a woman has a birth at that age. Her own mortality is not
  simulated during the search, as in Le Bras; her age at death is drawn afterwards, conditional on
  her having lived through the events of her history. Because the age at union is drawn
  independently of having had a child at that age, it is too low, and the mothers it selects are
  more fertile than they should be.
- **BACKFOR_MIXED** is not a published algorithm: the first two steps of BACKFOR, then the
  mother taken from the pool among the women who had a birth that year in a union begun at the
  age drawn. Compared with KINFERT it isolates the effect of drawing the age at union apart.
- **CAMSIM_1987** (Smith, 1987) simulates complete life histories of women, death included,
  until one has at least one child, and takes one of her children at random. A mother is chosen
  for having children, not in proportion to their number, so the mothers it selects are less
  fertile than they should be. Her history is simulated with the rates of her child's cohort,
  since the age at childbearing is not known beforehand.
- **CAMSIM_1993** (Laslett, 1988; Smith and Oeppen, 1993) draws, from one birth of the pool in the
  reference year, the completed parity of the mother, the birth order of the child and the age of
  the mother at that birth, then simulates complete life histories until a woman has that parity
  and her birth of that order at that age. Smith and Oeppen describe the same target reached by
  rejection: a woman accepted with a probability proportionate to her number of births, one of
  her births drawn with equal probability, then accepted according to the age of the mother.
  With `CAMSIM_1993_ANY_AGE_UNION` off, the age at union is drawn below the age at childbearing,
  as in BACKFOR, which brings back BACKFOR's bias.

The criterion of the annex (the fertility of ego's mothers, seen from ego, equals the fertility
of female egos plus its variance divided by its mean) measures these differences; the comparison
is the subject of KF-081 in the working checklist.

### 8.7 Inheritance

<!-- >>> Claude 2026-11-18 start KF-235 -->
<!-- When **Find heirs and decedents** (`INHERITANCE`) is on, KinFert resolves, for each
ego, who inherits from whom and in what share, restricted to the chosen **heirs
set** and **decedents set** ([§6.5](#65-inheritance)) and according to the selected
**country rules**. -->
When **Inheritance** (`INHERITANCE`) is on, KinFert finds, for each ego, who inherits from ego
(**Find ego's heirs**) and from which relatives ego inherits (**Find ego's decedents**), with the
shares, according to the selected **country rules** ([§6.5](#65-inheritance)).
<!-- <<< Claude 2026-11-18 end -->

<!-- >>> Claude 2026-11-18 start KF-233, KF-003, KF-004: the rules for Spain and Catalonia; PARTNER_FIRST_HEIR and PARTNER_FULL_HEIR removed; the first algorithm runs only with DEBUG -->
**Two rule sets.** `COUNTRY_INHERITANCE_RULES` chooses between the common civil code of Spain
(0, the default) and the civil code of Catalonia (1). The estate of a decedent goes to the first
group, in the order of the chosen rules, that has an heir alive at the death:

| | Spain | Catalonia |
|---|---|---|
| 1 | descendants | descendants |
| 2 | ascendants | partner |
| 3 | partner | ascendants |
| 4 | siblings and nephews | siblings and nephews |
| 5 | other collateral kin up to the fourth degree | the same |
| 6 | nobody: the Crown | nobody: the Generalitat |

The groups:

- **Descendants, by lineage.** The children share equally. The share of a child who died
  before the decedent goes to that child's own children, who divide it equally, and the same
  again one generation further, down to the great-grandchildren, where the simulated tree
  stops. What a line receives does not depend on how many people are in it, and a line with
  nobody alive receives nothing.
- **Ascendants, by degree.** The parents share equally, and one surviving parent takes
  everything. Otherwise the nearest degree takes everything, halved between the father's side
  and the mother's side and divided equally within a side; a side with no heir of that degree
  leaves its half to the other side.
- **Partner.** The partner of the last union, if that union ended with the decedent's death,
  takes the whole estate.
- **Siblings and nephews.** The siblings share, and the children of a dead sibling divide that
  sibling's share; when no sibling is alive, all the nephews and nieces share equally. In Spain
  a half-sibling takes half of what a full sibling takes; in Catalonia, the same share as a full
  sibling. <!-- Claude 2026-11-18 KF-233, was: in Catalonia the same --> In Catalonia,
  when the nephews of two or more dead siblings inherit together with a living sibling, the shares
  of their parents are put together and divided equally among all of them.
- **Other collateral kin.** Aunts and uncles (degree 3) exclude everyone of degree 4; then the
  first cousins, the grand-nephews and grand-nieces and the grand-aunts and grand-uncles
  (degree 4) share equally. A grand-nephew does not stand in for a dead nephew: he inherits only
  in this group.

<!-- >>> Claude 2026-11-18 start KF-004 -->
**Who counts as alive at the death.** An heir must be alive at the death, or conceived before it
and born alive: a child born within nine months after the death of a parent inherits from that
parent, as articles 29 and 30 of the civil code provide (KF-004). Until November 2026 such a child
was not an heir, and its share went to the other heirs.
<!-- <<< Claude 2026-11-18 end -->

The two parameters **Partner first heir** (`PARTNER_FIRST_HEIR`) and **Partner full heir**
(`PARTNER_FULL_HEIR`), which put the partner before the descendants, were removed in November
2026: no rule set does that. A settings file that still gives them runs, and the log says they
are ignored. The value 1 of `COUNTRY_INHERITANCE_RULES`, which was Other and computed nothing,
is now Catalonia.

**What is not modelled.**

- Usufruct. The shares are shares of the property, which is bare property where a surviving
  partner would have the usufruct: a third in Spain, the whole estate in Catalonia, when there
  are descendants.
- The legítima of the parents in Catalonia. When the partner inherits, the parents keep a
  claim to a quarter of the estate's value; the partner takes everything in the model (KF-234).
<!-- >>> Claude 2026-11-18 start KF-004 -->
<!-- - A posthumous child. A child born after the death of the decedent is not an heir. Whether
  it should be is an open question (KF-004).
- The difference between a marriage and a cohabiting union. Every union counts, which is
  right for Catalonia (stable partners have the rights of a spouse) and gives cohabiting
  partners in Spain an inheritance the common code does not give them. -->
- The difference between a marriage and a cohabiting union. **Every partner is taken to be
  married**: the partner of a union that ended with the decedent's death inherits under both
  rule sets. This is an assumption of the model. In Catalonia a stable partner has the rights of
  a spouse; in Spain the common code gives a cohabiting partner no inheritance, so a study that
  needs the difference cannot get it from the program.
<!-- <<< Claude 2026-11-18 end -->

<!-- >>> Claude 2026-11-18 start KF-235 -->
**The kin that must be simulated.** The heirs can only be found among the kin of the simulated
tree. A run with **Inheritance** on is therefore refused unless the kin set includes every kin
type the two options need ([§6.5](#65-inheritance)). With the default kin set, 5 kin types
needed to find ego's heirs and 13 needed to find ego's decedents are missing, among them
great-grandchildren, grand-nephews and grand-nieces, first cousins once removed, great-grandparents,
grand-aunts and grand-uncles, and second cousins. Before November 2026 the run only warned about
it, and an estate that should have gone to them went to a more distant group or to the Crown
(KF-227, KF-235).
<!-- <<< Claude 2026-11-18 end -->

<!-- >>> Claude 2026-11-18 start KF-236 -->
<!-- **Two algorithms.** Every result written comes from the second algorithm, which applies the
rules above. The first algorithm is an older, independent calculation kept as a cross-check: it
runs only with **Debug** (`DEBUG`) and the Spanish rules, and its answers go to extra columns of
the individual kinship file. For collateral kin beyond the nephews it follows a rule of branches
that is not the civil code, so the differences the check `inhHeirKinTypes` reports there are
expected (KF-003). -->
**Two algorithms.** Every result written comes from the second algorithm, which applies the
rules above. The first algorithm is an older, independent calculation kept as a cross-check: it
runs only with **Debug** (`DEBUG`) and the Spanish rules, and its answers go to extra columns of
the individual kinship file. It names the group that inherits (descendants, ascendants, partner,
siblings and nephews, aunts and uncles, or the collateral kin of degree four), and three checks
compare it with the second: `inhHeirsFoundByOneOnly` (both find heirs or both find none),
`inhHeirKinTypes` (the heirs of the second belong to the group the first names) and
`inhHeirNotConfirmed` (the heirs the first lists are heirs of the second). A fourth,
`inhHeirShares`, tests that the shares of every estate sum to 1. Until November 2026 the first
algorithm let grand-nephews and first cousins stand in for a dead nephew or aunt, and could not
reach the aunts and uncles of some relatives, which gave a few hundred disagreements per thousand
egos. It now follows the same order as the second (KF-236), and in a test with 1,000 egos and
every kin type, the two agreed on all 61,308 relatives compared and on the decedents of every
ego. The first still computes some shares its own way, and no check compares the shares of the
two.
<!-- <<< Claude 2026-11-18 end -->
<!-- <<< Claude 2026-11-18 end -->

### 8.8 Targets, iteration and adjusted values

Most entries of a demographic regime are *a priori* values: the simulation applies
them as they are given. Two of them can instead be read as **targets**, that is as
properties the finished cohort should reproduce. The program then searches for the
a priori value that produces the requested result, and the value it settles on is
called an **adjusted value**.

A search is needed because the quantity asked for and the quantity the model
consumes are not the same thing. A parity progression ratio describes a completed
reproductive life. What the model acts on, month by month, is contraceptive
behaviour. Between the two lie sterility, the waiting time to conception,
postpartum amenorrhea, union formation and dissolution, and mortality, each of
which keeps some women from a birth that the ratios alone would have given them. A
set of ratios used directly as behaviour therefore produces a cohort with fewer
children than the ratios describe, so the a priori behaviour has to be placed above
the target to compensate. The same argument applies to separation, since unions are
also ended by death.

| Target | Switch | What is compared | Adjusted value | Limit | Tolerance |
|---|---|---|---|---|---|
| Parity progression ratios | `PPR_TARGET` | each simulated ratio against the one asked for in `APRIORI_PPR`; from a parity reached by few women on, their mean ratio <!-- Claude 2026-11-17 KF-075 --> | `ADJUSTED_PPR` | 10 passes | twice the sampling error of each ratio, and at least 0.005 |
| Proportion separating | `SEP_TARGET` | the simulated proportion of first unions ending in separation, against `SEPARATION` | `SEPARATION_ADJUSTED` | 20 trials | 0.003 in absolute terms, or 1.5 per cent in relative terms |

> **The `NSTEP_` fields are not the iteration counts of these searches.** They set
> how many values a parameter takes when a run sweeps it across a range
> ([§13.5](#135-sweeping-parameters-over-a-range-of-steps)). Each search has its own
> fixed limit, given in the table above. The one place where a sweep and a target
> meet is contraception, as described in the next section.

#### 8.8.1 The parity progression ratio target

**The three sets of ratios.** For each cohort the program keeps three arrays with
one value per parity side by side:

| Array in the source | Configuration name | Meaning |
|---|---|---|
| `aPrioriPPR` | `APRIORI_PPR` | what the user asks for. With `PPR_TARGET` on this is the target, and the search never changes it. |
| `aPrioriPPR_adjusted` | `ADJUSTED_PPR` | the working values, which the search moves. They begin as a copy of the target, unless `ADJUSTED_PPR` is given in the settings file or the cohort file: the values given are then used as they are, a first value of 0 included. <!-- Claude 2026-11-15 KF-187: a first value of 0 was taken as 'not given' --> |
| `aPrioriPPR_result` | written as `PPR_RESULT_` *i* | the ratios the last simulation produced, among women ever in a union. |

The single number used to judge a fit is the cohort total fertility implied by a
set of ratios, a sum of cumulative products:

    CTFR  =  PPR(0) + PPR(0)·PPR(1) + PPR(0)·PPR(1)·PPR(2) + …

computed by `computeTFRfromPPRs` and rounded to three decimals.

**How an adjusted ratio reaches the simulation.** The ratios are not applied as
probabilities of a further birth. `adjustContraception` turns them into the
per-parity intention to stop childbearing:

    curr_contracepStopping[i]  =  1 − (1 − ADJUSTED_PPR[i]) × f

where *f* = (*s* − 1)/(*n* − 1) for contraception step *s* out of *n*
(`NSTEP_CONTRACEPTION`), and *f* = 1 when *n* = 1. At *f* = 0 nobody stops, which is
natural fertility; at *f* = 1 the adjusted ratio is itself the probability of not
stopping at parity *i*. A sweep over contraception steps is thus a sweep from
natural fertility to the full adjusted schedule, and the target adjustment fixes
the schedule that sits at the end of that sweep.

<!-- >>> Claude 2026-11-17 start KF-075: the search was reworked; the old description (one factor per pass for every parity, four passes, judged on the total fertility) is replaced -->
**Two searches.** Since 17 November 2026 the program has two searches, chosen by
`PPR_ADJUST_METHOD`, a setting of the settings file:

| Value | Search |
|---|---|
| 0 | **By total fertility**, the search used until November 2026 (described at the end of this section). |
| 1 | **By parity**, the default, described below. |
| 2 | **Both.** Each search runs from the same starting values. The two sets of adjusted ratios they settle on are then simulated with the same random numbers and compared parity by parity. The one whose worst parity is nearer to its target, measured in tolerances, is kept. The log prints the comparison, one line per parity. |

Whichever search runs, the warnings for targets out of reach described below are
given.

**What the search by parity compares.** It works parity by parity, and from a parity
onward on a mean ratio:

- **Parities reached by many women.** A parity is adjusted on its own while at least
  500 women of the calibration sample reach it. Its target is the ratio asked for, and
  its result is the simulated ratio among women ever in a union.
- **Parities reached by few women.** From the first parity *m* reached by fewer than
  500 women, the parities are too thinly populated: the ratio of a single high parity
  would swing from pass to pass. All the parities from *m* up are adjusted together, on
  their **mean parity progression ratio** (Devolder 2018, *Population* 73(1),
  equation 5):

      ā(m+)  =  F(m+1)+ / F(m+),      F(n+) = F(n) + F(n+1) + …

  Here F(n) is the proportion of women who reached parity *n*. ā(m+) is the mean of
  the ratios from *m* up, weighted by the women who reached each parity. The target
  is computed from the ratios asked for, and the result from the simulation.
- **Where *m* falls.** It is chosen once per cohort, from the first simulation. With
  low fertility it falls at about 2 or 3, with high fertility at 7 to 9, and it moves
  up as the number of women simulated grows.

**One pass.** For each parity below *m*, and for the group from *m* up, the program
compares the simulated ratio with its target:

- **Within tolerance:** if the gap is at most twice the sampling error of the ratio,
  √(p(1−p)/n) with *n* the women at risk (and at least 0.005), the ratio is left as it
  is, so the search does not chase chance.
- **Outside tolerance:** otherwise the adjusted ratio is multiplied by target ÷
  result, capped at 0.99999. For the group from *m* up, the same factor is applied to
  every adjusted ratio from *m*, which keeps the shape of the ratios asked for.

The adjusted ratios are then turned into contraceptive stopping, as above, and the
cohort is simulated again.

**The same random numbers in every pass.** Before the first simulation the program
saves the state of the random generator, and each pass starts again from it. Two
passes then differ by their adjusted ratios only, not by chance, which makes the
search stable.

**Why parity by parity works.** The simulated ratio at parity *n* depends on the
adjusted ratios of parities 0 to *n*, through who reaches parity *n* and at what age,
but never on the higher ones. Each pass therefore corrects all the parities at once,
and the passes settle them from the bottom up: parity 0 first, then 1, and so on.

**When the search stops.** It stops when every parity is within its tolerance, or
after ten passes. The pass kept is the one whose worst parity is nearest to its
target, measured in tolerances. If it is not the last pass, the program simulates it
again from the saved random state, so the tables and the adjusted values written
belong to the same pass.

**Targets that cannot be reached.** An adjusted ratio of 1 means that nobody stops
by choice: that is natural fertility, the most the biological model allows. If a
parity stays below its target while its adjusted ratio is at that limit, the target
cannot be reached with these settings. The usual causes are:

- a late age at union;
- long waiting times, which push births into the ages where sterility rises;
- sterility itself;
- separation and mortality.

Such a parity no longer keeps the search going, and the log names it, for example:

```
===> WARNING: cohort 2000, parity progression ratio 0 asked 0.970 cannot be reached with these settings: nobody stops by choice and the simulation gives 0.760. Check the age at union, the waiting times, sterility, separation and mortality
```

A parity still outside its tolerance after ten passes, but not at the limit, gets a
warning saying so. Both kinds are recorded in `verification.txt` under the check
`pprTarget`.

**The lines in the log.** Each search prints a line, then a summary line closes the
cohort, for example:

```
PPR adjustment by parity, cohort 2000: pass 2 of 2 kept; parities 0 to 2 adjusted one by one, 3 and above together
PPR adjustment, cohort 2000: ratios kept by parity; every parity within its sampling error; cohort total fertility 0.023 from the target of 2.194
```

The total fertility distance is reported for information only; it is no longer what
decides. Ticking **More feedback** (`TALKATIVE`) adds, for every pass and every
parity, the target, the adjusted ratio, the simulated ratio and the number of women
at risk.

<!-- >>> Claude 2026-11-17 start KF-225 -->
**The table of the first nine ratios.** After the line `Iterated CTFR value for cohort`
the log gives, for parities 0 to 8, the ratio asked for, the adjusted ratio the
simulation used at the end of the search, the simulated ratio, their difference, the
number of women ever in union at the parity and the tolerance the search worked to:

```
Parity progression ratios of cohort 2000, women ever in union:
  parity      asked  adjusted  simulated  difference  women  tolerance
  0 -> 1     0.9000    1.0000     0.7653     -0.1347   1879     0.0138
  1 -> 2     0.8500    0.9440     0.8498     -0.0002   1438     0.0188
  2 -> 3     0.4500    0.4889     0.4394     -0.0106   1222     0.0285
  3 -> 4     0.3500    0.4329     0.3948     +0.0448    537     0.0412
  4 -> 5*    0.3500    0.4329     0.3821     +0.0321    212     0.0655
  …
  * adjusted together from parity 4 up, on their mean ratio (fewer than 500 women at the parity)
```

A star marks the parities adjusted together: for them the mean ratio, not each ratio,
is what the search brings back. In this example (a mean age at union of 33 years)
parity 0 is out of reach: the adjusted ratio is at 1 and the simulation gives 0.765.
A technical report on the two searches is in `docs/PPR-adjustment-technical-report.md`.
<!-- <<< Claude 2026-11-17 end -->

**What the fit does and does not guarantee.**

- The fit is judged parity by parity, so births cannot be traded between parities
  without the log showing it. Above *m*, however, only the mean ratio is fitted, not
  each ratio.
- Agreement within twice the sampling error of the calibration sample does not mean
  the production run, with its own random numbers, lands exactly on the target. The
  gap there is of the same order.
- A target that cannot be reached is reported, not forced: the adjusted ratio stays
  at the biological limit, and the simulated ratio is the most the model gives.

**The search by total fertility** (`PPR_ADJUST_METHOD` = 0). This is the search used
until November 2026, kept as it was.

- **One pass.** Each pass multiplies every adjusted ratio from parity 0 to 15 by
  target ÷ simulated, capped at 0.99999. A parity nobody reached is skipped. The
  parities above 15 take the factor of the last parity reached.
- **Which pass is kept.** A pass is judged on one number: the cohort total fertility
  implied by the simulated ratios, against the one implied by the targets. The search
  stops at a distance of 0.01 children or after four passes, and keeps the pass with
  the smallest distance.
- **Random numbers.** Each pass draws new random numbers.
- **Limits.** Errors of opposite sign at different parities can cancel in the total.
  The high parities, reached by few women, move the factors by chance. Taken alone,
  this search gives no warning for a target out of reach; the warnings come from the
  common step after it.
<!-- <<< Claude 2026-11-17 end -->

#### 8.8.2 The separation target

**The quantities.** `SEPARATION` (`freqSeparation`) is the target: the proportion of
unions that end in separation. What is searched for is the level handed to
`calcSeparation`, which builds the schedule of monthly separation risks by duration
of union. That schedule is a generalized log-logistic cumulative in duration, with
median `separation_median` and shape `separation_shape`, normalized so that it
reaches 1 at sixty years of union duration and then scaled down to the level
supplied. The level is therefore the proportion that would separate over a complete
union if nothing else ended it.

What is measured after each trial is `separationFinalProp`, computed from the
simulated union table as a single-decrement life-table proportion over first
unions: at each duration the separation rate takes as its denominator the unions
still intact less half of the exits by other causes, and the proportion separating
is one minus the product of the complements. It is thus a proportion net of
widowhood and of the woman's own death, which is what makes it comparable with the
target.

**The search.** A secant rule on the pair (level tried, proportion obtained). With
*a* for a level and *r* for the proportion it produced,

    α  =  (r(n−2) − target) / (r(n−2) − r(n−1)),   with α held at 0.01 or above
    a(n)  =  a(n−2) − α · ( a(n−2) − a(n−1) )

The first guess is placed above the target, by a factor of 1.1 plus the a priori
desired family size divided by 30, because the measured proportion comes out below
the level supplied. When the secant step falls outside the open interval (0, 1),
two fallbacks are used: if the last two results lie on the same side of the target,
the smaller level is rescaled in proportion, as *a* × target / *r*; otherwise the
midpoint of the last two levels is taken.

Each trial costs a complete fertility simulation of the cohort. It is run with
`NUMBER_WOMEN` women rather than the configured number of egos, and with the
individual microdata file switched off, so a trial is cheaper than a full run but
not cheap.

**Stopping.** A trial is accepted when the difference from the target is below
0.003 in absolute terms, or below 1.5 per cent in relative terms, and in any case
after twenty trials. The trial with the smallest absolute difference is kept, the
risk schedule is rebuilt from it, and the level is stored in `SEPARATION_ADJUSTED`,
with the proportion it produced stored beside it. When twenty trials pass without
reaching the tolerance the log says so, on a line beginning `No convergence:`.

The search is skipped entirely when the target is 0 or 1, and when `SEP_TARGET` is off.
<!-- Claude 2026-11-17 KF-188: it was also skipped when separation was homogeneous, so a positive target ended with an adjusted value of 0, that is no separation at all; homogeneous separation now only removes the effect of the children on the risk -->

**The lines in the log.** One line per trial:

```
1950: iterating propSeparation: 3 objective: 0.28 apriori prop: 0.372 approximation: 0.2731
```

where *objective* is the target, *apriori prop* the level being tried, and
*approximation* the proportion that level produced.

#### 8.8.3 Adjusted values, and reusing them

Both searches cost several complete simulations of every cohort, so with a long
series of cohorts they can dominate the running time of a run. The adjusted values
are therefore written out and can be read back.

- **Writing.** **Write adjusted values** (`WRITE_ADJUSTED_VALUES`,
  [§6.3](#63-general-output-options)), on by default, writes the adjusted values where
  they can be read back, whatever **Save only non-default values** says: <!-- >>> Claude 2026-11-18 start KF-232 -->
  - without a cohort file, in the settings file of the run (`<root>_CONFIG.TXT`):
    `SEPARATION_ADJUSTED` and the table `ADJUSTED_PPR`;
  - with a cohort file, in `<root>_ALLCOHORTS.TXT`, a cohort file with the cohorts read
    (all the cohorts with **Write complete cohort file**) and the columns
    `SEPARATION_ADJUSTED` and `PPR_ADJUSTED_0`, `PPR_ADJUSTED_1`, …. Used as
    `DEM_REG_FILENAME`, it reproduces the run without the searches.

  Until November 2026 the settings file had them only with **Write detailed config file**,
  and the cohort file was written only with **Write complete cohort file**. <!-- <<< Claude 2026-11-18 end -->
  It also produces `<root>_target.txt`, one line per
  cohort, with `SEPARATION`, `SEPARATION_ADJUSTED` and the proportion obtained,
  then the target, adjusted and simulated parity progression ratios. This file is not read.
- **Reading back.** A cohort file that carries adjusted values marks the cohort as
  adjusted, and the parity progression search is then skipped. **Force computation
  of Fertility PPR target iterations** (`FORCE_PPR_TARGET`,
  [§5.4](#54-fertility-iteration-controls)) makes the search run anyway.
<!-- >>> Claude 2026-11-16 start KF-221 -->
- **The separation value.** With **Force computation of separation iterations**
  (`FORCE_SEP_ITER`) off, the default, a positive `SEPARATION_ADJUSTED` read from the
  settings or cohort file is applied as it is and no search is made. The search runs when
  the file gives no value, and at every step of a sweep of the separation, where each step
  has its own target; a value typed in the window, or found by an earlier run of the
  session, is then only the first guess. With `FORCE_SEP_ITER` on, the search always runs.

**Rerunning a run.** The settings file written at the end of a run (`<FILENAME>_CONFIG.TXT`)
adds the adjusted values found by the two searches. Read back, it skips both searches, so
its results differ from those of the first run, which searched; every later run of that
file, or of the files it writes in turn, gives exactly the same results, with the same
random sequence and no multithreading. To reproduce the first run itself, use its original
settings file.
<!-- <<< Claude 2026-11-16 end -->

### 8.9 Stable populations

The program can also compute a **stable population** (`StablePopulation`). A run is a stable
population run when it uses one demographic regime, that is when no cohort file is read.
*`[TODO: describe what the stable-population mode produces and when it is used.]`*

Bootstrapping, which repeated a whole run a given number of times, was removed in November
2026; see [§13.9](#139-repeating-a-run) for how to repeat a run.

### 8.10 Randomness and reproducibility

Random draws come from a `TRandomNumberGenerator`. Ticking **Same Random
Sequence** (`INIT_RANDOM_NUMBERS`) re-initialises the generator identically so a
run can be reproduced exactly (subject to the multithreading caveat in
[§6.6](#66-multithreading)).

### 8.11 Multithreading

Three phases can run in parallel (demographic-regime initialisation, motherhood
initialisation, and kinship simulation) under the master `MULTITHREADING` switch,
with a configurable thread cap ([§6.6](#66-multithreading)). The option of processing egos
in batches (`BATCH`) was removed in 2026; a configuration line naming it is refused.

---

## 9. Kin taxonomy reference

KinFert recognises the following kin types (enumeration `KinTypes`, with the
display names from `str_kinship`). Ego's network is built from the subset you
choose under **Select kin to simulate**.

![Select kin to simulate dialog](img/kin-selection.png)

| Internal name | Display name | Branch |
|---|---|---|
| `kt_ego` | ego | none |
| `kt_partner` | partner | partner |
| `kt_child` | child | descendants |
| `kt_grandChild` | grand child | descendants |
| `kt_greatGrandChild` | great grand child | descendants (no further descent) |
| `kt_father`, `kt_mother` | father, mother | ascendants (1) |
| `kt_grandFather`, `kt_grandMother` | grand father, grand mother | ascendants (2) |
| `kt_greatGrandFather`, `kt_greatGrandMother` | great grand father/mother | ascendants (3) |
| `kt_sibling` | sibling | collateral (0) |
| `kt_nieceNephew` | niece-nephew | collateral via siblings |
| `kt_grandNieceNephew` | grand niece-nephew | collateral via siblings |
| `kt_greatGrandNieceNephew` | great grand niece-nephew | collateral (no further descent) |
| `kt_auntUncle` | aunt-uncle | collateral (1 up) |
| `kt_grandAuntUncle` | grand aunt-uncle | collateral (2 up) |
| `kt_cousin` | first cousin | collateral |
| `kt_cousin_removed` | first cousin once removed | collateral |
| `kt_cousin_twice_removed` | first cousin twice removed | collateral |
| `kt_cousin_thrice_removed` | first cousin thrice removed | collateral (no further descent) |
| `kt_great_cousin_removed` | great first cousin once removed | collateral |
| `kt_second_cousin` | second cousin | collateral |
| `kt_second_cousin_removed` | second cousin once removed | collateral |
| `kt_second_cousin_twice_removed` | second cousin twice removed | collateral |
| `kt_nonBio` | non-bio | non-biological kin |
| `kt_total` | total | (aggregate row, not a real kin) |

**Default set simulated** (`gKinToSimulate`): ego, partner, father, mother,
sibling, grandfather, grandmother, aunt-uncle, child, grandchild.

**Kin with no further descendance** (`gKinWithNoDescendance`): great-grandchild,
great-grand-niece-nephew, first cousin thrice removed, second cousin twice
removed, i.e. the program does not extend descendants below these.

<!-- >>> Claude 2026-11-18 start KF-235 -->
**Find ego's heirs** needs 16 kin types of this list, and **Find ego's decedents** all of them
apart from non-biological kin ([§6.5](#65-inheritance)).
<!-- <<< Claude 2026-11-18 end -->
The kinship **output** range runs from `kt_ego` to
`kt_second_cousin_twice_removed`.

---

## 10. Input file formats

### 10.1 Configuration (command) file

A configuration file is a plain text file created by **Save config file** and read by
**Read config file**. Its conventions, as `ReadCmdFileUnit.pas` reads it:

- **One parameter per line**, written `NAME=VALUE`, with the internal names listed in chapters
  [4](#4-configuring-a-simulation-the-config-window) to [6](#6-outputs-the-outputs-window).
  Names are not case sensitive, and blanks and tabs around the name and the value are ignored.
- **Comment lines** begin with `!`, `#`, `/` or `*`, and blank lines are ignored. The files the
  program writes use `!`.
- A **decimal comma** is read as a decimal point, so files written under a European locale load
  correctly.
- **Logical values** are `ON`, `OFF`, `TRUE` or `FALSE`. Three parameters that write a file
  (`DUMPALL`, `DUMPALLCOHORTS` and `SAVE_LOG`) also accept a file name,
  which turns them on and names the file. <!-- Claude 2026-11-15 KF-205: the other options that
  were read in the same way (ZIP_INDIVIDUAL, TALKATIVE, the MULTITHREADING options, FORCE_NUM_THREADS,
  DETAILED_COHORT_DATA, WRITE_ADJUSTED_VALUES, WRITE_ONLY_CHANGES, WRITE_FOLDER) now take a logical
  value only --> <!-- Claude 2026-11-14 KF-051 and KF-219: CREATE_COHORT_FILE
  and DUMP are no longer options; a file that still contains them is read with a warning and the
  line is ignored. The settings of a run are always written in <FILENAME>_CONFIG.TXT -->
- **Tables** of values, such as the a-priori PPRs, stopping efficacy, spacing proportions and
  waiting times, start with a line holding the name in square brackets, `[APRIORI_PPR]`, followed
  by one row per value, `index value`, and end with a row that has a valid index and a negative
  value, for instance `3 -1`. The rows may leave indices out: the cells before the first index
  given take its value, the cells between two indices are interpolated, and the cells after the
  last index repeat its value. A table that gives its last index needs no ending row.
  <!-- Claude 2026-11-15 KF-204 and KF-218: the ending row was described as an index of -1, which the
  reader refuses; the completion of the cells is now the same on every path -->
<!-- >>> Claude 2026-11-16 start KF-186 -->
- **Biological tables.** With **Write detailed config file** (`DUMPALL`) the file also contains <!-- Claude 2026-11-17 KF-122: and WRITE_ONLY_CHANGES=OFF was needed --> the tables the program builds: `FECUNDABILITY`,
  `DEFINITIVE_STERILITY`, `INTRAUTERINE_MORTALITY_RISK`, `LATE_FOETAL_DEATH`,
  `DISTRIB_INTRAUTERINE_MORTALITY`, `DISTRIB_FECUNDABILITY`, `DISTRIB_AMENORRHEA` and
  `DURATION_CONTR_AFTER_UNION`. A table edited in the file replaces the one the program builds, in
  every run of that file, until another file is read or the defaults are restored. A table left as
  written changes nothing, so an option changed later in the LowLevel window still acts on it. The
  log names the tables taken from the file. All values must lie between 0 and 1; the cumulative
  distributions must not fall, and `DISTRIB_AMENORRHEA`, the proportion of women still in
  amenorrhoea by lunar month after the delivery, must not rise. With a cohort file,
  `DISTRIB_AMENORRHEA` and `DURATION_CONTR_AFTER_UNION` are built for each cohort and the tables of
  the settings file are not used.
<!-- <<< Claude 2026-11-16 end -->
<!-- >>> Claude 2026-11-17 start KF-226: these five tables were written for information only and not read -->
- **Life tables, separation risk and schedules of first union.** Five more tables can be edited
  in the same way. Each replaces what the program builds from parameters, which then have no
  effect on it; the log says so.

  | Table | What it is | Rules | Parameters it replaces |
  |---|---|---|---|
  | `SURVIVAL_MEN`, `SURVIVAL_WOMEN` | proportion surviving by age, 0 to 130 | 1 at age 0, never rises | the life expectancy of that sex; the check `e0Table` is not made |
  | `SEPARATION_RISK` | monthly risk of separation by duration of the union, before the effect of the children | between 0 and 1 | `SEPARATION` and `SEPARATION_ADJUSTED`: the risk is used as it is and the search for the adjusted separation does not run; `NSTEP_SEPARATION` has no effect |
  | `PROP_SINGLE_MEN`, `PROP_SINGLE_WOMEN` | proportion still single at exact age, 10 to 80 for men and 10 to 75 for women | 1 up to age 14 for men and 10 for women, never rises | the mean age at union, its standard deviation and the proportion ever in union of that sex, and their steps; the two mean ages still set the age difference between partners. The check `ageUnionSchedule` is not made for that sex |

  The risk of separation of a woman with living children is still this risk multiplied by the
  relative risks of [§8.3](#83-nuptiality). With a cohort file, these tables are built for each
  cohort and those of the settings file are not used.

  How an unedited `SEPARATION_RISK` is recognised. `SEPARATION` is the proportion of unions that
  should end in a separation, for instance 0.2. Children lower the risk, so the program searches
  for the level of the schedule that gives 0.2 once they are counted, say 0.26, and keeps it as
  `SEPARATION_ADJUSTED`. The table a detailed file writes is the risk built from 0.26, not from
  0.2. When the file is read back, the program compares the table with the risk built from
  `SEPARATION` and, if they differ, with the risk built from `SEPARATION_ADJUSTED`, which the
  detailed file also contains; the second comparison matches, and the table is taken as
  unedited. If `SEPARATION_ADJUSTED` is deleted or changed while the table is left in the file,
  neither comparison matches: the table is then taken as edited and used as it is, and changing
  `SEPARATION` has no effect until the table is deleted too.
- **Tables written for information.** At its end, a detailed file gives as comment lines,
  marked *For information only (cannot be read by KINFERT)*, the tables the program builds that
  a settings file cannot give: the relative risk of separation by the living children
  (`SEPARATION_REL_RISK_CHILDREN`), repartnering by age and by duration after a separation or a
  widowhood (`REPARTNERING_PROP`, `REPARTNERING_WIDOWHOOD_PROP`, `REPARTNERING_DURATION`,
  `REPARTNERING_WIDOWHOOD_DURATION`), the distribution of the age of each partner for each age of
  the other (`AGE_OF_MAN_AT_UNION`, `AGE_OF_WOMAN_AT_UNION`) and the waiting time of spacing
  contraception for each birth interval (`WAITING_TIME_SPACING_DISTRIB`).
<!-- <<< Claude 2026-11-17 end -->
- A **documentation** block starts with a line `DOCUMENTATION` and runs to a line starting with
  `---`; the text in between is kept as the note of the configuration. A block without its
  ending line is an error. <!-- Claude 2026-11-15 KF-205 -->
- A line `COMMANDFILE=name` makes the file a **list of configuration files**: each file named this
  way is run in turn, and no other line of the list is applied. The name of the file is taken as
  it is typed, capitals included. <!-- Claude 2026-11-15 KF-205 -->
- **Save only non-default values** (`WRITE_ONLY_CHANGES`) shortens the file to the parameters
  that differ from the defaults; **Write detailed config file** (`DUMPALL`) writes everything,
  comments and tables included, and takes precedence over `WRITE_ONLY_CHANGES`. <!-- Claude 2026-11-17 KF-122: with both on, which is the default for WRITE_ONLY_CHANGES, the tables were left out -->

A short example, the first reference configuration of `tools/verif/`:

```
! R1, minimal stable population
FILENAME=R1
FIRST_COHORT=2000
LAST_COHORT=2000
NWOMEN=10000
NEGO=10000
FERTILITY=ON
KINSHIP=ON
EDUCATION=0
MULTITHREADING=OFF
INIT_RANDOM_NUMBERS=ON
OPTIMAL_TREES=200
```

**How a configuration file is checked.** Since November 2026 the file is checked before anything
is simulated, and a file with an error is **not run**. The log shows one line beginning
`===> ERROR:` for each fault, then a line saying that the file was not run. The faults are:

- a line that is neither a comment, nor a parameter the program knows, nor a table;
- a logical value other than `ON`, `OFF`, `TRUE` or `FALSE`;
- a number that cannot be read, a value that is not a finite number (`NaN`, `Inf`), or a value
  outside the range allowed for its parameter
  (the ranges are listed in [Appendix B](#appendix-b-key-constants));
- a table row that is not an index followed by a value, or a table with no value before its
  ending row; a row of a table is read as numbers only, so a command placed inside a table is
  refused and not carried out;
- in the tables `APRIORI_PPR`, `ADJUSTED_PPR`, `EFF_STOPPING_CONTRACEP` and `PROP_USING_SPACING`, a
  value above 1, and in `WAITING_TIME_SPACING` a value above 8 years;
- a documentation block that is not ended by a line starting with `---`;
- in a cohort file: no cohort on the line after the header, a value that is not a finite number,
  a parity progression ratio, a contraception proportion or an education probability outside 0 to
  1, or a waiting time outside 0 to 8 years;
  <!-- Claude 2026-11-15 KF-203, KF-204, KF-205: the four entries above are new -->
- once the whole file is read: `STEP_COHORT` below 1, `FIRST_COHORT` after `LAST_COHORT`,
  `NUMBER_WOMEN` or `MODEGO` outside their ranges, and, when the survey file is asked for,
  `FERT_SURVEY_MIN` not below `FERT_SURVEY_MAX`.

A warning, which does not stop the run, says when the cohorts of egos go beyond the cohorts of the
cohort file, since those cohorts then take the regime of the nearest cohort in the file.

A value typed in a window is not refused but corrected: a value outside its range is replaced by
the nearest allowed value, generally the minimum, as it is typed.

Two lines written by versions before November 2026, `BOOTSTRAP_NRUNS` and
`OUTPUT_BOOTSTRAP_MULTIPLE_INDIV_FILES`, are accepted and ignored, with a warning when
`BOOTSTRAP_NRUNS` is above 1.

### 10.2 Cohort / demographic-regime data file

When a run spans several cohorts, their demographic regimes are supplied in a
**cohort file** (named in `DEM_REG_FILENAME`, loaded with **Read Cohorts**). Use
**Create cohort file** to write one, in the file you choose, with the cohorts read so far
(not the cohorts interpolated between them); <!-- Claude 2026-11-14 KF-051 --> **Write complete cohort file** (`DUMPALLCOHORTS`) writes the full set, and
**Write detailed cohort data** (`DETAILED_COHORT_DATA`) adds detail.

The file is a **tab-separated table**. The first line is a header whose first column
must be the word `COHORT` and whose other columns are parameter names. Each line after
it describes one cohort: the year of birth in the first column, then one value per
column of the header, in the same order. A parameter with no column keeps the value
built into the program, and cohorts between two that the file supplies are
interpolated.

The **education** columns are the three families described in
[§8.5](#85-education): `EDU_<level>_<sex>` (6), `EDUPARTNER_<level>_<sex>_<level>`
(18) and `EDUPARTNERCHILDREN_<level>_<level>_<level>` (27). They are read only by the
two modes that follow observed levels, and a run in one of those modes says in its log
whether the file supplied them or the built-in values were used instead.

The cohort file is checked like a configuration file, and a file with an error is not
run: a header of more than 200 columns, a column named twice, or a name the program does not
know is refused, as is a row with more values than the header has columns. Each value is held to
the range of its parameter, as in a configuration file, and a parameter that takes whole numbers
must be given one. The message names the column and the cohort.

*`[TODO: document the remaining column families (fertility, nuptiality, mortality,
contraception) and give a small complete example file.]`*

---

## 11. Output file formats

### 11.1 Output location and file naming

Results are written under the **output directory** (set on the main window). All
files of a run share the **root file name** (`FILENAME`); the program appends tags
identifying the table or content (built by the internal `outputFileNameHeader`
routine). **Write results in folder** (`WRITE_FOLDER`) places them in a dedicated
sub-folder.

<!-- >>> Claude 2026-11-16 start KF-202 -->
The full path of an output file, folder included, can have at most 255 characters.
A longer path used to be cut at 255 characters without an error, so two files whose
names differed only after that point overwrote each other. A run that would write
such a file now stops, with the path in the log. Choose a shorter output folder, or
keep `OUTPUT_SHORTFILENAME` on (the default) in a run with steps.
<!-- <<< Claude 2026-11-16 end -->

### 11.2 Aggregate result tables

Each ticked output in [§6.1](#61-fertility-result-tables) and
[§6.4](#64-kinship-outputs) produces a corresponding tab-delimited table file
(e.g. cohort TFR, parity by age, kin distribution). *`[TODO: list the file-name tag
and column layout for each table.]`*

### 11.3 Individual microdata files

With **Individual results** ticked, KinFert writes one record per individual
(fertility) or per kin (kinship):

- The **fertility** file has a base set of fields, extended by **Extended file**
  (`OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED`); abortions can be excluded
  (`OUTPUT_EXCLUDE_ABORTION`); ages can be integer or decimal
  (`OUTPUT_INDIVIDUAL_AGE_FLOAT`); the number of unions/births per record is capped
  by `OUTPUT_MAXNUMUNION` / `OUTPUT_MAXNUMBIRTHS`.
<!-- >>> Claude 2026-11-16 start KF-192 -->
- In the extended fertility file, the months are lunar months since the woman's birth.
  `monthFecundation` is the month of the conception and `monthEndPregnancy` the month
  the pregnancy ends: nine months later for a live birth, eight for a stillbirth, and
  two to eight for a miscarriage. `monthNewOvulation` is the month the woman can
  conceive again: one month after a miscarriage, and after the amenorrhea for a live
  birth. With fixed fertility (`FIXED_FERTILITY`) the birth is at the age given and the
  conception nine months before.
<!-- <<< Claude 2026-11-16 end -->
- The **kinship** file's columns are chosen in **Select optional fields**
  ([§6.4.1](#641-optional-per-kin-fields)); its layout follows
  `KINSHIP_INDIV_FORMAT`.
<!-- >>> Claude 2026-11-18 start KF-235 -->
- The eight inheritance fields of the kinship file are written on ego's row only; their
  lists are separated by semicolons ([§6.4.1](#641-optional-per-kin-fields)).
<!-- <<< Claude 2026-11-18 end -->

- Both can be ZIP-compressed (`ZIP_INDIVIDUAL`).
- The DemoCare format of the kinship file is described in
  [§14.9.1](#1491-the-democare-format-and-its-link-file).

*`[TODO: give the exact column order of the base and extended fertility records.]`*

### 11.4 Other files

- **Adjusted values** (`WRITE_ADJUSTED_VALUES`): the fitted fertility and
  separation values from the target iterations ([§8.8](#88-targets-iteration-and-adjusted-values)).
- **Log** (`SAVE_LOG`, or **Save output log**): the run log.

---

## 12. Tutorial: a first simulation

A minimal end-to-end run (generic; adapt the numbers to your study):

1. Start KinFert. On the main window click **Edit config**.
2. Under **Model type**, tick **Fertility** and **Kinship**.
3. Under **Cohorts simulated**, set **First**, **Last** and **Step** (for a single
   cohort, set First = Last).
4. Set **Mortality** (e0 women/men), the **a-priori PPRs** (or a **CTFR** with
   **PPR values as target**), and the **Union** parameters (mean age at union,
   proportion ever in union).
5. Set **Number of Egos** (start small, e.g. a few thousand, to test quickly).
6. Click **Output Options** and tick a few results (for example **Cohort TFR**,
   **Parity by age**, **Kin Statistics**), then **OK**.
7. **Save config file**, then **OK** to close the Config window.
8. On the main window click **Output directory** and choose a folder.
9. Click **run simulation**. Watch the log and progress bar.
10. When done, confirm the **error status** is not red, open **Graphs**, and find
    the result files in your output directory.

*`[TODO: replace this with a concrete worked example using a real configuration
file and expected output figures, so users can verify their build reproduces
known results; this also doubles as a regression test.]`*

---

## 13. Experimenting with the fertility model

> **Status of this chapter.** The skeleton, the verified facts and the figure slots
> are in place; the didactic text is still to be written. Each section carries a
> note headed **To write** saying what belongs there, and each figure slot names the
> file to drop into `docs/img/` and what the capture should show. The register of
> every expected screenshot is in [`docs/img/README.md`](img/README.md).

This chapter and the next are the two guided parts of the manual. Chapters 3 to 7
say what every control is; chapter 8 says how the model works. These two chapters
say how to *use* the program for a piece of research: what to set, in what order,
what to look at, and how to recognise a result that cannot be trusted. This one
takes the fertility model on its own, in the setting where it is easiest to
understand and to experiment with, a single stable population. The next takes the
kinship model.

### 13.1 Why experiment in a stable population

> **To write.** The argument for starting here: with one demographic regime and no
> cohort file, every individual the program simulates, of whatever generation, lives
> under the same fertility, nuptiality and mortality conditions. A change in a
> result then comes from the parameter that was changed and from nothing else. Say plainly what this buys (interpretability, speed, comparability with
> analytical results) and what it costs (no cohort change, so nothing about real
> populations in transition).

**What "stable population" means in the program.** It is not an option to tick. A
run is a stable population run when no cohort file has been read, so that the
collection of demographic regimes contains a single regime (`nCohorts = 0`, which is
what the function `StablePopulation` tests). Reading a cohort file ends it; every
individual then takes the regime of her own birth cohort, with the one exception
noted in [§8.6](#86-the-kinship-algorithm). Two consequences follow, and both
matter in practice:

- the **sweeps** of [§13.5](#135-sweeping-parameters-over-a-range-of-steps) are
  allowed only in a stable population. If a cohort file is loaded, every `NSTEP_`
  value is silently reset to 1 and the sweep does not happen;
- in a stable population the program builds the **pools of mothers and brides** used
  by the backward kinship algorithm, which are not built when regimes change by
  cohort. This is a difference in memory and in the internal path, not in the
  demographic meaning.

<!-- >>> Claude 2026-11-14 start  KF-051 -->
The parameter `STABLE_POPULATION` is inactive: a run without a cohort file is a stable
population, whatever its value. It is still read from a configuration file, so that it can be
given a meaning later if one is needed.
<!-- <<< Claude 2026-11-14 end -->

### 13.2 A minimal fertility-only run

> **To write.** The shortest path from starting the program to a first set of
> fertility tables, in numbered steps, with the figures below taken in sequence so
> that a reader can follow along on screen. Keep it to one cohort, a few thousand
> women, two or three tables, and no kinship, so that it finishes in seconds. End
> with what the output directory now contains.

![Figure 13-1. The main window before a run](img/fert-01-main-window.png)

> *Figure 13-1 to capture: the main window with an output directory chosen and no
> run yet made, so the log and the error indicator are empty.*

![Figure 13-2. Model type set to fertility only](img/fert-02-model-type.png)

> *Figure 13-2 to capture: the Model type group of the Config window with
> **Fertility** ticked and **Kinship** cleared.*

![Figure 13-3. A single cohort](img/fert-03-single-cohort.png)

> *Figure 13-3 to capture: the Cohorts group with First equal to Last, Step at 1,
> and no cohort file loaded (the cohort file label empty).*

![Figure 13-4. The fertility tables chosen for a first run](img/fert-04-outputs-minimal.png)

> *Figure 13-4 to capture: the Outputs window with only Cohort TFR, Parity by age
> and General Fertility ticked.*

![Figure 13-5. The log of a completed run](img/fert-05-log-done.png)

> *Figure 13-5 to capture: the main window after the run, with the log scrolled to
> the closing lines and the error indicator not red.*

### 13.3 The a priori inputs, group by group

> **To write.** One short subsection per group of the Config and LowLevel windows,
> each answering the same three questions: what the parameter means
> demographically, what a plausible range of values is, and what in the output
> moves when it is changed. The reference tables in chapters 4 and 5 already give
> the labels and internal names, so do not repeat them; point to them and spend the
> space on interpretation. Suggested order: the level of fertility (a priori parity
> progression ratios and the implied cohort total fertility), the biological floor
> (fecundability, sterility, amenorrhea), the behavioural layer (contraception for
> spacing and for stopping, and the waiting time), and the exposure layer
> (nuptiality: age at first union, proportion ever in union, separation,
> repartnering).

![Figure 13-6. The a priori parity progression ratios](img/fert-06-apriori-ppr.png)

> *Figure 13-6 to capture: the Union fertility (apriori) group with a set of ratios
> entered and the implied cohort total fertility shown beside them.*

![Figure 13-7. The contraception group](img/fert-07-contraception.png)

> *Figure 13-7 to capture: the Contraception use group, with the spacing and
> stopping fields filled as in the worked example of §13.11.*

![Figure 13-8. The biological options](img/fert-08-lowlevel-biology.png)

> *Figure 13-8 to capture: the fecundability and sterility groups of the LowLevel
> window.*

![Figure 13-9. The union group](img/fert-09-nuptiality.png)

> *Figure 13-9 to capture: the Union group of the Config window, with the women's
> mean age at union, the standard deviation and the proportion ever in union
> visible.*

### 13.4 Asking for a level, or asking for a target

> **To write.** The practical consequence of [§8.8](#88-targets-iteration-and-adjusted-values)
> for someone designing an experiment: when to treat the parity progression ratios
> and the proportion separating as behaviour to impose, and when to treat them as
> results to reproduce. Explain that a target costs several complete simulations per
> cohort, that the adjusted values can be saved and read back, and how to read the
> two reports the searches print. Say which of the two settings an experiment on
> the *shape* of fertility should use, and which an experiment on its *level*
> should use.

![Figure 13-10. The two target switches](img/fert-10-targets.png)

> *Figure 13-10 to capture: PPR values as target on the Config window, together with
> the Separation freq. as target switch and the SEPARATION_ADJUSTED field.*

![Figure 13-11. The report of the two searches in the log](img/fert-11-target-log.png)

> *Figure 13-11 to capture: the log of a run with both targets on, showing the
> separation trials and the PPR adjustment line for one cohort.*

### 13.5 Sweeping parameters over a range of steps

A run can repeat a complete simulation over a range of values of one parameter, or
over the Cartesian product of ranges of several. This is the main way of
experimenting with the fertility model: instead of editing a parameter and running
again, one run produces the whole series.

**How a range is declared.** Each sweep has a **number of steps** parameter. A
value of 1 means no sweep. A value above 1 means that many simulations, with the
swept parameter taking equally spaced values over the range given in the third
column below. Ranges run from 1 to 50 steps.

<!-- >>> Claude 2026-11-16 start KF-121 -->
The steps are for the fertility model alone. A run with a step above 1 must have
`FERTILITY=ON` and `KINSHIP=OFF`; otherwise it is not run and the log says why. The
kinship part would run only once, after the sweep, so its results and the key column
of its files would belong to no step.
<!-- <<< Claude 2026-11-16 end -->

| Order | Steps parameter | On screen | What is swept | From, at step 1 | To, at the last step |
|---|---|---|---|---|---|
| 1 (outermost) | `NSTEP_UNION_MEAN` | *Steps: mean age at union* | mean age at first union of women | `MEAN_AGE_UNION` | `MEAN_AGE_UNION_HIGH` |
| 2 | `NSTEP_UNION_PROP` | *Steps: prop. ever in union* | proportion ever in union by the end of the union ages | `EVER_INUNION_PROP_HIGH` | `EVER_INUNION_PROP` |
| 3 | `NSTEP_UNION_STDDEV` | *Steps: std dev. age at union* | standard deviation of the age at first union | 0.5 times its current value | 1.5 times its current value |
| 4 | `NSTEP_CONTRACEPTION` | *Steps: contraception* | the intention to stop childbearing, through the factor *f* of [§8.8.1](#881-the-parity-progression-ratio-target) | *f* = 0, nobody stops: natural fertility | *f* = 1, the adjusted ratios in full |
| 5 | `NSTEP_SEPARATION` | *Steps: separation* | proportion of unions ending in separation | 0, no separation | `SEPARATION` |
| 6 | `NSTEP_CONTRACEP_BEFORE_FIRST_CHILD` | *Steps: contracep. before first child* | mean time of contraceptive use in the first union before the first wanted birth | 0 | `CONTRACEP_TIME_AFTER_FIRST_UNION` |
| 7 (innermost) | `NSTEP_AMENORRHEA` | *Steps: amenorrhea* | the Lesthaeghe and Page parameter α | `AMENO_ALPHA` | `AMENO_ALPHA_HIGH` <!-- Claude 2026-11-10 --> |

Two points about this table are easy to get wrong:
<!-- Claude 2026-11-10: "Three points" became "Two points": the third, on the seventh sweep, is settled -->

- **the second sweep runs downward.** Step 1 takes the *high* value of the
  proportion ever in union and the last step takes the low one, the reverse of the
  first sweep. The source is explicit about it;
- **the third sweep is relative**, not absolute. It takes the standard deviation in
  force and spans half to one and a half times it. When the first sweep is also
  active the standard deviation is recomputed from each mean age at union before
  being scaled, by the relation chosen in the fixed-parameter options (a logistic
  form, or Campbell and Wood 1988).

Until November 2026 the seventh sweep took α to α + 2.4, whatever the user wanted, while its help
text said "from 0 to AMENO_ALPHA". It now runs from `AMENO_ALPHA` to `AMENO_ALPHA_HIGH`, like the
first sweep; with the defaults, from −1.18 to 0, that is from a median amenorrhea of about 5 months
to about 15.

**What a sweep costs.** The seven loops are nested, so the number of simulations is
the product of the seven numbers of steps, and each one is a complete simulation of
the cohort. Five steps on two parameters is twenty-five simulations, not ten.

**When a sweep is refused.** Every number of steps is reset to 1 when the run is not
a stable population ([§13.1](#131-why-experiment-in-a-stable-population)). The reset is made in two
places, and only one of them says so. When an individual file was also requested the
log carries two lines beginning *Loops on AgeUnion or freqCel...*; when no individual
file was requested the reset is made without a message, and the only sign of it is
that the run produces one set of results where several were expected. Check the
number of simulations before reading the output of what was meant to be a sweep.

Until November 2026 the steps were also reset whenever the bootstrap option **Mult. files** was
on, which was its default, so a sweep in a stable population ran only when that box had been
turned off. A configuration written before then that asks for steps now runs them.

> **To write.** The reader's checklist for designing a sweep: choose one parameter
> to move and keep the rest fixed, decide the number of steps from the resolution needed
> rather than from curiosity, estimate the running time from a single-step run
> before launching a large product, and keep the configuration file with the
> results.

![Figure 13-12. The steps fields](img/fert-12-steps-fields.png)

> *Figure 13-12 to capture: the group of the Config window holding the seven numbers
> of steps, with one of them set above 1.*

![Figure 13-13. A low and high pair](img/fert-13-low-high.png)

> *Figure 13-13 to capture: MEAN_AGE_UNION and MEAN_AGE_UNION_HIGH filled with
> different values, which is what defines the range of the first sweep.*

### 13.6 Reading the results of a sweep

**How the steps are identified in the output.** As soon as one number of steps is
above 1, the root name of the output of each simulation carries the seven step
indices, in the order of the table above, joined by dollar signs. A run named
`test` with five steps on the mean age at union produces `test1$1$1$1$1$1$1`,
`test2$1$1$1$1$1$1`, and so on. The header line written before each simulation
repeats the indices together with the value each swept parameter took, which is
what makes the series readable afterwards.

**The KEYS file, which is the table of the sweep.** When an individual file is
requested and at least one sweep is active, the run also writes `<root>_KEYS.txt`:
one row per simulation, with a key number in the first column, then, for every sweep
that is active and for no other, the index of the step and the value the parameter
took. <!-- Claude 2026-11-08: the sentence on bootstrapping removed --> The first field of
every record of the individual fertility and kinship files is that same key number,
so the KEYS file is the lookup table that turns a set of microdata into an analysis
by parameter value: read it, read the individual file, and join them on the key.
Without an individual file no KEYS file is written, and the step indices in the
output names together with the header lines are then the only record of what each
simulation was.

> **To write.** How to turn that series into an analysis: which tables accumulate
> across steps and which are written once per step, a worked join of the KEYS file
> to an individual file in a statistical package, and the recommended way of reading
> a whole set of aggregate tables at once. A short example of a table of results by
> step, with the parameter value as the first column, belongs here.

![Figure 13-14. A sweep in the Graphs window](img/fert-14-graph-inputs-variation.png)

> *Figure 13-14 to capture: the Inputs (variation) tab of the Graphs window after a
> sweep, showing the swept parameter across steps.*

![Figure 13-15. Fertility results across the steps of a sweep](img/fert-15-graph-outputs-fertility.png)

> *Figure 13-15 to capture: the Outputs: fertility tab after the same sweep.*

### 13.7 Choosing the aggregate tables

> **To write.** The aggregate fertility tables of [§6.1](#61-fertility-result-tables)
> grouped by the question they answer, rather than by their position in the window:
> the level of fertility (cohort TFR, cohort fertility, general fertility); the
> parity distribution (parity by age, PPRs by union status, parity by age at first
> union); the timing (intervals, intervals from union to conception, age at
> childbearing, age at last birth, durations); exposure (proportion single, union
> states, repartnering state, union life table); and the diagnostics (no
> fecundation, dump of the union table). For each group, say what a sound result
> looks like and what an implausible one looks like. State which tables are the ones
> to check first after any change of parameters.

![Figure 13-16. A cohort fertility table as written](img/fert-16-table-output.png)

> *Figure 13-16 to capture: one of the result files open in a spreadsheet or a text
> editor, so the layout of a result table is visible.*

### 13.8 The individual file for analysis

> **To write.** When aggregate tables are not enough and one record per simulated
> woman is needed. Cover: what a record contains and the effect of **Extended
> file**; the fields that depend on the options of
> [§6.3](#63-general-output-options) (ages as decimals, the precision fields, the
> caps on unions and births written per record); the effect of **Exclude abortion**;
> the size of the file and when to compress it; and the synthetic survey extract
> (**Fertility survey**, with its age bounds) and what it is for, namely producing
> data with the shape of a real fertility survey. Finish with a worked read of the
> file into a statistical package and one or two checks that the file agrees with
> the aggregate tables of the same run.

![Figure 13-17. The individual fertility options](img/fert-17-indiv-options.png)

> *Figure 13-17 to capture: the Individual fertility microdata group of the Outputs
> window, with the extended file and the survey options visible.*

![Figure 13-18. The first records of an individual file](img/fert-18-indiv-file.png)

> *Figure 13-18 to capture: the head of an individual fertility file, enough rows
> and columns to show the structure.*

### 13.9 Repeating a run

**To measure the sampling variability of a result**, run the same configuration several times
with **Same Random Sequence** (`INIT_RANDOM_NUMBERS`) off, each time with a different `FILENAME`,
and read the spread of the result across the runs. The program used to do this itself, with
`BOOTSTRAP_NRUNS`; that option was removed in November 2026, because the repeated runs reused
tables from the run before and could not be trusted.

**To check that a build or a change leaves the results as they were**, run the same
configuration with **Same Random Sequence** on and **MULTITHREADING** off, and compare the two
results folders with `compareruns` ([§13.12](#1312-checklist-before-trusting-a-fertility-result)
and `tools/README.md`). In those conditions two runs of the same build give identical files,
apart from the date and time on their first line, which `compareruns` does not compare. With
multithreading on, the order in which the threads draw their random numbers is not fixed, and
two runs differ.

The reference configurations of `tools/verif/` are made for this: <!-- Claude 2026-11-19 KF-153, was: The five reference configurations -->

| | What it exercises |
|---|---|
| R1 | One cohort, a stable population, fertility and kinship, one thread: the regression test |
| R2 | Several cohorts read from a cohort file, with interpolation between them |
| R3 | Kinship with every kin type, and the individual file in the ego genealogy format |
| R4 | A sweep of separation in three steps, with the individual fertility file and its KEYS file |
| R5 | Education, and the individual file in the DemoCare format <!-- Claude 2026-11-19 KF-153, was: Inheritance, education, and the individual file in the DemoCare format --> |
| R6 | Inheritance under the Spanish rules, ego's heirs and decedents, with the cross-check of the two algorithms <!-- Claude 2026-11-19 KF-153 --> |
| R7 | Inheritance under the Catalan rules <!-- Claude 2026-11-19 KF-153 --> |

<!-- >>> Claude 2026-11-19 start KF-153 -->
`python3 tools/regression.py check` runs R1, R3, R5 and R6 with `kinfertcli` ([§2.8](#28-the-program-without-windows-kinfertcli))
and compares them with a reference kept by `python3 tools/regression.py baseline` from a build you
trust, on the same computer; `--all` runs the seven. It needs Python 3 and `lazbuild`, and no
screen. `tools/README.md` gives the details.
<!-- <<< Claude 2026-11-19 end -->

### 13.10 Reading the log of a fertility run

> **To write.** A walk through the log of the worked example, line by line, naming
> the lines that are ordinary progress, the lines that report the two target
> searches ([§8.8](#88-targets-iteration-and-adjusted-values)), the lines that report
> a verification check, and the lines that mean the run should be discarded. The
> verification messages are listed in `verification.txt`, which every run writes
> beside its output.

![Figure 13-19. A log with a verification message](img/fert-19-log-check.png)

> *Figure 13-19 to capture: a log containing one of the verification messages, with
> the error indicator red.*

### 13.11 A worked experiment from beginning to end

> **To write.** One experiment carried through completely, with the configuration
> file printed, the figures above taken from it, and the result discussed: for
> example the effect of the mean age at first union on completed fertility, in ten
> steps, in a stable population, with everything else held. Give the numbers the
> reader should obtain, so the example doubles as a check that a fresh build
> reproduces known results. The configuration file belongs in the repository beside
> the manual.

### 13.12 Checklist before trusting a fertility result

> **To write.** A short list, each item a question with a way of answering it: is
> the run a stable population run, and was that intended; did every sweep actually
> happen, or were the steps reset; did the target searches converge, and how far did
> they land; are the parities with no women where they are expected; is the number
> of women large enough for the quantity being read; was the random sequence fixed;
> and does the individual file agree with the aggregate tables.

---

## 14. Working with the kinship model

> **Status of this chapter.** As in chapter 13, the skeleton, the verified facts and
> the figure slots are in place and the didactic text is still to be written. Each
> section carries a note headed **To write**, and each figure slot names the file to
> drop into `docs/img/` and what the capture should show.

### 14.1 What the kinship model produces

> **To write.** What a reader gets at the end of a kinship run, stated before any
> option is described: for every ego, a genealogical tree of relatives, each with a
> kin type, a date of birth, a date of death where applicable, a union history and
> a number of children; and from those trees, either aggregate tables (how many kin
> of each type an ego has, at each age, and their characteristics) or one record per
> kin. Make the point that the kin network is a by-product of the fertility
> histories and inherits all their properties, so a question about kin is always
> also a question about fertility, nuptiality and mortality.

![Figure 14-1. A simulated kin network](img/kinship-01-network-example.png)

> *Figure 14-1 to capture: a small genealogy taken from an individual kinship file,
> drawn by hand or with a genealogy viewer reading the GEDCOM output, to show what
> one ego's tree looks like.*

### 14.2 What the kinship model needs from the fertility model

> **To write.** That **Kinship** cannot be run without the fertility machinery
> underneath ([§4.2](#42-model-type)), and what that means in practice: every
> parameter of chapter 13 is still in force and still shapes the result. Name the
> parameters whose effect on kin counts is largest, with the mechanism in one line
> each: the level of fertility (the number of siblings, children and cousins), the
> mean age at first union and the age pattern of childbearing (the age gaps between
> generations, so whether grandparents are alive), mortality (the survival of every
> ascendant), and separation and repartnering (half-siblings and step-kin).

### 14.3 Setting up a kinship run

> **To write.** The ordered path from a working fertility configuration to a working
> kinship configuration, with the figures below taken in sequence. State explicitly
> that it is better to settle the fertility side first, as in chapter 13, and only
> then turn kinship on, because a kinship run is far slower and a parameter mistake
> is much more expensive to discover.

![Figure 14-2. Model type with kinship on](img/kinship-02-model-type.png)

> *Figure 14-2 to capture: the Model type group with both Fertility and Kinship
> ticked.*

![Figure 14-3. The kinship population sizes](img/kinship-03-sizes.png)

> *Figure 14-3 to capture: the Number of Egos field on the Config window together
> with the Number of mothers / brides field on the LowLevel window, in one composed
> image if possible.*

![Figure 14-4. The kinship outputs chosen for a first run](img/kinship-04-outputs.png)

> *Figure 14-4 to capture: the Kinship group of the Outputs window with Kin
> Statistics and Kin Distribution ticked.*

### 14.4 The three population sizes

Three separate numbers decide how much is simulated. Confusing them is the commonest
way of producing a run that is either far too slow or too small to interpret.

| Parameter | On screen | Where | What it sizes |
|---|---|---|---|
| `NEGO` | **Number of Egos in the Kinship model** | Config window, per cohort | How many egos get a kin network. This is the sample size of every kinship result. |
| `NWOMEN` | *(number of women)* | Config window, per cohort | How many women the fertility model simulates for that cohort's aggregate fertility tables. |
| `NUMBER_WOMEN` | **Number of mothers / brides for the kinship model** | LowLevel window, for the run | The size of the pools of possible mothers and possible brides from which the backward algorithm draws. It also sets the number of women used inside the separation search ([§8.8.2](#882-the-separation-target)). |

> **To write.** How to choose each of the three: what precision `NEGO` buys for a
> rare kin type as against a common one, why the pool size matters for the
> independence of the drawn ancestors, and the running time and memory each one
> costs. Give a small table of sensible starting values for a first exploratory run,
> for a working run, and for a run intended for publication.

### 14.5 Choosing which kin to simulate

> **To write.** The kin-type list of [§9](#9-kin-taxonomy-reference) and the dialog
> that selects from it: what is gained by restricting the set (speed, memory,
> smaller output files) and what is lost (a kin type not simulated is absent from
> every table and from the inheritance resolution, not merely unreported). Note that
> the selection interacts with the inheritance sets of
> [§6.5](#65-inheritance), which can only ever be subsets of what was simulated.

![Figure 14-5. The kin selection dialog](img/kin-selection.png)

> *Figure 14-5: the Select kin to simulate dialog. This is the same capture as the
> one listed for §9 in the screenshot register.*

### 14.6 The backward algorithm, and when the choice matters

The kin network is built by reconstructing ego's ancestors, and five algorithms for
choosing a reference child's mother are available. They are selected by
`MOTHER_ALGORITHM` in the configuration file, or by the checkboxes of the Utiles
window when the configuration file is silent; the configuration file wins when it
names one.

| Value | Name in a configuration file | What it is |
|---|---|---|
| 0 | `KINFERT` | KinFert's own algorithm, the default, and the one the published results rest on. |
| 1 | `BACKFOR` | Le Bras's original algorithm. |
| 2 | `BACKFOR_MIXED` | The same, with the mother taken from the pool of mothers rather than simulated afresh. |
| 3 | `CAMSIM_1987` | The first published CAMSIM algorithm. |
| 4 | `CAMSIM_1993` | The second, with `CAMSIM_1993_ANY_AGE_UNION` deciding whether the mother's age at union is drawn without an upper bound (the default) or bounded by the age at childbearing already selected. |

The four alternates exist so that the five can be run on one configuration and
compared.

> **To write.** For a reader who has to choose: what the five differ in, in
> demographic terms rather than in code; which results are sensitive to the choice
> and which are not; and the recommendation, which is to use `KINFERT` unless the
> point of the exercise is the comparison itself.

![Figure 14-6. The algorithm checkboxes](img/kinship-06-mother-algorithm.png)

> *Figure 14-6 to capture: the group of the Utiles window holding the five
> algorithm checkboxes and the unbounded age at union option.*

### 14.7 Cohorts, and checking that the ranges are wide enough

> **To write.** Why a kinship run reaches well outside the cohorts asked for: ego's
> grandparents were born two generations before ego and ego's great-grandchildren
> two generations after, so the program must index birth years and grooms' ages over
> a much wider span than First to Last. Explain the two diagnostics, what a
> complaint from either one means, and what to do about it. The coverage report is
> the authority: in a stable population run it names the two constants that size the
> bride and groom pools, and in a run with regimes by cohort a failure means the
> range computed in `initMotherhood` is wrong rather than a constant being too
> small.

![Figure 14-7. The child and groom coverage graph](img/kinship-07-graph-child-groom.png)

> *Figure 14-7 to capture: the Child / Groom tab of the Graphs window after a
> kinship run, with the accessed range well inside the available one.*

![Figure 14-8. The coverage report in the log](img/kinship-08-coverage-report.png)

> *Figure 14-8 to capture: the index coverage lines of the log, from a run where
> some unions were not found, so the advice text is visible.*

### 14.8 The aggregate kinship tables

> **To write.** The tables of [§6.4](#64-kinship-outputs) grouped by the question
> they answer: how many kin of each type (Kin Statistics, Kin Distribution, Kin
> Relative Distribution, number of kin by age of ego); how old they are (Kin Age
> Distribution, Ages Fathers and Sons); and the union life table. For each, the
> layout of the file, the unit of observation, the denominator, and one worked
> reading of a few cells. Say which tables are the ones to check first, and what an
> implausible value looks like in each.

![Figure 14-9. A kin distribution table as written](img/kinship-09-table-output.png)

> *Figure 14-9 to capture: one kinship result file open in a spreadsheet, showing
> the layout and the header rows.*

![Figure 14-10. Kinship results in the Graphs window](img/kinship-10-graph-outputs.png)

> *Figure 14-10 to capture: the Outputs: kinship tab of the Graphs window.*

### 14.9 The individual kinship file and its three formats

One record per kin can be written instead of, or beside, the aggregate tables. The
format is chosen with **File format** (`KINSHIP_INDIV_FORMAT`):

| Value | Format | Intended use |
|---|---|---|
| 0 | ego genealogy | KinFert's own layout, one row per kin of each ego, with the optional fields of [§6.4.1](#641-optional-per-kin-fields). The usual choice for statistical analysis. |
| 1 | DemoCare | The layout expected by DemoCare. |
| 2 | GEDCOM | The genealogical interchange format, readable by genealogy software. |

> **To write.** Which format to choose for which purpose, and what each one keeps
> and drops. For the ego genealogy format: how the rows of one ego hang together,
> how to identify ego's own row, and how to join the file to the fertility
> microdata of the same run. For DemoCare and GEDCOM: what the receiving program
> expects and what is lost in the conversion. Then the practical matters: the
> optional per-kin fields and the cost of each, the caps on unions and births per
> record, the size of the files, and compression. Finish with a worked read into a
> statistical package and a check against the aggregate tables of the same run.

![Figure 14-11. The individual kinship options](img/kinship-11-indiv-options.png)

> *Figure 14-11 to capture: the Individual results row of the Kinship group with the
> File format combo open, showing the three formats.*

![Figure 14-12. The optional per-kin fields](img/kin-output-fields.png)

> *Figure 14-12: the Select optional fields dialog. This is the same capture as the
> one listed for §6.4.1 in the screenshot register.*

![Figure 14-13. The first records of an individual kinship file](img/kinship-13-indiv-file.png)

> *Figure 14-13 to capture: the head of an individual kinship file in the ego
> genealogy format, enough rows to show two complete egos.*

**Which kin each format writes.** Each format keeps its own set of kin types, and switching the
format in the Outputs window swaps the set shown by **Select kin to simulate**: the ego genealogy
set (`OUTPUT_KINTYPES_STD`) and the DemoCare set (`OUTPUT_KINTYPES_DEMOCARE`). Only the set of
the format in use is saved in the configuration file, as `OUTPUT_KINTYPES`; the other returns to
its default when the program is restarted. The program simulates every kin type needed to reach
the ones asked for (asking for grandchildren brings in children and partners). The ego genealogy
file then writes only the kin types asked for; the DemoCare file writes every kin simulated.

**Which fields each format writes.** The optional fields of
[§6.4.1](#641-optional-per-kin-fields) belong to the ego genealogy format. For DemoCare, the same
button opens a smaller dialog with one choice, short or long records (`DEMOCARE_LARGE_FIELDS`).
<!-- >>> Claude 2026-11-12 start  KF-031 -->
GEDCOM has no dialog: its records have a fixed content, described below.
<!-- GEDCOM has no dialog; its writer is not implemented, and a GEDCOM request writes the ego
genealogy format instead, with a line in the log. -->


<!-- >>> Claude 2026-11-12 start  KF-031 -->
**The GEDCOM file.** The file is named after the run, with the extension `.ged`, and follows
GEDCOM 5.5.1 in its lineage-linked form, encoded in UTF-8. It can be opened by genealogy programs
such as Gramps, which reads the files of the test runs with no error. It writes the same people as
the ego genealogy file: the kin types asked for, with the non-biological kin when
`NON_BIO_KIN` is on.

- Each ego's network is a separate tree. The surname of every person of a network is `Tree n`,
  where n is the family number of the other formats, and the given name is the kin type and the
  KinFert identifier, for instance `mother 11 /Tree 1/`. The identifier is also written as a
  reference number (`REFN`).
- A person record (`INDI`) gives the sex, the date of birth and, when the person has died in the
  simulation, the date and age at death. Dates are written as day, month and year, converted from
  KinFert's decimal years; dates after the date of the run are kept, since every life is simulated
  to its end.
- A family record (`FAM`) is a union. It names the husband and the wife when they are written, and
  the children who are written, by date of birth. The start of the union is a marriage event
  (`MARR`), whatever the type of union, and an end by separation a divorce event (`DIV`); an end by
  widowhood needs no event, since it is the death of a spouse.
- A family is written whenever one of its spouses or one of its children is written. Brothers and
  sisters asked for without their parents are therefore still linked to each other, through a
  family with no husband or wife.
- With a key (several runs written to one file), every identifier starts with `K` and the key, so
  that the runs do not share identifiers.

The education level, the inheritance fields and the other optional fields of the ego genealogy
format are not written.

**Ids in the ego genealogy file.** The columns `idFather`, `idMother` and `idPartners` follow one
rule:

| Value | Meaning |
|---|---|
| id above 0 | a simulated person |
| `0` | no such kin: in practice, no partner because there is no union |
| `-1` | the kin existed but was not simulated: the parents of a grandparent or of ego's partner, or the partner of a kin with no descendants (a grandchild, a nephew or niece, a cousin) |

A simulated person has a row of the file only if his or her kin type is written, so an id above 0
may point to no row: for instance the partner of a child, when only children and grandchildren are
written, appears as the father or mother of a grandchild. The id is kept all the same, since it
still says that two grandchildren have the same parent. In R, `df$idFather %in% df$id`, within a
family, says which fathers have a row. **Include non bio kin** (`NON_BIO_KIN`) writes the partners of
the selected kin, which gives most of these persons a row.

Ages follow the numeric rule of the program: `-1` means not defined, as `ageUnion` and `ageEndUnion`
for a person never in union, or `ageEndUnion` for a union still running.

Until November 2026 the parents of a grandparent and of ego's partner were written as `0`.


#### 14.9.1 The DemoCare format and its link file

The DemoCare format describes each ego's network at one reference moment, when ego reaches the
reference age, as two comma separated files:

- `<root>_indKin.txt`, one row per person of the network, and
- `<root>_indKin_link.txt`, one row per link between two persons of that file.

When a sweep writes a KEYS file, both files start each row with the key
([§13.6](#136-reading-the-results-of-a-sweep)).

**The persons file.** The reference age is the age in ego's own row (50 in the reference runs).
The short record has nine columns:

| Column | Content |
|---|---|
| `idFamily` | Number of the network, one per ego |
| `id` | Number of the person |
| `sex` | Sex |
| `age` | Age of the person at the reference moment, or the age at which the person enters ego's network if later (birth, or union with a member) |
| `ageDef` | Age at death, in whole years |
| `status` | Educational level, empty when education is off |
| `tickIn` | Years after the reference moment at which the person enters the network: 0 for anyone already in it |
| `tickOut` | Years after the reference moment at which the person dies |
| `ego` | TRUE on ego's own row |

The long record adds seven columns: `partnershipStatus`, the union state of the person when ego
is at the reference age (`neverInUnion`, `firstUnion`, `secondUnions`, `widow`, `separated`, or
`dead` for a person no longer alive); `cohort`, the year of birth; `cohortRegDem`, the cohort
whose regime simulated the person; `relative`, the kin type; `byUnion`, TRUE for a person who
belongs to the network through a union rather than by birth; `ageAtTickZero`, the age the person
has, or would have, at the reference moment (negative for a person born later); and `nChildren`,
the number of children of the person.

**A relative who died before ego reached the reference age is not written**, since that person
is not part of the network at that moment, and no link points to such a person.

**The link file** has four columns, `id`, `idLink`, `linkType` and `idFamily`. Type `M` links a
person to each partner (one row per union, from each side); type `D` links a mother to a child or
grandchild of ego. Every `id` and `idLink` is a person of the persons file, so the two files can
be joined without loose ends.

### 14.10 Inheritance

> **To write.** Inheritance as a use of the kin network rather than a separate
> model: the two questions the module answers (who inherits from a given relative,
> and from whom does ego inherit), the succession rules applied, the two options that
> ask for them and the kin set each needs, and the two rule sets, Spain and Catalonia. <!-- Claude 2026-11-18 KF-235, was: and the two sets that restrict the answer. Explain the three partner options and what each does to the shares. --> Say what the output looks like, both in the aggregate and in the
> per-kin fields. The rules as implemented are documented at length in the header of
> `inheritance.pas`; summarise them here rather than repeating them. State plainly
> which parts are verified and which are not, with a pointer to the verification
> plan.

![Figure 14-14. The inheritance options](img/outputs-inheritance.png)

> *Figure 14-14: the Inheritance group of the Outputs window. This is the same
> capture as the one listed for §6.5 in the screenshot register.*

<!-- >>> Claude 2026-11-18 start KF-235 -->
![Figure 14-15. The inheritance fields](img/kin-output-fields.png)

> *Figure 14-15: the Select optional fields dialog, where the eight inheritance fields are
> chosen. Same capture as for §6.4.1. The dialog of the set of possible heirs is gone.*
<!-- <<< Claude 2026-11-18 end -->

### 14.11 Multithreading and running time

> **To write.** What a kinship run spends its time on, which phases can be run in
> parallel ([§6.6](#66-multithreading)), and what to expect from more threads. The
> reproducibility question belongs here too: say clearly what is guaranteed and what
> is not when **Same Random Sequence** and multithreading are combined, and advise
> running single-threaded for any result that has to be reproduced exactly. Give
> rough timings from a real machine, with the machine named, for a small, a medium
> and a large run.

![Figure 14-16. The multithreading options](img/kinship-16-multithreading.png)

> *Figure 14-16 to capture: the Multithreading group of the Outputs window.*

![Figure 14-17. Progress during a long kinship run](img/kinship-17-progress.png)

> *Figure 14-17 to capture: the main window during a kinship run, with the progress
> bar part way and the log showing the running count of ego trees.*

### 14.12 A worked kinship experiment from beginning to end

> **To write.** One experiment carried through completely, with the configuration
> file printed and the figures taken from it: for example the number of living
> grandparents at age 10 under two mortality levels, with everything else held. Give
> the numbers the reader should obtain, so that the example doubles as a check on a
> fresh build. The configuration file belongs in the repository beside the manual.

### 14.13 Checklist before trusting a kinship result

> **To write.** A short list, each item a question with a way of answering it: did
> the coverage report and the Child / Groom graph show the ranges to be wide enough;
> was every kin type the result depends on actually in the simulated set; is `NEGO`
> large enough for the rarest kin type being reported; which mother algorithm ran,
> and was that intended; was the run multithreaded, and does the result need to be
> reproducible; do the aggregate tables and the individual file agree; and did the
> fertility side of the same run pass the checklist of
> [§13.12](#1312-checklist-before-trusting-a-fertility-result).

---

<!-- >>> Claude 2026-11-13 start  KF-179 -->
### 14.14 Input files for DemoKin and Socsim

A kinship run can write the files needed to run the same population in DemoKin (the matrix
kinship models of Caswell) or in Socsim (a microsimulation), both through their R packages, so
that their kin counts can be compared with those of KinFert. Two check boxes of the Outputs window
ask for them, **DemoKin input** (`DEMOKIN_INPUT`) and **Socsim input** (`SOCSIM_INPUT`). They are
enabled only when the kinship model is selected, and only for a stable population (no cohort
file): the rates written are constant (see the end of this section for rates that change over
time). With a cohort file, or without the children of ego in the
kin to simulate (the births of the egos are read from their children), nothing is written and a
line in the log says why.

**The rates.**
- Fertility: the births and the exposure (woman-years, while alive, whatever the marital state) of
  the female egos of the run, by single year of age from 0 to 110, and by age and parity, with
  parities 0 to 5, the last open. A woman's parity is k from her k-th birth to the next one, and a
  birth is counted at the parity she had before it. fx, the births of both sexes per woman-year,
  and mx, the same by parity, are births divided by exposure.
- Mortality: the survival probabilities px = l(x+1)/l(x) of the life tables KinFert used for women
  and men, with px = 0 at age 110, which closes the table.
- The proportion of girls at birth is the one KinFert uses; the one observed among the births of
  the egos is given for comparison.

**The DemoKin file**, `<name>_DemoKin.zip`, contains `rates_age.csv` (age, exposure, births, fx,
px_women, px_men), `rates_age_parity.csv` (age, parity, exposure, births, mx), `info.txt` (total
fertility, life expectancy, number of female egos) and `run_demokin.R`. The script runs two models
on the same rates: the age model of Caswell (2019), `kin()`, with fx; and the age by parity model of
Caswell (2020), `kin_multi_stage(..., parity = TRUE)`, with the probabilities of a birth in the year
u = m / (1 + 0.5 m) (Caswell 2020, equation 37). It writes the kin by age of ego of both models
(`demokin_age.csv`, `demokin_parity.csv`) and prints the living kin at ages 0, 30 and 65.
<!-- >>> Claude 2026-12-01 start  KF-269 in the manual
The
conversion of rates into probabilities gives the parity model slightly fewer births than the age
model (about 4 per cent at a total fertility of 2).
-->
The conversion of rates into probabilities would give the parity model slightly fewer births than
the age model (about 4 per cent at a total fertility of 2), so the script scales the probabilities
age by age to give the births of the age rates.
<!-- <<< Claude 2026-12-01 end -->

<!-- >>> Claude 2026-12-01 start  KF-267, KF-268 and KF-269 in the manual
**The Socsim file**, `<name>_Socsim.zip`, contains the supervisory file `<name>.sup` (one segment
of 300 years, no marriage, father drawn at random, no minimum birth interval, no heterogeneity of
fertility, the proportion of boys of KinFert), the rate files `rates/fert` (monthly birth rates
fx / 12), `rates/mort` (monthly death probabilities 1 - px^(1/12), women and men) and
`rates/marriage` (none), `rates_age.csv`, and `run_socsim.R`. In a Socsim rate file each line
`y m r` gives the rate r up to y years and m months, so the rate of age x is written on the line
`x+1 0`. The script builds the initial population, a stable population with these rates of about
20,000 persons (`presim.opop`, and an empty `presim.omar`), then runs Socsim with `rsocsim`.
-->
**The Socsim file**, `<name>_Socsim.zip`, contains two supervisory files, `<name>.sup` (no minimum
birth interval and no heterogeneity of fertility, so that the births of a woman are a Poisson
process at the rates of her age) and `<name>_het.sup` (a minimum birth interval of 12 months,
`bint 12`, and heterogeneous fertility, `hetfert 1`), both with one segment of 300 years, no
marriage, the father drawn at random and the proportion of boys of KinFert. It also contains the
rate files `rates/fert` (monthly birth rates fx / 12), `rates/mort` (monthly death probabilities
1 - px^(1/12), women and men) and `rates/marriage` (none), `rates_age.csv`, and `run_socsim.R`.
In a Socsim rate file each line `y m r` gives the rate r up to y years and m months, so the rate of
age x is written on the line `x+1 0`.

The script builds the initial population, a stable population with these rates (`presim.opop`,
and an empty `presim.omar`), large enough that about 15,000 women are born 100 to 200 years after
the start, where the egos of [chapter 15](#15-comparing-kinfert-counts-of-kin-with-demokin-and-socsim)
are taken: between 20,000 and 1,000,000 persons, more when the rates imply a declining population.
It then runs Socsim with `rsocsim` on each supervisory file, each in its own R process (a second
simulation in the same R session can hang) and in a temporary folder of the computer, from which
the results are copied back (in a folder kept in step by Google Drive or a similar service, the
population file can be left empty). With heterogeneous fertility Socsim loses some births, and the
total fertility of the second run comes out 2 to 6 per cent low; the script then scales its birth
rates by the ratio of the total fertility of KinFert to the one realised and runs it again
(`fertility_calibration.txt` records the two runs).
<!-- <<< Claude 2026-12-01 end -->

In a test run (cohort 2000, default regime, 4,000 egos), Socsim run on these files reproduced the
total fertility (2.07 against 2.05 in KinFert) and the female life expectancy (80.1 against 80.0)
over its last 100 years.
<!-- <<< Claude 2026-11-13 end -->
<!-- >>> Claude 2026-11-13 start  KF-180 -->

**Rates that change over time (not implemented).** With a cohort file, KinFert does not write these
files. Doing so would be possible, and anyone who needs it can follow these lines.
- DemoKin (`kin(..., time_invariant = FALSE)`) and Socsim (a supervisory file with one segment per
  calendar year, each with its own rate files, as rsocsim builds for national rates) both take
  period rates, by age and calendar year. KinFert's regimes are defined by cohort, so the rate at
  age a in year t is the rate at age a of the cohort born in t − a.
- Survival comes from the life tables of each cohort. The fertility rates by age and parity are an
  output of the fertility model: they would come from a fertility-only simulation of a sample of
  women of each cohort of the cohort file, which needs no kin network.
- The years run from the first cohort of the cohort file (before it the rates are constant, which
  matches the stable start of DemoKin and Socsim) to the year of birth of the last ego plus 110.
- With a cohort file, KinFert takes the number of women born in each cohort from the column NWOMEN.
  DemoKin and Socsim instead derive cohort sizes from their own fertility rates, so the kin of the
  three programs agree only if NWOMEN is consistent with the fertility rates. DemoKin can be given
  the KinFert cohort sizes through its optional population matrix `n`; Socsim cannot.
<!-- <<< Claude 2026-11-13 end -->

<!-- >>> Claude 2026-12-01 start  chapter 15, comparison with DemoKin and Socsim (first written as section 14.15) -->
---

## 15. Comparing KinFert counts of kin with DemoKin and Socsim

This chapter compares the kin of KinFert with those that DemoKin and Socsim compute from the same
rates, for five demographic regimes going from natural fertility to very low fertility. The files
described in [§14.14](#1414-input-files-for-demokin-and-socsim) make the comparison possible: the
three programs share the same fertility and mortality by age, and differ only in the way they
distribute the births among women.

### 15.1 The two other models

**DemoKin** is an R package that implements the matrix kinship models of Caswell (2019, 2020). From
the fertility and survival rates by age of a population, it computes the expected (mean) number of
kin of each type, living and dead, of a woman (the *focal* individual) at each of her ages. The
model is deterministic: it works with means, not with individuals, and every woman of a given age
has the same fertility rate. The mother's age at the focal's birth is taken from the distribution
of the ages at childbearing in the stable population that the rates imply. The age model used here
(`kin()`) is a one-sex model: it counts the female kin of a woman through women, and has no
partners, since it has no unions.

**Socsim** is a stochastic microsimulation of a whole population, written at Berkeley from the
1970s (Hammel et al. 1976) and run today from R with the package `rsocsim`. It simulates
individuals month by month under the competing risks of birth, death and marriage, with rates by
age, sex and marital state, and keeps a register of all persons with their mother and father, from
which the kin of anyone can be read. Two of its options matter here: `hetfert`, which gives each
woman a multiplier of her birth rates (mean 1), and `bint`, a minimum interval between two births,
in months. The runs below have no marriage: the father of each child is drawn at random among the
men (`random_father`), so that the fertility of a woman depends only on her age, as in DemoKin.
This is why the comparison leaves out the partner: DemoKin has none by design, and these Socsim
runs have none either.

### 15.2 How the comparison is made

The folder [`model-comparison/`](../model-comparison/) of the repository contains the settings files
of the runs, the R script `compare_kin_models.R`, the DemoKin and Socsim scripts used for the plots
below, and a README that gives the steps to repeat the comparison.

1. **KinFert runs.** Five configuration files, one per regime, run one after the other from the
   collection file `COLLECTION_KDS_TFR5to1.TXT`. Each run is a stable population (no cohort file), with 21,000 egos (about
   10,100 to 10,300 female egos), the kin types up to first cousins, and the files of §14.14
   (`DEMOKIN_INPUT=ON`, `SOCSIM_INPUT=ON`).
2. **Rates.** From each run KinFert writes the fertility by single year of age of its female egos
   (births divided by woman-years lived, all marital states), which is the outcome of the
   fertility model, and the survival of the life tables used for women and men (§14.14). These
   rates are the only inputs of DemoKin and Socsim.
3. **DemoKin.** `run_demokin.R` runs the age model `kin()` on these rates.
4. **Socsim.** `run_socsim.R` builds an initial stable population large enough that about 15,000
   women are born in the years where the egos are taken, and runs Socsim for 300 years, twice on
   the same rates and initial population:
   - **Socsim (bint 0, hetfert 0)**: no minimum interval and no heterogeneity, so that the births
     of a woman are a Poisson process at the rates of her age, as DemoKin assumes;
   - **Socsim (bint 12, hetfert 1)**: a minimum interval of 12 months and heterogeneous fertility,
     the multiplier of each woman drawn independently of her mother's. Socsim then loses some
     births (the most fertile women are slowed down by the interval), so the script runs it a
     second time with the birth rates scaled to give the total fertility of KinFert (factors from
     1.027 to 1.065 in these runs; `fertility_calibration.txt` records them).

   The Socsim egos are 10,000 women drawn among those born at least 100 years after the start,
   so that the families of their mothers and grandmothers are simulated, and early enough to be
   followed to age 100.
5. **Counting.** The R script `compare_kin_models.R`, run from the folder of the KinFert runs,
   reads the three outputs and counts, for a female ego, her female kin through women, with the
   kin types of DemoKin: mother, maternal grandmother, daughters, granddaughters through
   daughters, older and younger sisters, older and younger maternal aunts, the daughters of these
   aunts (cousins), and the daughters of the sisters (nieces). As in DemoKin, the numbers at age x
   are means over the egos alive at x. It draws two plots per run: the living kin, and the kin
   ever born (alive at ego's birth or born later, the DemoKin definition), by age of ego.

DemoKin's age by parity model (Caswell 2020), which the files of §14.14 also allow, is left out
of this comparison.

### 15.3 The five regimes

The regimes are those of five cohorts of the cohort values used in the Spain, Sweden and Akan
runs, interpolated between rows when needed.

| Run | Regime | TFR | e0 women | NRR | r (per year) | Mean age at birth | PPR 2 to 3 | Female egos |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| KDS_1740 | Natural fertility, high mortality | 4.97 | 32.1 | 1.20 | +0.0063 | 29.2 | 0.90 | 10,340 |
| KDS_1867 | High fertility, falling mortality | 3.97 | 45.4 | 1.30 | +0.0088 | 30.2 | 0.84 | 10,301 |
| KDS_1898 | Early fertility decline | 2.99 | 50.1 | 1.07 | +0.0022 | 29.8 | 0.71 | 10,338 |
| KDS_1954 | Two-child family | 1.96 | 75.6 | 0.92 | -0.0031 | 28.2 | 0.36 | 10,137 |
| KDS_2100 | Very low fertility | 1.24 | 97.0 | 0.60 | -0.0180 | 27.8 | 0.17 | 10,172 |

TFR is the total fertility of the female egos (the sum of fx), NRR the net reproduction rate, r
the intrinsic growth rate of the stable population that these rates imply, and PPR 2 to 3 the a
priori parity progression ratio from the second to the third birth of women in union (the target
of the fertility model). The first three regimes give growing populations, the last two declining
ones. Contraception is absent in 1740 and 1867, used by 10 per cent of couples soon after the
first union in 1898, and by 38 to 46 per cent in 1954 and 2100, where the progression
beyond the second child falls to between a third and a sixth.

### 15.4 Living kin

![Living kin, KDS_1740](img/kds-1740-kin-living.png)

![Living kin, KDS_1867](img/kds-1867-kin-living.png)

![Living kin, KDS_1898](img/kds-1898-kin-living.png)

![Living kin, KDS_1954](img/kds-1954-kin-living.png)

![Living kin, KDS_2100](img/kds-2100-kin-living.png)

KinFert is drawn in black, DemoKin in red, Socsim in green (solid without heterogeneity, dashed
with it). The table gives the sum of the living collaterals (sisters, aunts, cousins and nieces,
older and younger) at age 30 of ego.

| Run | KinFert | DemoKin | Socsim (bint 0, hetfert 0) | Socsim (bint 12, hetfert 1) | KinFert / DemoKin |
| --- | ---: | ---: | ---: | ---: | ---: |
| KDS_1740 | 5.87 | 4.05 | 4.05 | 4.66 | +45% |
| KDS_1867 | 7.24 | 4.63 | 4.66 | 5.54 | +56% |
| KDS_1898 | 5.53 | 3.48 | 3.44 | 4.15 | +59% |
| KDS_1954 | 3.00 | 3.04 | 3.05 | 3.74 | -1% |
| KDS_2100 | 1.53 | 1.78 | 1.79 | 2.24 | -14% |

**Ascendants and descendants agree.** For the mother, the grandmother, the daughters and the
granddaughters, the four curves lie on top of each other in every regime, within a few per cent
(at age 30 of ego in KDS_1740, for instance, 0.49 living mothers in KinFert, DemoKin and Socsim,
and between 0.99 and 1.03 daughters). This is expected: the mean number of daughters depends only
on the mean fertility by age, and the survival of the mother and grandmother on the distribution
of the ages at childbearing, which the three programs share.

**Collaterals differ, for the reason known from DemoKin.** The number of sisters of a woman does
not depend only on the mean number of daughters of the mothers, but also on its variance, since a
woman is more likely to be born into a large family than into a small one. Among the daughters of
a cohort of women, without mortality, the mean number of sisters is given by Pearson's formula:

```text
sisters = E[D(D-1)] / E[D] = G + V/G - 1
```

where D is the number of daughters of a woman, G its mean and V its variance. In DemoKin, where
every woman of a given age has the same rates, the number of daughters is close to a Poisson
variable, V = G, and the number of sisters is G.

<!-- >>> Claude 2026-12-03 start  the paper of Demokin_Socsim_comparison -->
This was studied in the paper that goes with the GitHub project
[Demokin_Socsim_comparison](https://github.com/ddev2/Demokin_Socsim_comparison) (Devolder, under
review; its README gives a summary). The matrix model derives from the formulas of Goodman,
Keyfitz and Pullum (1974). For lateral kin these formulas need the fertility of ego's mother, a
woman known to have given birth to ego, and they use instead the fertility of all women of her
age. As the same authors explained in an addendum (Goodman, Keyfitz and Pullum 1975), this
assumes that the birth of ego says nothing about the other births of her mother, which is true for
a Poisson birth process and fails when births are spaced or when women differ in their capacity
to have children. In 32 scenarios run with the same rates, DemoKin and Socsim agree within about
1 per cent for sisters and cousins when births are independent; a minimum interval of 12 months
between births gives 8 to 15 per cent fewer lateral kin in Socsim, and differences in
fecundability between women give 15 to 48 per cent more. For sisters, the size of the difference
follows Pearson's formula, and cousins show practically the same relative difference.

The same mechanism explains the differences between KinFert and DemoKin here.
<!-- <<< Claude 2026-12-03 end -->
<!-- >>> Claude 2026-12-03 start  the sources of differences between women are in the next paragraph
In KinFert women differ: some never enter a
union or enter it late, some are or become sterile, fecundability varies between women, unions
end.
-->
Under natural or high fertility the variance of the number of children in KinFert is larger
than Poisson (see the next paragraph for why),
<!-- <<< Claude 2026-12-03 end -->
and KinFert has more sisters, between 45 and 59 per cent more collaterals at age 30 of ego in the
three regimes of high fertility. Aunts are the sisters of the mother, and cousins and nieces are the
daughters of aunts and sisters, so every collateral line carries the same excess. Under fertility
control, couples stop after their target number of children, family sizes gather around one or
two, and the variance falls below Poisson: KinFert then has fewer collaterals than DemoKin (14 per
cent fewer in KDS_2100). KDS_1954 lies close to the point where the two effects cancel.

<!-- >>> Claude 2026-12-03 start  why women differ more in KinFert than in Socsim -->
**Why women differ more in KinFert than in Socsim.** In Socsim without heterogeneity, the only
source of differences in the number of children is chance, what Caswell calls individual
stochasticity: all women of the same age have the same monthly probability of a birth, and they
end with different numbers of children by chance alone. With `hetfert`, each woman also receives
a multiplier of her birth rates, drawn at her birth and not inherited from her mother, whose
distribution, a beta law according to the Socsim documentation, has a mean of 1 and a standard
deviation of about 0.65 (Devolder, under review). `bint` adds a minimum interval between births.
In KinFert the births of a woman come from a model of the reproductive process (chapter 8), and
women differ in more ways than chance:

- **fecundability**: a relative level drawn once for each woman from a beta law of mean 0.23 and
  standard deviation 0.12 ([§8.2.1](#821-fecundability-and-its-heterogeneity)), the counterpart of
  the multiplier of Socsim;
- **age at permanent sterility**, drawn for each woman from an age schedule of sterility (Leridon
  2008 or KinFert's own, [§5.2](#52-sterility)): a few women are sterile before they start a
  union, while others are still fecund in their forties;
- **union**: some women never enter a union, and the others enter it at ages drawn from a
  schedule with a standard deviation of about five to seven years ([§8.3](#83-nuptiality)), so
  that the time spent in a union during the fertile ages differs between women;
- **the end of unions** by separation or widowhood, and the time before a new union, if any;
- **the non-susceptible period** after each conception: the pregnancy, possibly ending in an
  intrauterine death, and a postpartum amenorrhea of variable length (Lesthaeghe and Page),
  shortened when the child dies ([§8.2.2](#822-infant-death-and-the-birth-interval));
- **contraception**, used by some couples only, to space births or to stop once they have the
  number of children they want (the parity progression ratios,
  [§8.8.1](#881-the-parity-progression-ratio-target)).

The first four widen the range of family sizes. The non-susceptible period, which Socsim
represents only through `bint`, and stopping narrow it. Under natural fertility the first group
prevails, and KinFert has more variance than Socsim with `hetfert`; under fertility control,
stopping prevails, and Socsim has nothing equivalent.
<!-- <<< Claude 2026-12-03 end -->

**Socsim without heterogeneity is very close to DemoKin.** The totals of collaterals agree within
about 1 per cent in all five regimes, as they should, since both programs give every woman of the
same age the same rates. The split between older and younger kin differs a little: Socsim has
slightly more older kin (older sisters 1 to 6 per cent more at age 30 of ego, and also the daughters
of older aunts and of older sisters) and slightly fewer younger kin (younger sisters 3 to 6 per
cent fewer), in the growing and in the declining populations alike. The likely reason is the time
step of DemoKin. In its age model a sister born while the mother is in the same year of age as at
ego's birth is counted among the younger sisters, whereas in Socsim, which runs month by month,
such a sister is born before ego about as often as after. Population growth affects both programs
in the same way, since DemoKin takes the mother's age at the focal's birth from the stable
population and Socsim simulates that population.

**Socsim with heterogeneity misses KinFert in both directions.** The fertility multiplier adds
variance to the number of children, so this run has more collaterals than DemoKin in every regime
(15 to 26 per cent more at age 30 of ego). Under natural fertility this goes in the direction of
KinFert, but not far enough (4.66 collaterals against 5.87 in KDS_1740): a multiplier of the rates
gives less variance than the differences between women that KinFert simulates. Under fertility
control it goes the wrong way: in KDS_2100, where KinFert has fewer collaterals than DemoKin,
Socsim with heterogeneity has the most of all four models (2.24, against 1.53 in KinFert, 46 per
cent more). Socsim has no model of fertility control: in these runs the births of a woman depend
on her age, her rates and her multiplier, and not on the number of children she already has, so
nothing reduces the variance of family size below Poisson.

### 15.5 Kin ever born

The plots of kin ever born (living kin plus the kin who died after ego's birth, the DemoKin
definition) show the same pattern: the four models agree for the direct line, and differ for the
collaterals in the same direction and by about the same amounts as for the living kin.

![Kin ever born, KDS_1740](img/kds-1740-kin-everborn.png)

![Kin ever born, KDS_1867](img/kds-1867-kin-everborn.png)

![Kin ever born, KDS_1898](img/kds-1898-kin-everborn.png)

![Kin ever born, KDS_1954](img/kds-1954-kin-everborn.png)

![Kin ever born, KDS_2100](img/kds-2100-kin-everborn.png)

### 15.6 In short

KinFert and the two models that work from fertility rates by age agree for the direct line and
differ for the collaterals, where the variance of family size matters. The direction of the
difference depends on the regime: KinFert has more collaterals under natural fertility, where women
differ in their capacity to have children, and fewer under fertility control, where couples stop at
a target size. A model of heterogeneity such as `hetfert` can only add variance, so it can move
toward KinFert under natural fertility but not under fertility control.
<!-- <<< Claude 2026-12-01 end -->

<!-- >>> Claude 2026-12-01 start  chapters renumbered after the new chapter 15
## 15. Troubleshooting
-->
---

## 16. Troubleshooting
<!-- <<< Claude 2026-12-01 end -->

- **The error indicator is red after a run.** The last run logged errors; read the
  **Log** and **Save output log** for details.
- **A range-check / overflow / I-O error stops the run.** The shipped build has
  range, overflow and I/O checks enabled ([§2.4](#24-compiler-options-used)), so
  bad input or an out-of-range year often surfaces as an exception rather than a
  silent wrong number. Check the cohort/year ranges and the parameter values.
- **The Child/Groom graph shows the range being hit at its edges.** The configured
  span of birth years or grooms' ages is too narrow for the backward algorithm;
  widen the cohort range. (This is exactly what the state arrays in
  [§8.6](#86-the-kinship-algorithm) monitor.)

- **The log says that a configuration file was not run.** The lines beginning
  `===> ERROR:` above it name each fault: an unknown line, a misspelt logical value, or a value
  outside its range. Correct the file and read it again ([§10.1](#101-configuration-command-file)).
- **The log ends with STOPPED rather than FINISHED.** The run did not reach its end; the lines
  above say why, and the output files of that run are incomplete.

- **No output appears.** Make sure an **Output directory** is set and at least one
  output is ticked in the Outputs window.
- **Microdata files are huge.** Tick **Compress (ZIP) microdata files**, reduce
  **Number of Egos**, or cap unions/births per record.

---

<!-- >>> Claude 2026-12-01 start  chapters renumbered after the new chapter 15
## 16. Appendices
-->
## 17. Appendices
<!-- <<< Claude 2026-12-01 end -->

### Appendix A: Parameter glossary (demographic regime)

The per-cohort regime scalars (enumeration `paramDemReg_double`) map to the Config
labels as follows:

| Internal regime name | Config name | Label |
|---|---|---|
| `e0_women`, `e0_men` | `LIFE_EXPECTANCY_AT_BIRTH_WOMEN/MEN` | e0 women / men |
| `propFinalCelibacyLow`, `…High` | `EVER_INUNION_PROP`, `…_HIGH` | Prop. ever in union (women) |
| `propFinalCelibacyMen` | `EVER_INUNION_PROP_MEN` | Prop. ever in union (men) |
| `meanAgeUnionWomenLow`, `…High` | `MEAN_AGE_UNION`, `…_HIGH` | Age first union (women) |
| `meanAgeUnionMen` | `MEAN_AGE_UNION_MEN` | Age first union (men) |
| `stdnupt` | `STD_DEV_AGE_UNION` | Std dev age at union |
| `effContBeforeUnion` | `EFF_CONTRACEP_BEFORE_UNION` | Efficacy before first union |
| `meanTimeContraceptionAfterUnionHigh` | `CONTRACEP_TIME_AFTER_FIRST_UNION` | Contraception time after union |
| `propContraceptionAfterUnion` | `PROP_CONTRACEP_AFTER_FIRST_UNION` | Prop. waiting |
| `freqSeparation` | `SEPARATION` | Frequency separation |
| `rel_risk_2Separation` | `SECOND_SEPARATION_REL_RISK` | 2nd-union separation rel. risk |
| `repartnering_men_par`, `…_women_par` | `REPARTNERING_MEN/WOMEN` | Repartnering after separation |
| `repartnering_wid_men_par`, `…_women_par` | `REPARTNERING_WID_MEN/WOMEN` | Repartnering after widowhood |
| `amenorrhea_alpha`, `amenorrhea_beta` | `AMENO_ALPHA/BETA` | Lesthaeghe–Page α, β |
| `amenorrhea_alpha_high` | `AMENO_ALPHA_HIGH` | α at the last step of a sweep <!-- Claude 2026-11-10 --> |
| `propWomenAtBirth` | `PROP_WOMEN_AT_BIRTH` | Proportion girls at birth |

Iteration-step counts and the cohort range (`runtimeParam_longint`): `nStepsUnion_mean/prop/Dev`,
`nStepsAmeno`, `nStepsContrFert`, `nStepsSeparation`, `nStepsContrUseAfterUnion`, and the cohort
range and number of women.

### Appendix B: Key constants

From `Declarations.pas` (defaults built into the program):

| Constant | Value | Meaning |
|---|---|---|
| `kNbLunarMonths` | 12 | Lunar months per year (the time step). |
| `kMinAgeLife … kMaxAgeLife` | 0 … 130 | Age span of life. |
| `kMinAgeFert … kMaxAgeFert` | 10 … 59 | Reproductive ages. |
| `kMinAgeUnion … kMaxAgeUnion` | 10 … 79 | Ages at union. |
| `kMinAgeUnion_men` | 14 | Minimum age at union for men (= women + 4). |
| `kMaxParityInput` | 9 | Maximum input parity for PPRs. |
| `kMaxShownDurationUnion` | 49 | Max union duration shown in tables. |
| `kMaxDurationContraceptionUnionInMonths` | 120 | 10 years, in lunar months. |

<!-- >>> Claude 2026-11-15 start KF-218 -->
Other limits a user can meet:

| Constant | Value | Meaning |
|---|---|---|
| `kMaxNbChildren` | 50 | Largest number of children of one woman (one per reproductive age). |
| `kMaxNbChildrenCalc` | 15 | Highest parity for which a parity progression ratio is computed. |
| `kMaxNbUnion` | 30 | Largest number of unions of one person. |
| `kMinAgeUnion_women … kMaxAgeUnion_women` | 10 … 74 | Ages at union of women. |
| `kMinAgeUnion_men … kMaxAgeUnion_men` | 14 … 79 | Ages at union of men. An age drawn for a man is never below 14: draws that fall below are set to exactly 14 (KF-183). |
| `kMaxDiffAgeUnion_men_olderWomen` | 20 | A man enters a union with a woman at most this number of years older. |
| `kMaxDiffAgeUnion_women_olderMen` | 30 | A woman enters a union with a man at most this number of years older. In a stable population run the range of groom cohorts follows from these two constants; the log says when a union falls outside it. |
| `kMaxThreadsUsed` | 1024 | Largest value of `MAX_THREADS`. |
<!-- <<< Claude 2026-11-15 end -->

**Allowed ranges.** The table `kParameterRange` in `Declarations.pas` gives the range of each
parameter below. A configuration or cohort file with a value outside it is refused
([§10.1](#101-configuration-command-file)); a value typed in a window is brought back within it.

| Parameter | Lowest | Highest |
|---|---|---|
| `NSTEP_CONTRACEPTION` | 1 | 50 |
| `NWOMEN` | 100 | 1 000 000 |
| `NEGO` | 100 | 1 000 000 |
| `LIFE_EXPECTANCY_AT_BIRTH_WOMEN` | 20 | 112 |
| `LIFE_EXPECTANCY_AT_BIRTH_MEN` | 20 | 112 |
| `MEAN_AGE_UNION` | 15 | 40 <!-- Claude 2026-11-14 KF-032, was 10 to 59 --> |
| `MEAN_AGE_UNION_HIGH` | 15 | 40 <!-- Claude 2026-11-14 KF-032, was 10 to 59 --> |
| `NSTEP_UNION_MEAN` | 1 | 50 |
| `EVER_INUNION_PROP` | 0 | 1 |
| `EVER_INUNION_PROP_HIGH` | 0 | 1 |
| `NSTEP_UNION_PROP` | 1 | 50 |
| `STD_DEV_AGE_UNION` | 1 | 20; the value -1, the default, is also accepted: the standard deviation is then computed by the program from `MEAN_AGE_UNION` <!-- Claude 2026-11-14 KF-032, was 1 to 100; Claude 2026-11-15 KF-205 --> |
| `NSTEP_UNION_STDDEV` | 1 | 50 |
| `MEAN_AGE_UNION_MEN` | 15 | 40 <!-- Claude 2026-11-14 KF-032, was 10 to 69 --> |
| `EVER_INUNION_PROP_MEN` | 0 | 1 |
| `SEPARATION` | 0 | 1 |
| `SEPARATION_ADJUSTED` | 0 | 1 |
| `NSTEP_SEPARATION` | 1 | 50 |
| `SECOND_SEPARATION_REL_RISK` | 0 | 10 |
| `REPARTNERING_WOMEN` | 0 | 1 |
| `REPARTNERING_MEN` | 0 | 1 |
| `REPARTNERING_WIDOWHOOD_WOMEN` | 0 | 1 |
| `REPARTNERING_WIDOWHOOD_MEN` | 0 | 1 |
| `AMENO_ALPHA` | -5 | 1 <!-- Claude 2026-11-10 --> |
| `AMENO_ALPHA_HIGH` | -5 | 1 <!-- Claude 2026-11-10 --> |
| `AMENO_BETA` | 0 | 2 <!-- Claude 2026-11-10 --> |
| `NSTEP_AMENORRHEA` | 1 | 50 |
| `ZERO_FIXED_AMENORRHEA_` | 0 | 43 <!-- Claude 2026-11-16 KF-193: the table of amenorrhea can give 43 lunar months at most; 44 to 100 were accepted and simulated as 43 --> |
| `EFF_CONTRACEP_BEFORE_UNION` | 0 | 1 |
| `CONTRACEP_TIME_AFTER_FIRST_UNION` | 0 | 8 |
| `NSTEP_CONTRACEP_BEFORE_FIRST_CHILD` | 1 | 50 |
| `PROP_CONTRACEP_AFTER_FIRST_UNION` | 0 | 1 |
| `PROP_WOMEN_AT_BIRTH` | 0.45 | 0.55 <!-- Claude 2026-11-14 KF-032, was 0 to 1 --> |
| `FLOATING_POINT_PRECISION` | 1 | 15 |
| `FLOATING_POINT_DIGITS` | 1 | 10 |
| `FERT_SURVEY_MIN` | 10 | 30 <!-- Claude 2026-11-14 KF-032, was 1 to 30 --> |
| `FERT_SURVEY_MAX` | 10 | 59 <!-- Claude 2026-11-14 KF-032, was 1 to 99 --> |
| `OUTPUT_MAXNUMUNION` | 1 | 30 |
| `OUTPUT_MAXNUMBIRTHS` | 1 | 50 |
| `MAX_THREADS` | 1 | 1024 <!-- Claude 2026-11-14 KF-032, was 1 to 999999 --> |
| `AGE_FIXED_DEFINITIVE_STERILITY_` | 26 | 59 |
| `STEP_COHORT` | 1 | 100 |
| `MODEGO` | 1 | 1 000 000 |
| `NUMBER_WOMEN` | 100 | 1 000 000 |
| `FIXED_FERTILITY_VALUE` | 1 | 4 |

### Appendix C: Source-module map

**Simulation core**

| Unit | Responsibility |
|---|---|
| `Kinship.pas` | Main engine: builds ego kin networks (forward + backward). |
| `Fertility.pas` / `FertilityRuntime.pas` | Fertility declarations and the runtime fertility algorithm. |
| `Nuptiality.pas` | Union formation, separation, repartnering. |
| `Mortality.pas` | Survival / life tables. |
| `DemographicRegime.pas` | Per-cohort regime collection; read/adjust/write. |
| `inheritance.pas` | Heirs, decedents and shares. |
| `EducationalLevel.pas` | Education status assignment/transmission. |
| `Parenthood.pas` | Parent–child relationships. |
| `StablePop.pas` | Stable-population computations. |
| `Init.pas` | Initialisation, memory, kinship-tree structures. |
| `Declarations.pas` | Global constants and types. |
| `RandomNumbers.pas` | Random number generator (threaded). |
| `ReadCmdFileUnit.pas` | Reads/writes configuration (command) files. |
| `SpecialRuns.pas`, `Utilities.pas`, `NumCPULib.pas`, `Memory.pas`, `Profiler.pas` | Special run modes, helpers, CPU detection, memory, profiling. |

**Graphical interface**

| Unit | Form / role |
|---|---|
| `LazMain.pas` | Main window (`KinFertForm`). |
| `LazConfig.pas` | Config window. |
| `LazLowlevel.pas` | LowLevel options window. |
| `LazOutput.pas` | Outputs window. |
| `LazGraph.pas` | Graphs window (TAChart). |
| `LazUtiles.pas` | Debug/utility window. |
| `docform.pas` | Documentation note. |
| `lazkinselection.pas` | Select kin to simulate. |
| `lazkinoutputfields.pas` | Optional per-kin output fields. |
<!-- Claude 2026-11-18 KF-235: lazkinheirset.pas and lazkindecedentset.pas (heirs and decedents sets) removed -->
| `lazdemocarefields.pas` | Short or long records of the DemoCare file. <!-- Claude 2026-11-08 --> |
| `ComponentHelper.pas` | Binds form controls to parameters. |

### Appendix D: Glossary

*Fecundability, sterility, amenorrhea, parity, PPR, CTFR, nuptiality, spacing,
stopping, ego, cohort, demographic regime*, see [§1.4](#14-key-concepts-and-terminology).

### Appendix E: References

The model draws on established demographic methods named in the code:

- **CAMSIM** and **BACKFOR**: kinship microsimulation by backward projection.
- **Leridon (2008)**: age schedule of sterility.
- **Lesthaeghe–Page**: postpartum amenorrhea.
- Lesthaeghe, R. J. and H. J. Page (1980), "The post-partum non-susceptible period: development
  and application of model schedules", *Population Studies* 34 (1): 143-169.
<!-- >>> Claude 2026-11-11 start -->
- United Nations, Department of Economic and Social Affairs, Population Division (2013),
  *World Population Prospects: The 2012 Revision*, model life tables, General family: mortality
  ([§8.4](#84-mortality)).
- Andreev, E. M. and W. W. Kingkade (2015), "Average age at death in infancy and infant
  mortality level: Reconsidering the Coale-Demeny formulas at current levels of low mortality",
  *Demographic Research* 33 (13): 363-390.
<!-- <<< Claude 2026-11-11 end -->

<!-- >>> Claude 2026-12-01 start  references of section 14.14 and chapter 15 -->
- Caswell, H. (2019), "The formal demography of kinship: A matrix formulation", *Demographic
  Research* 41 (24): 679-712 (DemoKin's age model, [chapter 15](#15-comparing-kinfert-counts-of-kin-with-demokin-and-socsim)).
- Caswell, H. (2020), "The formal demography of kinship II: Multistate models, parity, and
  sibship", *Demographic Research* 42 (38): 1097-1146 (DemoKin's age by parity model).
- Hammel, E. A., D. W. Hutchinson, K. W. Wachter, R. T. Lundy and R. Z. Deuel (1976), *The
  SOCSIM Demographic-Sociological Microsimulation Program: Operating Manual*, Institute of
  International Studies, University of California, Berkeley.
- DemoKin, R package: <https://github.com/IvanWilli/DemoKin>. rsocsim, R package:
  <https://github.com/MPIDR/rsocsim>.
<!-- <<< Claude 2026-12-01 end -->
<!-- >>> Claude 2026-12-03 start  references of chapter 15 -->
- Devolder, D. (under review), "How many sisters? Bias in the counts of lateral kin from integral
  and matrix kinship models", submitted to *Demographic Research*. Code and summary:
  <https://github.com/ddev2/Demokin_Socsim_comparison>.
- Goodman, L. A., N. Keyfitz and T. W. Pullum (1974), "Family formation and the frequency of
  various kinship relationships", *Theoretical Population Biology* 5 (1): 1-27.
- Goodman, L. A., N. Keyfitz and T. W. Pullum (1975), "Addendum: Family formation and the
  frequency of various kinship relationships", *Theoretical Population Biology* 8 (3): 376-381.
<!-- <<< Claude 2026-12-03 end -->

*`[TODO: add full bibliographic citations for these and any others (e.g. the
fecundability / waiting-time and union-formation models).]`*

### Appendix F: Open questions for the author

The following points need your confirmation to finish the manual:

1. The Lazarus version that builds the **Windows** binary ([§2.1](#21-requirements)). The macOS versions and the release build are now documented.

2. The **conception / waiting-time** model and the precise role of spacing/stopping/waiting-time value lists ([§8.2](#82-fertility)).
3. The **repartnering hazard** shape and age-versus-duration dependence ([§8.3](#83-nuptiality)).
4. <!-- Claude 2026-11-11 --> Answered: the **e₀ → survival** mapping is described in [§8.4](#84-mortality) (UN General model life tables).
5. The current **default backward variant** and a summary of BACKFOR vs CAMSIM-1987 vs CAMSIM-1993 ([§8.6](#86-the-kinship-algorithm)).
6. The **country inheritance rule sets** and the share formula ([§6.5](#65-inheritance), [§8.7](#87-inheritance)).
7. Exact **file grammars**: configuration file lines and an example ([§10.1](#101-configuration-command-file)), cohort-file block layout ([§10.2](#102-cohort--demographic-regime-data-file)), and the column layouts of the aggregate tables and microdata files ([§11](#11-output-file-formats)).
8. The available **drop-down values** for the fixed-fertility value and the kinship file format ([§4.12](#412-model-options-and-other-options), [§6.4](#64-kinship-outputs)). The education model is now documented in [§8.5](#85-education).
9. A concrete **worked example** with known outputs for the tutorial / regression test ([§12](#12-tutorial-a-first-simulation)).

### Appendix G: Notes for developers

These notes keep the reasoning behind the corrections made since August 2026, so that it
survives the working documents in which it was first written. They are for whoever changes the
code; a user of the program does not need them.

#### G.1 Corrections that changed results

Results produced before the date given are not comparable with later ones wherever the option
concerned was in play.

| Date | What was wrong | Where |
|---|---|---|
| Aug. 2026 | **Fecundability.** Three faults in the Leridon model, two of which partly cancelled: the grid step was 46/47 of what it should be, the standard deviation was applied to the multiplier instead of to fecundability (a coefficient of variation of 12 per cent instead of 52), and the sampler returned one index too low. Corrected together; see [§8.2.1](#821-fecundability-and-its-heterogeneity). | `Fertility.pas` |
| Aug. 2026 | **Infant death** returned the mother to susceptibility a whole gestation too early; see [§8.2.2](#822-infant-death-and-the-birth-interval). | `FertilityRuntime.pas` |
| Aug. 2026 | **The first year of life had no mortality**, and the two Coale and Demeny branches of the infant correction were swapped. | `Mortality.pas` |
| Aug. 2026 | **Spacing contraception** was applied twice and added to the amenorrhea instead of overlapping it; after the first correction, separation was tested twice on the same months. | `FertilityRuntime.pas` |
| Aug. 2026 | **Women in the most fecund tail were made sterile at age 10**, about 2.8 per cent of women; the age at onset of sterility was also interpolated on the wrong interval. | `Fertility.pas` |
| Aug. 2026 | **A pregnancy could not be lost in the first month**: Barrett's months 2 to 8 were written from index 1. | `Fertility.pas`, `FertilityRuntime.pas` |
| Aug. 2026 | **The parity progression adjustment** treated a parity nobody reached as near-certain progression. | `FertilityRuntime.pas` |
| Aug. 2026 | **The Erlang waiting time** ignored its rate, so a mean of 5 years came out as 16.7. | `Fertility.pas` |
| Aug. 2026 | **The intrinsic growth rate** omitted the proportion female at birth. | `StablePop.pas` |
| Aug. 2026 | **Parameter sweeps did not sweep**: each step read the value the previous step had written. Runs with every number of steps at 1 were not affected. | `SpecialRuns.pas` |
| Aug. 2026 | **Lost unions**: a woman whose first union implied a groom outside the cohort range lost her later unions; the union setters could invent a union. | `Kinship.pas`, `Nuptiality.pas` |
| Aug. 2026 | **Education**: the probabilities of a cohort file never reached the draw; the intra-family mode linked four kin types out of twenty-seven. | `EducationalLevel.pas` |
| Aug. 2026 | **Threads**: counters incremented without interlocking, workers drawing their seeds with the run-time library's `random`, so two threads could receive the same seed, and the parity distribution counted from several threads at once, so a multithreaded run lost counts. | `Kinship.pas`, `Parenthood.pas`, `RandomNumbers.pas` |
| Sept. 2026 | **Fecundability law**: the default became the beta law, whose moments are exactly 0.23 and 0.12 ([§8.2.1](#821-fecundability-and-its-heterogeneity)). | `Fertility.pas` |
| Sept. 2026 | **The standard deviation of the ages at first union** (N51). | `Nuptiality.pas` |
| Sept. 2026 | **Inheritance**: the ascendants by degree and side of the family, the ancestor shared with a lateral relative, the last heir dropped by the ascendant share loop, and the niece and nephew block that tested the father twice. | `inheritance.pas` |
| Nov. 2026 | **The fertility of ego's partners** was reported as zero in every run: the routine that fills it was never called (KF-001). | `Kinship.pas` |
| Nov. 2026 | **A sweep with the individual fertility file lost that file**: it was closed and zipped after every step, so the later steps wrote into a closed file and the second zip, made from a file the first had deleted, replaced the good one with an empty file. The KEYS file was empty, its lines going to the main results file (KF-155). | `FertilityRuntime.pas`, `Utilities.pas` |
| Nov. 2026 | **Deaths after a union** were drawn for someone alive at the whole age at union, not at the exact age, and every death that fell between the two was moved to the union plus 0.1 year, which piled deaths, widowhood and repartnering on one date (KF-168). <!-- Claude 2026-11-11 --> | `Mortality.pas`, `FertilityRuntime.pas` |
| Nov. 2026 | **The separation search** read an unset slot of its history when it started from a saved value, left that value out of the choice of the best one, and reported the proportion of the last trial instead of the one of the value kept (KF-022). <!-- Claude 2026-11-11 --> | `FertilityRuntime.pas` |
| Nov. 2026 | **The separation risk and the children**: the age of the youngest child was taken from the last pregnancy only, so a loss or the death of the last child gave the relative risk of a newborn while older children were alive; and only the children of the current union counted. The age is now that of the youngest living child, and every living child of the woman counts (KF-223). <!-- Claude 2026-11-17 --> | `Nuptiality.pas` |
| Nov. 2026 | **Homogeneous separation with a target** ended with no separation at all: the search ran no trial in that mode and kept an adjusted value of 0 (KF-188). <!-- Claude 2026-11-17 --> | `FertilityRuntime.pas` |
| Nov. 2026 | **The Poisson waiting times** (`WAITING_TIME_ERLANG_POISSON` off) had undefined cells beyond about month 184 on the Mac, where the factorial overflowed; they are now computed with the incomplete gamma function, like the Erlang ones (KF-190). <!-- Claude 2026-11-17 --> | `Fertility.pas` |
| Nov. 2026 | **The table of time without conception** took, for the unions after the last pregnancy, the duration of the union of that pregnancy at each turn (KF-169). <!-- Claude 2026-11-11 --> | `Fertility.pas` |
| Nov. 2026 | **Workers of a multithreaded run** could receive different seeds and still draw the same sequence; a run with a variable sequence could only be one of about ten thousand (KF-170). With MULTITHREADING_INIT, the cohorts initialised at once shared the arrays of the intrinsic growth rate (KF-171). <!-- Claude 2026-11-11 --> | `RandomNumbers.pas`, `StablePop.pas` |
| Nov. 2026 | **A second run in the main window** simulated with parity progression ratios of zero and stopped when the first ego looked for a mother: forgetting the adjusted values of the first run put back ratios that had never been adjusted while the regime still said they were, so the search did not run again. The second run now gives the same results as the first (KF-239). <!-- Claude 2026-11-19 --> | `DemographicRegime.pas` |
| Nov. 2026 | **kinfertcli**, the program without windows, is built from the same units by `kinfertcli.lpi` and replaces `Simulxcode.pas`, which no longer compiled; the regression test runs it, and checks that it gives the same results as the windowed program (KF-153). The reference configuration R5 loses its inheritance, now in R6 (Spanish rules) and R7 (Catalan rules). In the cross-check, the first algorithm looks for the parents of ego's partner when they are simulated (KF-236). <!-- Claude 2026-11-19 --> | `Utilities.pas`, `Kinship.pas`, `ReadCmdFileUnit.pas`, `Declarations.pas`, `inheritance.pas`, `tools/` |
| Nov. 2026 | **Find ego's decedents** is off by default, and **Egos' partner can be decedent** follows it; ticking an inheritance option in the Outputs window lists the kin and fields it needs and can add them (KF-238). A settings file with `INHERITANCE=ON` and no `FIND_DECEDENTS` line, written with the version of 18 November, now finds the heirs only. <!-- Claude 2026-11-19 --> | `LazOutput.pas`, `Init.pas`, `ReadCmdFileUnit.pas`, `Kinship.pas`, `inheritance.pas` |
| Nov. 2026 | **A groom born after the last cohort with brides** stopped the run, which happened with the full kin set of inheritance and late ego cohorts; he now takes his bride from one of the three nearest cohorts with brides, and the log counts the cases (KF-237). <!-- Claude 2026-11-19 --> | `Kinship.pas` |
| Nov. 2026 | **Inheritance: a posthumous child**, conceived before the death and born alive, is an heir (KF-004); every partner is taken to be married. **The first algorithm** of the cross-check follows the order of the civil code among collateral kin: grand-nephews and first cousins no longer stand in for a dead nephew or aunt, and the aunts and uncles of a child or grandchild of ego are found (KF-236). <!-- Claude 2026-11-18 --> | `inheritance.pas`, `Declarations.pas` |
| Nov. 2026 | **Inheritance: two options, Find ego's heirs and Find ego's decedents**, replace the sets of possible heirs and decedents; a run whose kin set or fields cannot give the answer is refused instead of warned, since heirs missing from the kin set sent estates to more distant kin or to the Crown. The inheritance fields are written on ego's row only, and the number of heirs and of decedents comes with their identifiers (KF-235, KF-227). <!-- Claude 2026-11-18 --> | `inheritance.pas`, `Kinship.pas`, `ReadCmdFileUnit.pas`, `LazOutput`, `lazkinoutputfields` |
| Nov. 2026 | **Inheritance: the Catalan rules** replace the value Other of `COUNTRY_INHERITANCE_RULES`, which computed nothing; **Partner first heir** and **Partner full heir** are removed. The first algorithm runs only with `DEBUG` (KF-233, KF-003). <!-- Claude 2026-11-18 --> | `inheritance.pas`, `Kinship.pas`, `LazOutput` |
| Nov. 2026 | **The life tables, the separation risk and the schedules of first union** of a settings file are read and replace the ones the program builds (they were written for information only); a detailed file ends with the other tables the program builds, as comments (KF-226). <!-- Claude 2026-11-17 --> | `Fertility.pas`, `ReadCmdFileUnit.pas`, `FertilityRuntime.pas` |
| Nov. 2026 | **Write detailed config file** (`DUMPALL`) wrote none of the tables when **Save only non-default values** (`WRITE_ONLY_CHANGES`) was on, its default; it now writes everything whatever that setting (KF-122). <!-- Claude 2026-11-17 --> | `ReadCmdFileUnit.pas` |
| Nov. 2026 | **The women of the FERTILITY model were allotted to the ages at union** by rounding the share of each age on its own, which cut the tails of the schedule: with a mean age at union of 21.36 years the standard deviation of the ages at union was 2.4 per cent low with 1,000 women and 8 per cent low with 200. The cumulative schedule is now rounded (KF-224). Checks of the age at first union, the proportion ever in union and the end of unions are made at the end of every run (KF-076, KF-077, KF-079). <!-- Claude 2026-11-17 --> | `FertilityRuntime.pas`, `Nuptiality.pas` |
| Nov. 2026 | **Bootstrapping removed** (KF-005). With it went the reset of every sweep whenever the bootstrap box **Mult. files** was on, its default: a configuration that asks for steps in a stable population now runs them. | `ReadCmdFileUnit.pas` and others |

#### G.2 Rules the code follows

- **A configuration file with an error is not run.** Readers return a code; `checkCode` turns a
  non-zero code into a refusal, which sets `gConfigFileInError`; `doIt` then stops before
  simulating anything and says why. A value typed in a window is corrected instead, through the
  range given to its control. Both sides take their limits from the same table,
  `kParameterRange` in `Declarations.pas`, applied by `applyParameterRanges`. A new parameter
  with limits gets one line in that table.
- **Checks that can fail are named.** Every fault the program can detect during a run is an entry
  of `TCheckId` in `Verification.pas`, with a name, a description and a kind, and is reported with
  `if reportFailure (id, [context]) then breakOnFailure;`. Every message written with
  `writeAndWait` also reaches `verification.txt`. A trap that stops the debugger and records
  nothing should not be added.
- **The debugger stops only when the program runs from the IDE** (`gRunFromIDE`), through the
  `breakOnFailure` macro of `Defines.pas`.
- **Never narrow the set of kin to simulate after `setKinshipToSimulate`.** The ego genealogy
  writer filters what it writes; the DemoCare writer writes what was simulated.
- **A sweep needs a stable population**; `checkStepsAndStablePopulation` and `openFileKeys` reset
  the steps otherwise.

#### G.3 Checking a change

The regression test of `tools/README.md` runs a reference configuration, with a fixed random
sequence and one thread, and compares its results folder with one kept from before the change. A
change that is not meant to move a result must leave every file equal apart from
`verification.txt`, whose list of checks may change. The comparison has been made for the changes
of November 2026: on R1, R3 and R5, the results files of the code before the first of them and
after the last are identical, the individual files included.

The program can be compiled outside Lazarus with `lazbuild` on Linux, which is how changes are
compiled before they reach the Mac. <!-- Claude 2026-11-19 KF-153: --> Since November 2026 the
reference runs are made with `kinfertcli`, and `regression.py same` checks that it gives the same
files as the windowed program. The warnings of a complete build (`lazbuild -B`) are compared
with a stored list, so that a change adds no new warning.

#### G.4 Markers in the source

An open item of the working checklist is marked at each place in the code it concerns, between
`// ==> Claude level N` and `// <== Claude end`, with its description; a change waiting for review
is marked between `// >>> Claude <date> start` and `// <<< Claude <date> end`.
`tools/strip-claude-marks.py` lists and removes both.

---

*End of draft.*

