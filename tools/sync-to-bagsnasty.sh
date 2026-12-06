#!/bin/sh
# Copies PackYerBags and the shared kit into a BagsNasty checkout, the way BagsNasty bundles them:
#   Libs/LibStub, Libs/ForeverKit       (shared, the same files in both addons)
#   Libs/PackYerBags                    (PackYerBags' addon files and media, no TOC or tests)
# and records this commit in Libs/PackYerBags/SOURCE, which BagsNasty's CI checks the copy
# against. Commit here first, so SOURCE names a pushed commit.
# Usage: tools/sync-to-bagsnasty.sh ../bagsnasty
set -eu
BN=${1:?usage: tools/sync-to-bagsnasty.sh <bagsnasty checkout>}
BN=$(cd "$BN" && pwd) # absolute, before the cd below
cd "$(dirname "$0")/.."
if [ "$BN" = "$(pwd)" ]; then
  echo "give the BagsNasty checkout, not this one" >&2
  exit 1
fi
if [ -n "$(git status --porcelain -- Libs Core.lua Rules.lua Swap.lua Pages.lua Options.lua media)" ]; then
  echo "commit PackYerBags first: SOURCE must name a commit" >&2
  exit 1
fi
rm -rf "$BN/Libs/LibStub" "$BN/Libs/ForeverKit" "$BN/Libs/PackYerBags"
mkdir -p "$BN/Libs/PackYerBags/media"
cp -r Libs/LibStub Libs/ForeverKit "$BN/Libs/"
cp Core.lua Rules.lua Swap.lua Pages.lua Options.lua "$BN/Libs/PackYerBags/"
cp media/*.tga "$BN/Libs/PackYerBags/media/"
git rev-parse HEAD > "$BN/Libs/PackYerBags/SOURCE"
echo "synced PackYerBags $(git rev-parse --short HEAD) into $BN"
