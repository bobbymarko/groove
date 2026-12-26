#!/usr/bin/env bash
# Export the macOS and Windows builds, zip them with the version number, notarize
# and staple the Mac app (tools/notarize-mac.sh), put it on a disk image
# (tools/make-dmg.sh; the zip stays for the in-app updater) and build the Windows installer (tools/windows-installer.nsi). The Linux build is
# made too when its GDBLE library is in addons/gdble (libgdble.linux.x86_64.so,
# built on Linux with tools/build-gdble.sh); without it Linux is skipped.
#   tools/set-version.sh 0.0.21-beta.1 && tools/release.sh 0.0.21-beta.1     (or 0.0.21)
# Needs the Godot 4.7.2 export templates, the GDBLE libraries for both
# platforms in addons/gdble (see docs/dev-setup.md), the coach voice's Phonon
# extension from CI (tools/fetch-phonon-ci.sh), NSIS (brew install makensis), and the
# LLC's Developer ID certificate and "wfa-notary" login in the keychain. Upload with tools/publish.sh,
# which keeps betas away from everyone who has not asked for them.
set -euo pipefail
VERSION="${1:?usage: tools/release.sh <version>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
cd "$ROOT"
grep -q "application/version=\"${VERSION%%-*}\"" export_presets.cfg || { echo "export_presets.cfg is not at version ${VERSION%%-*}: run tools/set-version.sh $VERSION"; exit 1; }
grep -q "config/version=\"$VERSION\"" project.godot || { echo "project.godot is not at version $VERSION (the app reports this one to the updater)"; exit 1; }
ls addons/gdble/*.dylib >/dev/null 2>&1 || { echo "missing macOS GDBLE library"; exit 1; }
ls addons/gdble/*.dll >/dev/null 2>&1 || { echo "missing Windows GDBLE library"; exit 1; }
# The coach's voice (R48): one universal Mac library, the Windows one, and the notices of what is built into them.
lipo -archs addons/phonon/bin/macos/libphonon_godot.dylib 2>/dev/null | grep -q x86_64 && lipo -archs addons/phonon/bin/macos/libphonon_godot.dylib | grep -q arm64 \
  || { echo "missing the universal macOS Phonon library: tools/fetch-phonon-ci.sh"; exit 1; }
ls addons/phonon/bin/windows/phonon_godot.x86_64.dll >/dev/null 2>&1 || { echo "missing the Windows Phonon library: tools/fetch-phonon-ci.sh"; exit 1; }
ls addons/phonon/THIRD_PARTY_NOTICES.md >/dev/null 2>&1 || { echo "missing addons/phonon/THIRD_PARTY_NOTICES.md: tools/fetch-phonon-ci.sh"; exit 1; }
command -v makensis >/dev/null || { echo "missing NSIS: brew install makensis"; exit 1; }
"$ROOT/tools/notarize-mac.sh" --check || exit 1
LINUX=0
ls addons/gdble/libgdble.linux.x86_64.so >/dev/null 2>&1 && LINUX=1 || echo "no Linux GDBLE library: skipping the Linux build"
[ "$LINUX" = 0 ] || ls addons/phonon/bin/linux/libphonon_godot.x86_64.so >/dev/null 2>&1 || { echo "missing the Linux Phonon library: tools/fetch-phonon-ci.sh"; exit 1; }
# Godot 4.7 crashes at the end of a headless import that first meets an extension
# (godotengine/godot#111645): list them up front so they load at start-up.
mkdir -p .godot
printf 'res://addons/gdble/gdble.gdextension\nres://addons/phonon/phonon.gdextension\n' > .godot/extension_list.cfg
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
# Before the disk image, so both downloads carry the stapled app.
"$ROOT/tools/notarize-mac.sh" "build/Groove-$VERSION-macos.zip"
"$ROOT/tools/make-dmg.sh" "$VERSION"
# The exported Mac app must load the coach's voice, speak and open Settings' voice menu: a script
# error that only prints in the editor closes an exported game (0.0.13's voice menu).
CHECK="$(mktemp -d)"
ditto -x -k "build/Groove-$VERSION-macos.zip" "$CHECK"
VC="$(perl -e 'alarm 180; exec @ARGV' "$CHECK/Groove.app/Contents/MacOS/Groove" --headless -- voicecheck 2>&1 | grep "\[voicecheck\]" || true)"
# And press Where to ride's tabs and seasons and a course ride's Skip, H and End (app/ride_check.gd).
RC="$(perl -e 'alarm 240; exec @ARGV' "$CHECK/Groove.app/Contents/MacOS/Groove" --headless -- ridecheck 2>&1 | grep "\[ridecheck\]" || true)"
# And ride the routes that come with it, on their packed ground.
SC="$(perl -e 'alarm 240; exec @ARGV' "$CHECK/Groove.app/Contents/MacOS/Groove" --headless -- ridecheck showcase 2>&1 | grep "\[ridecheck\]" || true)"
rm -rf "$CHECK"
echo "${RC:-[ridecheck] no answer: the app crashed or hung}"
case "$RC" in
  *"ok:"*) ;;
  *) echo "the exported Mac app failed its ride check"; exit 1 ;;
esac
echo "${SC:-[ridecheck] no answer from the showcase ride: the app crashed or hung}"
case "$SC" in
  *"ok:"*) ;;
  *) echo "the exported Mac app failed its showcase ride"; exit 1 ;;
esac
echo "${VC:-[voicecheck] no answer: the app crashed or hung}"
case "$VC" in
  *"ok:"*) ;;
  *"not downloaded"*) echo "  (download the voice in Settings to check it)" ;;
  *) echo "the exported Mac app failed its voice check"; exit 1 ;;
esac
rm -f "build/Groove-$VERSION-windows-x86_64.zip"
(cd build/Groove-windows && zip -qr "../Groove-$VERSION-windows-x86_64.zip" .)
# The large files go into the installer in small pieces, so its progress bar moves as the bytes do.
"$ROOT/tools/installer-pieces.sh" "$ROOT/build/Groove-windows" "$ROOT/build/Groove-windows-pieces"
# (makensis crashes without a UTF-8 locale)
LC_ALL=en_US.UTF-8 makensis -V2 -DVERSION="$VERSION" -DNUMERIC="${VERSION%%-*}" -DSRC="$ROOT/build/Groove-windows" \
  -DPIECES="$ROOT/build/Groove-windows-pieces" \
  -DOUT="$ROOT/build/Groove-$VERSION-windows-setup.exe" tools/windows-installer.nsi > build/installer.log 2>&1 \
  || { echo "installer build failed, see build/installer.log"; exit 1; }
"$ROOT/tools/build-server.sh"   # the group ride server people host themselves (R52)
ls -la "build/Groove-$VERSION-macos.dmg" "build/Groove-$VERSION-macos.zip" "build/Groove-$VERSION-windows-setup.exe" "build/Groove-$VERSION-windows-x86_64.zip"
