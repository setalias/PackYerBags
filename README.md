# PackYerBags

Bags full and something good on the corpse? PackYerBags pops up with the loot and the junk in your bags, cheapest first. Pick one, press Delete & Loot, and the loot is yours. Nothing is ever deleted without that press.

Built for WoW: Forever.

Languages: English, Deutsch, Français, Español.

## Features

* **Swap in one click.** The loot on the left, your junk on the right, each with its value.
* **Sell at a vendor.** A purchase won't fit? Sell the junk instead of deleting it.
* **Best loot first.** Not everything fits? Quest items and the most valuable go in first.
* **Open early.** Optional: pops up while a few slots are still free.
* **Quest rewards.** A note at the quest giver when the reward won't fit.
* **Keep at most.** Keep 10 Soul Shards, offer the rest.
* **Junk first.** Trash and grey junk before anything still worth having.
* **Resizable.** Drag the corner: sideways for longer names, up or down for 1 to 15 items.
* **Honest about value.** If nothing is cheaper than the loot, it says so and picks nothing.
* **Auction prices.** Recent Auctionator, auxForever or TSM prices count when installed.
* **You choose what can go.** Gear by quality, trade goods, white consumables and junk.
* **Never the wrong thing.** Never Pawn upgrades, set pieces, uncollected looks, keys, bags, recipes, gems, pets or mounts.
* **Knows your quest items.** BagsNasty's smarts are built in. With QuestieDB, finished quest items can go.
* **Checked at the click.** The item is checked again the moment you press Delete & Loot.
* **Quest loot first.** Loot a quest needs or a Pawn upgrade always gets a pick.
* **Several items?** The next one is tried by itself. Or step through them with the arrows.
* **Profession bags.** Herb bags and other profession bags are understood.
* **Never offer.** Right-click an item and it's never offered again.
* **Not just loot.** Quest reward, mail, trade, roll or purchase won't fit? It frees a slot.
* **Movable loot window.** The game's loot window opens where you left it.
* **Works with BagsNasty.** With BagsNasty installed, its verdicts and Always keep list decide.
* **One addon is enough.** BagsNasty bundles PackYerBags. Have both? One button, one settings window.
* **One switch.** The power button turns all of it off.
* **Quiet.** No chat spam. Swaps and errors go to `/pyb log`.
* **Key binding, minimap button, AddOn Compartment entry and controller support.**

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

**Does it need other addons?** No. QuestieDB, Auctionator (or auxForever or TSM), Pawn and BagsNasty make it smarter when installed. Without QuestieDB, quest items are kept.

## License

All rights reserved. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
