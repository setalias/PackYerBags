-- PackYerBags settings pages. The same page builders fill PackYerBags' own settings window
-- (Options.lua) and, when PackYerBags is bundled, the Pack Yer Bags group in BagsNasty's window.
-- Each page def carries db(), so its widgets always save into PackYerBags' own settings.

local _, ns = ...
local PYB = ns.PYB
local Kit = LibStub("ForeverKit-1")

-- PackYerBags' saved settings, for page widgets.
local function DB()
	return PYB.db
end

-- Swap window: when it opens, how it looks, and the game's own loot window.
local function BuildSwap(page)
	page:Section("When it opens")
	page:Toggle("makeRoom", "Also for quest rewards, mail and purchases", "Frees one slot, then you try again.")
	page:Section("Window")
	page:Slider("Window size", nil, 50, 150, 5,
		function()
			return math.floor(PYB.Scale() * 100 + 0.5)
		end,
		function(v)
			PYB.SetScale(v / 100)
		end,
		function(v)
			return v .. "%"
		end)
	page:Slider("Items offered", "How many items from your bags the window shows.", 1, PYB.CHOICES_MAX, 1,
		function()
			return PYB.ChoiceCount()
		end,
		function(v)
			PYB.db.choices = v
		end,
		tostring)
	page:Buttons({ { "Preview swap", 120, function()
		PYB.Preview()
	end } })
	page:Text(("Delete & Loot key: Key Bindings > AddOns > %s."):format(PYB.standalone and "PackYerBags" or "BagsNasty"))
	page:Section("The game's loot window")
	page:Toggle("lootMove", "Drag the game's loot window", "By its title. It opens where you left it.")
end

-- True when any gear quality may be offered.
local function AnyGear()
	local db = PYB.db
	return db.gear0 ~= false or db.gear1 ~= false or db.gear2 == true or db.gear3 == true
end

-- True when Pawn upgrades are marked and Pawn is there to ask.
local function PawnOn()
	return PYB.db.upgrades ~= false and PYB.PawnReady()
end

-- True when junk and Sell and Trash items may be offered (the blue ones depend on it).
local function JunkOn()
	return PYB.db.dump ~= false
end

-- The choices for a Pawn scale menu: { { value, label } }, empty without Pawn. optional: the
-- first choice is "None" rather than "all visible scales".
local function ScaleList(optional)
	return function()
		local out = {}
		local scales = PYB.PawnScales()
		if #scales == 0 then
			return out
		end
		out[1] = { "", optional and "None" or "Pawn's visible scales" }
		for _, sc in ipairs(scales) do
			out[#out + 1] = { sc.name, sc.label }
		end
		return out
	end
end

-- A Pawn scale menu saved as PYB.db[key] (nil for the first, empty choice).
local function ScaleMenu(page, label, note, key, optional)
	page:Dropdown(label, note, ScaleList(optional), function()
		return PYB.db[key] or ""
	end, function(v)
		PYB.db[key] = v ~= "" and v or nil
	end, "Needs Pawn", PawnOn)
end

-- What can be offered: gear by quality and the other kinds of items.
local function BuildOffer(page)
	page:Section("Gear")
	page:ToggleRow("Quality", "Never epic or better, upgrades, equipment sets or looks you haven't collected.", {
		{ "gear0", "|cff9d9d9dGrey|r" },
		{ "gear1", "|cffffffffWhite|r" },
		{ "gear2", "|cff1eff00Green|r" },
		{ "gear3", "|cff0070ddBlue|r" },
	})
	page:Toggle("gearDungeon", "Only in dungeons and raids", "Out in the world, gear is left alone.", nil, AnyGear)
	page:Toggle("upgrades", "Keep Pawn upgrades", "Upgrades in your bags stay. One on the corpse always gets a pick.")
	ScaleMenu(page, "Pawn scale 1", nil, "pawn1", false)
	ScaleMenu(page, "Pawn scale 2", "Optional, for your other spec.", "pawn2", true)
	page:Section("Other items")
	page:Toggle("tradeGoods", "Trade goods and cooking",
		"White cloth, herbs, ore, leather, meat, fish. Never ones that still give skill points.")
	page:Toggle("consumables", "Consumables", "White food, drink, potions and scrolls.")
	if PYB.HasBagsNasty() then
		page:Toggle("dump", "Junk, Sell and Trash", "Grey junk and items BagsNasty says to Sell or Trash.")
		page:Toggle("dumpRare", "Blue Sell and Trash items", "Off: blue items other than gear stay.", nil, JunkOn)
	else
		page:Toggle("dump", "Junk and quest leftovers", "Grey junk, and quest items you are done with (needs QuestieDB).")
		page:Toggle("dumpRare", "Blue quest leftovers", "Off: blue items other than gear stay.", nil, JunkOn)
	end
	page:Toggle("dumpFaire", "Darkmoon Faire turn-ins",
		"Off: paws, tails, plumes and crafted ticket goods stay. Tickets, decks and cards always stay.")
	-- "Always keep" opens BagsNasty's Always keep page (when it is in the same window).
	local never = "Never offered: quest items you still need, keys, bags, recipes, gems, pets, mounts, and anything "
	page:Text(never .. (PYB.HasBagsNasty() and ("you've set to \"" .. page:PageLink("keep", "Always keep") .. "\".")
		or "on your never offer list."))
end

-- Never offer: the items the player took out of the window by right-click.
local function BuildNever(page)
	if PYB.HasBagsNasty() then
		page:Text("With BagsNasty, right-click in the swap window adds to \"" .. page:PageLink("keep", "Always keep")
			.. "\" instead. Items already here stay protected.")
	end
	PYB.neverRows = page:ItemList({ -- for tests
		map = PYB.Never,
		name = function(id, name)
			return Kit.ItemName(id, type(name) == "string" and name or nil)
		end,
		summary = function(n)
			return n == 0 and "None yet. Right-click an item in the swap window to add it."
				or ("%d %s never offered."):format(n, n == 1 and "item" or "items")
		end,
		changed = function() end,
	})
end

-- One line per thing PackYerBags works with, and whether it is there.
function PYB.StatusLines()
	local auctionator = type(Auctionator) == "table" and type(Auctionator.API) == "table"
	local lines = {
		auctionator and "Auctionator: found, auction prices count" or "Auctionator: not installed, vendor prices only",
		PYB.PawnReady() and "Pawn: found, upgrades are kept" or "Pawn: not installed",
		_G.BagsNastyAPI and "BagsNasty: found, its Sell and Trash items can be offered" or "BagsNasty: not installed",
	}
	-- Without BagsNasty, PackYerBags' copy of its engine reads QuestieDB itself.
	if not _G.BagsNastyAPI then
		lines[#lines + 1] = type(_G.LibQuestieDB) == "table" and "QuestieDB: found, finished quest items can be offered"
			or "QuestieDB: not installed, quest items are kept"
	end
	lines[#lines + 1] = ("Version %s"):format(Kit.Version(PYB.ADDON))
	return lines
end

-- General (own window only): the minimap button, the log, status and commands.
local function BuildGeneral(page)
	page:Buttons({
		{ "Preview swap", 130, function()
			PYB.Preview()
		end },
		{ "Log", 80, function()
			PYB.ShowLog()
		end },
	})
	page:Section("Minimap")
	page:Check("Minimap button", "Left-click: settings. Right-click: preview. Drag to move.",
		function()
			return not PYB.db.minimapHide
		end,
		function(v)
			PYB.db.minimapHide = not v
			PYB.UpdateMinimap()
		end)
	page:Check("Swap the minimap button's clicks", "Left-click: preview. Right-click: settings.",
		function()
			return PYB.db.minimapSwap == true
		end,
		function(v)
			PYB.db.minimapSwap = v and true or false
		end)
	page:Section("Status")
	local status = page:Text("", 12, Kit.COLORS.text)
	status.refresh = function()
		status.fs:SetText(table.concat(PYB.StatusLines(), "\n"))
	end
	page:Section("Commands")
	page:Table({
		{ "/pyb", "This window" },
		{ "/pyb on|off", "Offer swaps or not" },
		{ "/pyb preview", "Show the swap window with what's in your bags" },
		{ "/pyb log", "Swaps and errors" },
		{ "/pyb minimap", "Show or hide the minimap button" },
		{ "/pyb help", "All commands in chat" },
	})
end

-- The pages BagsNasty's window shows too, in order.
PYB.PAGES = {
	{ key = "swap", label = "Swap window", subtitle = "Bags full? Swap your cheapest junk for the loot.",
		build = BuildSwap, db = DB },
	{ key = "offer", label = "What can be offered", subtitle = "Nothing is deleted until you press Delete & Loot.",
		build = BuildOffer, db = DB },
	{ key = "never", label = "Never offer", subtitle = "Items the swap window never shows.",
		build = BuildNever, db = DB },
}

-- The nav heading over PackYerBags' pages, with the power button that turns all of it on or off.
PYB.GROUP = { group = "PackYerBags", power = {
	get = function()
		return PYB.Enabled()
	end,
	set = function(on)
		PYB.SetEnabled(on)
	end,
} }

-- PackYerBags' own window: the heading, the shared pages, then General.
PYB.OWN_PAGES = { PYB.GROUP }
for _, def in ipairs(PYB.PAGES) do
	PYB.OWN_PAGES[#PYB.OWN_PAGES + 1] = def
end
PYB.OWN_PAGES[#PYB.OWN_PAGES + 1] = { key = "general", label = "Minimap, log & commands",
	subtitle = "The minimap button, the log and what PackYerBags works with.", build = BuildGeneral, db = DB }
