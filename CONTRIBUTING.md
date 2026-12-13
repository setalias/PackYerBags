# Contributing

## Layout

| File | Job |
| --- | --- |
| `PackYerBags.toc` | Addon metadata and load order. A new file here needs a full game restart. |
| `Libs/LibStub/` | The library version stub (public domain). |
| `Libs/ForeverKit/` | The shared kit, a copy of the ForeverKit repository: secret-value guards, money, events, the log, window spots (`Kit.lua`), bag and item reads (`Items.lua`), the settings window and its widgets (`Settings.lua`), the copyable text window (`TextWindow.lua`), the minimap button (`Minimap.lua`). |
| `Core.lua` | Shared table, saved settings, settings from BagsNasty, the log, events, start-up. |
| `Brain.lua` | Standalone only: hosts BagsNasty's engine when BagsNasty is not installed (helpers, saved table `PackYerBagsDB.brain`, scans) and answers like `BagsNastyAPI`. Not bundled into BagsNasty. |
| `Libs/BagsNastyEngine/` | An exact copy of BagsNasty's decision engine (Compat, Scanner, ItemData, QuestData, Learn, HandData, Engine, Assess, Marks). Never edited here. Not bundled into BagsNasty. |
| `Skill.lua` | Materials that still give profession skill points. |
| `Pawn.lua` | Gear upgrades, asked of Pawn. |
| `Rules.lua` | What can be offered and why not (`PYB.Eligible`, codes in `PYB.WHY` and `PYB.KIND`), what it is worth, the order of the choices. Plain functions, fully testable. |
| `Loot.lua` | Reading the game's loot window, and letting the player drag it. |
| `Window.lua` | The swap window's frame: it only draws `PYB.state` (`PYB.Window`). |
| `Swap.lua` | When the window opens, Delete & Loot (or Sell at a vendor), the next item after a swap, events. |
| `Watch.lua` | Beyond the bags-full error: best loot first, Open early, the quest giver note, trades, rolls, Open All mail. |
| `Gamepad.lua` | The swap window in Forever's controller navigation. |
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

`Libs/ForeverKit` and `Libs/LibStub` are a copy of the [ForeverKit](https://github.com/setalias/ForeverKit)
repository, which is the master. Never edit the kit here. To change it: edit and push in
ForeverKit (raise `MINOR` in `Kit.lua`), then from the ForeverKit folder:

```
tools/sync-to.sh ../packyerbags
```

It writes the commit into `Libs/ForeverKit/SOURCE`; `tools/check-kit.sh` in CI checks the copy
against it. A new kit file needs a line in `PackYerBags.toc`.

## Updating BagsNasty's copy

Commit and push here, then from this folder:

```
tools/sync-to-bagsnasty.sh ../bagsnasty
```

It copies PackYerBags' files (the list is in the script) into BagsNasty and writes the commit
into `Libs/PackYerBags/SOURCE`; BagsNasty's CI checks its copy against that commit. BagsNasty
takes the kit from ForeverKit itself.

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

## Commit authorship

Every commit is authored and committed as Sandy Lee, with the GitHub noreply email that the existing commits in this repository use (`git log -1 --format='%an <%ae>'`). Set it before committing:

```
git config user.name "Sandy Lee"
git config user.email "$(git log -1 --format=%ae)"
```

Claude never appears as a commit author or committer. When Claude helped, it is credited only with a trailer at the end of the commit message:

```
Co-Authored-By: Claude <noreply@anthropic.com>
```
