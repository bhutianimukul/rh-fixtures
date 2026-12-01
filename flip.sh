#!/usr/bin/env bash
# Flip hosted fixtures between their recording (v1) and replay (v2/v3) DOM, push, wait for GitHub Pages.
#
#   ./flip.sh v1|v2|v3 [case ...]
#     case   = heal case name (f2, n5, gx8, many, combo page tb/guards/actions, or folder case bigdom): copies <case>-vN.html over <case>.html
#              no case given = every heal case that has a -vN file (robust pages are not touched)
#     rp     = all robust pages: v2 copies rp-replays/* over rp/*, v1 copies rp-recordings/* back
#     TC-NN  = one robust page, same rule as rp
#
# One commit per run, so a whole suite flips at once.
set -euo pipefail
cd "$(dirname "$0")"

REPO=bhutianimukul/rh-fixtures
TIMEOUT=300

ver="${1:-}"
case "$ver" in v1|v2|v3) ;; *) echo "usage: ./flip.sh v1|v2|v3 [case|rp|TC-NN ...]" >&2; exit 2 ;; esac
shift

flip_rp() { # $1 = TC-NN
  local src
  case "$ver" in v1) src=rp-recordings ;; v2) src=rp-replays ;; *) echo "skip $1: robust pages have no $ver" >&2; return ;; esac
  [ -d "$src/$1" ] || { echo "skip $1: no $src/$1" >&2; return; }
  rm -rf "rp/$1" && cp -R "$src/$1" "rp/$1"
  echo "rp/$1 <- $src/$1"
}

flip_case() { # $1 = case name (f2, or a combo page: tb / combo/tb)
  local c="${1%.html}"; c="${c%/}"
  [ ! -f "$c-v1.html" ] && [ -f "combo/$c-v1.html" ] && c="combo/$c"
  [ ! -f "$c-v1.html" ] && [ -f "$c/index-v1.html" ] && c="$c/index"   # folder case: bigdom
  if [ -f "$c-$ver.html" ]; then cp "$c-$ver.html" "$c.html"; echo "$c.html <- $c-$ver.html"
  else echo "skip $c: no $c-$ver.html" >&2; fi
}

if [ $# -eq 0 ]; then
  for f in *-v1.html combo/*-v1.html */index-v1.html; do flip_case "${f%-v1.html}"; done
else
  for a in "$@"; do
    case "$a" in
      rp) for d in rp-recordings/TC-*; do flip_rp "$(basename "$d")"; done ;;
      TC-*) flip_rp "$a" ;;
      *) flip_case "$a" ;;
    esac
  done
fi

git add -A
if git diff --cached --quiet; then echo "nothing changed (already at $ver)"; exit 0; fi
git commit -q -m "flip $ver ${*:-all}"
git push -q origin main
sha=$(git rev-parse HEAD)
echo "pushed $sha, waiting for the Pages build..."

start=$(date +%s)
while :; do
  read -r status commit < <(gh api "repos/$REPO/pages/builds/latest" --jq '"\(.status) \(.commit)"' 2>/dev/null || echo "unknown none")
  now=$(date +%s); el=$((now - start))
  if [ "$status" = built ] && [ "$commit" = "$sha" ]; then
    echo "Pages build done in ${el}s."
    break
  fi
  if [ "$status" = errored ] && [ "$commit" = "$sha" ]; then echo "Pages build errored after ${el}s" >&2; exit 1; fi
  if [ $el -ge $TIMEOUT ]; then echo "timeout after ${el}s (last: $status $commit)" >&2; exit 1; fi
  sleep 5
done
echo "Pages served the new page right after the build in tests; if a page looks stale, add ?t=<anything> to the URL."
if git diff --name-only HEAD~1 HEAD | grep -q '^xo/'; then
  echo "WARNING: xo/ (cross-origin frames on raw.githack.com) changed: githack took ~6 min to serve a change in tests."
fi
