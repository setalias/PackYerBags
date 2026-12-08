# Contributing

## Layout

| File | Job |
| --- | --- |
| `PackYerBags.toc` | Addon metadata and load order. A new file here needs a full game restart. |
| `Libs/LibStub/` | The library version stub (public domain). |
| `Libs/ForeverKit/` | The shared kit, also in BagsNasty: secret-value guards, money, events, the log, window spots (`Kit.lua`), bag and item reads (`Items.lua`), the settings window and its widgets (`Settings.lua`), the copyable text window (`TextWindow.lua`), the minimap button (`Minimap.lua`). |
| `Core.lua` | Shared table, saved settings, settings from BagsNasty, the log, events, start-up. |
| `Brain.lua` | Standalone only: hosts BagsNasty's engine when BagsNasty is not installed (helpers, saved table `PackYerBagsDB.brain`, scans) and answers like `BagsNastyAPI`. Not bundled into BagsNasty. |
| `Libs/BagsNastyEngine/` | An exact copy of BagsNasty's decision engine (Compat, Scanner, ItemData, QuestData, Learn, HandData, Engine, Assess, Marks). Never edited here. Not bundled into BagsNasty. |
| `Rules.lua` | What can be offered, what it is worth, skill-up materials, Pawn upgrades. Plain functions, fully testable. |
| `Swap.lua` | The swap window, Delete & Loot, the game's loot window, events. |
| `Pages.lua` | Settings pages. BagsNasty's window shows the same pages. |
| `Options.lua` | Own settings window, log window, minimap button, AddOn Compartment, Options > AddOns page, key binding, `/pyb`. |
| `Bindings.xml` | The Delete & Loot key binding. |
| `tests/mock.lua` | A stand-in for the game client (adapted from BagsNasty's). |
| `tests/run.lua` | The test suite. |
| `tools/` | Development checks and scripts. Not shipped. |

## Two copies, one running

PackYerBags ships on its own and bundled inside BagsNasty (`BagsNasty/Libs/PackYerBags`).

- Every PackYerBags file keeps its state in `ns.PYB`. Bundled, `ns` is BagsNasty's namespace, so
  nothing may use any other name in `ns` (apart from `ns.ForeverKitLoading` while the kit loads).
- The standalone addon starts at `PLAYER_LOGIN`. The bundled copy starts only when BagsNasty
  calls `PYB.StartBundled(BagsNastyDB)`, and stays asleep when the PackYerBags addon is loaded.
- Globals (the compartment functions, `PackYerBags_Confirm`, binding names) are defined only by
  the standalone copy. The running copy publishes itself as `PackYerBags`.
- Settings: standalone in `PackYerBagsDB`, bundled in `BagsNastyDB.pyb`. The first standalone
  start copies BagsNasty's settings over (`PYB.FromBagsNasty`).
- BagsNasty's verdicts come through the global `BagsNastyAPI` (`Verdict`, `Judged`, `IsKept`). Without
  BagsNasty, the standalone addon runs BagsNasty's engine itself (`Brain.lua`, `PYB.Judge()` picks
  who answers). `Brain.lua` and the engine use other names in `ns`, which is safe only because the
  bundled copy never loads them.
- Textures: `PYB.MEDIA` for PackYerBags' own, `Kit.MEDIA` for the kit's. Both work out the folder
  from the addon that loaded them.

## The kit

`Libs/ForeverKit` is the master copy. LibStub keeps only the newest copy loaded, so:

- Bump `MINOR` in `Kit.lua` whenever any kit file changes.
- Never remove or change the meaning of a kit function BagsNasty uses; add a new one instead.
- Kit files start with `local Kit = ns.ForeverKitLoading; if not Kit then return end`.

## Updating BagsNasty's copy

Commit and push here, then from this folder:

```
tools/sync-to-bagsnasty.sh ../bagsnasty
```

It copies the kit and PackYerBags into BagsNasty and writes the commit into
`Libs/PackYerBags/SOURCE`; BagsNasty's CI checks its copy against that commit.

## BagsNasty's engine

`Libs/BagsNastyEngine` comes from the BagsNasty repository, which is its master copy. To change a
decision, change BagsNasty (and its tests and pressure test), commit and push there, then from the
BagsNasty folder:

```
tools/sync-to-packyerbags.sh ../packyerbags
```

It writes the commit into `Libs/BagsNastyEngine/SOURCE`; `tools/check-engine.sh` in CI checks the
copy against it. Luacheck skips these files here (BagsNasty checks them).

## Conventions

Same as BagsNasty: a comment above every function, Capitalized function names, lowercase values,
UPPER_CASE constants, no em dashes in player-facing text or docs, nothing reads the game at file
scope, every game value passes through `Kit.Known` / `Kit.Number` / `Kit.String`.

## Checks

```
luacheck .
lua5.1 tests/run.lua
node tools/forever-api/api-lint.js . Libs/ForeverKit
node tools/check-events.js .
```

## Testing in the game

Copy the addon files into `World of Warcraft\_forever_\Interface\AddOns\PackYerBags\`. Edits to
existing files load with `/reload`; new files need a restart.

## Releasing

1. CI passes on `main`.
2. Move the CHANGELOG "Unreleased" notes under the new version.
3. Publish a GitHub release with a new tag `vX.Y.Z` on `main`. The release workflow runs the
   checks, then BigWigs packager builds the zip, attaches it to the release and uploads it to
   CurseForge (needs the `CF_API_KEY` repository secret).
4. Sync BagsNasty's copy (above).
