#!/usr/bin/env bash
# The macOS download as a disk image: Groove.app beside an Applications
# shortcut, on the background drawn by tools/dmg_art.gd. Made from the export's
# zip, which stays on the release too: the in-app updater downloads that.
#   tools/make-dmg.sh 0.0.12      (after tools/release.sh has made the zip)
# Lays the window out through Finder (AppleScript); the first run may ask to
# let the terminal control Finder. Without that the image still works, just
# without the arranged window.
set -euo pipefail
VERSION="${1:?usage: tools/make-dmg.sh <version>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ZIP="$ROOT/build/Groove-$VERSION-macos.zip"
OUT="$ROOT/build/Groove-$VERSION-macos.dmg"
VOL="Groove"
[ -f "$ZIP" ] || { echo "missing $ZIP (run tools/release.sh first)"; exit 1; }
[ -d "/Volumes/$VOL" ] && { echo "a volume named $VOL is mounted: eject it first"; exit 1; }
STAGE="$ROOT/build/dmg-stage"; RW="$ROOT/build/dmg-rw.dmg"
rm -rf "$STAGE" "$RW" "$OUT"
mkdir -p "$STAGE/.background"
ditto -x -k "$ZIP" "$STAGE"
[ -d "$STAGE/Groove.app" ] || { echo "the zip has no Groove.app"; exit 1; }
ln -s /Applications "$STAGE/Applications"
tiffutil -cathidpicheck "$ROOT/tools/dmg/background.png" "$ROOT/tools/dmg/background@2x.png" \
  -out "$STAGE/.background/background.tiff" >/dev/null 2>&1
MB=$(( $(du -sm "$STAGE" | cut -f1) + 40 ))
hdiutil create -quiet -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -size "${MB}m" "$RW"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$RW"
# Window: 640 x 460 of content (the background's size), icons where tools/dmg_art.gd drew their places.
if ! osascript <<OSA
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 840, 608}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Groove.app" of container window to {190, 216}
    set position of item "Applications" of container window to {450, 216}
    set extension hidden of item "Groove.app" to true
    close
    open
    set bounds of container window to {200, 120, 840, 608}
    update without registering applications
    delay 2
    close
    delay 1
  end tell
end tell
OSA
then
  echo "warning: Finder did not lay out the window; the image works but opens unarranged"
fi
# Finder writes the layout (.DS_Store) when it gets round to it.
for _ in $(seq 20); do [ -f "/Volumes/$VOL/.DS_Store" ] && break; sleep 0.5; done
sync
hdiutil detach -quiet "/Volumes/$VOL" || hdiutil detach -quiet -force "/Volumes/$VOL"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT"
rm -rf "$STAGE" "$RW"
ls -la "$OUT"
