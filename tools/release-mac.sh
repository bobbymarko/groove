#!/bin/zsh
# Export Groove for macOS (Developer ID signed, see export_presets.cfg), then notarize and staple it.
# Usage: tools/release-mac.sh   -> build/Groove-macos.zip. Run from a GUI Terminal (keychain).
set -e
cd "$(dirname "$0")/.."
/Applications/Godot.app/Contents/MacOS/Godot --headless --export-release "macOS" build/Groove-macos.zip
tools/notarize-mac.sh build/Groove-macos.zip
