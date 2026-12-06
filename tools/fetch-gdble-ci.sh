#!/usr/bin/env bash
# Puts the Linux and Windows GDBLE libraries built by the "GDBLE libraries"
# workflow (.github/workflows/gdble.yml) into addons/gdble.
#   tools/fetch-gdble-ci.sh            # the latest successful run
#   tools/fetch-gdble-ci.sh <run-id>   # a particular run
# Needs the GitHub CLI (gh), signed in.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUN="${1:-$(gh run list --workflow gdble.yml --status success --limit 1 --json databaseId -q '.[0].databaseId')}"
[ -n "$RUN" ] || { echo "no successful run of gdble.yml yet: start one from the Actions tab"; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
gh run download "$RUN" --dir "$TMP"
for f in "$TMP"/*/libgdble.*; do
  case "$f" in *.txt) continue ;; esac
  cp "$f" "$ROOT/addons/gdble/"
  echo "Installed addons/gdble/$(basename "$f"): $(cat "${f%.*}.txt" 2>/dev/null || true)"
done
