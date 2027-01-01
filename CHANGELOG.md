# Changelog

## Unreleased

### Fixed
- The swap window no longer offers your profession tools: fishing poles, mining picks, blacksmith hammers, skinning knives, engineering tools and enchanting rods. They are worth a few copper, so they used to come up first.

## 1.9.1

### Changed
- Settings: the open page's icon in the menu is as bright as its name.
- Settings: the menu lists pages only. The sections of the open page are no longer repeated under its name.

### Fixed
- What can be offered: opened in a fight, the strip of items now says it shows after the fight, and fills in when the fight ends.

## 1.9.0

### Changed
- The settings menu has a new layout, with page icons and each section in a box.
- What can be offered shows what your bags would give up right now, and follows every setting as you change it.

### Fixed
- Menu rows no longer flicker under the mouse.

## 1.8.2

### Fixed
- Soulbound quest rewards are no longer mistaken for leftovers of the quest you accepted right after, so they are not offered for deleting because of it.

## 1.8.1

### Fixed
- The wand, dagger and shield for Weapons of Choice count as sellable once the quest is done.

## 1.8.0

### Added
- Auction prices from Auctioneer and Auction House DataBase (AHDB) too, after Auctionator, auxForever and TradeSkillMaster.

### Changed
- Student Fodder is never offered for deleting: it heals you mid-fight.

## 1.7.0

### Changed
- The settings menu and windows have a new look, in the style of the game's own: metal frame, worn brown panels, red buttons, and your other addons from this family as tabs down the right side. Prefer the old look? Click Menu look at the bottom of any settings page. It changes all of them at once.

## 1.6.4

### Changed
- Quest rewards that do something (a sleeping bag, the Attuned Dampener) read Maybe instead of Keep: no quest needs them, so keep them only if you use them.
- The Cenarion Beacon reads Maybe instead of Keep, with a note on what it does: Felwood's salve items only drop while you carry it, and Maybess Riverbreeze gives a new one.

## 1.6.3

### Fixed
- The other addons' icons at the foot of the settings menu no longer run past its edge when you have many of them: they wrap into rows, with the version on its own line.

## 1.6.2

### Fixed
- The addon switcher at the bottom of the settings window shows PermaPet as "PET" again, so it no longer looks like PanicProtocol's "PP".

## 1.6.1

### Changed
- Code comments tidied up. Nothing changes in game.

## 1.6.0

### Changed
- New look for the settings window, the one TransmuteReminder has: night violet and gold, the banner at the top left with no box around it, and each page's title over its settings.
- The PackYerBags name and its power button now sit under the page list.
- The swap window wears the same colors.

## 1.5.1

### Changed
- PackYerBags is built into BagsNasty again (from BagsNasty 2.9). This addon is still its own download: when both are installed, this one runs and keeps your settings, and BagsNasty's minimap button is the only one.
- With BagsNasty installed, PackYerBags' settings sit in BagsNasty's menu under their own heading, with the power button beside it. One window for the bag addons. Without BagsNasty nothing changes.

## 1.5.0

- Items on BagsNasty's new Always sell list are offered first when your bags are full, alongside junk (needs BagsNasty 2.8). Your Never offer list still wins.
- Looting with full bags no longer gets stuck on "BagsNasty is still checking your bags". Items already judged are offered at once, and anything new is judged on the spot. In combat the window says the bags are checked again when combat ends.
- Without BagsNasty: quest items whose quests are all done count as Trash even when they have a Use: line or a cooldown (Beacon Torch), so they are offered first when your bags are full. Summoning items and keys are still left to you.
- Without BagsNasty: a quest item with something inside (a lockbox, a pack of supplies) is never offered as Trash after its quest.
- New icon: painted art (an overstuffed bag) replaces the lettered badge on the minimap button, in the AddOns list and in the settings menu.

## 1.4.1

- New icon: a dark round badge with the addon's initials in gold (BN, PYB, PP, TR). It is the minimap button, the AddOns list and compartment icon, and the button for each addon at the foot of the settings menu, so you can tell them apart without hovering.
- Keep at most: an item a quest in your log still needs is not offered, whatever its limit.
- Keep at most: "Never offer this item" (or BagsNasty's Always keep) on an item with a limit now wins. It kept being offered.
- A letter the game refused to send no longer opens the window with full bags. Only inbox items that won't fit do.
- Fixed an error when the window closed while Delete was asking "Sure?".

## 1.4.0

### Added
- New swap window: everything on the corpse on the left (click one to weigh it), what could go from your bags on the right, with the PackYerBags banner and your free bag slots on top.
- Drag the window's corner sideways to widen it and see more of each name, or up and down for 1 to 15 items offered (was up to 10). Both are also on the Swap window page (Window width, Items offered) and remembered.
- Sell at a vendor: when a purchase won't fit, the button reads Sell and the vendor pays you for the pick instead of it being deleted. On by default.
- Take the best loot first: when you open a corpse and not everything fits, money, quest items and the most valuable items are taken, and the window offers a swap for the best one left. Not with autoloot, where the game takes what fits itself. On by default.
- Open early: the window can open on loot while you still have a few free slots (Off by default, 1 to 5 slots). "Just loot" takes the item without deleting anything.
- Bag space at quest givers: a note under the quest window when the rewards won't fit, counting the items the turn-in takes. "Make room" opens the window and keeps it open until there's room for all of them.
- The window also opens for a trade, a Need or Greed roll or the mailbox's Open All with full bags, and when a quest you accept gives an item that won't fit.
- Keep at most: right-click an item in the window to keep only 1, 5, 10 or 20 of it (Soul Shards, say). The rest may be offered. The list is on the Never offer page.
- Ask twice: Delete can need a second click for green and better, white and better, or everything (Never by default).
- Auction prices from auxForever and TradeSkillMaster too, after Auctionator.
- Free bag slots in the minimap button's tooltip.
- Controller: with Forever's gamepad interface on, the window joins its navigation.

## 1.3.2

### Changed
- Swap order: after Trash and grey junk, Sell items, materials, consumables and gear are offered together, cheapest first. A 25c Cave Moss or Truffle now comes before Sell scrap worth far more.

## 1.3.1

### Changed
- The swap window now offers 7 items from your bags by default (was 3). If yours was still on the old default of 3, it moves to 7 once; pick any number from 1 to 10 under Swap window > Items offered.

## 1.3.0

- Settings: a search box finds any setting on any page, a long page lists its sections in the menu, and the scroll thumb can be dragged. Your other Forever addons' settings are one click away at the foot of the menu.
- Settings: "Reset page" at the bottom of the window puts the settings on the open page back to their defaults. The button then reads "Undo" until you leave the page.
- Now in German, French and Spanish. Verdicts, tooltips, windows, settings and chat replies follow your game language. English stays the fallback.
- License: from this version on, the addon is all rights reserved. Earlier versions keep their MIT license.

## 1.2.1

### Changed
- About 55 one of a kind items are never offered for a swap: one-time quest rewards with a unique use (Luffa, Carrot on a Stick, Linken's Boomerang), rare drops (Tidal Charm, Orb of Deception), fishing prizes, PvP insignias, dungeon keys and the Philosopher's Stone.

## 1.2.0

### Added
- "Swap the minimap button's clicks" setting (Minimap, log & commands page, off by default): left-click previews, right-click opens settings.

### Changed
- Junk goes first. The window lists Trash and grey junk, then Sell items, then things still worth having (materials, consumables, gear), cheapest first inside each. The pick is always one that loses no money.
- After a swap, the next item on the corpse is tried by itself. If it does not fit either, the window opens again for it.
- Several items on the corpse: step through them with the < > arrows beside the loot (the loot row is no longer a hidden button).
- Each offered item says what it is in a quiet word: Trash, Junk, Sell, Material, Consumable, Gear.
- When nothing can be offered because of a setting, the window says which one and has a button to it.
- The swap window has the settings window's look: flat buttons, thin outlines, icons edged in the item's quality color.
- Settings: Pawn sits with Gear on "What can be offered", "Never offer" has its own page, and options that do nothing right now are greyed out.
- With BagsNasty: right-click in the swap window adds to BagsNasty's Always keep list, so there is one list. Needs a BagsNasty that has it; otherwise the Never offer list is used as before.
- The minimap button: the same click again closes what it opened (settings, or the preview).
- A BagsNasty too old to say when its verdicts are current is no longer asked for them: PackYerBags judges with its own copy of the engine.

## 1.1.4

### Fixed
- Right-click menus (Never offer, setting lists) open in front of the windows, not behind them.

## 1.1.3

### Added
- "Darkmoon Faire turn-ins" setting (off by default): turn it on to let paws, tails, plumes and crafted ticket goods be offered. Tickets, decks and cards are never offered.

## 1.1.2

Darkmoon Faire items stay.

### Fixed
- Darkmoon Faire turn-ins (paws, tails, plumes, bat eyes, scorpid blood, tickets, decks, cards, crafted ticket goods) are never offered. Sayge's fortunes that start no quest can be.

## 1.1.1

QuestieDB comes along.

### Changed
- The CurseForge app now installs QuestieDB with PackYerBags, so finished quest items can be offered out of the box. Without it, quest items are kept.

## 1.1.0

BagsNasty's quest smarts, built in.

### Added
- Without BagsNasty, PackYerBags now makes BagsNasty's keep-or-dump calls itself, behind the scenes. With QuestieDB installed, quest items you're done with can be offered. Quest items you still need, quest starters before their quest is done, summoning items and keys never are. Without QuestieDB, quest items are kept.
- With BagsNasty installed, BagsNasty decides, as before.

## 1.0.3

Clearer logo, more swap choices, safer deletes.

### Changed
- Settings logo shows more clearly: its background starts at 70% on the left.
- Swap window offers 1 to 10 items (default 3), set on its Swap window page.
- Blue items other than gear are no longer offered unless "Blue Sell and Trash items" is on.

### Fixed
- Delete & Loot checks the item again at the click: BagsNasty's verdict now, Always keep, never offer and quest flags. If it changed, nothing is deleted and the window is redone.
- The window is redone when BagsNasty's verdicts change while it is open.
- Items BagsNasty has not checked yet (just looted, or picked up in combat) are not offered until it has.
- Quest starters are kept until their quest is done. Quest items are never offered, unless BagsNasty is installed and says Sell or Trash.

### With BagsNasty installed
- PackYerBags uses BagsNasty's verdicts. Items it calls Sell or Trash can be offered, including finished quest leftovers the game still flags, and anything on its Always keep list never is. Without BagsNasty only the game's own flags are used, so fewer items are offered.

## 1.0.2

Windows open on top of settings.

### Fixed
- The log window (`/pyb log`) and the swap window preview open on top of the settings window instead of behind it.

## 1.0.1

Always keep is now a shortcut to BagsNasty's list.

### Changed
- What can be offered: "Always keep" in the Never offered line opens BagsNasty's Always keep page. Without BagsNasty it names your never offer list.

## 1.0.0

PackYerBags on its own: the full-bags loot swap from BagsNasty, now its own addon. BagsNasty keeps bundling it.

### Added
- Bags full while looting? A small window shows the loot and the three cheapest items in your bags you allow it to offer, with their values. Press Delete & Loot to swap, or Cancel (which closes the loot window too). Nothing is deleted without that press.
- Choose what can be offered: gear by quality (grey and white on, green and blue off, never epic or better), gear only in dungeons and raids, trade goods and cooking, white consumables, and junk. Never Pawn upgrades, equipment set pieces, looks you haven't collected, or materials that still give skill points.
- Loot a quest needs or a Pawn upgrade always gets a pick. Click the loot to switch items. Right-click an item to never offer it again. Frees a slot when a quest reward, mail or purchase won't fit.
- Its own settings window (`/pyb`, the minimap button, the AddOn Compartment or Options > AddOns > PackYerBags) with a power button that turns all of it off, its own log (`/pyb log`) and a Delete & Loot key binding.
- With BagsNasty installed: its Sell and Trash items can be offered, its Always keep items never are, and BagsNasty's minimap button and settings window cover PackYerBags too (one icon). Needs BagsNasty 2.1.0 or later for the one icon.
- Your Pack Yer Bags settings and never-offer list come over from BagsNasty the first time.
