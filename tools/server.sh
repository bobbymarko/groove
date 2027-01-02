#!/usr/bin/env bash
# Run a group ride server from the repository, for testing (R52). The one to
# host with is built by tools/build-server.sh.
#   tools/server.sh [scene=summer] [time=live] [port=8799] [max=50] [name=…] [password=…] [bots=2]
#   tools/server.sh list | kick <name> | ban <name> | unban <name>
#   kick and ban also take the number "list" shows: kick 7 (or "kick id 7";
#   a bare #7 needs quotes, as the shell reads it as a comment).
# Riders join it in Groove: Ride together, then this computer's address.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
exec "$GODOT" --headless --path "$ROOT" -s tools/group_server.gd -- "$@"
