#!/usr/bin/env bash
# Builds Gradium's Phonon text-to-speech extension for Godot (MIT OR Apache-2.0,
# https://github.com/gradium-ai/phonon-godot) from source for this machine and
# installs it into addons/phonon, for this Mac only (a release takes the universal
# library and the other platforms' from CI: tools/fetch-phonon-ci.sh). Pinned to a
# known commit, with our patches in tools/phonon on top (none now). The model is not
# installed: Settings downloads it (core/voice).
#
# Requires: cargo (brew install rust), git.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/build" && touch "$ROOT/build/.gdignore"
REPO="${PHONON_REPO:-https://github.com/gradium-ai/phonon-godot.git}"
COMMIT="${PHONON_COMMIT:-95d2f184e8170351369036fec93179857727a879}"   # as .github/workflows/phonon.yml
SRC="$ROOT/build/phonon-godot-src"

[ -d "$SRC/.git" ] || git clone -q "$REPO" "$SRC"
git -C "$SRC" fetch -q origin
git -C "$SRC" checkout -q -f "$COMMIT"   # -f: drops the patches of the last build
for p in "$ROOT"/tools/phonon/*.patch; do if [ -f "$p" ]; then git -C "$SRC" apply "$p"; fi; done   # as CI does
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
