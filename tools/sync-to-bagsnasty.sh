#!/bin/sh
# Copies PackYerBags into a BagsNasty checkout, the way BagsNasty has it built in:
#   Libs/PackYerBags                    (PackYerBags' addon files, translations and textures; no TOC, tests or banner)
# The kit is not copied: BagsNasty takes Libs/ForeverKit from the ForeverKit repository itself.
# Records this commit in Libs/PackYerBags/SOURCE, which BagsNasty's CI checks the copy
# against (its tools/check-bundle.sh). Commit and push here first, so SOURCE names a pushed commit.
# Usage: tools/sync-to-bagsnasty.sh ../bagsnasty
set -eu
BN=${1:?usage: tools/sync-to-bagsnasty.sh <bagsnasty checkout>}
BN=$(cd "$BN" && pwd) # absolute, before the cd below
cd "$(dirname "$0")/.."
# The files BagsNasty loads, in load order (Brain.lua and the engine stay out: BagsNasty judges).
FILES="Core.lua Skill.lua Pawn.lua Rules.lua Loot.lua Window.lua Swap.lua Watch.lua Gamepad.lua Pages.lua Options.lua"
if [ "$BN" = "$(pwd)" ]; then
  echo "give the BagsNasty checkout, not this one" >&2
  exit 1
fi
if [ -n "$(git status --porcelain -- $FILES Locales media)" ]; then
  echo "commit PackYerBags first: SOURCE must name a commit" >&2
  exit 1
fi
rm -rf "$BN/Libs/PackYerBags"
mkdir -p "$BN/Libs/PackYerBags/media" "$BN/Libs/PackYerBags/Locales"
# shellcheck disable=SC2086
cp $FILES "$BN/Libs/PackYerBags/"
# The banner is only for PackYerBags' own window, which the built-in copy never opens.
for f in media/*.tga; do
  [ "$f" = "media/banner.tga" ] || cp "$f" "$BN/Libs/PackYerBags/media/"
done
cp Locales/*.lua "$BN/Libs/PackYerBags/Locales/"
git rev-parse HEAD > "$BN/Libs/PackYerBags/SOURCE"
echo "synced PackYerBags $(git rev-parse --short HEAD) into $BN"
