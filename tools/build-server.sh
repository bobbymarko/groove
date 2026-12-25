#!/usr/bin/env bash
# Build the group ride server people host themselves (R52): a small project of
# its own (server/) with core/group copied in, for Linux on x86_64 and arm64.
#   tools/build-server.sh   -> build/groove-server-<version>-linux-<arch>.tar.gz
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"
SRC="$ROOT/build/server-src"
rm -rf "$SRC"; mkdir -p "$SRC" && touch "$ROOT/build/.gdignore"
cp "$ROOT"/server/{project.godot,export_presets.cfg,main.gd,main.tscn} "$SRC/"
cp "$ROOT"/core/group/group_{protocol,server,host}.gd "$SRC/"
"$GODOT" --headless --path "$SRC" --import > "$SRC/import.log" 2>&1 || true
for ARCH in x86_64 arm64; do
  NAME="groove-server-$VERSION-linux-$ARCH"
  OUT="$SRC/out/$NAME"; mkdir -p "$OUT/bin"
  "$GODOT" --headless --path "$SRC" --export-release "$ARCH" "$OUT/bin/groove-server" > "$SRC/export-$ARCH.log" 2>&1 || true
  if grep -qiE "error|failed" "$SRC/import.log" "$SRC/export-$ARCH.log" || [ ! -s "$OUT/bin/groove-server" ]; then
    echo "server export failed, see $SRC/export-$ARCH.log"; exit 1
  fi
  cp "$ROOT"/server/{groove-server,server.cfg,groove-server.service,Dockerfile,compose.yaml,README.md} "$ROOT/LICENSE" "$OUT/"
  chmod +x "$OUT/groove-server" "$OUT/bin/groove-server"
  COPYFILE_DISABLE=1 tar -C "$SRC/out" --no-xattrs -czf "$ROOT/build/$NAME.tar.gz" "$NAME"
  ls -la "$ROOT/build/$NAME.tar.gz"
done
