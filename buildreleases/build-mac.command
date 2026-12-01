#!/bin/bash
# >>> Claude 2026-11-30 start  new file
#
# build-mac.command: builds the release binaries of KinFert on macOS (Apple Silicon) and
# packs them in one zip for the GitHub release.
#
# Double-click it in the Finder, or run it from a terminal:
#   buildreleases/build-mac.command            the version is kinfertVersion of Defines.pas
#   buildreleases/build-mac.command 0.9.1      the version is given
#
# What it does:
#   1. builds kinfert.lpi and kinfertcli.lpi in the Release build mode (optimised, without
#      debugging information, symbols stripped);
#   2. makes a fresh KinFert.app, with the executable itself inside instead of the link to the
#      project folder that Lazarus puts there, and without the .cfg files of this computer;
#   3. writes release/KinFert-v<version>-macOS-arm64.zip with KinFert.app, kinfertcli, LICENSE
#      and build-info.txt.
#
# lazbuild is looked for in the variable LAZBUILD, then on the PATH, then in the usual places.
# The Release build writes over KinFert and kinfertcli of the project folder: rebuild in the
# Default mode before going back to debugging.

set -euo pipefail

pauseIfFinder () {
	# a window opened by a double-click closes at once otherwise
	if [ -t 0 ] && [ -z "${KINFERT_NO_PAUSE:-}" ]; then
		read -r -n 1 -p "Press a key to close this window. " || true
		echo
	fi
}

onExit () {
	status=$?
	if [ $status -ne 0 ]; then
		echo
		echo "*** The release build stopped with an error (status $status). Nothing was published."
	fi
	pauseIfFinder
}
trap onExit EXIT

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
echo "KinFert folder: $ROOT"

# --- lazbuild ---
LAZBUILD="${LAZBUILD:-}"
if [ -z "$LAZBUILD" ]; then
	for candidate in "$(command -v lazbuild 2>/dev/null || true)" \
	                 "$HOME/fpcupdeluxe/lazarus/lazbuild" \
	                 "/Applications/Lazarus/lazbuild" \
	                 "/Applications/lazarus/lazbuild"; do
		if [ -n "$candidate" ] && [ -x "$candidate" ]; then
			LAZBUILD="$candidate"
			break
		fi
	done
fi
if [ -z "$LAZBUILD" ]; then
	echo "lazbuild was not found. Run again with its path, for instance:"
	echo "  LAZBUILD=~/fpcupdeluxe/lazarus/lazbuild buildreleases/build-mac.command"
	exit 1
fi
echo "lazbuild: $LAZBUILD ($("$LAZBUILD" --version 2>/dev/null | tail -1))"

# --- version and source ---
# the version of the program: {$define kinfertVersion:='0.9'} in Defines.pas, unless one is given
if [ $# -ge 1 ]; then
	VERSION="$1"
else
	VERSION="$(sed -n "s/.*kinfertVersion:='\([^']*\)'.*/\1/p" Defines.pas | head -1)"
fi
VERSION="${VERSION#v}"
if [ -z "$VERSION" ]; then
	echo "No version: kinfertVersion was not found in Defines.pas."
	exit 1
fi
echo "Version: $VERSION"
COMMIT="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
if [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null)" ]; then
	echo "Note: the folder has changes not committed; the binaries will not match a commit exactly."
	DIRTY="yes"
else
	DIRTY="no"
fi
if [ "$(uname -m)" != "arm64" ]; then
	echo "Note: this Mac is $(uname -m), not arm64; the zip is still named macOS-arm64."
fi

# --- build ---
echo
echo "=== Building kinfert.lpi (Release) ==="
"$LAZBUILD" -B --build-mode=Release kinfert.lpi
echo
echo "=== Building kinfertcli.lpi (Release) ==="
"$LAZBUILD" -B --build-mode=Release kinfertcli.lpi

for f in KinFert kinfertcli; do
	if [ ! -f "$f" ] || [ -L "$f" ]; then
		echo "The build did not produce $ROOT/$f."
		exit 1
	fi
done

# --- the application bundle ---
NAME="KinFert-v$VERSION-macOS-arm64"
STAGE="$ROOT/release/$NAME"
rm -rf "$STAGE" "$ROOT/release/$NAME.zip"
mkdir -p "$STAGE/KinFert.app/Contents/MacOS" "$STAGE/KinFert.app/Contents/Resources"
cp KinFert "$STAGE/KinFert.app/Contents/MacOS/KinFert"
printf 'APPLKinF' > "$STAGE/KinFert.app/Contents/PkgInfo"
cat > "$STAGE/KinFert.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple Computer//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>NSPrincipalClass</key>
  <string>KinFert</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>English</string>
  <key>CFBundleExecutable</key>
  <string>KinFert</string>
  <key>CFBundleName</key>
  <string>KinFert</string>
  <key>CFBundleIdentifier</key>
  <string>com.company.KinFert</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleSignature</key>
  <string>KinF</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
  <key>CSResourcesFileMapped</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST
cp kinfertcli "$STAGE/kinfertcli"
chmod 755 "$STAGE/KinFert.app/Contents/MacOS/KinFert" "$STAGE/kinfertcli"
cp LICENSE "$STAGE/LICENSE"

# an ad hoc signature for the whole bundle (the linker signs only the executable)
if command -v codesign >/dev/null 2>&1; then
	codesign --force --sign - "$STAGE/KinFert.app"
fi

cat > "$STAGE/build-info.txt" <<INFO
KinFert $VERSION, macOS Apple Silicon (arm64)
commit:         $COMMIT
uncommitted:    $DIRTY
built:          $(date '+%Y-%m-%d %H:%M %Z')
lazbuild:       $("$LAZBUILD" --version 2>/dev/null | tail -1)
fpc:            $(fpc -iV 2>/dev/null || echo "not on the PATH")
macOS:          $(sw_vers -productVersion 2>/dev/null || echo unknown)
build mode:     Release (optimisation 2, no debugging information, symbols stripped)

The application is not notarised by Apple. The first time, open it with a right-click (or
Control-click) on KinFert.app and Open, and confirm.
INFO

# --- the zip: no resource forks, extended attributes or quarantine flags ---
( cd "$ROOT/release" && ditto -c -k --norsrc --noextattr --noqtn --keepParent "$NAME" "$NAME.zip" )

echo
echo "=== Done ==="
ls -lh "$ROOT/release/$NAME.zip"
du -sh "$STAGE/KinFert.app/Contents/MacOS/KinFert" "$STAGE/kinfertcli"
echo
echo "Before attaching the zip to the GitHub release, run the regression test with these binaries:"
echo "  python3 tools/regression.py check --release"
# <<< Claude 2026-11-30 end
