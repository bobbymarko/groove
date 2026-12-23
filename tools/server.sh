#!/usr/bin/env bash
# Run a group ride server on this computer (R52).
#   tools/server.sh [scene=summer] [port=8799] [max=50] [bots=2]
# Riders join it in Groove: Ride together, then this computer's address.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
exec "$GODOT" --headless --path "$ROOT" -s tools/group_server.gd -- "$@"
