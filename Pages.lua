-- PackYerBags settings pages. The same page builders fill PackYerBags' own settings window
-- (Options.lua) and, when PackYerBags is bundled, the Pack Yer Bags group in BagsNasty's window.
-- Each page def carries db(), so its widgets always save into PackYerBags' own settings.

local _, ns = ...
local PYB = ns.PYB
local L = PYB.L
local Kit = LibStub("ForeverKit-1")

-- PackYerBags' saved settings, for page widgets.
local function DB()
	return PYB.db
end

-- Swap window: when it opens, how it looks, and the game's own loot window.
local function BuildSwap(page)
	page:Buttons({ { L["Preview swap"], 120, function()
		PYB.Preview()
	end } })
	page:Section(L["When it opens"])
	page:Toggle("makeRoom", L["Also for quest rewards, mail, trades, rolls and purchases"],
		L["Frees a slot, then you try again."])
	page:Slider(L["Open early"], L["When you open a corpse with this few free slots left. Not with autoloot."], 0, 5, 1,
		function()
			return tonumber(PYB.db.openAt) or 0
		end,
		function(v)
			PYB.db.openAt = v
		end,
		function(v)
			return v == 0 and L["Off"] or (v == 1 and L["1 slot"] or L["%d slots"]:format(v))
		end)
	page:Toggle("lootBest", L["Take the best loot first"],
		L["When not all of it fits: quest items, then the most valuable. Not with autoloot."])
	page:Toggle("questSpace", L["Bag space at quest givers"], L["A note under the quest window when a reward won't fit."])
	page:Toggle("sell", L["Sell at a vendor"], L["With a vendor open, Sell takes the place of Delete."])
	page:Dropdown(L["Ask twice"], L["Delete needs a second click for these."], function()
		return {
			{ 5, L["Never"] },
			{ 2, "|cff1eff00" .. L["Green and better"] .. "|r" },
			{ 1, L["White and better"] },
			{ 0, L["Everything"] },
		}
	end, function()
		return tonumber(PYB.db.confirmQuality) or 5
	end, function(v)
		PYB.db.confirmQuality = v
	end)
	page:Section(L["Window"])
	page:Slider(L["Window size"], nil, 50, 150, 5,
		function()
			return math.floor(PYB.Scale() * 100 + 0.5)
		end,
		function(v)
			PYB.SetScale(v / 100)
		end,
		function(v)
			return v .. "%"
		end)
	page:Slider(L["Window width"], L["Wider shows more of each name. Or drag the window's corner sideways."],
		PYB.WIDTH_MIN, PYB.WIDTH_MAX, 20,
		function()
			return PYB.Width()
		end,
		function(v)
			PYB.SetWidth(v)
		end,
		tostring)
	page:Slider(L["Items offered"], L["How many items from your bags the window shows. Or drag its corner up or down."],
		1, PYB.CHOICES_MAX, 1,
		function()
			return PYB.ChoiceCount()
		end,
		function(v)
			PYB.db.choices = v
			PYB.Recount()
		end,
		tostring)
	page:Text(L["Delete & Loot key: Key Bindings > AddOns > %s."]:format(PYB.standalone and "PackYerBags" or "BagsNasty"))
	page:Section(L["The game's loot window"])
	page:Toggle("lootMove", L["Drag the game's loot window"], L["By its title. It opens where you left it."])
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
		out[1] = { "", optional and L["None"] or L["Pawn's visible scales"] }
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
	end, L["Needs Pawn"], PawnOn)
end

-- The strip pinned to the top of "What can be offered": what your bags would give up now, the first to go
-- at the left. It asks the same rules as the swap window, so every switch on the page shows here at once.
local strip = { slots = {} }
PYB.strip = strip -- for tests
local STRIP_H, STRIP_SLOTS, STRIP_SLOT = 78, 10, 36

-- Draws the strip from what it last read: as many slots as fit, and the line over or instead of them.
local function DrawStrip()
	local list = strip.list
	local fit = math.floor(((tonumber((strip.frame:GetWidth())) or 0) - 20 + 4) / (STRIP_SLOT + 4))
	for i, s in ipairs(strip.slots) do
		local c = list and i <= fit and list[i] or nil
		s.itemID = c and c.itemID or nil
		s:SetShown(c ~= nil)
		if c then
			s.icon:SetTexture(c.icon or Kit.ItemIcon(c.itemID))
			s.count:SetText((c.count or 1) > 1 and c.count or "")
		end
	end
	strip.title:SetText(list and #list > 0 and L["Your bags now, first to go at the left"] or L["Your bags now"])
	if not list then
		strip.none:SetText(L["Shows after the fight."]) -- opened in combat: nothing was read yet
	else
		strip.none:SetText(#list == 0 and (strip.held or L["Nothing in your bags can be offered."]) or "")
	end
end

-- Fills the strip. Bags are not read in combat: it keeps what it shows until the page refreshes after.
local function PaintStrip()
	if not strip.frame then
		return
	end
	if not Kit.InCombat() then
		strip.list = PYB.Candidates({ family = 0, value = 0 })
		strip.held = #strip.list == 0 and PYB.HeldBack() or nil
	end
	DrawStrip()
end

-- The fight is over: a strip that is showing reads the bags it could not read before.
PYB.On("PLAYER_REGEN_ENABLED", function()
	if strip.frame and strip.frame:IsVisible() then
		PaintStrip()
	end
end)

-- Builds the strip.
local function BuildStrip(frame)
	local C = Kit.COLORS
	Kit.Tex(frame, C.row):SetAllPoints()
	strip.frame, strip.slots, strip.list = frame, {}, nil
	strip.title = Kit.Text(frame, 11, C.dim)
	strip.title:SetPoint("TOPLEFT", 10, -8)
	strip.none = Kit.Text(frame, 12, C.text)
	strip.none:SetPoint("TOPLEFT", 10, -38)
	for i = 1, STRIP_SLOTS do
		local s = CreateFrame("Button", nil, frame)
		s:SetSize(STRIP_SLOT, STRIP_SLOT)
		s:SetPoint("TOPLEFT", 10 + (i - 1) * (STRIP_SLOT + 4), -30)
		s.icon = s:CreateTexture(nil, "ARTWORK")
		s.icon:SetPoint("TOPLEFT", 3, -3) -- inside the outline, which would hide behind it
		s.icon:SetPoint("BOTTOMRIGHT", -3, 3)
		s.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		s.count = Kit.Text(s, 11, C.text)
		s.count:SetPoint("BOTTOMRIGHT", -3, 3)
		Kit.Outline(s, C.border)
		s:SetScript("OnEnter", function()
			if s.itemID then
				GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
				GameTooltip:SetItemByID(s.itemID)
				GameTooltip:Show()
			end
		end)
		s:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		strip.slots[i] = s
	end
	frame:SetScript("OnSizeChanged", DrawStrip) -- a new width shows more or fewer slots; the bags are not read again
end

-- What can be offered: gear by quality and the other kinds of items.
local function BuildOffer(page)
	page:Add({ refresh = PaintStrip, place = function(y)
		return y
	end })
	page:Section(L["Gear"])
	page:ToggleRow(L["Quality"], L["Never epic or better, upgrades, equipment sets or looks you haven't collected."], {
		{ "gear0", "|cff9d9d9d" .. L["Grey"] .. "|r" },
		{ "gear1", "|cffffffff" .. L["White"] .. "|r" },
		{ "gear2", "|cff1eff00" .. L["Green"] .. "|r" },
		{ "gear3", "|cff0070dd" .. L["Blue"] .. "|r" },
	})
	page:Toggle("gearDungeon", L["Only in dungeons and raids"], L["Out in the world, gear is left alone."], nil, AnyGear)
	page:Toggle("upgrades", L["Keep Pawn upgrades"],
		L["Upgrades in your bags stay. One on the corpse always gets a pick."])
	ScaleMenu(page, L["Pawn scale 1"], nil, "pawn1", false)
	ScaleMenu(page, L["Pawn scale 2"], L["Optional, for your other spec."], "pawn2", true)
	page:Section(L["Other items"])
	page:Toggle("tradeGoods", L["Trade goods and cooking"],
		L["White cloth, herbs, ore, leather, meat, fish. Never ones that still give skill points."])
	page:Toggle("consumables", L["Consumables"], L["White food, drink, potions and scrolls."])
	if PYB.HasBagsNasty() then
		page:Toggle("dump", L["Junk, Sell and Trash"], L["Grey junk and items BagsNasty says to Sell or Trash."])
		page:Toggle("dumpRare", L["Blue Sell and Trash items"], L["Off: blue items other than gear stay."], nil, JunkOn)
	else
		page:Toggle("dump", L["Junk and quest leftovers"],
			L["Grey junk, and quest items you are done with (needs QuestieDB)."])
		page:Toggle("dumpRare", L["Blue quest leftovers"], L["Off: blue items other than gear stay."], nil, JunkOn)
	end
	page:Toggle("dumpFaire", L["Darkmoon Faire turn-ins"],
		L["Off: paws, tails, plumes and crafted ticket goods stay. Tickets, decks and cards always stay."])
	-- "Always keep" opens BagsNasty's Always keep page (when it is in the same window).
	page:Text(PYB.HasBagsNasty()
		and L["Never offered: quest items you still need, keys, bags, recipes, gems, pets, mounts, and anything you've set to \"%s\"."]:format(page:PageLink("keep", L["Always keep"])) -- luacheck: no max line length
		or L["Never offered: quest items you still need, keys, bags, recipes, gems, pets, mounts, and anything on your never offer list."]) -- luacheck: no max line length
end

-- Never offer: the items the player took out of the window by right-click, and the ones they
-- keep only so many of.
local function BuildNever(page)
	if PYB.HasBagsNasty() then
		page:Text(L["With BagsNasty, right-click in the swap window adds to \"%s\" instead. Items already here stay protected."] -- luacheck: no max line length
			:format(page:PageLink("keep", L["Always keep"])))
	end
	PYB.neverRows = page:ItemList({ -- for tests
		map = PYB.Never,
		name = function(id, name)
			return Kit.ItemName(id, type(name) == "string" and name or nil)
		end,
		summary = function(n)
			return n == 0 and L["None yet. Right-click an item in the swap window to add it."]
				or (n == 1 and L["%d item never offered."] or L["%d items never offered."]):format(n)
		end,
		changed = function() end,
	})
	page:Section(L["Keep at most"])
	page:Text(L["Right-click an item in the swap window to keep only a few. What is beyond that may be offered."])
	PYB.limitRows = page:ItemList({ -- for tests
		map = PYB.Limits,
		name = function(id, entry)
			return Kit.ItemName(id, type(entry) == "table" and type(entry.name) == "string" and entry.name or nil)
		end,
		note = function(entry)
			return type(entry) == "table" and L["keep %d"]:format(tonumber(entry.n) or 0) or ""
		end,
		summary = function(n)
			return n == 0 and L["No limits yet."]
				or (n == 1 and L["%d item with a limit."] or L["%d items with a limit."]):format(n)
		end,
		changed = function()
			PYB.Changed()
		end,
	})
end

-- One line per thing PackYerBags works with, and whether it is there.
function PYB.StatusLines()
	local sources = Kit.AuctionSources()
	local lines = {
		#sources > 0 and L["Auction prices from %s"]:format(table.concat(sources, ", "))
			or L["No auction addon: vendor prices only"],
		PYB.PawnReady() and L["Pawn: found, upgrades are kept"] or L["Pawn: not installed"],
		_G.BagsNastyAPI and L["BagsNasty: found, its Sell and Trash items can be offered"] or L["BagsNasty: not installed"],
	}
	-- Without BagsNasty, PackYerBags' copy of its engine reads QuestieDB itself.
	if not _G.BagsNastyAPI then
		lines[#lines + 1] = type(_G.LibQuestieDB) == "table" and L["QuestieDB: found, finished quest items can be offered"]
			or L["QuestieDB: not installed, quest items are kept"]
	end
	lines[#lines + 1] = (L["Version %s"]):format(Kit.Version(PYB.ADDON))
	return lines
end

-- General (own window only): the minimap button, the log, status and commands.
local function BuildGeneral(page)
	page:Buttons({
		{ L["Preview swap"], 130, function()
			PYB.Preview()
		end },
		{ L["Log"], 80, function()
			PYB.ShowLog()
		end },
	})
	if PYB.OwnButton() then -- not built into BagsNasty, nor beside one that has the only button
		page:Section(L["Minimap"])
		page:Check(L["Minimap button"], L["Left-click: settings. Right-click: preview. Drag to move."],
			function()
				return not PYB.db.minimapHide
			end,
			function(v)
				PYB.db.minimapHide = not v
				PYB.UpdateMinimap()
			end)
		page:Check(L["Swap the minimap button's clicks"], L["Left-click: preview. Right-click: settings."],
			function()
				return PYB.db.minimapSwap == true
			end,
			function(v)
				PYB.db.minimapSwap = v and true or false
			end)
	end
	page:Section(L["Status"])
	local status = page:Text("", 12, Kit.COLORS.text)
	status.refresh = function()
		status.fs:SetText(table.concat(PYB.StatusLines(), "\n"))
	end
	page:Section(L["Commands"])
	page:Table({
		{ "/pyb", L["This window"] },
		{ "/pyb on|off", L["Offer swaps or not"] },
		{ "/pyb preview", L["Show the swap window with what's in your bags"] },
		{ "/pyb log", L["Swaps and errors"] },
		PYB.OwnButton() and { "/pyb minimap", L["Show or hide the minimap button"] } or false,
		{ "/pyb help", L["All commands in chat"] },
	})
end

-- The pages BagsNasty's window shows too, in order.
PYB.PAGES = {
	{ key = "swap", icon = PYB.MEDIA .. "page-swap",
		label = L["Swap window"], subtitle = L["Bags full? Swap your cheapest junk for the loot."],
		build = BuildSwap, db = DB },
	{ key = "offer", icon = PYB.MEDIA .. "page-offer",
		label = L["What can be offered"], subtitle = L["Nothing is deleted until you press Delete & Loot."],
		build = BuildOffer, db = DB, pinned = { height = STRIP_H, build = BuildStrip } },
	{ key = "never", icon = PYB.MEDIA .. "page-never",
		label = L["Never offer"], subtitle = L["Items the swap window never shows, or keeps a few of."],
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
PYB.OWN_PAGES[#PYB.OWN_PAGES + 1] = { key = "general", icon = PYB.MEDIA .. "page-commands",
	label = PYB.OwnButton() and L["Minimap, log & commands"] or L["Commands"],
	subtitle = PYB.OwnButton() and L["The minimap button, the log and what PackYerBags works with."] or nil,
	build = BuildGeneral, db = DB }

-- "Reset page": every page saves in PackYerBags' own settings, so each brings their defaults
-- (BagsNasty's window shows these pages too). After a reset or its undo the minimap button follows.
for _, def in ipairs(PYB.OWN_PAGES) do
	if def.build then
		def.defaults = PYB.DEFAULTS
		def.onReset = function()
			PYB.UpdateMinimap()
		end
	end
end
