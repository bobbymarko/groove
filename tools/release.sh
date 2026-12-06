#!/usr/bin/env bash
# Export the macOS and Windows builds, zip them with the version number, put
# the Mac app on a disk image (tools/make-dmg.sh; the zip stays for the in-app
# updater) and build the Windows installer (tools/windows-installer.nsi). The Linux build is
# made too when its GDBLE library is in addons/gdble (libgdble.linux.x86_64.so,
# built on Linux with tools/build-gdble.sh); without it Linux is skipped.
#   tools/release.sh 0.0.2
# Needs the Godot 4.7.2 export templates, the GDBLE libraries for both
# platforms in addons/gdble (see docs/dev-setup.md) and NSIS (brew install
# makensis). Upload with:
#   gh release create v<version> build/Groove-<version>-macos.dmg build/Groove-<version>-macos.zip build/Groove-<version>-windows-setup.exe build/Groove-<version>-windows-x86_64.zip
set -euo pipefail
VERSION="${1:?usage: tools/release.sh <version>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
cd "$ROOT"
grep -q "application/version=\"$VERSION\"" export_presets.cfg || { echo "export_presets.cfg is not at version $VERSION"; exit 1; }
grep -q "config/version=\"$VERSION\"" project.godot || { echo "project.godot is not at version $VERSION (the app reports this one to the updater)"; exit 1; }
ls addons/gdble/*.dylib >/dev/null 2>&1 || { echo "missing macOS GDBLE library"; exit 1; }
ls addons/gdble/*.dll >/dev/null 2>&1 || { echo "missing Windows GDBLE library"; exit 1; }
command -v makensis >/dev/null || { echo "missing NSIS: brew install makensis"; exit 1; }
LINUX=0
ls addons/gdble/libgdble.linux.x86_64.so >/dev/null 2>&1 && LINUX=1 || echo "no Linux GDBLE library: skipping the Linux build"
rm -rf build/Groove-macos.zip build/Groove-windows build/Groove-linux
mkdir -p build/Groove-windows
"$GODOT" --headless --path "$ROOT" --import > build/import.log 2>&1 || true
"$GODOT" --headless --path "$ROOT" --export-release "macOS" build/Groove-macos.zip > build/export-macos.log 2>&1
"$GODOT" --headless --path "$ROOT" --export-release "Windows Desktop" build/Groove-windows/Groove.exe > build/export-windows.log 2>&1
grep -iE "error|failed" build/export-macos.log build/export-windows.log && { echo "export reported errors, see build/export-*.log"; exit 1; } || true
if [ "$LINUX" = 1 ]; then
  mkdir -p build/Groove-linux
  "$GODOT" --headless --path "$ROOT" --export-release "Linux" build/Groove-linux/Groove.x86_64 > build/export-linux.log 2>&1
  grep -iE "error|failed" build/export-linux.log && { echo "Linux export reported errors, see build/export-linux.log"; exit 1; } || true
  chmod +x build/Groove-linux/Groove.x86_64
  rm -f "build/Groove-$VERSION-linux-x86_64.zip"
  (cd build/Groove-linux && zip -qr "../Groove-$VERSION-linux-x86_64.zip" .)   # zip keeps the executable bit
  ls -la "build/Groove-$VERSION-linux-x86_64.zip"
fi
mv build/Groove-macos.zip "build/Groove-$VERSION-macos.zip"
"$ROOT/tools/make-dmg.sh" "$VERSION"
rm -f "build/Groove-$VERSION-windows-x86_64.zip"
(cd build/Groove-windows && zip -qr "../Groove-$VERSION-windows-x86_64.zip" .)
# (makensis crashes without a UTF-8 locale)
LC_ALL=en_US.UTF-8 makensis -V2 -DVERSION="$VERSION" -DSRC="$ROOT/build/Groove-windows" \
  -DOUT="$ROOT/build/Groove-$VERSION-windows-setup.exe" tools/windows-installer.nsi > build/installer.log 2>&1 \
  || { echo "installer build failed, see build/installer.log"; exit 1; }
ls -la "build/Groove-$VERSION-macos.dmg" "build/Groove-$VERSION-macos.zip" "build/Groove-$VERSION-windows-setup.exe" "build/Groove-$VERSION-windows-x86_64.zip"
