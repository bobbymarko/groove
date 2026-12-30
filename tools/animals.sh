#!/usr/bin/env bash
# Opens the animal viewer (tools/animal_viewer.gd): every wild animal and what it does.
#   tools/animals.sh [fox|deer|rabbit|raccoon|songbird|crow|hawk|goose|duck]
# The trainer's radio stays off, so it can be open beside Groove.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUNNER="$ROOT/build/GrooveDev.app"
[ -d "$RUNNER" ] || "$ROOT/tools/make-dev-runner.sh"
"$RUNNER/Contents/MacOS/Godot" --headless --path "$ROOT" --import > "$ROOT/build/import.log" 2>&1 || true
open -n "$RUNNER" --args --path "$ROOT" --log-file "$ROOT/build/animals.log" res://tools/animal_viewer.tscn -- no-radio "$@"
