# KinFert

A kinship-network microsimulation program with a detailed fertility module, written in Free Pascal and built with Lazarus.

KinFert simulates the reproductive life of individual women month by month, taking account of fecundability, permanent sterility, postpartum amenorrhea, contraceptive behaviour for spacing and for stopping, union formation and dissolution, and mortality. From those simulated life histories it reconstructs the kinship network of selected individuals, called egos, and can resolve inheritance over that network: who the heirs and decedents of an ego are, and what share of an estate each receives.

The kin network is built by combining two directions of simulation. Forward, a woman's reproductive life is played out from the start of her reproductive span, generating her children inside her union history. Backward, ego's ancestors are reconstructed two generations up: ego's possible mothers generate ego and ego's siblings, and the mothers' own possible mothers generate the parents' generation. The backward reconstruction follows the tradition of the CAMSIM and BACKFOR kinship microsimulation models, and the source retains several variants of those algorithms.

Each ego therefore ends with a genealogical tree spanning descendants, ancestors, and their collateral relatives.

## Documentation

**[The KinFert manual](docs/KinFert-Manual.md)** is the place to start. It describes every window
and every option, the demographic model behind them, the kin taxonomy and the file formats, and it
has two guided chapters on using the fertility model and the kinship model. It is a first draft
reconstructed from the source, and the points where the code alone does not settle the intended
demographic meaning are marked and collected in its Appendix F.

What is open, and how the program is being verified, is summarised under Status below. The
detailed working list is kept with the author's notes; every open item that has a place in the code
is also marked there (see the end of Status).

## Status

**KinFert is in its verification phase. It is published so that the code, its documentation and
its results can be read and checked, not because the results are settled.** Nothing a run produces
should be treated as final until the verification described below has been made and answered.

The program has been used for research for many years. A systematic audit that began in August 2026
found a number of defects, and those that affect results have since been corrected: the
fecundability model, the birth interval and the effect of infant death on it, the parity
progression adjustment, the intrinsic rate and the net reproduction rate, the infant mortality age
correction and the life expectancy range, the education module, the lost unions and the union
setters, the schedule of ages at first union, and, on 30 September 2026, the inheritance rules for
ascendants and for lateral relatives.

What is still open, in summary:

| | |
|---|---|
| The fertility of ego's partners | The tables that compare ego, ego's mother and ego's partner read arrays that nothing fills, so the partner column is zero in every run. The repair is one call and is pending a decision |
| One deliberate decision | `Kinship.pas`, in the CAMSIM 1987 backward search: the mother is given the year of birth of her own child, so her reproductive life is simulated with the regime of the following generation. Correcting it would change what that algorithm is, so it is left as it stands and the comment at that line says so |
| One option with no effect | The country inheritance parameter never selects between the two rule sets. Both run unconditionally |
| Guardrails | Several parameters accept values the model cannot use, and a few indices are computed without bounds. None of them binds while the inputs are sensible |
| Threading | Questions of object lifetime and memory ordering |
| The dialogs | Faults reachable by clicking rather than by running |

Limits of the model, by design rather than by oversight: a groom has no simulated life of his own
(men enter a kin network as the partner of a simulated woman, with the one union they were created
for); the pool of brides exists only under a stable population; and the two education modes that
follow observed levels fall back to built-in values for any distribution the cohort file does not
supply, which the log reports.

The verification is planned in stages: the decisions that move a number are settled and the
program is tagged; five reference configurations, a baseline binary, the comparison tool in
`tools/` and a result log are set up; the program's own checks must pass on every reference run;
each module is compared with published results (Leridon's Table I for fecundability, schedule
recovery for nuptiality, life expectancy for mortality, the criterion for the mother algorithms);
every option is run at least once; the kin counts are compared with the matrix model of DemoKin fed
with KinFert's realised rates; and the program's response to bad input is tested.

<!-- >>> Claude 2026-11-08 start -->
The reference configurations and a regression test are in `tools/verif/`, described in
`tools/README.md`. <!-- Claude 2026-11-19 KF-153, was: The five reference configurations --> The manual's two guided chapters and their screenshots are still to be written.
Bootstrapping was removed in November 2026: to repeat a run, run the same configuration again with
**Same Random Sequence** off.

A configuration file is now checked before anything is simulated. A line the program does not
understand, a logical value other than ON, OFF, TRUE or FALSE, or a value outside the range allowed
for its parameter makes the program refuse the file and say why in the log. A value typed in the
windows is corrected instead, to the nearest allowed value. The allowed ranges are listed in the
manual, Appendix B.
<!-- <<< Claude 2026-11-08 end -->

Every open item that has a place in the code is marked there between `// ==> Claude level N` and
`// <== Claude end`, with a description of the problem; the level runs from 0, most urgent, to 8.
The markers are removed as the items are closed.

Results produced with earlier versions of the program are not comparable with results produced
today wherever one of the corrected defects was in play.

## Building from source

KinFert is a desktop application with a graphical interface. It is developed on macOS, including
Apple Silicon, and also targets Windows.

You need:

- **Lazarus 4.6**, which bundles the **Free Pascal Compiler**. The reference build uses
  **FPC 3.2.2**. Both were installed with fpcupdeluxe.
- The **LCL** package, which ships with Lazarus.
- The **TAChartLazarusPkg** package, which also ships with Lazarus and provides the charts on the
  Graphs window.

`kinfert.lpi` declares exactly those two packages. To build, open `kinfert.lpi` in Lazarus and
compile, or run `lazbuild kinfert.lpi` from a terminal.

<!-- >>> Claude 2026-11-19 start KF-153 -->
**The program without windows.** `kinfertcli.lpi` builds `kinfertcli` from the same units, without
the LCL and the charts: it needs only the **LazUtils** package, which ships with Lazarus, and links
nothing but the system's C library. It runs one settings file from a terminal and writes the log
there:

```
lazbuild kinfertcli.lpi
./kinfertcli mysettings.txt -o results/
```

The results go to the folder given by `-o`, otherwise to the `OUTPUT_DIRECTORY` of the file, otherwise
to the folder of the file; a file of `COMMANDFILE` lines runs each file it names; with `SAVE_LOG` on
the log of each run is saved beside its results; `-q` keeps the terminal silent. The exit code is 0
when every run went to its end and 1 otherwise. It gives the same results as the windowed program,
which `python3 tools/regression.py same` checks, and it is what the regression test runs. It
replaces `Simulxcode.pas`, which no longer compiled.
<!-- <<< Claude 2026-11-19 end -->

Compile-time switches live in `Defines.pas`, which every unit includes with `{$I Defines.pas}`.
Range checking is on, and `ARM` is defined for `CPUAARCH64`. The `Debug` symbol was removed in
August 2026: it was defined in every build, so the blocks it guarded were never optional and are
now unconditional. Diagnostics are controlled at run time instead, by the `DEBUG` parameter and by
`gRunFromIDE`.

Compiled binaries and build artefacts are not stored in the repository.

<!-- >>> Claude 2026-11-08 start -->

### A release build

The binaries attached to a release are built from a tagged commit, with the project exactly as it
is in the repository, so that anyone with the same Lazarus can rebuild the same program.

1. **Tag the commit.** Commit, then `git tag -a v0.x -m "..."` and `git push --tags`. The tag
   names the source of the binaries.
2. **Choose the build mode.** <!-- Claude 2026-11-15 --> `kinfert.lpi` has two build modes.
   **Default** has range, overflow and I/O checks on, no optimisation and debugging information; it
   is the mode the program is developed and tested in. **Release** (`lazbuild -B
   --build-mode=Release kinfert.lpi`) keeps the same checks, optimises (level 2) and leaves out the
   debugging information, which makes the executable about four times smaller. On Linux the
   Release build gave the same results files as Default for R1, R3, R4 and R5 and ran 5 to 15 per
   cent faster. Before publishing Release binaries, run the regression test with them on the
   machine that built them (`python3 tools/regression.py check --release`, see `tools/README.md`).
3. **macOS.** Run `lazbuild -B kinfert.lpi` on the Mac (Apple Silicon). Lazarus makes
   `KinFert.app` with `Contents/MacOS/KinFert` as a **symbolic link** to the executable in the
   project folder, which would be empty on any other machine. Copy the bundle and replace the link
   by the file:

   ```
   mkdir -p release && rm -rf release/KinFert.app
   cp -R KinFert.app release/
   rm release/KinFert.app/Contents/MacOS/KinFert
   cp KinFert release/KinFert.app/Contents/MacOS/KinFert
   cd release && ditto -c -k --keepParent KinFert.app KinFert-v0.x-macOS-arm64.zip
   ```

   `ditto` keeps the permissions and the signature that the linker adds; a zip made otherwise may
   lose the execute permission. The binary runs on Apple Silicon only. An Intel build needs an
   x86_64 cross compiler, which fpcupdeluxe can install.
4. **Windows.** Build with Lazarus on Windows (64 bits) and zip `KinFert.exe` as
   `KinFert-v0.x-Windows-x64.zip`.
5. **Write the release notes.** Name the commit, the Lazarus and FPC versions that built each
   binary, and the changes since the last release (the working checklist keeps a draft under
   KF-108). Attach the two zip files to the GitHub release made from the tag.
6. **Check the two binaries** before publishing: download them from the release page, open them
   as a user would (see [Binaries](#binaries)), and run the regression test of `tools/README.md`.

The executables are large (25 MB on macOS, about 60 MB on Windows) because they carry debugging
information. Adding `-Xs` to the compiler options strips it; this does not change any result.
<!-- <<< Claude 2026-11-08 end -->

### On macOS: leave the deployment target alone

Do not add `-WM11.0`, or any other macOS minimum version, to the compiler options. FPC 3.2.2 emits
Objective-C metadata that Apple's current linker rejects once the deployment target is macOS 11 or
later, because that turns on chained fixups, and the link then fails inside an LCL Cocoa unit with

```
ld: malformed method list atom 'ltmp5' (cocoawsextctrls.o), fixups found beyond the number of
method entries
```

With the target left at its default the program links. Two groups of messages are then expected and
harmless: several hundred lines of `ld: warning: object file ... was built for newer macOS version
(11.0) than being linked (10.15)`, and one line reading `-macosx_version_min has been renamed to
-macos_version_min`, which Lazarus counts as an error although the link succeeds. A newer Free
Pascal is the proper remedy and is on the list.

### The two configuration files

The program keeps two small text files of one line each: the folder configurations were last read
from, and the folder results were last written to. It writes them itself, the first whenever a
configuration file is read and the second whenever an output directory is chosen with the
**Output directory** button.

**They are the program's own state. They are not input, and are not meant to be created or edited
by hand.** A fresh installation has neither, which is not an error: the two paths start empty, and
the program writes the files as soon as the folders have been chosen in the interface.

Each system keeps them in the folder it sets aside for an application's per-user state, under a name
that says which system wrote it, so that a Mac and a Windows PC never overwrite each other's paths:

| System | Files |
|---|---|
| macOS | `~/Library/Application Support/KinFert/ConfigDir-macOS.cfg` and `OutputDir-macOS.cfg` |
| Windows | `%APPDATA%\KinFert\ConfigDir-Windows.cfg` and `OutputDir-Windows.cfg` |
| other Unix | `$XDG_CONFIG_HOME`, or `~/.config` when it is unset, then `KinFert/ConfigDir-Linux.cfg` and `OutputDir-Linux.cfg` |

Before 1 October 2026 both files sat next to the executable instead, which on macOS meant inside
the application bundle. A version from before that date leaves its two files there; the first run of
a later version reads them, writes the new ones, and from then on uses only the new ones. Nothing
has to be moved by hand, and the old files can be deleted once a run has been made.

## Binaries

Compiled programs for macOS and for Windows are attached to the releases rather than kept in the
repository, since neither can be produced from the other without the matching toolchain.

<!-- >>> Claude 2026-11-12 start -->
Two binaries are published, and only two:

| System | Processor | File |
|---|---|---|
| macOS | Apple Silicon (M1 and later, arm64) | `KinFert.app` |
| Windows | Intel or AMD (x86-64) | `KinFert.exe` |

Any other combination, an Intel Mac, Windows on ARM, Linux or another system, needs a build from
the source in Lazarus, as described under [Building from source](#building-from-source). Lazarus
and Free Pascal are free and run on all of these, and the source needs nothing beyond the two
packages that come with Lazarus.
<!-- <<< Claude 2026-11-12 end -->

<!-- >>> Claude 2026-11-07 start -->
Neither binary is signed by Apple or Microsoft, so the first time a downloaded copy is opened the
system refuses it or warns about it. This concerns only files downloaded from the internet: the
browser marks them, and the system checks every file so marked. A program you compile yourself
carries no such mark and opens without any message.

### macOS

On a first open macOS says that it cannot verify that KinFert is free of malware, and offers only
to move it to the bin or to close the message. Close it, then use one of the following, from the
simplest to the most involved.

1. **Allow it in System Settings.** Open System Settings, then Privacy & Security, scroll down to
   the Security section, where a line says that KinFert was blocked, and click **Open Anyway**.
   Confirm with your password, then click **Open** in the message that follows. macOS remembers the
   choice, so this is done once. (On macOS 14 and earlier, a right click on KinFert in the Finder
   and the **Open** command do the same; since macOS 15 that shortcut no longer works.)
2. **Remove the quarantine mark in the Terminal.** Type the following, followed by a space:

   ```
   xattr -d com.apple.quarantine
   ```

   then drag `KinFert.app` from the Finder into the Terminal window, which writes its full path
   after the command, and press Return. The command prints nothing when it succeeds. KinFert then
   opens normally.
3. **Build it yourself from the source**, as described under
   [Building from source](#building-from-source). A program compiled on your own Mac is never
   checked by Gatekeeper.

### Windows

When the downloaded program is first started, Microsoft Defender SmartScreen may show "Windows
protected your PC". Click **More info**, then **Run anyway**. Alternatively, before unpacking the
downloaded zip file, right-click it, choose **Properties**, tick **Unblock** and click **OK**; the
files unpacked from it are then not marked. In PowerShell the same is done with
`Unblock-File -Path <path to the file>`. An antivirus program may occasionally flag a program
compiled with Free Pascal although it is harmless. Building from the source in Lazarus for Windows
is again the alternative.

### Linux

<!-- >>> Claude 2026-11-08 start -->
No Linux binary is released. The program compiles on Linux (Lazarus 3.0, FPC 3.2.2, GTK2
widgets) and has been run there without its windows, for the regression test of `tools/README.md`,
but the interactive program has not been tried on Linux. `kinfertcli`, the program without windows,
builds and runs on Linux with no display at all. <!-- Claude 2026-11-19 KF-153 --> Building from the source in Lazarus is the
route; reports of success or failure are welcome.
<!-- <<< Claude 2026-11-08 end -->

<!-- >>> Claude 2026-11-12 start -->
Every change to the program is compiled on Linux before it is released, so the source keeps
building there. One limitation is known: with the GTK2 widgets, a run started from the main window
may stop with a GTK error, because the simulation, which runs in a thread of its own, writes to the
windows directly, which GTK does not allow. macOS and Windows accept it. Running a configuration
file from the command line is not affected. Only the GTK2 widgets have been tried, not Qt5 or Qt6.
<!-- <<< Claude 2026-11-12 end -->

<!-- <<< Claude 2026-11-07 end -->

## Repository layout

| Path | Contents |
|---|---|
| `*.pas`, `*.lfm` | The Pascal units and the Lazarus form definitions. |
| `kinfert.lpi`, `kinfert.lpr` | The Lazarus project. |
| `kinfertcli.lpi`, `kinfertcli.lpr` | The program without windows, built from the same units. <!-- Claude 2026-11-19 KF-153 --> |
| `docs/KinFert-Manual.md` | User and reference manual: every window and option, the demographic model, the kin taxonomy, and the file formats. A first draft, with open questions collected in its Appendix F. |
| `model-comparison/` | The settings files and R scripts that compare the kin counted by KinFert with those of DemoKin and Socsim on the same rates (manual, chapter 15). <!-- Claude 2026-12-01 new row --> |
| `tools/` | `compareruns.lpr`, which compares two results folders, the reference configurations in `tools/verif/`, the regression test `regression.py`, and the small scripts described in `tools/README.md`. <!-- Claude 2026-11-19 KF-153, was: the five reference configurations and the regression test in tools/verif/ --> |

### The main units

| Unit | Role |
|---|---|
| `Kinship.pas` | The kinship engine: tree construction, the backward algorithms, threading, and the individual output files. |
| `Fertility.pas`, `FertilityRuntime.pas` | The fertility model and its month-by-month runtime. |
| `Nuptiality.pas` | Union formation, dissolution and repartnering. |
| `Mortality.pas` | Model life tables and survival. |
| `Parenthood.pas` | The person memory block and the parent-side bookkeeping. |
| `DemographicRegime.pas`, `StablePop.pas` | Per-cohort parameter sets, the cohort file, and the stable population. |
| `EducationalLevel.pas` | Assignment of educational level, with the three correlation modes. |
| `inheritance.pas` | Heirs, decedents and shares, under two algorithms. |
| `Declarations.pas`, `Init.pas` | Global types, the parameter objects, and their defaults. |
| `ReadCmdFileUnit.pas` | Reading and writing the configuration file. |
| `Utilities.pas`, `StringOfLib.pas` | File handling, formatting and messages. |
| `RandomNumbers.pas` | The random number generator, one instance per thread. |
| `Laz*.pas`, `lazkin*.pas` | The GUI windows and dialogs. |

## Citation

If you use KinFert in published work, please cite the program and the version you used. A formal citation entry is still to be added here.

## Licence

MIT. See `LICENSE`.

## Author

Daniel Devolder, Centre d'Estudis Demogràfics, Universitat Autònoma de Barcelona.
