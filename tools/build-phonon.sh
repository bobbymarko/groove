#!/usr/bin/env bash
# Builds Gradium's Phonon text-to-speech extension for Godot (MIT OR Apache-2.0,
# https://github.com/gradium-ai/phonon-godot) from source for this machine and
# installs it into addons/phonon. Pinned to a known commit. The model itself is
# not installed: PhononSpeaker downloads it on first load.
#
# Requires: cargo (brew install rust), git.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/build" && touch "$ROOT/build/.gdignore"
REPO="${PHONON_REPO:-https://github.com/gradium-ai/phonon-godot.git}"
COMMIT="${PHONON_COMMIT:-main}"
SRC="$ROOT/build/phonon-godot-src"

[ -d "$SRC/.git" ] || git clone -q "$REPO" "$SRC"
git -C "$SRC" fetch -q origin
git -C "$SRC" checkout -q "$COMMIT"
(cd "$SRC" && cargo build --release --locked)

mkdir -p "$ROOT/addons/phonon"
cp -R "$SRC/addons/phonon/." "$ROOT/addons/phonon/"
case "$(uname -s)" in
  Darwin) mkdir -p "$ROOT/addons/phonon/bin/macos"
          cp "$SRC/target/release/libphonon_godot.dylib" "$ROOT/addons/phonon/bin/macos/" ;;
  Linux)  mkdir -p "$ROOT/addons/phonon/bin/linux"
          cp "$SRC/target/release/libphonon_godot.so" "$ROOT/addons/phonon/bin/linux/libphonon_godot.x86_64.so" ;;
  *) echo "Unsupported host: $(uname -s)"; exit 1 ;;
esac
echo "Installed addons/phonon from phonon-godot $(git -C "$SRC" rev-parse --short HEAD) ($(git -C "$SRC" log -1 --format=%cs))"
