# PackYerBags

Bags full and something good on the corpse? PackYerBags pops up with the loot and the three cheapest things in your bags. Pick one, press Delete & Loot, and the loot is yours. Nothing is ever deleted without that press.

Built for WoW: Forever.

## Features

* **Swap in one click.** The loot on top, your three cheapest offerable items under it (or 1 to 10, your pick), each with its value. The cheapest is picked when it's worth less than the loot.
* **Honest about value.** When everything is worth more than the loot, the window says so in red and picks nothing. Stacks show the price per item. Recent Auctionator prices count when installed.
* **You choose what can go.** Gear by quality (grey and white on, green and blue off, epic never), gear only in dungeons, trade goods and cooking, white consumables, and junk.
* **Never the wrong thing.** Never Pawn upgrades, equipment set pieces, looks you haven't collected, materials that still give skill points, quest items you still need, quest starters before their quest is done, keys, bags, recipes, gems, pets or mounts.
* **Knows your quest items.** BagsNasty's keep-or-dump smarts are built in and work quietly in the background. With QuestieDB installed, quest items you're done with can be offered. Quest items you still need, summoning items and keys never are.
* **Smart about loot.** Loot a quest needs or a Pawn upgrade always gets a pick (one or two Pawn scales, custom ones too). Several items on the corpse? Click the loot to switch. Herb and other profession bags are understood.
* **Never offer.** Right-click an item in the window and it's never offered again. Manage the list in settings.
* **Not just loot.** Quest reward, mail or purchase won't fit? It offers to free one slot.
* **Drag the game's loot window.** It opens where you left it, also with loot at mouse on.
* **Works with BagsNasty.** With BagsNasty installed, its verdicts decide: its Sell and Trash items can be offered (blue ones only if you allow it), and its Keep, Use, Maybe and Always keep items never are. BagsNasty also bundles PackYerBags, so you only need one of the two. Have both? You still get one minimap button and one settings window.
* **One switch.** The power button in settings turns all of it off: no swap window, no loot window dragging.
* **Quiet.** No chat spam: swaps and errors go to a log (`/pyb log`).
* **Delete & Loot key binding, minimap button and AddOn Compartment entry.**

## Getting started

1. Install with the CurseForge app.
2. Fill your bags and loot something. The window opens by itself.
3. Try it without risk: right-click the minimap button for a preview that never deletes.

Settings: left-click the minimap button, or type `/pyb`. With BagsNasty installed, they are in BagsNasty's settings under PackYerBags.

## Commands

* `/pyb` opens the settings
* `/pyb on` / `off` offers swaps or not
* `/pyb preview` shows the window with what's in your bags (nothing is deleted)
* `/pyb log` shows swaps and errors (last 500 lines)
* `/pyb minimap` shows or hides the minimap button
* `/pyb help` lists every command

## FAQ

**Can it delete something by itself?** No. It deletes one item only when you press Delete & Loot (or its key). Cancel leaves everything as it was and closes the loot window.

**What if my bags shift while the window is open?** It checks the exact item again before deleting, by its unique id, along with its quest flags and BagsNasty's verdict. If anything changed, nothing is deleted and the window shows the new choices.

**I have BagsNasty. Do I need this too?** No, BagsNasty includes PackYerBags. If you install both, only one copy runs, BagsNasty's minimap button and settings window cover it, and your settings come over from BagsNasty the first time.

**Do I need BagsNasty for the quest smarts?** No. PackYerBags makes the same calls on its own. BagsNasty adds what you see: verdicts on tooltips, bag marks and a list of what to sell or trash.

**Does it need other addons?** No. QuestieDB, Auctionator, Pawn and BagsNasty make it smarter when installed. Without QuestieDB, quest items are kept.

## Feedback

Found a bug or have an idea? Open an [issue on GitHub](https://github.com/setalias/packyerbags/issues).

## License

MIT. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
