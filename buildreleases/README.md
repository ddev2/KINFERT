<!-- >>> Claude 2026-11-30 start  new file -->
# Release builds

Two scripts build the binaries attached to a GitHub release, each on its own system. Both build
`kinfert.lpi` and `kinfertcli.lpi` in the **Release** build mode (optimisation 2, no debugging
information, symbols stripped) and write one zip in `release/`, which git ignores.

| Script | Run it on | Writes |
|---|---|---|
| `build-mac.command` | a Mac with Apple Silicon | `release/KinFert-v<version>-macOS-arm64.zip`: `KinFert.app`, `kinfertcli`, `LICENSE`, `build-info.txt` |
| `build-windows.cmd` | Windows 10 or 11, 64 bits | `release/KinFert-v<version>-Windows-x64.zip`: `KinFert.exe`, `kinfertcli.exe`, `LICENSE.txt`, `build-info.txt` |

Double-click the script, or run it from a terminal, optionally with the version:

```
buildreleases/build-mac.command 0.9.1
buildreleases\build-windows.cmd 0.9.1
```

Without a version, the scripts take `kinfertVersion` from `Defines.pas`
(`{$define kinfertVersion:='0.9'}` gives `KinFert-v0.9-...zip`), so change it there before a
release. `build-info.txt` records the commit, whether files had changes not committed, the
Lazarus and FPC versions and the date, so a binary can be traced to its source.

Each script looks for `lazbuild` in the variable `LAZBUILD`, then on the `PATH`, then where
fpcupdeluxe and the Lazarus installers put it. If it is elsewhere, give its path:

```
LAZBUILD=/path/to/lazbuild buildreleases/build-mac.command
set LAZBUILD=C:\path\to\lazbuild.exe   (then run build-windows.cmd from the same window)
```

On macOS, the script assembles a new `KinFert.app` with the executable inside it. The bundle
Lazarus makes in the project folder holds only a link to the executable, which would be empty on
another computer, and it may hold the `.cfg` files of this computer. The bundle gets an ad hoc
signature; it is not notarised, so the first opening needs a right-click and Open.

The Release build writes over `KinFert` and `kinfertcli` (`KinFert.exe` and `kinfertcli.exe`) in
the project folder. Rebuild in the Default mode before debugging again.

Before attaching the zips to the release, run the regression test with them, as described in
`tools/README.md` (`python3 tools/regression.py check --release`).
<!-- <<< Claude 2026-11-30 end -->
