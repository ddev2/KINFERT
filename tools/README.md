# tools

Two helpers. The first is part of KinFert's verification; the second maintains the markers of
the working checklist and is needed by nobody building or running the program.

## compareruns.lpr

A Free Pascal console program that compares two results folders cell by cell, or checks
the column counts of one of them against its header rows. It is the out-of-process half
of verification: `Verification.pas` decides what can be checked inside a single run, and
this decides what needs two runs, or a run against a folder kept from an earlier one.

Build it once:

```
cd tools
fpc -O2 compareruns.lpr
```

Then:

```
compareruns A B                 every file, cell by cell
compareruns A B -tol 1e-9       numbers within that relative distance count as equal
compareruns A B -only fec       only files whose name contains fec
compareruns A B -summary        one line per file
compareruns A B -max 5          at most five differences listed per file
compareruns A -headers          column counts against the header row
```

The exit code is 0 when the two folders agree and 1 when they do not, so it can be used
from a script. A file present in one folder only counts as a difference.

<!-- >>> Claude 2026-11-08 start -->
## verif: the reference configurations and the regression test

`tools/verif/` contains five configuration files that between them exercise the main paths of the
program (KF-063). R1, R3 and R5 take under half a minute each, R4 about two minutes and R2 about
twenty, on the Linux machine where they were first run:

| File | What it exercises |
|---|---|
| `R1.txt` | One cohort in a stable population, fertility and kinship, one thread: the regression test |
| `R2.txt` | Several cohorts read from a cohort file, `R2-cohorts.txt`, with interpolation between them |
| `R3.txt` | Kinship with every kin type, and the individual file in the ego genealogy format |
| `R4.txt` | A sweep of separation in three steps, with the individual fertility file and its KEYS file |
| `R5.txt` | Education, and the individual file in the DemoCare format (inheritance until November 2026) |
| `R6.txt` | Inheritance under the Spanish rules: the heirs and the decedents of ego, every kin type they need, and the cross-check of the two algorithms (`DEBUG`) <!-- Claude 2026-11-19 KF-153 --> |
| `R7.txt` | Inheritance under the Catalan rules <!-- Claude 2026-11-19 KF-153 --> |

All five fix the random sequence (`INIT_RANDOM_NUMBERS=ON`) and run on one thread
(`MULTITHREADING=OFF`), so that the same build gives the same files every time. They name no
output directory: the results go to the one chosen in the main window.

**The regression test (KF-067).** Keep the results folder of R1 from a build you trust, then, after
any change, run R1 again and compare:

```
compareruns <output>/R1_results tools/verif/R1-expected
```

Every file must be equal except `verification.txt`, whose list of checks changes when a check is
added. The first line of each results file, the date and time of the run, is not compared. A
change meant to move a result shows up here, and the comparison says in which file, row and
column.

`R1-expected` must come from the same kind of machine as the build being tested. The copy in
`tools/verif/R1-expected-linux-x86_64` was made on Linux (x86-64) on 8 November 2026; an Apple
Silicon Mac may differ from it in the last digits, so make `R1-expected` on the Mac with a build you
trust, or compare with a tolerance (`-tol 1e-9`).

The record of each verification run is kept in `KINFERT_runs/verif/LOG.txt`, one line per run
(KF-066), outside the repository.

<!-- <<< Claude 2026-11-08 end -->

<!-- >>> Claude 2026-11-15 start -->
## regression.py and runner: the regression test in one command

<!-- >>> Claude 2026-11-19 start KF-153 -->
**Since 19 November 2026 the runs are made with `kinfertcli`**, the program without windows
(`kinfertcli.lpi` in the project folder), which needs no display and builds with the LazUtils package
alone. `python3 tools/regression.py build` builds it. The runner described below is kept for one
command, which checks that the two programs give the same results:

```
python3 tools/regression.py same              R1, R3, R5 and R6 with both programs, compared
python3 tools/regression.py same --all        R1 to R7
```

That check is needed once, and again after a change to the code that differs between the two
programs, the parts guarded by `LAZARUS_GUI` (the log, the writing of files from several threads,
the start of a run). The default set of `run`, `baseline` and `check` is now R1, R3, R5 and R6, and
`--all` runs R1 to R7. R5 no longer has inheritance, which needs the ego genealogy format; R6 and R7
are new.
<!-- <<< Claude 2026-11-19 end -->

`tools/regression.py` builds a small program, the runner (`tools/runner/kinfertrun.lpr`), that
runs one settings file through the code of the application without anyone at the keyboard, then
runs the reference settings of `tools/verif` and compares the results folders. It needs Python 3
and `lazbuild`.

```
python3 tools/regression.py baseline          run R1, R3 and R5 and keep the results as the reference
python3 tools/regression.py check             run them again and compare with the reference
python3 tools/regression.py check R1          one settings file only
python3 tools/regression.py check --all       R1 to R5 (R2 takes about twenty minutes)
python3 tools/regression.py check --release   with the runner built in its Release mode
python3 tools/regression.py compare A B       compare two results folders
```

Make the reference (`baseline`) with a build you trust, on the machine that will run `check`.
After a change, `check` must say "all the same", unless the change was meant to move a result;
then it names the files that differ and the first line that does. The line with the date and time
is left out, a zip file is compared by the content of its members, and the logs are not compared.
<!-- >>> Claude 2026-11-22 start -->
The runs go to `KINFERT_runs/regression-<machine>` and the reference to
`KINFERT_runs/regression-reference-<machine>`, both outside the repository, where `<machine>` names
the system and the processor (`mac-arm64`, `windows-amd64`, `linux-x86_64`). Each computer that
syncs the project folder has its own: with one folder for all, a baseline made on the PC replaced
the one made on the Mac (22 November 2026). <!-- was: The runs go to `KINFERT_runs/regression` and
the reference to `KINFERT_runs/regression-reference`, both outside the repository. -->
<!-- <<< Claude 2026-11-22 end -->

The runner is built from a copy of the sources (`tools/runner/src`, made by
`tools/runner/sync.py`), so the project folder is not touched. When `lazbuild` is not on the PATH
nor in `~/fpcupdeluxe/lazarus`, give its path in the environment variable `LAZBUILD`, and any
extra argument (`--lazarusdir=...`) in `LAZBUILD_ARGS`. On Linux a display is needed; without
`DISPLAY`, the script starts Xvfb. The runner was written and tested on Linux (x86-64, gtk2); on
macOS and Windows it has not been run yet, and its main form appears for the time of the run.

<!-- <<< Claude 2026-11-15 end -->

<!-- >>> Claude 2026-11-23 start -->
## runseries.py: a series of runs, one process each

Runs several settings files with `kinfertcli`, the same way on macOS, Windows and Linux, each file in
its own process. A process gives all its memory back when it ends, and a run that stops does not stop
the ones after it, unlike a list given to `kinfertcli` itself, which runs every file in one process
and ends at the first failure.

```
python3 tools/runseries.py KINFERT_runs/COLLECTION.txt -o KINFERT_runs -q     the files of a list
python3 tools/runseries.py KINFERT_runs/v1720_CONFIG.TXT KINFERT_runs/v1730_CONFIG.TXT -q
```

A list is a file of `COMMANDFILE=` lines, as the main window reads it; a line that starts with `#`,
`!`, `*` or `/` is left out, and the files are looked for beside the list. The results go to the
folder given with `-o`, or else to the folder of the list (of each file, when the files are named on
the command line), so the `OUTPUT_DIRECTORY` of a settings file written on the other computer does
not matter: one set of settings files serves both. `-q` shows only the main steps of each run, with
the time (`kinfertcli -s` shows nothing); the log of each run is still saved as `<name>_LOG.TXT`. At the end, one line per file: finished, stopped or not found, and
the time taken. On Windows, write `python` (or `py`) for `python3` and `\` in the paths.

<!-- <<< Claude 2026-11-23 end -->

## strip-claude-marks.py

Removes the markers that Claude leaves in the source. Every open item of the working checklist
that has a place in the code is bracketed there, at each site:

```
// ==> Claude level 2
//   KF-019 (was ...): title, then the description of the problem
...the code concerned...
// <== Claude end
```

The level runs from 0, most urgent, to 8. Once an item is closed, remove its brackets:

```
python3 tools/strip-claude-marks.py --list            every bracket, with file, line, level and ID
python3 tools/strip-claude-marks.py --item KF-019     the brackets of one item (several IDs allowed)
python3 tools/strip-claude-marks.py --level 8         every item of one level
```

Only the marker and description lines are removed; the code is untouched. The older review
markers around a change, `// >>> Claude <date> start` and `// <<< Claude <date> end`, are removed
with `--review` (optionally followed by a date, and `--list` to see them first).

The script needs only a Python 3 interpreter and are unrelated to the program.
