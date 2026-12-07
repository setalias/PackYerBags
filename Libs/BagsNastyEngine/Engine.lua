-- Engine: decides what to do with an item. Pure: it reads only the item facts and the context it
-- is handed (quest facts, the quest log, the character, settings) and never calls the game, so
-- every rule is testable without a client.
--
--   Engine.Assess(item, ctx, settings) -> assessment
--
-- Rules add reason codes. A reason can propose an action and can veto getting rid of the item.
-- After all rules ran, vetoes remove VENDOR and DISCARD, and the most protective action left
-- wins: KEEP > USE > REVIEW > VENDOR > DISCARD. A new rule can only add a proposal or a veto, so
-- it cannot weaken an existing protection. Items no rule speaks to get no verdict (action nil):
-- BagsNasty judges quest items and plain junk, not gear, consumables or materials.
--
-- Quest states, first match wins (adapted from KW Quest Trash by Krool, MIT):
--   ACTIVE      in the quest log
--   REPEATABLE  repeatable, daily, weekly or monthly
--   SEASONAL    filed under a holiday or the Darkmoon Faire
--   COMPLETED   the client says it is done
--   NOT_FOR_YOU race or class can never take it
--   CLOSED      out of reach for good, proven by the character's own progress (why: exclusive,
--               breadcrumb, expired, maxlevel, prereq)
--   NO_DATA     QuestieDB does not know it
--   OUTLEVELED  open, but grey in the quest log for the character (classic level ranges)
--   OPEN        anything else: a quest still ahead

local _, ns = ...

local Engine = {}
ns.Engine = Engine

Engine.ORDER = { "KEEP", "USE", "REVIEW", "VENDOR", "DISCARD" }
local RANK = {}
for i, action in ipairs(Engine.ORDER) do
	RANK[action] = i
end

-- An action's place in ORDER (1 = most protective), or nil for an unknown action.
function Engine.Rank(action)
	return RANK[action]
end

-- From the saved settings' defaults (Core.lua), so the two never disagree. outleveledThreshold:
-- 0 turns off outleveled quests; also how far below you bound quest gear is old.
Engine.DEFAULTS = {
	outleveledThreshold = ns.DEFAULTS.outleveledThreshold,
}

local CLASS_QUEST = 12
local CLASS_KEY = 13
local CLASS_MISC, SUBCLASS_REAGENT = 15, 1
local QUALITY_POOR = 0

-- Items worth keeping whatever the quest data says: attunements, keys and portals whose quests
-- are long done but which still open doors.
-- Quest items no quest uses anymore: Blizzard removed the objective, so QuestieDB links them to
-- nothing. Each one checked by hand. [itemID] = the quest it used to be for.
Engine.RETIRED = {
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

-- Items no quest links, checked by hand: [itemID] = { action, what to say }.
Engine.HAND = {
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
	Engine.HAND[itemID] = Engine.HAND[itemID] or DARKMOON_CARD
end

Engine.PROTECTED = {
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
	[11511] = "Cenarion Beacon",
	[6948] = "Hearthstone",
}

-- QuestSort ids (negative zoneOrSort) of holidays and recurring events: the event's name where
-- the tooltip can say it, true otherwise.
local EVENT_SORTS = {
	[-404] = true, [-402] = true, [-378] = true, [-376] = true, [-375] = true, [-374] = true,
	[-370] = "Brewfest", [-369] = "Midsummer", [-366] = "Lunar Festival", [-364] = "Darkmoon Faire",
	[-41] = true, [-22] = true, [-21] = true,
}

-- Holiday quests QuestieDB files under no holiday sort: Children's Week is under "Special" (-284),
-- next to one-time Library quests, so the sort alone cannot say. [questID] = the holiday.
Engine.SEASONAL_QUESTS = {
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

-- The holiday or event a quest belongs to: its name ("Darkmoon Faire", "Children's Week"), true
-- for an event with no name to show, or nil for an ordinary quest.
function Engine.EventOf(questID, q)
	return Engine.SEASONAL_QUESTS[questID] or (q and EVENT_SORTS[q.zoneOrSort]) or nil
end

local SPECIAL_REPEATABLE = 1
local FLAG_DAILY, FLAG_WEEKLY, FLAG_MONTHLY = 4096, 32768, 65536

-- Races whose quest masks are not validated yet (Skyborne); the race test is skipped for them so
-- a wrong mask can never close a quest.
local UNVERIFIED_RACES = { [95] = true, [96] = true }

-- Masks can pass 32 bits, so no bit library: arithmetic is exact up to 2^53.
local function HasBit(mask, bit)
	return type(mask) == "number" and mask ~= 0 and math.floor(mask / bit) % 2 == 1
end
Engine.HasBit = HasBit

-- True for a number other than 0 (QuestieDB writes 0 for "none").
local function Nonzero(v)
	return type(v) == "number" and v ~= 0
end

-- A quest level QuestieDB really gives: it writes 0 for none and -1 for "your own level".
local function Level(v)
	return type(v) == "number" and v > 0 and v or nil
end

-- True when QuestieDB asks for something: a number other than 0, or a { id, value } pair whose id
-- is (requiredSkill and requiredMinRep come as pairs).
local function Required(v)
	return Nonzero(v) or (type(v) == "table" and Nonzero(v[1]))
end

-- True when any of the quests is done.
local function AnyCompleted(ctx, ids)
	for _, id in ipairs(ids) do
		if ctx.Quest(id).completed then
			return true
		end
	end
	return false
end

-- What stops the character taking a quest now: "level" (below its required level), "skill" or
-- "rep" (a profession or reputation it asks for), "prereq" (an earlier quest not done), or nil when
-- nothing known stands in the way.
local function Unmet(q, ctx)
	local level = ctx.character and ctx.character.level
	if level and Level(q.requiredLevel) and level < q.requiredLevel then
		return "level"
	elseif Required(q.requiredSkill) then
		return "skill"
	elseif Required(q.requiredMinRep) then
		return "rep"
	end
	for _, p in ipairs(type(q.preQuestGroup) == "table" and q.preQuestGroup or {}) do
		if not ctx.Quest(p).completed then
			return "prereq"
		end
	end
	local single = type(q.preQuestSingle) == "table" and q.preQuestSingle or {}
	if #single > 0 and not AnyCompleted(ctx, single) then
		return "prereq"
	end
	return nil
end

-- How many levels below you a quest stays green before it turns grey, by the classic rules
-- Forever's quest log follows. Not UnitQuestTrivialLevelRange: on Forever that gives a much
-- smaller range than the quest log uses (a level 43 quest read grey at 49 while the log showed
-- it green).
function Engine.GreenRange(level)
	if level <= 5 then
		return 5
	elseif level <= 39 then
		return 5 + math.floor(level / 10)
	elseif level <= 59 then
		return 1 + math.floor(level / 5)
	end
	return 9
end

-- Grey in the quest log: too low to be worth much to a character of this level.
function Engine.IsTrivial(questLevel, level)
	return level - questLevel > Engine.GreenRange(level)
end

-- -------------------------------------------------------------------- quest state

-- The state of one quest for this character (see the list at the top of the file).
-- Returns state, why, race: why is set for NOT_FOR_YOU ("Alliance", "Horde", "race", "class",
-- "raceclass") and CLOSED ("exclusive", "breadcrumb", "expired", "maxlevel", "prereq"); race is the
-- one race a "race" quest is for, when the context can name it. depth and seen guard the
-- prerequisite walk against long or looping chains; callers leave them out.
function Engine.QuestState(questID, ctx, settings, depth, seen)
	depth, seen = depth or 0, seen or {}
	local q = ctx.Quest(questID)
	if q.active then
		return "ACTIVE"
	end
	if not q.inDB then
		if q.completed then
			return "COMPLETED"
		end
		return "NO_DATA"
	end
	-- Before repeatable and seasonal: an Alliance-only bounty is not yours to repeat as Horde.
	local char = ctx.character or {}
	local raceMask = not UNVERIFIED_RACES[char.raceID or 0] and ctx.RaceMask and ctx.RaceMask() or nil
	local classMask = ctx.ClassMask and ctx.ClassMask() or nil
	local wrongClass = classMask and Nonzero(q.requiredClasses) and not HasBit(q.requiredClasses, classMask)
	if raceMask and Nonzero(q.requiredRaces) and not HasBit(q.requiredRaces, raceMask) then
		-- "Horde-only" only when the player's own side is shut out: a Tauren-only quest is not
		-- "Horde-only" to an Orc.
		local side = ctx.FactionOnly and ctx.FactionOnly(q.requiredRaces)
		if side and side ~= char.faction then
			return "NOT_FOR_YOU", side
		elseif wrongClass then
			return "NOT_FOR_YOU", "raceclass"
		end
		return "NOT_FOR_YOU", "race", ctx.RaceName and ctx.RaceName(q.requiredRaces) or nil
	end
	if wrongClass then
		return "NOT_FOR_YOU", "class"
	end
	-- Before repeatable: the Darkmoon Faire's ticket turn-ins repeat, but what the player needs to
	-- know is that they belong to the faire.
	local event = Engine.EventOf(questID, q)
	if event then
		return "SEASONAL", type(event) == "string" and event or nil
	end
	if q.clientRepeatable or HasBit(q.specialFlags, SPECIAL_REPEATABLE) or HasBit(q.questFlags, FLAG_DAILY)
		or HasBit(q.questFlags, FLAG_WEEKLY) or HasBit(q.questFlags, FLAG_MONTHLY) then
		return "REPEATABLE"
	end
	if q.completed then
		return "COMPLETED"
	end
	for _, other in ipairs(type(q.exclusiveTo) == "table" and q.exclusiveTo or {}) do
		if other ~= questID and ctx.Quest(other).completed then
			return "CLOSED", "exclusive"
		end
	end
	if Nonzero(q.breadcrumbForQuestId) then
		local target = ctx.Quest(q.breadcrumbForQuestId)
		if target.completed or target.active then
			return "CLOSED", "breadcrumb"
		end
	end
	if Nonzero(q.availableUntilCompleted) and ctx.Quest(q.availableUntilCompleted).completed then
		return "CLOSED", "expired"
	end
	local level = char.level
	if Level(q.requiredMaxLevel) and level and level > q.requiredMaxLevel then
		return "CLOSED", "maxlevel"
	end
	-- A prerequisite that is closed closes this quest too. One that is only race/class-locked
	-- does not: that would rest on the masks alone.
	if depth < 6 then
		seen[questID] = true
		for _, p in ipairs(type(q.preQuestGroup) == "table" and q.preQuestGroup or {}) do
			if not seen[p] and Engine.QuestState(p, ctx, settings, depth + 1, seen) == "CLOSED" then
				seen[questID] = nil
				return "CLOSED", "prereq"
			end
		end
		local single = type(q.preQuestSingle) == "table" and q.preQuestSingle or {}
		if #single > 0 then
			local allClosed = true
			for _, p in ipairs(single) do
				if seen[p] or Engine.QuestState(p, ctx, settings, depth + 1, seen) ~= "CLOSED" then
					allClosed = false
					break
				end
			end
			if allClosed then
				seen[questID] = nil
				return "CLOSED", "prereq"
			end
		end
		seen[questID] = nil
	end
	-- Outleveled means grey in the quest log, so the tooltip and the log never disagree.
	local threshold = (settings or Engine.DEFAULTS).outleveledThreshold or 0
	if threshold > 0 and level and Level(q.questLevel) and Engine.IsTrivial(q.questLevel, level) then
		return "OUTLEVELED"
	end
	return "OPEN"
end

-- -------------------------------------------------------------------- reasons

-- code = { action = proposed action (nil: the rule passes its own to Add),
--          veto = true blocks VENDOR and DISCARD, confidence = High | Medium | Low | Unknown }
Engine.REASONS = {
	ITEM_DATA_PENDING = { action = "REVIEW", veto = true, confidence = "Unknown" },
	USER_PROTECTED = { action = "KEEP", veto = true, confidence = "High" },
	USER_REVIEW = { action = "REVIEW", veto = true, confidence = "High" },
	PROTECTED_ITEM = { action = "KEEP", veto = true, confidence = "High" },
	QUEST_LOG_OBJECTIVE = { action = "KEEP", veto = true, confidence = "High" },
	ACTIVE_QUEST_REQUIRED = { action = "KEEP", veto = true, confidence = "High" },
	REPEATABLE_QUEST = { action = "KEEP", veto = true, confidence = "Medium" },
	SEASONAL_QUEST = { action = "KEEP", veto = true, confidence = "Medium" },
	QUEST_STARTER = { action = "USE", veto = true, confidence = "Medium" },
	-- the game says it begins a quest QuestieDB does not know
	QUEST_STARTER_UNKNOWN = { action = "USE", veto = true, confidence = "Low" },
	FUTURE_QUEST_REQUIRED = { action = "KEEP", veto = true, confidence = "Medium" },
	QUEST_KEY = { action = "KEEP", veto = true, confidence = "Medium" },
	CRAFTING_REAGENT = { action = "KEEP", veto = true, confidence = "Medium" },
	QUEST_DATA_UNAVAILABLE = { action = "REVIEW", veto = true, confidence = "Unknown" },
	QUEST_INDEX_PENDING = { action = "REVIEW", veto = true, confidence = "Unknown" },
	QUEST_NOT_IN_DB = { action = "REVIEW", veto = true, confidence = "Low" },
	QUEST_READ_ONLY = { action = "REVIEW", veto = true, confidence = "Low" },
	-- unknown quest item that does something: a piece of a chain
	QUEST_ITEM_USE = { action = "KEEP", veto = true, confidence = "Low" },
	QUEST_OUTLEVELED = { action = "REVIEW", veto = true, confidence = "Low" },
	QUEST_NOT_FOR_YOU = { action = "REVIEW", veto = false, confidence = "Low" },
	-- its action depends on the item, see below
	QUEST_COMPLETED = { veto = false, confidence = "High" },
	VENDOR_JUNK = { action = "VENDOR", veto = false, confidence = "High" },
	-- a key no quest speaks for: may still open something
	KEY_ITEM = { action = "KEEP", veto = true, confidence = "Medium" },
	-- a rune, recipe, pet or mount not learned yet
	LEARNABLE = { action = "USE", veto = true, confidence = "Medium" },
	-- learned already: sell or throw away (see Describe)
	ALREADY_KNOWN = { veto = false, confidence = "High" },
	-- the game says it holds loot
	OPEN_IT = { action = "USE", veto = true, confidence = "High" },
	-- conjured, or for the player's class only
	CLASS_ITEM = { action = "KEEP", veto = true, confidence = "Medium" },
	-- for other classes only: sell it when it can be sold
	OTHER_CLASS = { action = "REVIEW", veto = false, confidence = "High" },
	HOLIDAY_ITEM = { action = "KEEP", veto = true, confidence = "Low" },
	-- a one-off no quest needs: the player decides
	NO_QUEST = { action = "REVIEW", veto = true, confidence = "Low" },
	-- a quest gave it, no quest needs it, it does something
	QUEST_REWARD_USE = { action = "KEEP", veto = true, confidence = "Medium" },
	-- a quest gave it, no quest needs it
	QUEST_REWARD = { action = "REVIEW", veto = true, confidence = "Low" },
	CLASS_QUEST_ITEM = { action = "REVIEW", veto = true, confidence = "Medium" },
	CLASS_TOOL = { action = "KEEP", veto = true, confidence = "Medium" },
	-- no quest uses it anymore: sell it or throw it away
	RETIRED_QUEST_ITEM = { veto = false, confidence = "High" },
	-- checked by hand (Engine.HAND): its own action and words
	HAND_NOTE = { veto = false, confidence = "Medium" },
}

local CONFIDENCE_RANK = { High = 1, Medium = 2, Low = 3, Unknown = 4 }

-- -------------------------------------------------------------------- assessment

-- An empty result for an item, filled in by Add and closed by Decide.
local function NewResult(item)
	return {
		itemID = item.itemID,
		reasons = {}, -- codes in the order they fired
		proposals = {}, -- [action] = code that proposed it first
		vetoed = false,
		quests = {}, -- { questID, name, role, state, why, questLevel }
		missing = {},
	}
end

-- Fires a reason: records the code, its proposed action (or the one passed in) and its veto.
local function Add(result, code, action)
	local spec = Engine.REASONS[code]
	result.reasons[#result.reasons + 1] = code
	action = action or (spec and spec.action)
	if action and not result.proposals[action] then
		result.proposals[action] = code
	end
	if spec and spec.veto then
		result.vetoed = true
	end
end

-- Picks the verdict: vetoes remove VENDOR and DISCARD, then the most protective action left
-- wins (ORDER). Puts the deciding reason first and sets the confidence.
local function Decide(result)
	local best
	for action in pairs(result.proposals) do
		local disposal = action == "VENDOR" or action == "DISCARD"
		if not (disposal and result.vetoed) then
			if not best or RANK[action] < RANK[best] then
				best = action
			end
		end
	end
	if not best and result.vetoed then
		best = "REVIEW" -- a veto with nothing left to propose: never silently dispose
		result.proposals.REVIEW = result.proposals.REVIEW or result.reasons[1]
	end
	result.action = best
	local deciding = best and result.proposals[best]
	result.decidedBy = deciding
	-- Deciding reason first, then the rest in firing order.
	if deciding then
		local ordered = { deciding }
		for _, code in ipairs(result.reasons) do
			if code ~= deciding then
				ordered[#ordered + 1] = code
			end
		end
		result.reasons = ordered
	end
	local spec = deciding and Engine.REASONS[deciding]
	result.confidence = spec and spec.confidence or nil
	-- QUEST_COMPLETED on a non-quest item is less certain than on a quest item.
	if deciding == "QUEST_COMPLETED" and not result.questClass then
		result.confidence = "Medium"
	end
	result.proposals = nil
	return result
end

local CLASS_TRADE_GOODS = 7
local CLASS_CONSUMABLE = 0
local EVERYDAY_CONSUMABLES = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true }

-- Fishing bait and lures, by their use text ("Attach to your fishing pole", "fishing skill").
local function FishingItem(item)
	return type(item.useText) == "string" and item.useText:lower():find("fishing", 1, true) ~= nil
end

-- Trade goods, crafting reagents, everyday consumables (food, potions, bandages...), fishing
-- bait and lures, and stackable things vendors sell (anyone can buy more).
local function Material(item)
	if item.classID == CLASS_QUEST then
		return false
	end
	return item.classID == CLASS_TRADE_GOODS or item.isCraftingReagent == true
		or (item.classID == 0 and EVERYDAY_CONSUMABLES[item.subclassID or -1] == true)
		or FishingItem(item)
		or (item.soldByVendor == true and (item.maxStack or 1) > 1)
end

-- True for anything that can be worn or wielded.
local function Equippable(item)
	local loc = item.equipLoc
	return type(loc) == "string" and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP" and loc ~= "INVTYPE_NON_EQUIP_IGNORE"
end
Engine.Equippable = Equippable

-- Goods anyone can use: a consumable that does something and that a vendor pays for (a
-- weightstone, a bomb, a scope), outside the everyday subclasses Material covers. Not a quest
-- tool (those say "Quest Item" or are worth nothing). A quest it was for never makes it Sell or
-- Trash: like a material, it gets no quest verdict once the quest is over, only a Keep while the
-- quest is ahead.
local function UsableGoods(item)
	return item.classID == CLASS_CONSUMABLE and not Equippable(item) and item.questItem ~= true
		and (item.sellPrice or 0) > 0 and (item.useText ~= nil or item.spellName ~= nil)
end

-- Lowercase text an item's use speaks with: its Use: line and the name of the spell it casts.
local function UseWords(item)
	local use = type(item.useText) == "string" and item.useText:lower() or ""
	local spell = type(item.spellName) == "string" and item.spellName:lower() or ""
	return use, spell
end

-- Words of a use that calls up a creature ("Summon Myzrael", "Awaken Kerlonian", "to lure Ishamuhale").
local SUMMON_WORDS = { "summon", "awaken", "%f[%a]lure", "%f[%a]spawn", "beckon" }

-- "summon" when using the item calls up a creature, "reuse" when its use has a cooldown or is
-- a disguise (both mean it is not used up), else nil.
local function Reusable(item)
	local use, spell = UseWords(item)
	for _, word in ipairs(SUMMON_WORDS) do
		if use:find(word) or spell:find(word) then
			return "summon"
		end
	end
	if use:find("cooldown", 1, true) or spell:find("^illusion") then
		return "reuse"
	end
	return nil
end

-- True for a key the game files as a quest or misc item: named "... Key" or "... Keystone", or
-- its use opens a lock.
local function KeyLike(item)
	local name = type(item.name) == "string" and item.name or ""
	local _, spell = UseWords(item)
	return name:find("%f[%a]Keys?$") ~= nil or name:find("Keystone$") ~= nil
		or spell:find("^opening") ~= nil or spell:find("^unlock") ~= nil
end

-- Sell it (VENDOR) when a vendor pays for it, else nil. Soulbound items sell to vendors too.
local function VendorPays(item)
	return (item.sellPrice or 0) > 0 and "VENDOR" or nil
end

-- VENDOR for an item someone else may need (another class or race), only when it is tradable
-- (or its binding is unknown) and a vendor pays for it. A soulbound one stays the player's call
-- (Maybe), in case the race or class data is wrong.
local function TradableSale(item)
	return item.isBound ~= true and VendorPays(item) or nil
end

-- True when any linked quest is linked with this role.
local function HasRole(result, role)
	for _, q in ipairs(result.quests or {}) do
		if q.role == role then
			return true
		end
	end
	return false
end

-- True when every linked quest is tied to the item by its name alone (QuestData "named" links and
-- objectives learned from the quest log by name).
local function ByNameOnly(result)
	local any = false
	for _, q in ipairs(result.quests or {}) do
		if not q.byName then
			return false
		end
		any = true
	end
	return any
end

-- A stack of goods (not a quest item) collected for a Season of Discovery mission ("Hinterlands
-- Mission X: Star Lotus"). Repeat missions ("More Star Lotus") that QuestieDB does not list ask
-- for more.
local function MissionGoods(result, item)
	if item.classID == CLASS_QUEST or (item.maxStack or 1) <= 1 then
		return false
	end
	for _, q in ipairs(result.quests or {}) do
		if q.role == "objective" and type(q.name) == "string" and q.name:find(" Mission [IVXL]+:") then
			return true
		end
	end
	return false
end

-- What happens to an item whose quests are all over. This is the case BagsNasty exists for:
-- items the game does not file as quest items but that only mattered for a quest. Anything that
-- is not gear and not a crafting material is trash, or sold when a vendor buys it. Soulbound gear
-- far below the character's level is outgrown and goes the same way; other gear is the player's
-- call. Materials were kept by an earlier rule. Never trash, the player's call instead: summoning
-- and reusable items, items tied to the quest by name only, and mission goods. Usable goods get
-- no action at all (nil), like materials.
local function AfterQuests(result, item, ctx, settings)
	-- A summoning item whose quest is done: the summoned creature still drops loot.
	if HasRole(result, "summons") then
		result.afterWhy = "summon"
		return "REVIEW"
	end
	-- A consumable that does something (a weightstone, a bomb): no verdict, like a material.
	if UsableGoods(item) then
		return nil
	end
	-- It still does something: calls a creature again (Horn of Echeyakee, Brazier of Beckoning),
	-- has a cooldown or is a disguise. Some are used up and some are not; the data cannot tell.
	local reuse = Reusable(item)
	if reuse then
		result.afterWhy = reuse
		return "REVIEW"
	end
	-- Only a name ties it to the quest (the quest's text, or a quest log objective of the same
	-- name): never enough to get rid of it. Grey junk still sells.
	if ByNameOnly(result) and not (item.quality == QUALITY_POOR and VendorPays(item)) then
		result.afterWhy = "name"
		return "REVIEW"
	end
	if MissionGoods(result, item) then
		result.afterWhy = "mission"
		return "REVIEW"
	end
	if item.classID == CLASS_QUEST then
		result.questClass = true
		return VendorPays(item) or "DISCARD"
	end
	if Equippable(item) then
		-- Soulbound quest gear far below the character's level has been outgrown.
		local level = ctx.character and ctx.character.level
		local threshold = settings.outleveledThreshold or 0
		local req = item.reqLevel
		if item.isBound == true and threshold > 0 and level and Nonzero(req) and req <= level - threshold then
			result.afterWhy = "oldgear"
			result.gearLevel = req
			return (item.sellPrice or 0) > 0 and "VENDOR" or "DISCARD"
		end
		result.afterWhy = "gear"
		result.sellPrice = item.sellPrice
		return "REVIEW"
	end
	if (item.sellPrice or 0) > 0 then
		if item.isBound == false then
			result.afterWhy = "tradable"
		end
		return "VENDOR"
	end
	return "DISCARD"
end

-- The quest log entry whose objective names this item, or nil.
local function NameMatch(ctx, item)
	local log = ctx.questLog and ctx.questLog.objectiveItems
	if type(log) ~= "table" or type(item.name) ~= "string" then
		return nil
	end
	return log[item.name:lower()]
end

-- Adds QUEST_DATA_UNAVAILABLE or QUEST_INDEX_PENDING when quest data cannot answer yet.
-- Returns true when it did.
local function QuestDataMissing(result, ctx)
	if not ctx.available then
		Add(result, "QUEST_DATA_UNAVAILABLE")
		result.missing[#result.missing + 1] = "quest_data"
		return true
	elseif not ctx.ready then
		Add(result, "QUEST_INDEX_PENDING")
		result.missing[#result.missing + 1] = "quest_index"
		return true
	end
	return false
end

-- Step 1: what the player set, items that always stay, and the quest log itself. An objective
-- naming this item keeps it, even for a quest QuestieDB does not know (Forever's own quests).
-- Returns the quest log entry that asks for the item, or nil.
local function PlayerAndLogRules(result, item, ctx)
	local rule = ctx.UserRule and ctx.UserRule(item.itemID)
	if rule == "keep" then
		Add(result, "USER_PROTECTED")
	elseif rule == "review" then
		Add(result, "USER_REVIEW")
	end
	if Engine.PROTECTED[item.itemID] then
		Add(result, "PROTECTED_ITEM")
	end
	local logged = NameMatch(ctx, item)
	if logged then
		Add(result, "QUEST_LOG_OBJECTIVE")
		result.logQuest = logged
		if item.location == "bank" then
			result.takeFromBank = true
		end
	end
	return logged
end

-- Step 2: the quests linked to the item, { {questID, role}, ... } (all of them, then the ones that
-- speak). Materials and everyday consumables are used by countless quests (cloth turn-ins,
-- cooking quests), so a quest only speaks for them while it is in the log, or when it is a
-- Darkmoon Faire ticket turn-in (weightstones, armor kits, widgets: made for the faire, not bought).
-- Otherwise they get no verdict.
local function QuestLinks(item, ctx, logged)
	local links = ctx.Links and ctx.Links(item.itemID, item.startsQuest, item.name, item.classID == CLASS_QUEST) or {}
	if not Material(item) or logged then
		return links, links
	end
	local kept = {}
	for _, link in ipairs(links) do
		local q = ctx.Quest(link[1])
		if q.active or (q.inDB and Engine.EventOf(link[1], q) == "Darkmoon Faire") then
			kept[#kept + 1] = link
		end
	end
	return kept, links
end

-- Records every linked quest's state on result.quests. Returns has (a set of the states seen)
-- and whether an open quest is one the item starts.
local function CollectQuests(result, links, ctx, settings)
	local has, starts = {}, false
	for _, link in ipairs(links) do
		local questID, role = link[1], link[2]
		local state, why, race = Engine.QuestState(questID, ctx, settings)
		local q = ctx.Quest(questID)
		result.quests[#result.quests + 1] = {
			questID = questID,
			name = q.name,
			role = role,
			byName = link.byName, -- only a name ties the item to this quest
			state = state,
			why = why,
			race = race,
			blocked = state == "OPEN" and role == "starts" and Unmet(q, ctx) or nil,
			questLevel = Level(q.questLevel),
			requiredLevel = Level(q.requiredLevel),
			reputationReward = q.reputationReward,
			classQuest = Nonzero(q.requiredClasses),
		}
		has[state] = true
		if state == "OPEN" and role == "starts" then
			starts = true
		end
	end
	return has, starts
end

-- The first of the links whose quest the character can still do (in the log, ahead, repeatable,
-- seasonal, grey, or unknown to QuestieDB), as a result.quests entry, or nil.
local function OpenQuest(links, ctx, settings)
	local probe = { quests = {} }
	CollectQuests(probe, links, ctx, settings)
	for _, q in ipairs(probe.quests) do
		if q.state ~= "COMPLETED" and q.state ~= "CLOSED" and q.state ~= "NOT_FOR_YOU" then
			return q
		end
	end
	return nil
end

-- Every linked quest is done or closed for good. Items from class quests are often
-- irreplaceable and needed again later in ways the data does not record, so they are never
-- trash; keys may still open a door or a chest; crafters still use reagents.
local function QuestsOver(result, item, ctx, settings)
	for _, q in ipairs(result.quests) do
		if q.classQuest then
			Add(result, "CLASS_QUEST_ITEM")
			result.classQuestName = q.name
			break
		end
	end
	if item.classID == CLASS_KEY then
		Add(result, "QUEST_KEY")
	elseif KeyLike(item) then
		-- A key filed as a quest item (Lion-headed Key, cauldron keys): some are used up, some
		-- still open a door or chest. The player decides.
		Add(result, "QUEST_KEY", "REVIEW")
	elseif item.isCraftingReagent then
		Add(result, "CRAFTING_REAGENT")
	end
	Add(result, "QUEST_COMPLETED", AfterQuests(result, item, ctx, settings))
end

-- Step 3: reasons from the linked quests' states. Any quest still ahead, in the log, repeatable
-- or seasonal protects the item; only when none does do the others speak.
local function QuestRules(result, item, ctx, settings, links)
	local has, starts = CollectQuests(result, links, ctx, settings)
	if has.ACTIVE then
		Add(result, "ACTIVE_QUEST_REQUIRED")
		if item.location == "bank" then
			result.takeFromBank = true
		end
	end
	if has.SEASONAL then
		Add(result, "SEASONAL_QUEST")
	end
	if has.REPEATABLE then
		Add(result, "REPEATABLE_QUEST")
	end
	if has.OPEN then
		Add(result, starts and "QUEST_STARTER" or "FUTURE_QUEST_REQUIRED")
	end
	local protective = has.ACTIVE or has.REPEATABLE or has.SEASONAL or has.OPEN
	if not protective then
		if has.OUTLEVELED then
			Add(result, "QUEST_OUTLEVELED")
		elseif has.NO_DATA then
			Engine.NotInDB(result, item, ctx)
		elseif QuestDataMissing(result, ctx) then
			if not ctx.available then
				result.doneWithoutData = has.COMPLETED or nil -- done, but later quests cannot be checked
			end
		elseif has.COMPLETED or has.CLOSED then
			QuestsOver(result, item, ctx, settings)
		elseif has.NOT_FOR_YOU then
			-- Only someone else can turn it in (Troll Tribal Necklaces drop for everyone, but
			-- only the Alliance takes them). Tradable with a vendor price: sell it. Soulbound, a
			-- consumable that does something, or tied to the quest by name only: the player decides.
			local sell = not ByNameOnly(result) and not UsableGoods(item) and TradableSale(item) or nil
			Add(result, "QUEST_NOT_FOR_YOU", sell)
		end
	end
	result.turnin = Engine.TurninFor(result, ctx)
	result.readyTurnin = Engine.ReadyTurnin(result, item, ctx)
end

-- Step 4, only when no rule has spoken yet: grey junk, class tools, what the game itself says
-- about the item (Describe), and finally one-off items no quest needs.
local function ItemRules(result, item, ctx)
	-- Checked by hand: its own action and words (Sayge's fortunes, the Jubling egg).
	if Engine.HAND[item.itemID] and item.classID ~= CLASS_QUEST then
		Engine.HandNote(result, item)
		return
	end
	if item.quality == QUALITY_POOR and (item.sellPrice or 0) > 0 then
		Add(result, "VENDOR_JUNK")
		return
	end
	-- A soulbound spell reagent with no vendor price is a class tool (a shaman's totems, say).
	if item.classID == CLASS_MISC and item.subclassID == SUBCLASS_REAGENT
		and item.isBound == true and (item.sellPrice or 0) == 0 then
		Add(result, "CLASS_TOOL")
		return
	end
	if not Equippable(item) then
		Engine.Describe(result, item)
		if result.reasons[1] then
			return
		end
	end
	if result.unlinkedQuestItem then
		if not QuestDataMissing(result, ctx) then
			Engine.NotInDB(result, item, ctx)
		end
		return
	end
	-- It looks like a one-off item (not gear, a material or an everyday consumable). A quest
	-- reward says which quest gave it; anything else says plainly that no quest needs it,
	-- whether it is soulbound and what a vendor pays.
	if Engine.Unplaced(item) and not Engine.Rewarded(result, item, ctx) then
		if item.readable then
			-- A letter or book: lore far more often than anything else, but Forever may add its quest.
			Add(result, "QUEST_READ_ONLY")
			return
		end
		Add(result, "NO_QUEST")
		result.noQuest = {
			bound = item.isBound == true,
			price = item.sellPrice or 0,
			use = item.useText ~= nil,
		}
	end
end

-- The verdict for one item. Runs the steps above in order, then Decide picks the action.
-- item = { itemID, name, loaded, classID, subclassID, quality, isBound, sellPrice, isCraftingReagent,
--          equipLoc, reqLevel, maxStack, useText (the tooltip's "Use:" line), spellName (the spell
--          it casts), readable, questItem ("Quest Item"), beginsQuest ("This Item Begins a Quest"),
--          startsQuest (client flag: the quest ID), location ("bags" | "keyring" | "bank"), count }
-- Returns the result: { action, decidedBy, reasons, confidence, quests, ... }.
function Engine.Assess(item, ctx, settings)
	settings = settings or Engine.DEFAULTS
	local result = NewResult(item)
	result.location = item.location

	if not item.loaded then
		Add(result, "ITEM_DATA_PENDING")
		result.missing[#result.missing + 1] = "item_data"
		return Decide(result)
	end

	local logged = PlayerAndLogRules(result, item, ctx)
	local links, all = QuestLinks(item, ctx, logged)
	if #links > 0 then
		QuestRules(result, item, ctx, settings, links)
	elseif item.classID == CLASS_QUEST and not logged and not QuestDataMissing(result, ctx) then
		Engine.NotInDB(result, item, ctx)
	end
	if not result.reasons[1] then
		-- Another class's item that a quest the character can still do asks for (a rogue's
		-- Essence of Agony for Unending Torment): never Sell.
		if item.otherClass and #all > #links then
			result.openQuest = OpenQuest(all, ctx, settings)
		end
		-- The game's own "Quest Item" and "This Item Begins a Quest" lines: a quest item no
		-- quest we know links, read like the quest class once the game's other facts are heard.
		result.unlinkedQuestItem = #all == 0 and not logged and (item.questItem == true or item.beginsQuest == true)
		ItemRules(result, item, ctx)
	end
	return Decide(result)
end

local CLASS_RECIPE = 9
local SUBCLASS_PET, SUBCLASS_HOLIDAY, SUBCLASS_MOUNT = 2, 3, 5

-- Something that teaches: a rune, a recipe, a pet or a mount.
local function Learnable(item)
	if item.classID == CLASS_MISC and (item.subclassID == SUBCLASS_PET or item.subclassID == SUBCLASS_MOUNT) then
		return true
	end
	local use = item.useText
	if type(use) ~= "string" then
		return false
	end
	return use:find("Teaches you") ~= nil or use:find("^[^:]*: Learn") ~= nil or use:find("Engraving") ~= nil
		or item.classID == CLASS_RECIPE and use:find("[Tt]each") ~= nil
end
Engine.Learnable = Learnable

-- Reasons from what the game itself says about an item no quest speaks for: another class's item,
-- a key, something to learn (or already learned), loot to open, a class item, a holiday item.
function Engine.Describe(result, item)
	if item.otherClass then
		-- "Classes: Mage" on a Shaman: never theirs to use. Tradable with a price: sell it, unless
		-- a quest the character can still do asks for it.
		local sell = not result.openQuest and TradableSale(item) or nil
		result.otherClass = { classes = item.classes, sellable = sell ~= nil }
		Add(result, "OTHER_CLASS", sell)
	elseif item.classID == CLASS_KEY then
		Add(result, "KEY_ITEM")
	elseif Learnable(item) then
		result.learnable = true
		if item.known then
			Add(result, "ALREADY_KNOWN", VendorPays(item) or "DISCARD")
		else
			Add(result, "LEARNABLE")
		end
	elseif item.hasLoot then
		Add(result, "OPEN_IT")
	elseif item.conjured or item.classRestricted then
		Add(result, "CLASS_ITEM")
	elseif item.classID == CLASS_MISC and item.subclassID == SUBCLASS_HOLIDAY then
		Add(result, "HOLIDAY_ITEM")
	end
end

-- Item classes and consumable subclasses that are ordinary (no verdict of their own), so an
-- unplaced one is not worth flagging.
local ORDINARY_CLASSES = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true,
	[9] = true, [11] = true, [16] = true, [19] = true }
local ODD_CONSUMABLES = { [0] = true, [8] = true } -- devices and "Other"

-- Fires the hand-checked note for an item in Engine.HAND. Returns true when there is one.
function Engine.HandNote(result, item)
	local hand = Engine.HAND[item.itemID]
	if not hand then
		return false
	end
	local action = hand[1]
	if action == "VENDOR" and not VendorPays(item) then
		action = "DISCARD"
	end
	Add(result, "HAND_NOTE", action)
	result.handNote = hand[2]
	return true
end

-- A quest item QuestieDB does not know. If it does something ("Use: Join together the map
-- fragments"), it is most likely a piece of a quest chain: keep it and quote what it does.
function Engine.NotInDB(result, item, ctx)
	if Engine.HandNote(result, item) then
		return
	end
	if Engine.RETIRED[item.itemID] then
		Add(result, "RETIRED_QUEST_ITEM", VendorPays(item) or "DISCARD")
		return
	end
	if Engine.Rewarded(result, item, ctx) then
		return
	end
	if item.beginsQuest then
		-- The game says it begins a quest, but not which (seen on hover, not in the bags).
		Add(result, "QUEST_STARTER_UNKNOWN")
	elseif item.useText then
		Add(result, "QUEST_ITEM_USE")
		result.useText = item.useText
	elseif item.readable then
		-- A letter or book no quest we know asks for: lore (Belamoore's Research Journal) far more
		-- often than a quest piece, but Forever adds quests QuestieDB may not know yet: Maybe.
		Add(result, "QUEST_READ_ONLY")
	else
		Add(result, "QUEST_NOT_IN_DB")
	end
end

-- No quest needs the item, but one handed it out: a reward (a sleeping bag, a torch). One that
-- does something is kept for that; otherwise the player decides. Returns true when it was one.
function Engine.Rewarded(result, item, ctx)
	local questID = ctx and ctx.RewardOf and ctx.RewardOf(item.itemID)
	if not questID then
		return false
	end
	local q = ctx.Quest(questID)
	result.quests[#result.quests + 1] = {
		questID = questID,
		name = q.name,
		role = "reward",
		state = "REWARD",
		questLevel = Level(q.questLevel),
		requiredLevel = Level(q.requiredLevel),
	}
	if item.useText then
		Add(result, "QUEST_REWARD_USE")
	else
		Add(result, "QUEST_REWARD")
	end
	return true
end

-- True for a one-off item no rule placed and that is not an ordinary kind (gear, materials,
-- everyday consumables): worth a NO_QUEST note rather than silence.
function Engine.Unplaced(item)
	if not item.loaded or Equippable(item) or item.isCraftingReagent then
		return false
	end
	-- One-offs only: unique items, or soulbound ones vendors will not buy. Stackable, tradable
	-- things (lures, campfire kits, fish oil) are everyday items, not one-offs.
	local unique = item.maxStack == 1
	local boundWorthless = item.isBound == true and (item.sellPrice or 0) == 0
	if not unique and not boundWorthless then
		return false
	end
	if item.classID == CLASS_MISC and item.subclassID == SUBCLASS_REAGENT then
		return false -- spell reagents: kept above when bound, ordinary otherwise
	end
	if item.classID == CLASS_CONSUMABLE then
		return ODD_CONSUMABLES[item.subclassID or 8] == true
	end
	return not ORDINARY_CLASSES[item.classID or -1]
end

-- -------------------------------------------------------------------- ready to turn in

-- A quest's entry in the quest log, or nil.
local function LogEntry(ctx, questID)
	for _, q in ipairs(ctx.questLog and ctx.questLog.quests or {}) do
		if q.questID == questID then
			return q
		end
	end
	return nil
end

-- The NPC IDs from a QuestieDB startedBy / finishedBy field.
local function NpcList(givers)
	return type(givers) == "table" and type(givers[1]) == "table" and givers[1] or {}
end

-- A delivery quest not yet taken, that this item finishes on the spot: the item is its only
-- objective (no kills, objects or anything else), the item does not stack (so one is enough),
-- the same NPC gives and takes the quest, and nothing the character can't be sure of stands in
-- the way (level, prerequisites, a skill or reputation). Library books are the model case.
function Engine.DeliverNow(questID, item, ctx)
	local q = ctx.Quest(questID)
	if not q or item.maxStack ~= 1 then
		return false
	end
	if not (ctx.character and ctx.character.level) or Unmet(q, ctx) then
		return false
	end
	local objectives = q.objectives
	if type(objectives) ~= "table" then
		return false
	end
	for kind, list in pairs(objectives) do
		if kind ~= 3 and type(list) == "table" and next(list) ~= nil then
			return false
		end
	end
	local items = objectives[3]
	if type(items) ~= "table" then
		return false
	end
	local count = 0
	for _, entry in pairs(items) do
		count = count + 1
		local id = type(entry) == "table" and entry[1] or entry
		if id ~= item.itemID then
			return false
		end
	end
	if count ~= 1 then
		return false
	end
	local takers = {}
	for _, npc in ipairs(NpcList(q.finishedBy)) do
		takers[npc] = true
	end
	for _, npc in ipairs(NpcList(q.startedBy)) do
		if takers[npc] then
			return true
		end
	end
	return false
end

local DELIVERED_ROLES = { objective = true, required = true, provided = true }

-- The turn-in NPC when the item can be handed in right now, else nil. Two cases only, so the
-- bag mark never sends anyone on a wasted trip: a quest in the log the game calls complete, or
-- a delivery quest the item finishes on the spot (see DeliverNow).
function Engine.ReadyTurnin(result, item, ctx)
	if not ctx.Turnin then
		return nil
	end
	for _, q in ipairs(result.quests) do
		local ready = false
		if DELIVERED_ROLES[q.role] then
			if q.state == "ACTIVE" then
				-- The game says complete and every objective says done: either alone has been
				-- seen to disagree with the turn-in window.
				local entry = LogEntry(ctx, q.questID)
				ready = entry ~= nil and entry.isComplete == true
				for _, o in ipairs(ready and type(entry.objectives) == "table" and entry.objectives or {}) do
					if type(o) == "table" and o.finished ~= true then
						ready = false
					end
				end
			elseif q.role == "objective" and (q.state == "OPEN" or q.state == "OUTLEVELED") then
				ready = Engine.DeliverNow(q.questID, item, ctx)
			end
		end
		if ready then
			local t = ctx.Turnin(q.questID)
			if t then
				t.questID = q.questID
				t.questName = q.name
				return t
			end
		end
	end
	return nil
end

-- Who to bring the item to: the turn-in NPC of the first linked quest in the log, still ahead,
-- or repeatable, in that order of preference. Returns Turnin(questID) plus questID and
-- questName, or nil.
function Engine.TurninFor(result, ctx)
	if not ctx.Turnin then
		return nil
	end
	-- The order QuestRules speaks in, so the turn-in line belongs to the quest the sentence names.
	for _, wanted in ipairs({ "ACTIVE", "SEASONAL", "REPEATABLE", "OPEN", "OUTLEVELED" }) do
		for _, q in ipairs(result.quests) do
			if q.state == wanted then
				local t = ctx.Turnin(q.questID)
				if t then
					t.questID = q.questID
					t.questName = q.name
					return t
				end
			end
		end
	end
	return nil
end

-- Lower is more sure. For sorting.
function Engine.ConfidenceRank(confidence)
	return CONFIDENCE_RANK[confidence or "Unknown"] or 5
end
