#!/usr/bin/env bash
# Put what tools/release.sh built on GitHub, in two steps:
#   tools/publish.sh draft 0.0.21-beta.1 notes.md    uploads it; only we can see it
#   gh workflow run ride-check.yml -f version=0.0.21-beta.1
#   tools/publish.sh live 0.0.21-beta.1              out it goes
# A version with "-beta" becomes a GitHub pre-release: only people who chose
# betas in Settings are offered it. Afterwards this checks what GitHub calls the
# latest release, which is what everyone else is offered.
set -euo pipefail
STEP="${1:-}"; V="${2:-}"
REPO=bobbymarko/groove
cd "$(dirname "$0")/.."
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-beta\.[0-9]+)?$ ]] || { sed -n '2,9p' "$0"; exit 1; }
BETA=false; [[ "$V" == *-beta* ]] && BETA=true
latest() { gh api "repos/$REPO/releases/latest" --jq .tag_name; }

case "$STEP" in
draft)
  NOTES="${3:?give a file with the release notes}"
  [ -f "$NOTES" ] || { echo "no notes at $NOTES"; exit 1; }
  FILES=("build/Groove-$V-macos.dmg" "build/Groove-$V-macos.zip" "build/Groove-$V-windows-setup.exe" "build/Groove-$V-windows-x86_64.zip")
  for f in "build/Groove-$V-linux-x86_64.zip" build/groove-server-"$V"-linux-*.tar.gz; do [ ! -f "$f" ] || FILES+=("$f"); done
  for f in "${FILES[@]}"; do [ -f "$f" ] || { echo "missing $f: run tools/release.sh $V"; exit 1; }; done
  [ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "there are uncommitted changes"; exit 1; }
  HEAD="$(git rev-parse HEAD)"
  git grep -q "^config/version=\"$V\"" HEAD -- project.godot || { echo "this commit is not version $V"; exit 1; }
  git fetch -q origin
  [ -n "$(git branch -r --contains "$HEAD")" ] || { echo "push this commit first: the release is tagged on it"; exit 1; }
  if [ "$BETA" = false ] && ! git merge-base --is-ancestor "$HEAD" origin/main; then echo "a release is made from main"; exit 1; fi
  gh release create "v$V" "${FILES[@]}" --repo "$REPO" --draft --prerelease="$BETA" --target "$HEAD" --title "Groove $V" --notes-file "$NOTES"
  ;;
live)
  WAS="$(latest)"
  [ "$(gh release view "v$V" --repo "$REPO" --json isDraft --jq .isDraft)" = true ] || { echo "v$V is not a draft"; exit 1; }
  if [ "$BETA" = true ]; then
    gh release edit "v$V" --repo "$REPO" --draft=false --prerelease --latest=false
    WANT="$WAS"
  else
    gh release edit "v$V" --repo "$REPO" --draft=false --prerelease=false --latest
    WANT="v$V"
  fi
  NOW="$(latest)"
  echo "Everyone is offered: $NOW"
  [ "$NOW" = "$WANT" ] || { echo "WRONG: that should be $WANT"; exit 1; }
  ;;
*)
  sed -n '2,9p' "$0"; exit 1 ;;
esac
