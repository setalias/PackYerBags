#!/bin/sh
# Checks that Libs/BagsNastyEngine is an exact copy of setalias/bagsnasty at the commit named in
# Libs/BagsNastyEngine/SOURCE. The engine is never edited here: change it in bagsnasty, then run
# its tools/sync-to-packyerbags.sh.
# Usage: tools/check-engine.sh
set -eu
cd "$(dirname "$0")/.."
SHA=$(cat Libs/BagsNastyEngine/SOURCE)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git init -q "$TMP"
git -C "$TMP" fetch -q --depth 1 https://github.com/setalias/bagsnasty.git "$SHA"
git -C "$TMP" checkout -q FETCH_HEAD
status=0
for f in Libs/BagsNastyEngine/*.lua; do
  cmp "$TMP/$(basename "$f")" "$f" || status=1
done
for f in Compat.lua Scanner.lua ItemData.lua QuestData.lua Learn.lua HandData.lua Engine.lua Assess.lua Marks.lua; do
  [ -f "Libs/BagsNastyEngine/$f" ] || { echo "missing Libs/BagsNastyEngine/$f" >&2; status=1; }
done
if [ "$status" -ne 0 ]; then
  echo "Libs/BagsNastyEngine differs from bagsnasty $SHA: run tools/sync-to-packyerbags.sh in bagsnasty" >&2
  exit 1
fi
echo "check-engine: Libs/BagsNastyEngine matches bagsnasty ${SHA}"
