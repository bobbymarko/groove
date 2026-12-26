#!/usr/bin/env bash
# Give Groove its next version, everywhere it is written.
#   tools/set-version.sh 0.0.21-beta.1     a beta
#   tools/set-version.sh 0.0.21            its release
set -euo pipefail
V="${1:?usage: tools/set-version.sh <version>}"
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-beta\.[0-9]+)?$ ]] || { echo "$V is neither a release (0.0.21) nor a beta (0.0.21-beta.1)"; exit 1; }
cd "$(dirname "$0")/.."
N="${V%%-*}"        # the systems' own version fields take numbers only; Groove shows and compares project.godot's
perl -pi -e "s/^config\/version=.*/config\/version=\"$V\"/" project.godot
perl -pi -e "s/^application\/(short_version|version)=\"\d.*/application\/\$1=\"$N\"/; s/^application\/file_version=\"\d.*/application\/file_version=\"$N.0\"/; s/^application\/product_version=\"\d.*/application\/product_version=\"$N\"/" export_presets.cfg
grep -n "^config/version=" project.godot
grep -nE "^application/(short_version|version|file_version|product_version)=" export_presets.cfg
