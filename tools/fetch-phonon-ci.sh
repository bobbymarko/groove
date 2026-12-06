#!/usr/bin/env bash
# Puts the Phonon extension built by the "Phonon libraries" workflow
# (.github/workflows/phonon.yml) into addons/phonon: the universal macOS, Linux
# and Windows libraries and the third-party notices, for a release.
#   tools/fetch-phonon-ci.sh            # the latest successful run
#   tools/fetch-phonon-ci.sh <run-id>   # a particular run
# Needs the GitHub CLI (gh), signed in.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUN="${1:-$(gh run list --workflow phonon.yml --status success --limit 1 --json databaseId -q '.[0].databaseId')}"
[ -n "$RUN" ] || { echo "no successful run of phonon.yml yet: start one from the Actions tab"; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
gh run download "$RUN" --name phonon-addon --dir "$TMP"
rm -rf "$ROOT/addons/phonon/bin"
mkdir -p "$ROOT/addons/phonon"
cp -R "$TMP/phonon/." "$ROOT/addons/phonon/"
xattr -dr com.apple.quarantine "$ROOT/addons/phonon/bin" 2>/dev/null || true
echo "Installed addons/phonon: $(cat "$ROOT/addons/phonon/BUILD.txt")"
lipo -info "$ROOT/addons/phonon/bin/macos/libphonon_godot.dylib" 2>/dev/null || true
