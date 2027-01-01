-- HandData: the lists behind the engine's hand-checked rules. Data only: Engine.lua holds the
-- rules that read them (as Engine.RETIRED, Engine.HAND, Engine.PROTECTED and
-- Engine.SEASONAL_QUESTS). Every entry was checked by hand against a source; add one only after
-- checking too. Loaded before Engine.lua.
--
--   RETIRED          [itemID] = the quest a quest item used to be for (objective removed)
--   HAND             [itemID] = { action, what to say } for items no quest links
--   PROTECTED        [itemID] = name: never Sell or Trash, whatever the quest data says
--   EVENT_SORTS      [QuestSort id] = event name, or true for an event with no name to show
--   SEASONAL_QUESTS  [questID] = holiday, for quests QuestieDB files under no holiday sort
--   QUESTS           [questID] = facts for a Forever quest QuestieDB does not have yet

local _, ns = ...

local Data = {}
ns.HandData = Data

-- Quest items no quest uses anymore: Blizzard removed the objective, so QuestieDB links them to
-- nothing. Each one checked by hand. [itemID] = the quest it used to be for.
Data.RETIRED = {
	[10450] = "A Meeting with the Master", -- Undamaged Hippogryph Feather: objective removed in 1.7.0
	-- Book of Deathstones: started "Book of Deathstones" for Archmage Tarsis Kir-Moldir in Naxxramas, a
	-- Season of Mastery quest (1.14.3) that is not in Forever.
	[191550] = "Book of Deathstones", -- Book of Deathstones: Mask of Death
	[191605] = "Book of Deathstones", -- Book of Deathstones: Rune of Teleportation I
	[191606] = "Book of Deathstones", -- Book of Deathstones: Orb of Corruption
	[191607] = "Book of Deathstones", -- Book of Deathstones: Skeletal Artifact
	[191608] = "Book of Deathstones", -- Book of Deathstones: Rod of Necromancy
	[191609] = "Book of Deathstones", -- Book of Deathstones: Fungal Spore Cluster
	[191610] = "Book of Deathstones", -- Book of Deathstones: Ritual Dagger
	[191611] = "Book of Deathstones", -- Book of Deathstones: Failsafe Phylactery
	[191612] = "Book of Deathstones", -- Book of Deathstones: Rune of Teleportation II
	[191613] = "Book of Deathstones", -- Book of Deathstones: Rune of Fortune
	[191614] = "Book of Deathstones", -- Book of Deathstones: Skeletal Hitching Post
	[191664] = "Book of Deathstones", -- Book of Deathstones: Thaddius' Lightning Bolts
	[191666] = "Book of Deathstones", -- Book of Deathstones: Monstrous Spider Fang
	-- Checked one by one (2026-12-06): Classic items with no drop, vendor, container or quest in
	-- Forever's data and no quest that uses them (removed objectives, old class quest scrolls,
	-- unused heads and letters, writs with no Forever quest, "NYI" items).
	[895] = "unused", -- Worgen Skull
	[896] = "unused", -- Worgen Fang
	[1352] = "unused", -- Cracked Skull Mortar
	[1356] = "unused", -- Commendation - Elwynn Forest
	[2477] = "unused", -- Ravager's Skull
	[2668] = "unused", -- Threshadon Tooth
	[2669] = "unused", -- Threshadon Claw
	[3516] = "unused", -- Lescovar's Head
	[3620] = "unused", -- Lillith's Remains
	[3707] = "unused", -- Nagaz Parchment
	[3744] = "unused", -- Bloodstone Pendant
	[4966] = "unused", -- Mazzranache's Head
	[5174] = "unused", -- Note from Neeru
	[5353] = "unused", -- Message for Elissa Starbreeze
	[5380] = "unused", -- Sealed Letter to Elissa
	[5381] = "unused", -- Sealed Letter to Balthule
	[5400] = "unused", -- Blood of Cobrahn
	[5401] = "unused", -- Blood of Pythas
	[5402] = "unused", -- Blood of Anacondra
	[5403] = "unused", -- Blood of Serpentis
	[5681] = "unused", -- Corrosive Sap
	[6075] = "unused", -- Vimes's Report
	[6192] = "unused", -- Khan Hratha's Head
	[6262] = "unused", -- Galen's Journal
	[6276] = "unused", -- Musty Note
	[6277] = "unused", -- Musty Parchment
	[6278] = "unused", -- Musty Scroll
	[6279] = "unused", -- Musty Letter
	[6280] = "unused", -- Musty Missive
	[6489] = "unused", -- Weatherworn Parchment
	[6490] = "unused", -- Dark Parchment
	[6491] = "unused", -- Heavy Parchment
	[6492] = "unused", -- Sooty Parchment
	[6493] = "unused", -- Tattered Parchment
	[6494] = "unused", -- Scrawled Parchment
	[6495] = "unused", -- Weatherbeaten Parchment
	[6496] = "unused", -- Detailed Parchment
	[6516] = "unused", -- Imp Summoning Scroll
	[6544] = "unused", -- Voidwalker Summoning Scroll
	[6620] = "unused", -- Elaborate Parchment
	[6623] = "unused", -- Succubus Summoning Scroll
	[6648] = "unused", -- Stoneskin Totem Scroll
	[6649] = "unused", -- Searing Totem Scroll
	[6650] = "unused", -- Healing Stream Totem Scroll
	[6777] = "unused", -- Tome of Righteousness
	[6778] = "unused", -- Tome of Justice
	[6850] = "unused", -- Bloodscalp Scalp
	[6988] = "unused", -- Felhunter Summoning Scroll
	[7271] = "unused", -- Flawless Ivory Tusk
	[7275] = "unused", -- The Agamaggan Scrolls
	[7425] = "unused", -- Cyrik's Head
	[7679] = "unused", -- Shrike Bat Fang
	[7680] = "unused", -- Jadespine Basilisk Scale
	[10650] = "unused", -- Plague-Infested Quilboar Mane
	[11222] = "unused", -- Head of Krom'zar
	[11507] = "unused", -- Spotted Hyena Pelt
	[12762] = "unused", -- Secrecy of Plans
	[17731] = "unused", -- Scroll of Celebras
	[17822] = "unused", -- Frostwolf Maps
	[17823] = "unused", -- Stormpike Battle Plans
	[19482] = "unused", -- LeCraft Rabbit Pelt
	[19882] = "unused", -- The Hexxer's Head
	[20018] = "unused", -- Angerclaw Grizzly Hide
	[20024] = "unused", -- Putrid Bile Duct
	[20026] = "unused", -- Rotting Flesh
	[21043] = "unused", -- Mysterious Envelope
	[21159] = "unused", -- Hive'Zora Scout Orders
	[22386] = "unused", -- Head of Instructor Razuvious DEP
	[22387] = "unused", -- Heart of Anub'Rekhan
	[22619] = "unused", -- Craftsman's Writ - Greater Frost Protection Potion
	[22625] = "unused", -- Craftsman's Writ - Baked Salmon
	[22626] = "unused", -- Craftsman's Writ - Runn Tum Tuber Surprise
	[23360] = "unused", -- Head of Instructor Razuvious
	-- Placeholder items left in the game files ("Deprecated", "OLD", "[PH]", "UNUSED", "DNT", "DEBUG" names). They
	-- never drop; listed so the unknown-items audit (docs/unknown-quest-items.tsv) stays clear.
	[527] = "placeholder", -- Deprecated Gnoll War Beads
	[734] = "placeholder", -- Deprecated Malakai's Medallion
	[877] = "placeholder", -- Deprecated Old Skull
	[883] = "placeholder", -- Deprecated Fire Eyed Skull
	[898] = "placeholder", -- Deprecated Broken Venomweb Fang
	[956] = "placeholder", -- Deprecated Area Trigger Flag - Jasperlode mine
	[958] = "placeholder", -- Deprecated Area Trigger Flag - Darkhollow Mine
	[960] = "placeholder", -- Deprecated Area Trigger Flag - Fargodeep
	[1078] = "placeholder", -- Deprecated Writ of Lakeshire
	[1115] = "placeholder", -- Deprecated Ragged Scalp
	[1125] = "placeholder", -- Deprecated Amulet of the Nightmare
	[1324] = "placeholder", -- Deprecated Parker's Lunch
	[1527] = "placeholder", -- Deprecated Fistful of Hay
	[1663] = "placeholder", -- Deprecated Stranglethorn Mine Map
	[1672] = "placeholder", -- Deprecated Ogre Head
	[1692] = "placeholder", -- Deprecated Shadowmaw Fang
	[1698] = "placeholder", -- Deprecated Lashtail Claw
	[1699] = "placeholder", -- Deprecated Jungle Stalker Tail
	[1924] = "placeholder", -- Deprecated Hollowed Wooden Tube
	[1940] = "placeholder", -- Deprecated Skin of Sweet Rum
	[2191] = "placeholder", -- Deprecated End Spawn Ticket
	[2638] = "placeholder", -- Deprecated Ironband's Powder Approval
	[2793] = "placeholder", -- Deprecated Book: The History of Stormwind
	[3338] = "placeholder", -- Deprecated Obsidian Stone
	[3410] = "placeholder", -- Deprecated Glade Bear Fang
	[3504] = "placeholder", -- Deprecated Encrypted Letterr
	[3513] = "placeholder", -- Deprecated Contract for the Magistrate
	[3519] = "placeholder", -- Deprecated DEFAULT QUEST ITEM - Scroll
	[3584] = "placeholder", -- Deprecated Perenolde's Head
	[3624] = "placeholder", -- Deprecated QDROP - Ma'ruk Wyrmscale
	[3677] = "placeholder", -- Deprecated Remington's List
	[3686] = "placeholder", -- Deprecated Jkaplan TEST
	[3881] = "placeholder", -- Deprecated Kurzen's Head
	[4431] = "placeholder", -- Deprecated Shard of Myzrael
	[4452] = "placeholder", -- Deprecated Resonant Gem
	[4523] = "placeholder", -- Deprecated Shadow Hunter Knife
	[4620] = "placeholder", -- Deprecated Scribbled Note
	[4754] = "placeholder", -- Deprecated Empty Skin
	[4839] = "placeholder", -- Deprecated Demon Scarred Pelt
	[4868] = "placeholder", -- Deprecated Scorched Heart
	[4884] = "placeholder", -- Deprecated Small Scorpid Carapace
	[4885] = "placeholder", -- Deprecated Large Scorpid Carapace
	[4889] = "placeholder", -- Deprecated Mottled Boar Steaks
	[4927] = "placeholder", -- Deprecated Keg of Chen's Stormstout
	[5171] = "placeholder", -- Deprecated Neeru's Power Stone
	[5333] = "placeholder", -- Deprecated Mathystra Relic
	[5372] = "placeholder", -- Deprecated Glowing Shrunken Skull
	[5384] = "placeholder", -- Deprecated Tower of Althalaxx Key
	[5438] = "placeholder", -- OLDPlague Vials
	[5449] = "placeholder", -- Deprecated Cracked Elemental Bracer
	[5450] = "placeholder", -- Deprecated Busted Elemental Bracer
	[5453] = "placeholder", -- Deprecated Shattered Elemental Bracer
	[5454] = "placeholder", -- Deprecated Split Elemental Bracer
	[5515] = "placeholder", -- Deprecated Iron Pummel
	[5531] = "placeholder", -- Deprecated Brakgul Deathbringer's Head
	[5651] = "placeholder", -- Deprecated Dull Razormane Backstabber
	[5652] = "placeholder", -- Deprecated Cracked Razormane Wand
	[5653] = "placeholder", -- Deprecated Broken Razormane War Shield
	[6090] = "placeholder", -- OLDNoboru's Cudgel
	[6639] = "placeholder", -- Deprecated Rough Pebble
	[9464] = "placeholder", -- Deprecated Orwin's Shovel
	[11663] = "placeholder", -- [PH] Greater Arcane Amalgamation (MANA/FR)
	[11664] = "placeholder", -- [PH] Greater Arcane Amalgamation (HP/FR)
	[11666] = "placeholder", -- [PH] Greater Arcane Amalgamation (AC/FR)
	[11667] = "placeholder", -- [PH] Greater Arcane Amalgamation (STR/FR)
	[11670] = "placeholder", -- [PH] Greater Arcane Amalgamation (STA/FR)
	[11671] = "placeholder", -- [PH] Greater Arcane Amalgamation (AGI/FR)
	[11672] = "placeholder", -- [PH] Greater Arcane Amalgamation (SPI/FR)
	[11673] = "placeholder", -- [PH] Greater Arcane Amalgamation (INT/FR)
	[11676] = "placeholder", -- [PH] Legendary Arcane Amalgamation (Melee)
	[11683] = "placeholder", -- [PH] Legendary Arcane Amalgamation (Caster)
	[19932] = "placeholder", -- UNUSED Empowered Mojo Bundle
	[1014] = "placeholder", -- Large Moneybag (old)
	[5896] = "placeholder", -- Theramore Guard Medallion UNUSED
	[6437] = "placeholder", -- Flayed Demon Skin (old)
	[6683] = "placeholder", -- Tyranis' Pendant (old)
	[9572] = "placeholder", -- <UNUSED> Glyphic Rune
	[12186] = "placeholder", -- Drakefire Amulet (OLD) (UNUSED)
	[13543] = "placeholder", -- Krastinov's Bag of Horrors UNUSED
	[16024] = "placeholder", -- Ashbringer Test 001
	[17122] = "placeholder", -- ALEX BUG TEST ITEM
	[18565] = "placeholder", -- Vessel of Rebirth DEPRECATED
	[18566] = "placeholder", -- Essence of the Firelord DEPRECATED
	[18589] = "placeholder", -- Dormant Wind Kissed Blade DEPRECATED
	[18593] = "placeholder", -- Thorium Brotherhood Contract (OLD)
	[18685] = "placeholder", -- Shadowy Potion OLD
	[20739] = "placeholder", -- Deadwood Headdress Feather DEPRECATED
	[20740] = "placeholder", -- Winterfall Spirit Beads DEPRECATED
	[22933] = "placeholder", -- [UNUSED] Abom Stoone
	[254549] = "placeholder", -- [UNUSED] Mine Water Sample Kit
	[254562] = "placeholder", -- Quest Item Placeholder
	[11613] = "placeholder", -- DEBUG Samophlange Manual Cover
	[17347] = "placeholder", -- Syndicate Man Tracker (MURP)
	[251279] = "placeholder", -- [DNT] Fragment of Air Essence REUSE
	[251280] = "placeholder", -- [DNT] Fragment of Fire Essence REUSE
	[251281] = "placeholder", -- [DNT] Fragment of Earth Essence REUSE
	[251282] = "placeholder", -- [DNT] Fragment of Water Essence REUSE
	[257103] = "placeholder", -- (DNT) Trophy Axe REUSE
}

local ZG_PIECE = { "KEEP", "Piece of a Zul'Gurub class trinket.\nCombine with a Punctured Voodoo Doll." }

local SAYGE_WORDS = { "DISCARD", "A fortune from Sayge, just for fun. It starts no quest." }
local DARKMOON_DECK = { "KEEP", "A Darkmoon deck. Turn it in at the Darkmoon Faire." }

-- The Scarlet Banner puzzle: four Echoes from graves, each used at its archivist's statue in the
-- Scarlet Monastery Library, in this order. Wowhead's Forever guide "Scarlet Banner Puzzle
-- Locations" and mmo-champion.com agree, 2026-12-30.
local ECHO = "One of four Echoes for the Scarlet Banner, a campsite decoration.\n"

-- Items no quest links, checked by hand: [itemID] = { action, what to say }. An optional
-- others = { action, what to say } speaks instead when the item is for another class.
Data.HAND = {
	-- Zul'Gurub, Edge of Madness: the boss each summons drops one of these four pieces, which go
	-- with a Punctured Voodoo Doll into a class trinket.
	[19931] = { "KEEP", "Summons an Edge of Madness boss in Zul'Gurub." }, -- Gurubashi Mojo Madness
	[19939] = ZG_PIECE, -- Gri'lek's Blood
	[19940] = ZG_PIECE, -- Renataki's Tooth
	[19941] = ZG_PIECE, -- Wushoolay's Mane
	[19942] = ZG_PIECE, -- Hazza'rah's Dream Thread
	-- Zul'Gurub, Gahz'ranka: Zulian Mudskunks make a Mudskunk Lure, fished at the Muddy Churning Waters.
	[19974] = { "KEEP", "Summons Gahz'ranka in Zul'Gurub." }, -- Mudskunk Lure
	[19975] = { "KEEP", "Makes a Mudskunk Lure, which summons Gahz'ranka." }, -- Zulian Mudskunk
	-- Checked one by one (2026-12-06, warcraft.wiki.gg).
	[23008] = { "DISCARD", "Scourge Invasion letter. No quest uses it." }, -- Sealed Research Report
	[23010] = { "DISCARD", "Scourge Invasion letter. No quest uses it." }, -- Sealed Research Report
	[23011] = { "DISCARD", "Scourge Invasion letter. No quest uses it." }, -- Sealed Research Report
	[23012] = { "DISCARD", "Scourge Invasion letter. No quest uses it." }, -- Sealed Research Report
	[23013] = { "DISCARD", "Scourge Invasion letter. No quest uses it." }, -- Sealed Research Report
	[23016] = { "DISCARD", "Scourge Invasion letter. No quest uses it." }, -- Sealed Research Report
	[15696] = { "DISCARD", "No quest uses it." }, -- Ruined Tome
	-- Dropped by Warden Belamoore (Alterac Mountains): lore for a quest that was never added (Bloodstone Pendant).
	[3711] = { "DISCARD", "A journal to read. Its quest never made it into the game." }, -- Belamoore's Research Journal
	-- Hand-checked on Warcraft Wiki (2026-12-06): readable keepsakes and items of quests that
	-- never shipped.
	[11108] = { "DISCARD", "A photo to look at, from Linken's pack. No quest uses it." }, -- Faded Photograph
	-- Words of the High Chief
	[13158] = { "DISCARD", "A letter to read, mailed after Words of the High Chief. No quest uses it." },
	[10664] = { "DISCARD", "Has no use. No quest uses it." }, -- A Note to Magus Rimtori
	[7389] = { "REVIEW", "Forever's quest We've Been Robbed! asks for a Venture Co. Ledger." }, -- Venture Co. Ledger
	[5389] = { "DISCARD", "Its quest never made it into the game." }, -- Corrupted Furbolg Totem
	[7333] = { "DISCARD", "Its quest never made it into the game." }, -- Overseer's Whistle
	[10818] = { "KEEP", "Summons the Avatar of Hakkar in the Sunken Temple. Not used up." }, -- Yeh'kinya's Scroll
	-- Security DELTA Data Access Card
	[9327] = { "REVIEW", "Engineers: opens the Discombobulator Ray schematic in Gnomeregan." },
	-- Cenarion Beacon: Felwood's salve turn-ins (shards, Fel Creep, tainted skin, vitriol) only drop
	-- while it is carried. Free again from Maybess Riverbreeze or Arathandris Silversky.
	[11511] = {
		"REVIEW", "Felwood's salve items only drop while you carry it. Maybess Riverbreeze in Felwood gives a new one.",
	},
	-- Scarlet Banner puzzle.
	[215425] = { "KEEP", ECHO .. "Use it 1st, at the warrior statue in Scarlet Monastery Library." }, -- Swamp Echo
	[215427] = { "KEEP", ECHO .. "Use it 2nd, at the mage statue in Scarlet Monastery Library." }, -- Arathi Echo
	[215428] = { "KEEP", ECHO .. "Use it 3rd, at the paladin statue in Scarlet Monastery Library." }, -- Theramore Echo
	[215426] = { "KEEP", ECHO .. "Use it 4th, at the priest statue in Scarlet Monastery Library." }, -- Graveyard Echo
	-- Rune of Opening: for the Hidden Strongboxes (object 2039). warcraft.wiki.gg and Wowhead, 2026-12-30.
	[3745] = {
		"REVIEW", "Opens Hidden Strongboxes in the Dalaran ruins, Alterac Mountains.\nMostly vendor junk inside.",
	},
	-- Rusted Cage Key: the cage holds the library book A Luddite's Guide to Caring for Your Demonic
	-- Pet (quest 79953). Mage only, though it drops for everyone; other classes loot the book
	-- through the cage. Many player reports on Wowhead's Forever pages, December 2026.
	[216523] = {
		"REVIEW",
		"Opens the cage around a library book in Fallow Sanctuary, Swamp of Sorrows.\nNo use once you have the book.",
		others = {
			"DISCARD", "Only Mages can use it.\nYou can often loot the caged library book in Fallow Sanctuary without it.",
		},
	},
	[13159] = { "DISCARD", "Waste from making a Resonating Skull. No use." }, -- Bone Dust
	[20541] = { "VENDOR", "Twilight's Hammer newsletter to read. No quest uses it." }, -- Decoded Twilight Text
	[20545] = { "VENDOR", "Twilight's Hammer newsletter to read. No quest uses it." }, -- Decoded Twilight Text
	[20552] = { "VENDOR", "Twilight's Hammer newsletter to read. No quest uses it." }, -- Decoded Twilight Text
	[20676] = { "VENDOR", "Twilight's Hammer newsletter to read. No quest uses it." }, -- Decoded Twilight Text
	[20677] = { "VENDOR", "Twilight's Hammer newsletter to read. No quest uses it." }, -- Decoded Twilight Text
	[20678] = { "VENDOR", "Twilight's Hammer newsletter to read. No quest uses it." }, -- Decoded Twilight Text
	[20679] = { "VENDOR", "Twilight's Hammer newsletter to read. No quest uses it." }, -- Decoded Twilight Text
	-- Darkmoon Faire (warcraft.wiki.gg, 2026-12-07). Sayge's Fortunes #23, #24, #25 and #27 begin
	-- "Your Fortune Awaits You..." (QuestieDB links those); the rest are only words.
	-- Darkmoon Faire Fortune
	[19422] = { "USE", "From Sayge at the Darkmoon Faire.\nUse it for a fortune. Some fortunes start a quest." },
	[19462] = { "KEEP", "Hatches into a Jubling pet about a week after Spawn of Jubjub." }, -- Unhatched Jubling Egg
	[19229] = SAYGE_WORDS, -- Sayge's Fortune #1
	[19256] = SAYGE_WORDS, -- Sayge's Fortune #2
	[19238] = SAYGE_WORDS, -- Sayge's Fortune #3
	[19239] = SAYGE_WORDS, -- Sayge's Fortune #4
	[19240] = SAYGE_WORDS, -- Sayge's Fortune #5
	[19241] = SAYGE_WORDS, -- Sayge's Fortune #6
	[19242] = SAYGE_WORDS, -- Sayge's Fortune #7
	[19243] = SAYGE_WORDS, -- Sayge's Fortune #8
	[19244] = SAYGE_WORDS, -- Sayge's Fortune #9
	[19245] = SAYGE_WORDS, -- Sayge's Fortune #10
	[19246] = SAYGE_WORDS, -- Sayge's Fortune #11
	[19247] = SAYGE_WORDS, -- Sayge's Fortune #12
	[19248] = SAYGE_WORDS, -- Sayge's Fortune #13
	[19249] = SAYGE_WORDS, -- Sayge's Fortune #14
	[19250] = SAYGE_WORDS, -- Sayge's Fortune #15
	[19251] = SAYGE_WORDS, -- Sayge's Fortune #16
	[19253] = SAYGE_WORDS, -- Sayge's Fortune #17
	[19252] = SAYGE_WORDS, -- Sayge's Fortune #18
	[19237] = SAYGE_WORDS, -- Sayge's Fortune #19
	[19266] = SAYGE_WORDS, -- Sayge's Fortune #20
	[19254] = SAYGE_WORDS, -- Sayge's Fortune #21
	[19255] = SAYGE_WORDS, -- Sayge's Fortune #22
	[19451] = SAYGE_WORDS, -- Sayge's Fortune #26
	[19453] = SAYGE_WORDS, -- Sayge's Fortune #28
	[19454] = SAYGE_WORDS, -- Sayge's Fortune #29
	-- Season of Discovery decks QuestieDB files as quest items, and Forever's own deck items.
	[221272] = DARKMOON_DECK, -- Wilds Deck
	[221280] = DARKMOON_DECK, -- Plagues Deck
	[221289] = DARKMOON_DECK, -- Dunes Deck
	[221299] = DARKMOON_DECK, -- Nightmares Deck
	[235275] = DARKMOON_DECK, -- Portals Deck
	[235276] = DARKMOON_DECK, -- Elementals Deck
	[235277] = DARKMOON_DECK, -- Warlords Deck
	[235278] = DARKMOON_DECK, -- Beasts Deck
}

-- Season of Discovery Darkmoon cards (Ace to Eight of Wilds, Plagues, Dunes and Nightmares, with
-- their decks in between): no quest takes the decks they make, so they get their own note.
local DARKMOON_CARD = { "KEEP", "A Darkmoon card. Ace to Eight of one suit make its deck." }
for itemID = 221271, 221306 do
	Data.HAND[itemID] = Data.HAND[itemID] or DARKMOON_CARD
end

-- Items worth keeping whatever the quest data says: attunements, keys and portals whose quests
-- are long done but which still open doors.
Data.PROTECTED = {
	[17333] = "Aqual Quintessence",
	[22754] = "Eternal Quintessence",
	[17191] = "Scepter of Celebras",
	[9173] = "Goblin Transponder", -- Gnomer-gooooone! reward, for the Booty Bay transporter
	[12344] = "Seal of Ascension",
	[16309] = "Drakefire Amulet",
	[9240] = "Mallet of Zul'Farrak",
	[13704] = "Skeleton Key",
	[11000] = "Shadowforge Key",
	[6893] = "Workshop Key",
	[5396] = "Key to Searing Gorge",
	[18249] = "Crescent Key",
	[12846] = "Argent Dawn Commission",
	[6948] = "Hearthstone",
	[12382] = "Key to the City", -- Stratholme
	[7146] = "The Scarlet Key", -- Scarlet Monastery
	[7733] = "Staff of Prehistoria", -- Uldaman's map room
	[277507] = "Dalaran Sewer Key",
}

-- One-of-a-kind things, kept whatever the quest data says, each with one short line saying why
-- (never what the item's own tooltip already says). Not gear upgrades: only things with a use
-- nothing else has, that cannot be bought or made again. Checked against QuestieDB's Forever
-- item names and quest rewards (2026-12-11); the reasons are players' common knowledge.
local REWARD = "A one-time quest reward. You can't get another."
local RARE = "A rare drop with a use nothing else has."
local PVP = "Your PvP trinket."
local AV = "Earned in Alterac Valley. Each rank builds on the last."
local FISHING = "A fishing prize you can't buy."
local SKINNING = "Raises your skinning skill. A rare drop."
Data.KEPT_FOR = {
	[19141] = "Removes bleeds. Worth holding on to.", -- Luffa
	-- Student Fodder: an instant heal and class resource, then more healing over 12 seconds (Trail
	-- Snack, spell 436432). In Forever it gives no rested experience. Seen in game
	-- 2026-12-28: 500 health, 176 every 2 sec for 12 sec, 900 mana.
	[216619] = "Heals about 1,550 over 12 sec, plus 900 mana.\nSave it for an elite or an ambush.",
	[11122] = REWARD, -- Carrot on a Stick
	[2820] = REWARD, -- Nifty Stopwatch
	[4984] = REWARD, -- Skull of Impending Doom
	[11905] = REWARD, -- Linken's Boomerang
	[14022] = REWARD, -- Barov Peasant Caller (Alliance)
	[14023] = REWARD, -- Barov Peasant Caller (Horde)
	[13209] = REWARD, -- Seal of the Dawn
	[19812] = REWARD, -- Rune of the Dawn
	[22057] = REWARD, -- Brazier of Invocation
	[1404] = RARE, -- Tidal Charm
	[7734] = RARE, -- Six Demon Bag
	[13379] = RARE, -- Piccolo of the Flaming Fire
	[1973] = RARE, -- Orb of Deception
	[16768] = RARE, -- Furbolg Medicine Pouch
	[9452] = RARE, -- Hydrocane
	[19979] = FISHING, -- Hook of the Master Angler
	[19972] = FISHING, -- Lucky Fishing Hat
	[11020] = "Grows Morrowgrain, again and again.", -- Evergreen Pouch
	[5462] = "A one of a kind toy. Gone for good if deleted.", -- Dartol's Rod of Transformation
	[274444] = PVP, -- Greater Insignia of the Horde
	[274445] = PVP, -- Greater Insignia of the Alliance
}
-- The same line for a class it reads differently for: [itemID] = { [class] = "one short why line" }.
Data.KEPT_FOR_CLASS = {
	-- Student Fodder gives a class without mana its own resource (amount not seen in game yet).
	[216619] = {
		WARRIOR = "Heals about 1,550 over 12 sec, plus rage.\nSave it for an elite or an ambush.",
		ROGUE = "Heals about 1,550 over 12 sec, plus energy.\nSave it for an elite or an ambush.",
	},
}
-- Profession tools, a verdict of their own (Tool): never sold, thrown away or offered for a swap,
-- and not a quest item either. White, worth a few copper and linked to no quest, so nothing else
-- speaks for them. [itemID] = one short why line. Names and "Serves as a ..." lines checked against
-- Wowhead's Forever tooltips (2027-01-01). Left out on purpose: 285279 (its text says it can't
-- smith) and 276203 (a polearm).
local POLE = "You need a pole to fish."
local PICK = "Miners need it to mine."
local KNIFE = "Skinners need it to skin."
local HAMMER = "Blacksmiths need it to forge."
local ENGINEER = "Engineers need it to build."
local ROD = "Enchanters need it to enchant."
local ALCHEMIST = "Alchemists need it to transmute."
local SALT = "Leatherworkers need it to refine Deeprock Salt."
Data.TOOLS = {
	[9149] = ALCHEMIST, -- Philosopher's Stone
	[15846] = SALT, -- Salt Shaker
	[6218] = ROD, -- Runed Copper Rod
	[6339] = ROD, -- Runed Silver Rod
	[11130] = ROD, -- Runed Golden Rod
	[11145] = ROD, -- Runed Truesilver Rod
	[16207] = ROD, -- Runed Arcanite Rod
	[6256] = POLE, -- Fishing Pole
	[6365] = POLE, -- Strong Fishing Pole
	[6366] = POLE, -- Darkwood Fishing Pole
	[6367] = POLE, -- Big Iron Fishing Pole
	[12225] = POLE, -- Blump Family Fishing Pole
	[285094] = POLE, -- Ravaged Fishing Pole
	[2901] = PICK, -- Mining Pick
	[7005] = KNIFE, -- Skinning Knife
	[269716] = KNIFE, -- Keen Skinning Knife
	[287069] = KNIFE, -- Yeti Skinner
	[5956] = HAMMER, -- Blacksmith Hammer
	[285280] = HAMMER, -- Mithril Blacksmith Hammer
	[285281] = HAMMER, -- Arcanite Blacksmith Hammer
	[6219] = ENGINEER, -- Arclight Spanner
	[10498] = ENGINEER, -- Gyromatic Micro-Adjustor
	-- The prize versions of a tool are tools too, with their own line.
	[19970] = FISHING, -- Arcanite Fishing Pole
	[19022] = REWARD, -- Nat Pagle's Extreme Angler FC-5000
	[12709] = SKINNING, -- Finkle's Skinner
	[19901] = SKINNING, -- Zulian Slicer
	-- What a campfire takes: the flint stays, a fire burns one wood.
	[4471] = "Lights a campfire to cook on.", -- Flint and Tinder
	[4470] = "A campfire burns one each time.", -- Simple Wood
	-- Grey, so it would read Sell as junk. Its use is not checked in game.
	[271965] = "A jewelcrafting tool.", -- Jewelcrafting Chisel
}
-- Any other fishing pole (weapon class 2, subclass 20) is a tool too, with this line.
-- A pole with a line of its own is listed above.
Data.TOOL_POLE = POLE

-- A quest reward no quest needs, with a word on why it might matter, said in place of "Keep it if
-- you use it.": [itemID] = "one short line". The verdict stays Maybe, the player decides.
Data.REWARD_NOTES = {
	-- Night Watchman's Torch: reveals hidden objects for Forever secrets (the Dawn Waker hilt on
	-- Zephras Isle, the Befouled Water Globe). warcraft.wiki.gg "An Unfortunate End" and
	-- "Night Watchman's Torch", 2026-12-20.
	[280612] = "Some Forever secrets need it. Look them up before you get rid of it.",
}

-- What a repeatable turn-in's reward does, shown under "Reward:" when its name says nothing:
-- [questID] = "one short line". The Burning Steppes librams (Mathredis Firestar), from the
-- Lesser Arcanum tooltips on Wowhead's Forever item pages (11622, 11642-11645), 2026-12-20.
Data.TURNIN_REWARD_NOTES = {
	[4463] = "A head or leg enchant: +150 mana.", -- Libram of Rumination
	[4481] = "A head or leg enchant: +150 health.", -- Libram of Constitution
	[4482] = "A head or leg enchant: +125 armor.", -- Libram of Tenacity
	[4483] = "A head or leg enchant: +20 fire resistance.", -- Libram of Resilience
	[4484] = "A head or leg enchant: +8 to one stat you pick.", -- Libram of Voracity
}

-- Insignia of the Horde and of the Alliance, one per class.
for _, itemID in ipairs({ 18834, 18845, 18846, 18849, 18850, 18851, 18852, 18853,
	18854, 18856, 18857, 18858, 18859, 18862, 18863, 18864 }) do
	Data.KEPT_FOR[itemID] = PVP
end
-- Frostwolf and Stormpike Insignia, ranks 1 to 6.
for _, itemID in ipairs({ 17690, 17905, 17906, 17907, 17908, 17909, 17691, 17900, 17901, 17902, 17903, 17904 }) do
	Data.KEPT_FOR[itemID] = AV
end
for itemID in pairs(Data.KEPT_FOR) do
	Data.PROTECTED[itemID] = Data.PROTECTED[itemID] or true
end

-- Gear that drops only to be handed in. Once its quest is done it sells, whatever the character's
-- level. Other quest gear within reach of the level stays the player's call (AfterQuests).
Data.QUEST_GEAR = {
	-- Weapons of Choice (893), the quest's three objectives in QuestieDB Forever. 2026-12-27.
	[5092] = true, -- Charred Razormane Wand
	[5093] = true, -- Razormane Backstabber
	[5094] = true, -- Razormane War Shield
}

-- QuestSort ids (negative zoneOrSort) of holidays and recurring events: the event's name where
-- the tooltip can say it, true otherwise.
Data.EVENT_SORTS = {
	[-404] = true, [-402] = true, [-378] = true, [-376] = true, [-375] = true, [-374] = true,
	[-370] = "Brewfest", [-369] = "Midsummer", [-366] = "Lunar Festival", [-364] = "Darkmoon Faire",
	[-41] = true, [-22] = true, [-21] = true,
}

-- Holiday quests QuestieDB files under no holiday sort: Children's Week is under "Special" (-284),
-- next to one-time Library quests, so the sort alone cannot say. [questID] = the holiday.
Data.SEASONAL_QUESTS = {
	[171] = "Children's Week", -- A Warden of the Alliance
	[172] = "Children's Week", -- Children's Week (Horde)
	[558] = "Children's Week", -- Jaina's Autograph
	[910] = "Children's Week", -- Down at the Docks
	[911] = "Children's Week", -- Gateway to the Frontier
	[915] = "Children's Week", -- You Scream, I Scream...
	[925] = "Children's Week", -- Cairne's Hoofprint
	[1468] = "Children's Week", -- Children's Week (Alliance)
	[1479] = "Children's Week", -- The Bough of the Eternals
	[1558] = "Children's Week", -- The Stonewrought Dam
	[1687] = "Children's Week", -- Spooky Lighthouse
	[1800] = "Children's Week", -- Lordaeron Throne Room
	[4822] = "Children's Week", -- You Scream, I Scream...
	[5502] = "Children's Week", -- A Warden of the Horde
}

-- Forever quests QuestieDB does not have yet, whose pieces drop in different places:
--   facts   what QuestieDB would say (QuestData.StaticQuest uses it only while QuestieDB cannot)
--   weekly  true for a weekly quest
--   turnin  who takes it in: name, place (the town, when the zone alone is vague), zoneID, x, y
--   pieces  every item it wants and who drops it: item, boss, zoneID, wing (of the dungeon)
-- The tooltip of each piece lists where the missing ones drop (Assess.PiecesLine).
local WEEKLY = 32768 -- questFlags

-- Pix Xizzix's rotating level 60 weekly: a different quest each week, each with its own three
-- items, so the item alone says which one it belongs to.
local function InDemand(name, pieces)
	return {
		facts = { name = "In Demand - " .. name, questLevel = 60, requiredLevel = 60, questFlags = WEEKLY,
			zoneOrSort = 33 },
		weekly = true,
		turnin = { name = "Pix Xizzix", place = "Booty Bay", zoneID = 33, x = 28.4, y = 75.8 },
		pieces = pieces,
	}
end

-- Quests, items, bosses and zones from Wowhead's Forever quest, item and NPC pages, 2026-12-23.
Data.QUESTS = {
	[96075] = InDemand("Blackrock Legal Records", {
		-- Overseer's License, Nefarion's Remit, Bronzebeard Wedding Contract
		{ item = 272018, boss = "Overlord Wyrmthalak", zoneID = 1583, zone = "Blackrock Spire", wing = "lower" },
		{ item = 272017, boss = "General Drakkisath", zoneID = 1583, zone = "Blackrock Spire", wing = "upper" },
		{ item = 272019, boss = "Emperor Dagran Thaurissan", zoneID = 1584, zone = "Blackrock Depths" },
	}),
	[96076] = InDemand("Ancient Elven Curiosities", {
		-- Felvine Seed, Ancient Memento, Earthstone Diamond Pinky Ring
		{ item = 272020, boss = "Alzzin the Wildshaper", zoneID = 2557, zone = "Dire Maul", wing = "east" },
		{ item = 272021, boss = "Prince Tortheldrin", zoneID = 2557, zone = "Dire Maul", wing = "west" },
		{ item = 272022, boss = "King Gordok", zoneID = 2557, zone = "Dire Maul", wing = "north" },
	}),
	[96087] = InDemand("Plague Records", {
		-- Headmaster's Records, Grain Shipment Records, Dathrohan's Correspondence
		{ item = 272023, boss = "Darkmaster Gandling", zoneID = 2057, zone = "Scholomance" },
		{ item = 272024, boss = "Baron Rivendare", zoneID = 2017, zone = "Stratholme", wing = "undead side" },
		{ item = 272025, boss = "Grand Crusader Dathrohan", zoneID = 2017, zone = "Stratholme", wing = "Scarlet side" },
	}),
	[96088] = InDemand("Titan Relics", {
		-- Ysera's Tear, Mark of Xavius, Freya's Sigil
		{ item = 272026, boss = "Shade of Eranikus", zoneID = 1477, zone = "Sunken Temple" },
		{ item = 272027, boss = "Varrox Bleakhoof", zoneID = 16554, zone = "Blackmaw Hold" },
		{ item = 272028, boss = "Nanaya", zoneID = 16667, zone = "The Shaper's Terrace" },
	}),
}

-- What a repeatable turn-in really asks for, where QuestieDB leaves out the numbers or the
-- gold: [questID] = { items = { [itemID] = count }, money = copper }. The bag "?" only shows
-- when all of it is carried (Engine.RepeatNow). From Wowhead's Forever quest pages, 2026-12-14.
local LIBRAM_GOLD = 300000 -- 30 gold
Data.TURNIN_NEEDS = {
	[4463] = { items = { [11754] = 1, [11752] = 1, [8424] = 1, [11732] = 1 }, money = LIBRAM_GOLD }, -- Rumination
	[4481] = { items = { [11754] = 1, [8411] = 1, [11733] = 1, [11952] = 4 }, money = LIBRAM_GOLD }, -- Constitution
	[4482] = { items = { [11754] = 1, [11734] = 1, [11564] = 4, [11753] = 1 }, money = LIBRAM_GOLD }, -- Tenacity
	[4483] = { items = { [11754] = 1, [11567] = 4, [11751] = 1, [11736] = 1 }, money = LIBRAM_GOLD }, -- Resilience
	[4484] = { items = { [11754] = 1, [11737] = 1, [11951] = 4, [11563] = 4 }, money = LIBRAM_GOLD }, -- Voracity
	[7483] = { items = { [18332] = 1, [18335] = 1, [14344] = 2, [12938] = 2 } }, -- Libram of Rapidity
	[7484] = { items = { [18333] = 1, [18335] = 1, [14344] = 4, [12753] = 2 } }, -- Libram of Focus
	[7485] = { items = { [18334] = 1, [18335] = 1, [14344] = 2, [12735] = 1 } }, -- Libram of Protection
	[98685] = { items = { [282712] = 1, [18335] = 1, [14344] = 2, [12363] = 1 } }, -- Libram of Binding
}
