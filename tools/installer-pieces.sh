#!/usr/bin/env bash
# Cuts the large files of a Windows build into small pieces for the installer,
# so its progress bar moves as the bytes do (see tools/windows-installer.nsi).
#   tools/installer-pieces.sh build/Groove-windows build/Groove-windows-pieces
# Writes the pieces and pieces.nsh (what the installer puts in, in order) into
# the second folder; pass it to makensis as -DPIECES=<folder>.
set -euo pipefail
SRC="${1:?usage: tools/installer-pieces.sh <build folder> <pieces folder>}"
OUT="${2:?usage: tools/installer-pieces.sh <build folder> <pieces folder>}"
PIECE_MB=2                    # the size of a piece: about ninety steps for Groove
rm -rf "$OUT"
mkdir -p "$OUT"
LIST="$OUT/pieces.nsh"
: > "$LIST"
for f in "$SRC"/Groove.exe "$SRC"/Groove.pck "$SRC"/*.dll; do
  [ -f "$f" ] || continue
  name="$(basename "$f")"
  if [ "$(wc -c < "$f")" -le $((PIECE_MB * 2 * 1024 * 1024)) ]; then
    echo "!insertmacro Whole \"$name\"" >> "$LIST"
    continue
  fi
  split -b "${PIECE_MB}m" -a 3 "$f" "$OUT/$name."
  echo "!insertmacro Cut \"$name\"" >> "$LIST"
  for piece in "$OUT/$name".???; do      # aaa, aab, ...: the glob sorts them
    echo "!insertmacro Piece \"$(basename "$piece")\"" >> "$LIST"
  done
  echo "!insertmacro Done \"$name\"" >> "$LIST"
done
