-- PackYerBags test suite. Run from the repository root:  lua5.1 tests/run.lua
-- Exits non-zero when any test fails.

package.path = "./tests/?.lua;" .. package.path
local Mock = require("mock")
Mock.root = "./"

local passed, failed = 0, 0

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL " .. name .. "\n     " .. tostring(err))
	end
end

local function eq(actual, expected, what)
	if actual ~= expected then
		error(("%s: expected %s, got %s"):format(what or "value", tostring(expected), tostring(actual)), 2)
	end
end

local function ok(value, what)
	if not value then
		error((what or "expected a true value"), 2)
	end
end

local function has(text, part, what)
	if type(text) ~= "string" or not text:find(part, 1, true) then
		error(("%s: %q not found in:\n%s"):format(what or "text", part, tostring(text)), 2)
	end
end

local function hasnt(text, part, what)
	if type(text) == "string" and text:find(part, 1, true) then
		error(("%s: %q should not appear"):format(what or "text", part), 2)
	end
end

local function chatHas(part)
	for _, line in ipairs(Mock.chat) do
		if line:find(part, 1, true) then
			return true
		end
	end
	return false
end

-- True when a line of the PackYerBags log (/pyb log) contains part.
local function logHas(ns, part)
	for _, line in ipairs(ns.PYB.db.log or {}) do
		if line:find(part, 1, true) then
			return true
		end
	end
	return false
end


-- The shared kit, as loaded (the newest copy).
local function Kit()
	return LibStub("ForeverKit-1")
end

local function AuctionatorWith(prices)
	local function Price(_, id)
		return prices[id] and prices[id][1]
	end
	local function Age(_, id)
		return prices[id] and prices[id][2]
	end
	return { API = { v1 = { GetAuctionPriceByItemID = Price, GetAuctionAgeByItemID = Age } } }
end

-- ---------------------------------------------------------------- loading

test("every file in the TOC exists and loads", function()
	for _, file in ipairs(Mock.TocFiles()) do
		local f = io.open((file:gsub("\\", "/")), "r")
		ok(f, "missing file " .. file)
		f:close()
	end
	local ns = Mock.Boot()
	ok(ns.PYB and ns.PYB.Eligible and ns.PYB.Offer and ns.PYB.PAGES and ns.PYB.SetupOptions, "modules loaded")
	ok(Kit().NewSettings and Kit().SlotItem and Kit().NewTextWindow and Kit().NewMinimapButton, "kit loaded")
end)

test("TOC: Forever's interface, its own saved variables, CurseForge id, compartment added at start", function()
	local toc = io.open("PackYerBags.toc"):read("*a")
	has(toc, "## Interface: 16001")
	has(toc, "## SavedVariables: PackYerBagsDB")
	has(toc, "## X-Curse-Project-ID: 1856462")
	hasnt(toc, "AddonCompartmentFunc", "registered at start, so BagsNasty can host it instead")
end)

test("nothing starts before login; at login it publishes itself and /pyb", function()
	local ns = Mock.Boot()
	eq(_G.PackYerBags, nil, "not before login")
	Mock.Fire("PLAYER_LOGIN")
	ok(_G.PackYerBags == ns.PYB, "the running copy is the global PackYerBags")
	eq(SLASH_PACKYERBAGS1, "/pyb")
	ok(type(SlashCmdList.PACKYERBAGS) == "function", "slash handler")
	ok(PackYerBagsDB == ns.PYB.db, "saved in PackYerBagsDB")
	eq(ns.PYB.db.enabled, true, "on by default")
end)

test("the kit: an older or equal copy loaded later changes nothing, a newer one takes over", function()
	Mock.Boot()
	local kit = Kit()
	local minor = kit.MINOR
	local chunk = assert(loadfile("Libs/ForeverKit/Kit.lua"))
	local other = {}
	chunk("BagsNasty", other)
	eq(other.ForeverKitLoading, nil, "same version: skipped")
	eq(kit.MEDIA, "Interface\\AddOns\\PackYerBags\\Libs\\ForeverKit\\media\\", "media from the first copy")
	local src = io.open("Libs/ForeverKit/Kit.lua"):read("*a")
	local newer = assert(loadstring((src:gsub('MAJOR, MINOR = "ForeverKit%-1", %d+', 'MAJOR, MINOR = "ForeverKit-1", ' .. (minor + 1)))))
	newer("BagsNasty", other)
	ok(other.ForeverKitLoading == kit, "newer: same table, upgraded")
	eq(kit.MINOR, minor + 1)
	eq(kit.MEDIA, "Interface\\AddOns\\BagsNasty\\Libs\\ForeverKit\\media\\", "media from the newer copy")
end)

test("the kit's block list: a listed player gets no events and no /pyb, everyone else starts", function()
	local ns = Mock.Boot()
	local kit = Kit()
	eq(#kit.BLOCKED, 0, "the list ships empty")
	eq(kit.IsBlocked(), false, "nobody listed")
	kit.blocked = nil
	kit.BLOCKED = { "Someone-Else", "thrallson - test realm" }
	Mock.Fire("PLAYER_LOGIN")
	eq(kit.IsBlocked(), true, "Name-Realm matches whatever the case and spaces")
	eq(_G.PackYerBags, nil, "never started")
	eq(SlashCmdList.PACKYERBAGS, nil, "no /pyb")
	eq(ns.PYB.db, nil, "no saved settings touched")
	Mock.Boot()
	kit = Kit()
	kit.BLOCKED = { "Thrallson-Otherrealm", "Thrall-Testrealm" }
	Mock.Fire("PLAYER_LOGIN")
	eq(kit.IsBlocked(), false, "same name on another realm, or another name, is not blocked")
	ok(_G.PackYerBags, "started")
end)

-- ---------------------------------------------------------------- settings from BagsNasty

test("first start: PackYerBags settings and the never-offer list come over from BagsNasty 2.0", function()
	local state = Mock.DefaultState()
	state.bagsNastyDB = { version = 1, pack = true, packGear2 = true, packTradeGoods = false, packScale = 1.2,
		packNever = { [802] = "Shiny Fish Scales" }, packPawn1 = "Robot", lootPoint = { "TOP", "TOP", 1, 2 },
		chars = { ["Me-Realm"] = { skillMats = { [197] = { [840] = true } } } }, tooltips = true }
	local ns = Mock.Login(state)
	local db = ns.PYB.db
	eq(db.gear2, true, "green gear")
	eq(db.tradeGoods, false, "trade goods off")
	eq(db.scale, 1.2)
	eq(db.never[802], "Shiny Fish Scales", "never-offer list")
	eq(db.pawn1, "Robot")
	eq(db.lootPoint[1], "TOP")
	eq(db.chars["Me-Realm"].skillMats[197][840], true, "skill-up materials per character")
	eq(db.tooltips, nil, "nothing of BagsNasty's own")
	eq(db.gear0, true, "defaults fill the rest")
	db.never[802] = nil
	ok(state.bagsNastyDB.packNever[802], "a copy: BagsNasty's own list is untouched")
end)

test("first start copies BagsNasty's bundled PackYerBags settings; later starts keep their own", function()
	local state = Mock.DefaultState()
	state.bagsNastyDB = { version = 1, pyb = { version = 1, gear3 = true, never = { [5] = "Thing" } }, packGear3 = false }
	local ns = Mock.Login(state)
	eq(ns.PYB.db.gear3, true, "from BagsNastyDB.pyb, not the old flat setting")
	eq(ns.PYB.db.never[5], "Thing")
	state.savedDB = { version = 1, gear3 = false }
	ns = Mock.Login(state)
	eq(ns.PYB.db.gear3, false, "its own settings win once it has them")
end)

test("settings from an unknown format are set aside, not read", function()
	local state = Mock.DefaultState()
	state.savedDB = { version = 99, enabled = "garbage" }
	local ns = Mock.Login(state)
	eq(ns.PYB.db.version, 1)
	eq(ns.PYB.db.enabled, true, "reset")
	eq(ns.PYB.db.previous.version, 99, "old data kept")
end)

test("BagsNasty 2.0's built-in swap is switched off once, so only one window opens", function()
	local state = Mock.DefaultState()
	state.bagsNastyDB = { version = 1, pack = true }
	state.oldBagsNastyConfirm = function() end
	local ns = Mock.Login(state)
	eq(state.bagsNastyDB.pack, false, "old built-in one off")
	eq(ns.PYB.db.enabled, true, "this one on")
	ok(logHas(ns, "switched off"), "logged")
	state.bagsNastyDB = { version = 1, pack = true }
	state.bagsNastyAPI = {}
	Mock.Login(state)
	eq(state.bagsNastyDB.pack, true, "a BagsNasty with the API (bundled copy) is left alone")
end)

-- ---------------------------------------------------------------- bundled in BagsNasty

-- Loads PackYerBags' files the way BagsNasty's TOC does: inside BagsNasty's folder and namespace.
local function BootBundled(state)
	Mock.addon = "BagsNasty"
	local ok2, ns = pcall(Mock.Boot, state)
	Mock.addon = nil
	assert(ok2, ns)
	return ns
end

test("bundled: starts from BagsNasty's login, saves in BagsNastyDB.pyb, moves the flat settings in", function()
	local state = Mock.DefaultState()
	local host = { version = 1, packGear1 = false, packNever = { [7] = "Seven" } }
	_G.PackYerBagsMinimapButton = nil -- left by earlier tests
	local ns = BootBundled(state)
	Mock.Fire("PLAYER_LOGIN")
	eq(_G.PackYerBags, nil, "the bundled copy waits for BagsNasty")
	eq(ns.PYB.MEDIA, "Interface\\AddOns\\BagsNasty\\Libs\\PackYerBags\\media\\", "its textures in BagsNasty's folder")
	hasnt(ns.PYB.MEDIA, "AddOns\\PackYerBags\\", "not the standalone folder")
	ok(ns.PYB.StartBundled(host), "started")
	ok(host.pyb == ns.PYB.db, "saved inside BagsNasty's settings")
	eq(host.pyb.gear1, false)
	eq(host.pyb.never[7], "Seven")
	ok(_G.PackYerBags == ns.PYB, "published")
	eq(_G.PackYerBagsMinimapButton, nil, "no second minimap button")
	eq(#_G.AddonCompartmentFrame.entries, 0, "no compartment entry")
	local entry = Kit().SuiteEntry("PackYerBags")
	ok(entry and entry.host == "BagsNasty" and entry.pages == ns.PYB.OWN_PAGES,
		"its pages go to BagsNasty's menu, under their own heading")
	eq(ns.PYB.StartBundled(host), false, "starts once")
end)

test("bundled: stays asleep when the PackYerBags addon is installed too", function()
	local state = Mock.DefaultState()
	state.loadedAddons = { PackYerBags = true }
	local ns = BootBundled(state)
	eq(ns.PYB.StartBundled({ version = 1 }), false, "asleep")
	eq(_G.PackYerBags, nil)
	eq(ns.PYB.running, nil)
end)

-- ---------------------------------------------------------------- options

test("settings window: every page builds, Preview swap on the Swap page, Escape closes it", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 2589, 1, { name = "Linen Cloth", quality = 1, sellPrice = 13, classID = 7 })
	local ns = Mock.Login(state)
	SlashCmdList.PACKYERBAGS("")
	local S = ns.PYB.settings
	ok(S:IsShown(), "/pyb opens it")
	for _, def in ipairs(ns.PYB.OWN_PAGES) do
		if def.key then
			S:Open(def.key)
			ok(S.pages[def.key].scroll.shown, def.key .. " shown")
			ok(#S.pages[def.key].items > 0, def.key .. " has content")
		end
	end
	eq(ns.PYB.lastError, nil, "no page failed")
	local found = false
	for _, name in ipairs(UISpecialFrames) do
		found = found or name == "PackYerBagsSettings"
	end
	ok(found, "Escape closes it")
	eq(#S.frame.footerButtons, 0, "only Close in the footer")
	local preview
	for _, it in ipairs(S.pages.swap.items) do
		preview = preview or (rawget(it, "buttons") and it.buttons[1])
	end
	eq(preview and preview.label.text, "Preview swap", "Preview swap on the Swap page")
	eq(ns.PYB.db.settingsPage, "general", "remembers the page")
end)

test("settings: the gear quality row saves each quality", function()
	local ns = Mock.Login(Mock.DefaultState())
	ns.PYB.OpenSettings("offer")
	local row
	for _, it in ipairs(ns.PYB.settings.pages.offer.items) do
		row = row or rawget(it, "checks")
	end
	ok(row and #row == 4, "grey, white, green, blue")
	eq(row[1].check.get(), true, "grey on")
	eq(row[3].check.get(), false, "green off")
	row[3].check.scripts.OnClick(row[3].check)
	eq(ns.PYB.db.gear2, true, "green turned on")
end)

test("menu: every page has a picture", function()
	local ns = Mock.Login(Mock.DefaultState())
	ns.PYB.OpenSettings("swap")
	local seen = 0
	for _, it in ipairs(ns.PYB.settings.navItems or {}) do
		if it.def and it.def.key then
			seen = seen + 1
			ok(it.def.icon, it.def.key .. " has a picture")
		end
	end
	eq(seen, 4, "swap, offer, never, commands")
end)

test("settings: the offer page shows what your bags would give up now", function()
	local st = Mock.DefaultState()
	local ns = Mock.Login(st)
	local list = {}
	ns.PYB.Candidates = function()
		return list
	end
	ns.PYB.OpenSettings("offer")
	eq(ns.PYB.strip.none.text, "Nothing in your bags can be offered.", "an empty strip says so")
	eq(ns.PYB.strip.slots[1].shown, false)
	list = { { itemID = 11, icon = 1, count = 5 }, { itemID = 12, icon = 2, count = 1 } }
	ns.PYB.strip.frame.GetWidth = function()
		return 500
	end
	ns.PYB.settings:Refresh()
	eq(ns.PYB.strip.slots[1].itemID, 11, "the first to go comes first")
	eq(ns.PYB.strip.slots[1].count.text, 5)
	eq(ns.PYB.strip.slots[2].count.text, "", "no count on a single item")
	eq(ns.PYB.strip.slots[3].shown, false)
	eq(ns.PYB.strip.none.text, "")
	st.combat = true
	list = {}
	ns.PYB.settings:Refresh()
	eq(ns.PYB.strip.slots[1].itemID, 11, "bags are not read in combat")
	local reads = 0
	ns.PYB.Candidates = function()
		reads = reads + 1
		return list
	end
	ns.PYB.strip.frame.scripts.OnSizeChanged(ns.PYB.strip.frame)
	st.combat = false
	ns.PYB.strip.frame.scripts.OnSizeChanged(ns.PYB.strip.frame)
	eq(reads, 0, "a new width does not read the bags again")
end)

test("settings: the offer page opened in a fight says when its strip shows", function()
	local st = Mock.DefaultState()
	local ns = Mock.Login(st)
	ns.PYB.Candidates = function()
		return { { itemID = 11, icon = 1, count = 5 } }
	end
	st.combat = true
	ns.PYB.OpenSettings("offer")
	eq(ns.PYB.strip.none.text, "Shows after the fight.")
	eq(ns.PYB.strip.slots[1].shown, false)
	st.combat = false
	ns.PYB.strip.frame.IsVisible = function()
		return true
	end
	Mock.Fire("PLAYER_REGEN_ENABLED")
	eq(ns.PYB.strip.slots[1].itemID, 11, "filled when the fight ends")
	eq(ns.PYB.strip.none.text, "")
end)

test("/pyb on|off, minimap, log and help", function()
	local ns = Mock.Login(Mock.DefaultState())
	SlashCmdList.PACKYERBAGS("off")
	eq(ns.PYB.db.enabled, false)
	ok(chatHas("swaps are off"), "answers in chat")
	SlashCmdList.PACKYERBAGS("on")
	eq(ns.PYB.db.enabled, true)
	ok(_G.PackYerBagsMinimapButton.shown, "minimap button shown")
	SlashCmdList.PACKYERBAGS("minimap")
	eq(ns.PYB.db.minimapHide, true)
	ok(not _G.PackYerBagsMinimapButton.shown, "hidden")
	SlashCmdList.PACKYERBAGS("log")
	ok(_G.PackYerBagsTextWindow.shown, "log window")
	SlashCmdList.PACKYERBAGS("nonsense")
	ok(chatHas("/pyb preview"), "help")
end)

test("the minimap button and the compartment: left-click settings, right-click preview", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 2589, 1, { name = "Linen Cloth", quality = 1, sellPrice = 13, classID = 7 })
	local ns = Mock.Login(state)
	local b = _G.PackYerBagsMinimapButton
	b.scripts.OnClick(b, "LeftButton")
	ok(ns.PYB.settings:IsShown(), "settings")
	b.scripts.OnClick(b, "LeftButton")
	ok(not ns.PYB.settings:IsShown(), "again closes")
	local entries = _G.AddonCompartmentFrame.entries
	eq(#entries, 1, "one compartment entry")
	eq(entries[1].text, "PackYerBags")
	entries[1].func(nil, { buttonName = "RightButton" })
	ok(ns.PYB.IsShown(), "preview")
	ok(ns.PYB.state.preview, "it is a preview")
	ns.PYB.Click("RightButton")
	ok(not ns.PYB.IsShown(), "the same click again closes the preview")
	ns.PYB.db.minimapSwap = true
	ns.PYB.settings:Close()
	ns.PYB.Click("RightButton")
	ok(ns.PYB.settings:IsShown(), "swapped: right-click opens settings")
	ns.PYB.Click("RightButton")
	ok(not ns.PYB.settings:IsShown(), "and closes them again")
	ns.PYB.Click("LeftButton")
	ok(ns.PYB.IsShown() and ns.PYB.state.preview, "swapped: left-click previews")
	ns.PYB.db.minimapSwap = false
	ok(ns.PYB.addOnsButton, "Options > AddOns page")
end)

test("with BagsNasty hosting it: no second minimap button, compartment entry or window", function()
	local state = Mock.DefaultState()
	local opened = {}
	state.loadedAddons = { BagsNasty = true }
	state.bagsNastyAPI = { OpenSettings = function(key) opened[#opened + 1] = key end }
	_G.PackYerBagsMinimapButton = nil -- left by earlier tests
	local ns = Mock.Login(state)
	ok(ns.PYB.Hosted(), "hosted")
	eq(_G.PackYerBagsMinimapButton, nil, "no minimap button")
	eq(#_G.AddonCompartmentFrame.entries, 0, "no compartment entry")
	SlashCmdList.PACKYERBAGS("")
	eq(opened[1], "swap", "/pyb opens BagsNasty's window on the Swap page")
	eq(ns.PYB.settings, nil, "no window of its own")
	SlashCmdList.PACKYERBAGS("minimap")
	ok(chatHas("BagsNasty's minimap button"), "explains the one button")
end)

test("beside BagsNasty 2.8 (PackYerBags no longer built in): own window, BagsNasty's verdicts, old settings copied", function()
	local state = Mock.DefaultState()
	state.loadedAddons = { BagsNasty = true }
	-- BagsNasty 2.8's API: verdicts and Always keep, no settings window to host PackYerBags.
	state.bagsNastyAPI = {
		Verdict = function(id) return id == 5 and { action = "DISCARD" } or nil end,
		Judged = function() return true end,
		IsKept = function(id) return id == 6 end,
	}
	state.bagsNastyDB = { version = 1, pyb = { version = 1, enabled = true, gear2 = true, never = { [7] = "Thing" } } }
	_G.PackYerBagsMinimapButton = nil -- left by earlier tests
	local ns = Mock.Login(state)
	ok(not ns.PYB.Hosted(), "not hosted")
	ok(_G.PackYerBagsMinimapButton, "its own minimap button")
	eq(ns.PYB.db.gear2, true, "settings copied from BagsNastyDB.pyb")
	eq(ns.PYB.db.never[7], "Thing", "Never list copied")
	eq(ns.PYB.Verdict(5).action, "DISCARD", "BagsNasty judges")
	ok(ns.PYB.AlwaysKept(6), "BagsNasty's Always keep counts")
	ok(not (ns.PYB.Brain and ns.PYB.Brain.active), "its own engine stays off")
	eq(state.bagsNastyDB.pack, nil, "BagsNasty's settings untouched")
	SlashCmdList.PACKYERBAGS("")
	ok(ns.PYB.settings, "/pyb opens its own window")
end)

test("beside BagsNasty 2.9 (its menu lists PackYerBags): no minimap button or compartment entry of its own", function()
	local state = Mock.DefaultState()
	state.loadedAddons = { BagsNasty = true }
	state.bagsNastyAPI = { HostsMenus = true, Judged = function() return true end }
	_G.PackYerBagsMinimapButton = nil -- left by earlier tests
	local ns = Mock.Login(state)
	ok(ns.PYB.running and not ns.PYB.Hosted(), "the addon runs")
	ok(not ns.PYB.OwnButton())
	eq(_G.PackYerBagsMinimapButton, nil, "no minimap button")
	eq(#_G.AddonCompartmentFrame.entries, 0, "no compartment entry")
	ok(Kit().SuiteEntry("PackYerBags").host == "BagsNasty", "its pages go to BagsNasty's menu")
end)

test("the log keeps the last 500 lines, once per repeat, plain text", function()
	local ns = Mock.Login(Mock.DefaultState())
	for i = 1, 520 do
		ns.PYB.Log("line " .. i)
	end
	ns.PYB.Log("line 520")
	eq(#ns.PYB.db.log, 500, "capped")
	ok(ns.PYB.db.log[1]:find("line 21", 1, true), "oldest dropped first")
	ok(ns.PYB.db.log[500]:find("line 520", 1, true), "a repeat is kept once")
	ns.PYB.Log("|cffffffff|Hitem:1:0|h[Thing]|h|r for |cffffd100x|r")
	ok(ns.PYB.db.log[500]:find("[Thing] for x", 1, true), "plain text")
end)
-- ---------------------------------------------------------------- the swap window

local BILL = { name = "Curved Yellow Bill", quality = 0, sellPrice = 300, classID = 15 }
local SCALE = { name = "Shiny Fish Scales", quality = 0, sellPrice = 7, classID = 15 }
local CLAW = { name = "Chipped Claw", quality = 0, sellPrice = 20, classID = 15 }
local FUR = { name = "Torn Fur", quality = 0, sellPrice = 40, classID = 15 }
local HIDE = { name = "Ruined Hide", quality = 0, sellPrice = 90, classID = 15 }
local RUSTY = { name = "Rusty Sword", quality = 0, sellPrice = 50, classID = 2, equipLoc = "INVTYPE_WEAPON" }
local CLOAK = { name = "Plain Cloak", quality = 1, sellPrice = 10, classID = 4, equipLoc = "INVTYPE_CLOAK" }
local GEM = { name = "Tigerseye", quality = 0, sellPrice = 1, classID = 3 }
local PEACEBLOOM = { name = "Peacebloom", quality = 1, sellPrice = 5, classID = 7, family = 32 }
local LINEN7 = { name = "Linen Cloth", quality = 1, sellPrice = 13, classID = 7 }

-- Bags full, a loot window open with `loot` in slot 1, and the game saying inventory is full.
-- These tests count on three items offered (the default is 7).
local function FullBags(state, lootItemID, lootItem)
	state.items[lootItemID] = lootItem
	state.savedDB = state.savedDB or { version = 1 }
	if state.savedDB.choices == nil then
		state.savedDB.choices, state.savedDB.choices7 = 3, true
	end
	state.loot = { { itemID = lootItemID, count = 1 } }
	local ns = Mock.Login(state)
	Mock.Fire("LOOT_OPENED")
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	return ns
end

local function ChoiceIDs(ns)
	local ids = {}
	for _, c in ipairs(ns.PYB.state.choices) do
		ids[#ids + 1] = c.itemID
	end
	return table.concat(ids, ",")
end

test("PackYerBags offers the three cheapest junk items worth less than the loot, cheapest picked", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 801, 1, HIDE)
	Mock.Put(state, 0, 2, 802, 1, SCALE)
	Mock.Put(state, 0, 3, 803, 1, FUR)
	Mock.Put(state, 0, 4, 804, 1, CLAW)
	Mock.Put(state, 0, 5, 805, 9, SCALE) -- 9 x 7c = 63c: a stack counts whole
	local ns = FullBags(state, 900, BILL)
	ok(ns.PYB.IsShown(), "window open")
	eq(ChoiceIDs(ns), "802,804,803", "cheapest three")
	eq(ns.PYB.state.selected, 1, "cheapest preselected")
	eq(ns.PYB.state.loot.value, 300)
	local swap = _G.PackYerBagsFrame.swap
	eq(rawget(swap, "pick").itemID, 802, "the swap line shows the picked bag item")
	eq(rawget(swap, "loot").itemID, 900, "and the loot")
	has(rawget(swap["in"].value, "text"), "3", "loot value under its icon")
	ok(not rawget(swap.out.value, "text"):find("each"), "totals only under the icons")
	eq(rawget(swap.out.value, "justifyH"), "RIGHT", "left value runs leftward")
	eq(rawget(swap["in"].value, "justifyH"), "LEFT", "right value runs rightward")
	local short = rawget(_G.PackYerBagsFrame, "height")
	ns.PYB.db.choices = 5 -- Swap window page: Items offered
	ns.PYB.Refresh()
	eq(#ns.PYB.state.choices, 5, "five offered")
	eq(rawget(_G.PackYerBagsFrame, "height"), short + 2 * 32, "the window grows two rows")
	ns.PYB.db.choices = 3
	ns.PYB.Refresh()
	eq(rawget(_G.PackYerBagsFrame.note, "text"), "", "no text line when an item is picked")
end)

test("PackYerBags offers by category: grey and white gear and trade goods by default, never gems or always keep", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 811, 1, CLOAK)
	Mock.Put(state, 0, 2, 812, 1, GEM)
	Mock.Put(state, 0, 3, 813, 1, LINEN7)
	Mock.Put(state, 0, 4, 814, 1, CLAW)
	Mock.Put(state, 0, 5, 815, 1, RUSTY)
	state.bagsNastyAPI = { IsKept = function(id) return id == 814 end } -- marked always keep in BagsNasty
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "815,811,813", "grey sword first, then white cloak, linen")
	ns.PYB.db.gear1, ns.PYB.db.tradeGoods = false, false
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "815", "white gear and trade goods turned off")
	ns.PYB.db.gear0 = false
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "", "grey gear turned off too")
	local all = ns.PYB.Categories({ gear = { [0] = true, [1] = true }, tradeGoods = true })
	local slot = Kit().SlotItem(0, 5)
	slot.isLocked = true
	ok(not ns.PYB.Eligible(slot, Kit().ItemFacts(815), nil, all), "locked never")
	ok(not ns.PYB.Eligible(Kit().SlotItem(0, 4), Kit().ItemFacts(814), nil, all), "always keep never")
	-- BagsNasty's Always sell: offered first, like junk, whatever its category.
	state.bagsNastyAPI.IsSold = function(id) return id == 812 end
	local yes, kind = ns.PYB.Eligible(Kit().SlotItem(0, 2), Kit().ItemFacts(812), nil, all)
	ok(yes, "always sell: offered")
	eq(kind, "SOLD")
	eq(ns.PYB.KIND.SOLD.tier, 1, "first, with junk")
	ns.PYB.Never()[812] = "Gem"
	ok(not ns.PYB.Eligible(Kit().SlotItem(0, 2), Kit().ItemFacts(812), nil, all), "Never offer still wins")
	ns.PYB.Never()[812] = nil
	state.bagsNastyAPI.IsSold = nil
	state.items[816] = { name = "Odd Token", quality = 0, sellPrice = 0, classID = 15 }
	Mock.Put(state, 0, 6, 816, 1)
	ok(not ns.PYB.Eligible(Kit().SlotItem(0, 6), Kit().ItemFacts(816), nil, all), "no vendor price never")
end)

test("PackYerBags gear: green and blue only when turned on, epic never, the dungeon-only option", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 840, 1, { name = "Green Boots", quality = 2, sellPrice = 30, classID = 4, equipLoc = "INVTYPE_FEET" })
	Mock.Put(state, 0, 2, 841, 1, { name = "Blue Ring", quality = 3, sellPrice = 40, classID = 4, equipLoc = "INVTYPE_FINGER" })
	Mock.Put(state, 0, 3, 842, 1, { name = "Epic Axe", quality = 4, sellPrice = 50, classID = 2, equipLoc = "INVTYPE_WEAPON" })
	Mock.Put(state, 0, 4, 815, 1, RUSTY)
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "815", "green and blue off by default")
	ns.PYB.db.gear2, ns.PYB.db.gear3 = true, true
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "815,840,841", "green and blue on (after the grey sword); never the epic")
	local _, why = ns.PYB.Eligible(Kit().SlotItem(0, 3), Kit().ItemFacts(842), nil,
		ns.PYB.Categories({ gear = { [4] = true } }))
	eq(why, "EPIC")
	ns.PYB.db.gearDungeon = true
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "", "dungeon-only: no gear out in the world")
	_G.IsInInstance = function() return true, "party" end
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "815,840,841", "gear inside a dungeon")
	_G.IsInInstance = nil
end)

test("PackYerBags gear: never equipment set pieces, Pawn upgrades or uncollected looks", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 811, 1, CLOAK)
	Mock.Put(state, 0, 2, 815, 1, RUSTY)
	Mock.Put(state, 0, 3, 802, 1, SCALE)
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "802,815,811")
	C_Container.GetContainerItemEquipmentSetInfo = function(bag, slot)
		return bag == 0 and slot == 1, "Resto"
	end
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "802,815", "the cloak is in an equipment set")
	C_Container.GetContainerItemEquipmentSetInfo = nil
	local upgrade = ns.PYB.UpgradeFor
	ns.PYB.UpgradeFor = function(link)
		return link and link:find("item:815") and { scale = "Default", percent = 0.1 } or nil
	end
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "802,811", "the sword is a Pawn upgrade")
	ns.PYB.UpgradeFor = upgrade
	_G.C_TransmogCollection = {
		GetItemInfo = function(link) return 100, link:find("item:811") and 7 or 8 end,
		PlayerHasTransmogByItemInfo = function(link) return not link:find("item:811") end,
		PlayerCanCollectSource = function() return true, true end,
	}
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "802,815", "the cloak's look is not collected yet")
	_G.C_TransmogCollection.PlayerCanCollectSource = function() return true, false end
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "802,815,811", "a look this character can't collect does not protect it")
	_G.C_TransmogCollection = nil
end)

test("Settings: the gear quality row saves each quality", function()
	local state = Mock.DefaultState()
	local ns = Mock.Login(state)
	ns.PYB.OpenSettings("offer")
	local row
	for _, it in ipairs(ns.PYB.settings.pages.offer.items) do
		row = row or rawget(it, "checks")
	end
	ok(row and #row == 4, "grey, white, green, blue")
	eq(row[1].check.get(), true, "grey on")
	eq(row[3].check.get(), false, "green off")
	row[3].check.scripts.OnClick(row[3].check)
	eq(ns.PYB.db.gear2, true, "green turned on")
end)

test("PackYerBags: consumables (white only) and junk follow their settings", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 831, 1, { name = "Healing Draught", quality = 1, sellPrice = 50, classID = 0 })
	Mock.Put(state, 0, 2, 832, 1, { name = "Green Elixir", quality = 2, sellPrice = 60, classID = 0 })
	Mock.Put(state, 0, 3, 802, 1, SCALE)
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "802,831", "white potion and grey junk; never the green elixir")
	ns.PYB.db.consumables = false
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "802", "consumables off")
	ns.PYB.db.dump = false
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "", "junk off")
end)

test("PackYerBags offers materials and consumables BagsNasty says to Sell only by their own settings", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 830, 4, { name = "Firefin Snapper", quality = 1, sellPrice = 62, classID = 7 })
	Mock.Put(state, 0, 2, 831, 1, { name = "Healing Draught", quality = 1, sellPrice = 50, classID = 0 })
	local ns = FullBags(state, 900, BILL)
	local sell = { action = "VENDOR" }
	local off = ns.PYB.Categories({ tradeGoods = false, consumables = false })
	local on = ns.PYB.Categories({ tradeGoods = true, consumables = false })
	ok(not ns.PYB.Eligible(Kit().SlotItem(0, 1), Kit().ItemFacts(830), sell, off), "fish: no")
	ok(ns.PYB.Eligible(Kit().SlotItem(0, 1), Kit().ItemFacts(830), sell, on), "fish: with trade goods on")
	ok(not ns.PYB.Eligible(Kit().SlotItem(0, 2), Kit().ItemFacts(831), sell, on), "potion: not with consumables off")
end)

test("PackYerBags shows the price per item for stacks", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 4, SCALE)
	local ns = FullBags(state, 900, BILL)
	has(ns.PYB.Money(28), "28")
	local row = _G.PackYerBagsFrame.rows[1]
	has(row.value.text, "each)")
end)

test("PackYerBags offers a finished quest leftover BagsNasty says to Trash", function()
	local state = Mock.DefaultState()
	local TOKEN = { name = "Dented Token", quality = 1, sellPrice = 0, classID = 12 }
	Mock.Put(state, 0, 1, 5001, 1, TOKEN)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "804", "without BagsNasty a quest item with no price is never offered")
	ns.PYB.Close()
	state.bagsNastyAPI = { Verdict = function(id) return id == 5001 and { action = "DISCARD" } or nil end,
		Judged = function() return true end }
	_G.BagsNastyAPI = state.bagsNastyAPI
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	eq(ChoiceIDs(ns), "5001,804", "the dead quest item first (no vendor value)")
end)

test("PackYerBags: Delete & Loot deletes exactly the picked item, then loots", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local ns = FullBags(state, 900, BILL)
	ns.PYB.state.selected = 2 -- the player picks the claw instead
	ns.PYB.Confirm()
	eq(#Mock.deleted, 1)
	eq(Mock.deleted[1], "guid:0:2:804", "the claw, by its id")
	eq(#Mock.looted, 0, "loots only after the game confirms")
	Mock.Fire("BAG_UPDATE_DELAYED")
	eq(Mock.looted[1], 1, "looted slot 1")
	ok(not ns.PYB.IsShown(), "closed")
	ok(state.bags[0].slots[1], "the scales are untouched")
	ok(logHas(ns, "deleted [Chipped Claw]"), "logged, link as plain [name]")
	ok(not chatHas("deleted"), "nothing in chat")
end)

test("PackYerBags: no delete when the bag slot changed or the loot is gone", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	local ns = FullBags(state, 900, BILL)
	Mock.Put(state, 0, 1, 804, 1, CLAW) -- something else now sits in that slot
	ns.PYB.Confirm()
	eq(#Mock.deleted, 0, "slot changed")
	Mock.Fire("BAG_UPDATE_DELAYED") -- the bag change the game reports; the new item is judged
	Mock.RunTimers()
	ns.PYB.Refresh()
	state.loot = {}
	ns.PYB.Confirm()
	eq(#Mock.deleted, 0, "loot gone")
	ok(not ns.PYB.IsShown())
end)

test("PackYerBags: a delete the game ignores is reported and nothing is looted", function()
	local state = Mock.DefaultState()
	state.blockDelete = true
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	local ns = FullBags(state, 900, BILL)
	ns.PYB.Confirm()
	Mock.Fire("BAG_UPDATE_DELAYED")
	eq(#Mock.looted, 0, "still in bags: no loot")
	Mock.RunTimers()
	ok(logHas(ns, "did not delete"), "logged")
	ok(not chatHas("did not delete"), "not in chat")
	eq(ns.PYB.state.pending, nil)
	ok(state.bags[0].slots[1], "item still there")
end)

test("PackYerBags: right-click Never offer swaps in the next cheapest", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	Mock.Put(state, 0, 3, 803, 1, FUR)
	Mock.Put(state, 0, 4, 801, 1, HIDE)
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "802,804,803")
	ns.PYB.NeverOffer(802, "Shiny Fish Scales")
	eq(ChoiceIDs(ns), "804,803,801", "next one in")
	eq(ns.PYB.db.never[802], "Shiny Fish Scales", "saved")
	ns.PYB.OpenSettings("never")
	eq(ns.PYB.neverRows[1].itemID, 802, "listed in Settings")
	ns.PYB.neverRows[1].remove.scripts.OnClick(ns.PYB.neverRows[1].remove)
	eq(ns.PYB.db.never[802], nil, "removed from Settings")
end)

test("PackYerBags: herb bags only help herbs", function()
	local state = Mock.DefaultState()
	state.bags[1] = { size = 10, family = 32, slots = {} } -- an herb bag
	Mock.Put(state, 1, 1, 820, 1, PEACEBLOOM)
	Mock.Put(state, 0, 1, 804, 1, CLAW)
	state.savedDB = { version = 1, tradeGoods = true }
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "804", "a herb slot cannot take the bill")
	ns.PYB.Close()
	state.items[821] = { name = "Silverleaf", quality = 1, sellPrice = 25, classID = 7, family = 32 }
	state.loot = { { itemID = 821, count = 1 } }
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	eq(ChoiceIDs(ns), "804,820", "an herb can go in either bag (junk first)")
end)

test("Junk first: Trash and grey, then Sell and things worth having together, cheapest first; the pick loses no money", function()
	local state = Mock.DefaultState()
	state.savedDB = { version = 1, choices = 4, choices7 = true }
	Mock.Put(state, 0, 1, 813, 1, LINEN7) -- white cloth, 13c
	Mock.Put(state, 0, 2, 801, 1, HIDE) -- grey, 90c
	Mock.Put(state, 0, 3, 850, 1, { name = "Dull Scale", quality = 1, sellPrice = 60, classID = 15 }) -- Sell
	Mock.Put(state, 0, 4, 804, 1, CLAW) -- grey, 20c
	state.bagsNastyAPI = { Verdict = function(id) return id == 850 and { action = "VENDOR" } or nil end,
		Judged = function() return true end }
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "804,801,813,850", "greys by value, then the 13c cloth before the 60c Sell item")
	eq(ns.PYB.state.choices[1].kind, "JUNK")
	eq(ns.PYB.state.choices[3].kind, "GOODS")
	eq(ns.PYB.state.choices[4].kind, "SELL")
	eq(ns.PYB.state.selected, 1, "cheapest junk picked")
	-- Loot worth 15c: no junk is cheaper, but the cloth is, and it is the pick.
	ns.PYB.Close()
	state.items[903] = { name = "Bent Spoon", quality = 0, sellPrice = 15, classID = 15 }
	state.loot = { { itemID = 903, count = 1 } }
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	eq(ChoiceIDs(ns), "804,801,813,850", "a swap that loses nothing is never hidden")
	eq(ns.PYB.state.selected, 3, "and it is the pick")
	eq(_G.PackYerBagsFrame.warn.text, "", "no warning: one choice is cheaper")
end)

test("A cheaper item past the shown rows takes the last place, so a swap that loses nothing shows", function()
	local state = Mock.DefaultState()
	state.savedDB = { version = 1, choices = 2, choices7 = true }
	Mock.Put(state, 0, 1, 813, 1, LINEN7) -- white cloth, 13c
	Mock.Put(state, 0, 2, 801, 1, HIDE) -- grey, 90c
	Mock.Put(state, 0, 3, 804, 1, CLAW) -- grey, 20c
	local ns = FullBags(state, 903, { name = "Bent Spoon", quality = 0, sellPrice = 15, classID = 15 })
	eq(ChoiceIDs(ns), "804,813", "the cloth replaces the 90c hide")
	eq(ns.PYB.state.selected, 2, "and it is the pick")
end)

test("PackYerBags: when everything is worth more, the window says so and picks nothing", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 801, 1, HIDE)
	local ns = FullBags(state, 902, CLAW)
	ok(ns.PYB.IsShown(), "window open")
	eq(ChoiceIDs(ns), "801")
	eq(ns.PYB.state.selected, nil, "nothing picked")
	local f = _G.PackYerBagsFrame
	has(f.warn.text, "worth more than the loot")
	has(f.note.text, "Click an item")
	ns.PYB.Confirm()
	eq(#Mock.deleted, 0, "no pick, no delete")
	ns.PYB.state.selected = 1 -- the player clicks it anyway
	ns.PYB.Confirm()
	eq(#Mock.deleted, 1, "their choice")
end)

test("PackYerBags: nothing to offer shows an empty window; turned off does nothing", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 812, 1, GEM)
	local ns = FullBags(state, 900, BILL)
	ok(ns.PYB.IsShown(), "window open")
	eq(ChoiceIDs(ns), "")
	ok(_G.PackYerBagsFrame.empty.shown, "says nothing can be offered")
	ns.PYB.Close()
	SlashCmdList.PACKYERBAGS("off")
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	ok(not ns.PYB.IsShown(), "off")
end)

test("PackYerBags values with recent auction prices only", function()
	local state = Mock.DefaultState()
	state.auctionator = AuctionatorWith({ [804] = { 1000, 1 }, [803] = { 5000, 30 } })
	Mock.Put(state, 0, 1, 804, 1, CLAW)
	Mock.Put(state, 0, 2, 803, 1, FUR)
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "803,804", "the claw sells for 9s 50c on auction now; the old fur price is ignored")
end)

test("Settings: checkboxes and the Pack Yer Bags window size slider", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 801, 1, HIDE)
	Mock.Put(state, 0, 2, 802, 1, SCALE)
	local ns = Mock.Login(state)
	eq(ns.PYB.db.enabled, true, "on by default")
	eq(ns.PYB.db.tradeGoods, true, "trade goods on by default")
	eq(ns.PYB.db.gear2, false, "green gear off by default")
	ns.PYB.OpenSettings("swap")
	local page = ns.PYB.settings.pages.swap
	local switch, slider
	for _, it in ipairs(page.items) do
		switch = switch or rawget(it, "check")
		slider = slider or rawget(it, "slider")
	end
	ok(switch and slider, "a checkbox and a slider")
	eq(switch.get(), true, "shows on")
	switch.scripts.OnClick(switch)
	eq(ns.PYB.db.makeRoom, false, "turned off")
	-- The power button on the PackYerBags heading turns all of it off and greys its pages out.
	local S = ns.PYB.settings
	local power = S.powerButtons[ns.PYB.GROUP]
	ok(power, "power button on the heading")
	eq(S.pages.swap.blocker.shown, false, "page usable while on")
	power.scripts.OnClick(power)
	eq(ns.PYB.db.enabled, false, "all of it off")
	eq(S.pages.swap.blocker.shown, true, "page takes no clicks")
	eq(rawget(S.pages.swap.content, "alpha"), 0.35, "greyed out")
	has(S.frame.subtitle.text, "PackYerBags is off")
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	ok(not ns.PYB.IsShown(), "no swap window while off")
	power.scripts.OnClick(power)
	eq(ns.PYB.db.enabled, true, "back on")
	eq(S.pages.swap.blocker.shown, false)
	slider.scripts.OnValueChanged(slider, 102)
	eq(ns.PYB.db.scale, 1, "snapped to 100%")
	ns.PYB.Preview()
	ok(ns.PYB.IsShown(), "preview open")
	eq(ns.PYB.state.loot.itemID, 801, "most valuable item stands in for the loot")
	has(_G.PackYerBagsFrame.warn.text, "Preview")
	ns.PYB.state.selected = 1
	ns.PYB.Confirm()
	eq(#Mock.deleted, 0, "preview never deletes")
	eq(_G.PackYerBagsFrame.scripts.OnMouseWheel, nil, "no mouse wheel resize (it would steal camera zoom)")
end)

test("PackYerBags: the corner grip widens the window sideways and offers more or fewer items up and down", function()
	local state = Mock.DefaultState()
	for slot = 1, 15 do
		Mock.Put(state, 0, slot, 802, 1, SCALE)
	end
	local ns = FullBags(state, 900, BILL)
	local f = _G.PackYerBagsFrame
	ok(f.grip, "has a grip")
	eq(#ns.PYB.state.choices, 3)
	f.GetEffectiveScale = function() return 1 end
	f.GetLeft = function() return 100 end
	f.GetTop = function() return 500 end
	f.GetPoint = function()
		local a = rawget(f, "anchors")[1]
		return a[1], a[2], a[3], a[4], a[5]
	end
	local real = _G.GetCursorPosition
	_G.GetCursorPosition = function() return 400, 300 end
	f.grip.scripts.OnMouseDown(f.grip)
	_G.GetCursorPosition = function() return 500, 300 - 4 * ns.PYB.ROW_STEP end -- 100 wider, 4 rows lower
	f.grip.scripts.OnUpdate(f.grip)
	f.grip.scripts.OnMouseUp(f.grip)
	eq(ns.PYB.db.width, 680, "100 wider")
	eq(ns.PYB.db.choices, 7, "four more items")
	eq(#ns.PYB.state.choices, 7, "offered right away")
	eq(f.grip.scripts.OnUpdate, nil, "stops following the cursor on release")
	eq(ns.PYB.db.point[1], "TOPLEFT", "pinned by its top-left corner")
	eq(ns.PYB.db.point[3], 100)
	eq(ns.PYB.db.point[4], 500)
	_G.GetCursorPosition = function() return 400, 300 end
	f.grip.scripts.OnMouseDown(f.grip)
	_G.GetCursorPosition = function() return 0, 2000 end -- far up and left
	f.grip.scripts.OnUpdate(f.grip)
	f.grip.scripts.OnMouseUp(f.grip)
	_G.GetCursorPosition = real
	eq(ns.PYB.db.width, ns.PYB.WIDTH_MIN, "never narrower than the least")
	eq(ns.PYB.db.choices, 1, "at least one item")
	ns.PYB.db.choices = 40
	eq(ns.PYB.ChoiceCount(), 15, "at most 15")
end)

test("PackYerBags: everything on the corpse is listed on the left; a click weighs that item", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	state.items[901] = HIDE
	local ns = FullBags(state, 900, BILL)
	local f = _G.PackYerBagsFrame
	ok(f.lootRows[1].shown, "the bill is listed")
	ok(not f.lootRows[2], "one item: one row")
	table.insert(state.loot, { itemID = 901, count = 1 })
	ns.PYB.Refresh()
	ok(f.lootRows[2].shown, "the hide is listed too")
	ok(f.lootRows[1].selected.shown and not f.lootRows[2].selected.shown, "the bill is the one weighed")
	f.lootRows[2].scripts.OnClick(f.lootRows[2])
	eq(ns.PYB.state.loot.itemID, 901, "now weighs the hide")
	ok(f.lootRows[2].selected.shown, "and marks it")
	ns.PYB.StepLoot(1)
	eq(ns.PYB.state.loot.itemID, 900, "stepping still works (wraps around)")
	eq(f.leftLabel.text, "On the corpse")
	eq(f.rightLabel.text, "From your bags")
end)

test("After a swap the next item on the corpse is tried, and the window opens again if it does not fit", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	state.items[901] = HIDE
	local ns = FullBags(state, 900, BILL)
	table.insert(state.loot, { itemID = 901, count = 1 })
	ns.PYB.Confirm()
	Mock.Fire("BAG_UPDATE_DELAYED")
	eq(Mock.looted[1], 1, "the bill is looted")
	ok(not ns.PYB.IsShown(), "closed while the game takes it")
	Mock.Fire("LOOT_SLOT_CLEARED", 1)
	eq(Mock.looted[2], 2, "the hide is tried without a click")
	state.loot[2] = { itemID = 901, count = 1 } -- it does not fit either: still on the corpse
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	ok(ns.PYB.IsShown(), "the window is back")
	eq(ns.PYB.state.loot.itemID, 901, "for the hide")
	Mock.Fire("LOOT_SLOT_CLEARED", 2)
	eq(#Mock.looted, 2, "only one try per swap")
end)

test("Nothing to offer because of a setting: the window names it and links to the settings page", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 840, 1, { name = "Green Blade", quality = 2, sellPrice = 500, classID = 2, equipLoc = "INVTYPE_WEAPON" })
	Mock.Put(state, 0, 2, 841, 1, { name = "Green Hat", quality = 2, sellPrice = 400, classID = 4, equipLoc = "INVTYPE_HEAD" })
	Mock.Put(state, 0, 3, 813, 1, LINEN7)
	state.savedDB = { version = 1, tradeGoods = false }
	local ns = FullBags(state, 900, BILL)
	local f = _G.PackYerBagsFrame
	eq(ChoiceIDs(ns), "")
	eq(ns.PYB.held.GEAR_OFF, 2)
	eq(f.emptyWhy.text, "2 gear items are held back by your quality settings.")
	ok(f.emptyOpen.shown, "a way to the setting")
	f.emptyOpen.scripts.OnClick(f.emptyOpen)
	eq(ns.PYB.db.settingsPage, "offer", "opens What can be offered")
end)

test("With a BagsNasty that takes it, right-click puts the item on Always keep (one list)", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local kept = {}
	state.bagsNastyAPI = { IsKept = function(id) return kept[id] == true end,
		Keep = function(id) kept[id] = true end }
	local ns = FullBags(state, 900, BILL)
	eq(ns.PYB.ProtectLabel(), "Always keep this item")
	ns.PYB.NeverOffer(802, "Shiny Fish Scales")
	ok(kept[802], "on BagsNasty's list")
	eq(ns.PYB.db.never[802], nil, "not on a second list")
	eq(ChoiceIDs(ns), "804", "and out of the window")
end)

test("PackYerBags: white stackable Miscellaneous items (Forever's cooking meats) count as materials", function()
	local state = Mock.DefaultState()
	local MEAT = { name = "Stringy Wolf Meat", quality = 1, sellPrice = 4, classID = 15, subclassID = 0, maxStack = 10 }
	Mock.Put(state, 0, 1, 2672, 6, MEAT)
	local ns = Mock.Login(state)
	local slot, facts = Kit().SlotItem(0, 1), Kit().ItemFacts(2672)
	local ok1, why = ns.PYB.Eligible(slot, facts, { action = "VENDOR" }, ns.PYB.Categories({ tradeGoods = false }))
	ok(not ok1, "not offered while trade goods are off")
	eq(why, "GOODS_OFF")
	ok(ns.PYB.Eligible(slot, facts, { action = "VENDOR" }, ns.PYB.Categories({ tradeGoods = true })),
		"offered with trade goods on")
end)

test("the game's loot window can be dragged and opens where it was left", function()
	local state = Mock.DefaultState()
	local hooks = {}
	_G.hooksecurefunc = function(t, name, fn)
		hooks[name] = fn
	end
	local ns = Mock.Login(state)
	local lf = CreateFrame("Frame", "LootFrame")
	rawset(lf, "Open", function() end)
	rawset(lf, "HookScript", function(self, script, fn)
		self.scripts[script] = fn
	end)
	_G.LootFrame = lf
	ns.PYB.SetupLootWindow()
	ok(hooks.Open, "follows the window's Open")
	lf.GetPoint = function()
		return "TOPLEFT", UIParent, "BOTTOMLEFT", 300, 700
	end
	lf.scripts.OnDragStop(lf)
	eq(ns.PYB.db.lootPoint[3], 300, "saved where it was dropped")
	rawset(lf, "anchors", {})
	hooks.Open(lf)
	eq(rawget(lf, "anchors")[1][4], 300, "opens there")
	ns.PYB.db.lootMove = false
	rawset(lf, "anchors", {})
	hooks.Open(lf)
	eq(#rawget(lf, "anchors"), 0, "turned off: the game places it")
	_G.LootFrame, _G.hooksecurefunc = nil, nil
end)

test("PackYerBags: Cancel also closes the game's loot window", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	local closed = 0
	_G.CloseLoot = function()
		closed = closed + 1
	end
	local ns = FullBags(state, 900, BILL)
	ns.PYB.Cancel()
	ok(not ns.PYB.IsShown(), "window closed")
	eq(closed, 1, "loot window closed too")
	ns.PYB.Preview()
	ns.PYB.Cancel()
	eq(closed, 1, "a preview leaves the loot window alone")
	_G.CloseLoot = nil
end)

test("PackYerBags: the window has PackYerBags' banner, the free slots and no close button", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	FullBags(state, 900, BILL)
	local f = _G.PackYerBagsFrame
	eq(rawget(f, "template"), nil, "no ButtonFrameTemplate (title, portrait, X): the kit's flat look")
	ok(f.banner, "the banner art is in the header")
	has(f.tagline.text, "Swap junk for loot")
	has(f.free.text, "Free bag slots: 25")
	has(f.lootRows[1].name.text, "Curved Yellow Bill")
	has(f.lootRows[1].value.text, "3")
	eq(f.ok.label.text, "Delete & Loot")
end)

test("PackYerBags: loot a quest needs gets a pick even when everything is worth more", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 801, 1, HIDE)
	state.items[903] = { name = "Gnoll Paw", quality = 1, sellPrice = 0, classID = 12 }
	state.loot = { { itemID = 903, count = 1, quest = 4242 } }
	local ns = Mock.Login(state)
	_G.C_QuestLog.GetTitleForQuestID = function(id)
		return id == 4242 and "Paws for Thought" or nil
	end
	Mock.Fire("LOOT_OPENED")
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	ok(ns.PYB.IsShown(), "window open")
	has(ns.PYB.state.loot.priority, "Needed for")
	has(ns.PYB.state.loot.priority, "Paws for Thought")
	eq(ns.PYB.state.selected, 1, "picked although the hide is worth more")
	eq(_G.PackYerBagsFrame.warn.text, "", "no worth-more warning for quest loot")
end)

test("PackYerBags: Pawn upgrades on the chosen scales get a pick; the scale list fills the dropdowns", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 801, 1, HIDE)
	local HELM = { name = "Sturdy Helm", quality = 2, sellPrice = 40, classID = 4, equipLoc = "INVTYPE_HEAD" }
	_G.PawnIsReady = function() return true end
	_G.PawnGetAllScalesEx = function()
		return {
			{ Name = "Pawn default", LocalizedName = "Default", IsVisible = true },
			{ Name = "\"Robot\":RESTO", LocalizedName = "Robot Resto", IsVisible = false },
		}
	end
	_G.PawnGetItemData = function(link)
		return { Link = link, InvType = link:find("item:904") and "INVTYPE_HEAD" or "INVTYPE_CLOAK" }
	end
	_G.PawnGetItemDataForInventorySlot = function(slot)
		return slot == 1 and { worn = true } or nil
	end
	_G.PawnGetSingleValueFromItem = function(item, scale)
		if item.worn then
			return 100
		end
		return scale == "\"Robot\":RESTO" and 125 or 90
	end
	local ns = FullBags(state, 904, HELM)
	eq(ns.PYB.state.loot.priority, nil, "Pawn's visible default scale says no upgrade")
	ns.PYB.db.pawn1 = "\"Robot\":RESTO"
	ns.PYB.Refresh()
	has(ns.PYB.state.loot.priority, "Upgrade: +25% Robot Resto")
	eq(ns.PYB.state.selected, 1, "picked for an upgrade")
	ns.PYB.db.upgrades = false
	ns.PYB.Refresh()
	eq(ns.PYB.state.loot.priority, nil, "switched off")
	-- Settings dropdowns list Pawn's scales, hidden ones too.
	ns.PYB.OpenSettings("offer")
	local lists = {}
	for _, it in ipairs(ns.PYB.settings.pages.offer.items) do
		if rawget(it, "list") then
			lists[#lists + 1] = it
		end
	end
	eq(#lists, 2, "two scale dropdowns")
	local entries = lists[2].list()
	eq(entries[1][2], "None", "the second is optional")
	eq(entries[3][2], "Robot Resto")
	lists[2].set("")
	eq(ns.PYB.db.pawn2, nil, "None clears it")
	for _, name in ipairs({ "PawnIsReady", "PawnGetAllScalesEx", "PawnGetItemData",
		"PawnGetItemDataForInventorySlot", "PawnGetSingleValueFromItem" }) do
		_G[name] = nil
	end
end)

test("PackYerBags keeps materials that still give skill-ups, even with trade goods on", function()
	local state = Mock.DefaultState()
	state.skills = { [197] = 120 } -- Tailoring
	local WOOL = { name = "Wool Cloth", quality = 1, sellPrice = 33, classID = 7, subclassID = 5 }
	local COPPER = { name = "Copper Ore", quality = 1, sellPrice = 5, classID = 7, subclassID = 7 }
	Mock.Put(state, 0, 1, 840, 1, WOOL)
	Mock.Put(state, 0, 2, 841, 1, COPPER)
	local ns = FullBags(state, 900, BILL)
	ns.PYB.db.tradeGoods = true
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "841", "cloth kept for a tailor before the profession window was read")
	-- Opening the profession window: wool is only used by grey recipes now.
	_G.C_TradeSkillUI = {
		GetBaseProfessionInfo = function() return { professionID = 197 } end,
		GetAllRecipeIDs = function() return { 1, 2 } end,
		GetRecipeInfo = function(id)
			return { learned = true, relativeDifficulty = id == 1 and 3 or 1 }
		end,
		GetRecipeSchematic = function(id)
			return { reagentSlotSchematics = { { reagents = { { itemID = id == 1 and 840 or 2996 } } } } }
		end,
	}
	Mock.Fire("TRADE_SKILL_SHOW")
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "841,840", "wool offered: no recipe that still gives points uses it")
	ok(ns.PYB.SkillMaterial(2996, Kit().ItemFacts(2996)), "bolts still give points")
	_G.C_TradeSkillUI = nil
end)

test("PackYerBags: bags full outside looting offers to free a slot; nothing is looted after", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local ns = Mock.Login(state)
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	ok(ns.PYB.IsShown(), "window open without a loot window")
	ok(ns.PYB.state.loot.makeRoom, "make-room mode")
	eq(ns.PYB.state.selected, 1, "cheapest picked")
	local f = _G.PackYerBagsFrame
	eq(f.ok.label.text, "Delete")
	eq(rawget(f.swap["in"].value, "text"), "Free slot", "swap line ends in a free slot")
	ns.PYB.Confirm()
	eq(#Mock.deleted, 1, "deleted")
	Mock.Fire("BAG_UPDATE_DELAYED")
	eq(#Mock.looted, 0, "nothing looted")
	ok(not ns.PYB.IsShown(), "closed")
	ns.PYB.db.makeRoom = false
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	ok(not ns.PYB.IsShown(), "turned off")
end)

test("PackYerBags: the Delete & Loot key binding presses the button", function()
	local f = io.open("Bindings.xml")
	ok(f, "Bindings.xml ships")
	local xml = f:read("*a")
	f:close()
	has(xml, "PACKYERBAGS_CONFIRM")
	has(xml, "PackYerBags_Confirm()")
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	local ns = FullBags(state, 900, BILL)
	ok(_G.BINDING_NAME_PACKYERBAGS_CONFIRM, "named in Key Bindings")
	_G.PackYerBags_Confirm()
	eq(#Mock.deleted, 1, "deleted the picked item")
	ok(ns.PYB.IsShown())
end)

-- ---------------------------------------------------------------- BagsNasty's verdicts stay current

local DULL = { name = "Dull Frenzy Scale", quality = 0, sellPrice = 5, classID = 15 }

-- A BagsNasty stand-in. verdicts[itemID] = action and kept[itemID] = true can change at any time.
-- judged: nil for a BagsNasty without BagsNastyAPI.Judged, else judged[itemID] = true.
local function FakeBagsNasty(verdicts, judged)
	local api = { verdicts = verdicts or {}, kept = {} }
	api.Verdict = function(id)
		local action = api.verdicts[id]
		return action and { action = action } or nil
	end
	api.IsKept = function(id)
		return api.kept[id] == true
	end
	-- Judged: by the table when given; otherwise everything, except while api.scanning is set
	-- (a scan is waiting, as after a bag or quest change).
	api.Judged = function(id)
		if judged then
			return judged[id] == true
		end
		return not api.scanning
	end
	return api
end

-- True when the item in bag 0, slot `slot` was deleted.
local function DeletedSlot(slot, itemID)
	for _, guid in ipairs(Mock.deleted) do
		if guid == ("guid:0:%d:%d"):format(slot, itemID) then
			return true
		end
	end
	return false
end

test("Delete & Loot re-checks BagsNasty's verdict at the click: an item it keeps now is not deleted", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local api = FakeBagsNasty({ [850] = "VENDOR" })
	state.bagsNastyAPI = api
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "850,804", "offered while BagsNasty says Sell (a grey, so with the junk, cheapest first)")
	ns.PYB.state.selected = 1 -- the player picks the scale
	api.verdicts[850] = "KEEP" -- a quest now asks for it; the window has not been redone yet
	ns.PYB.Confirm()
	eq(#Mock.deleted, 0, "nothing deleted")
	eq(ChoiceIDs(ns), "804", "the window is redone without it")
	ok(logHas(ns, "was not deleted: BagsNasty says Keep"), "logged in plain words")
	has(_G.PackYerBagsFrame.warn.text, "was not deleted", "said in the window")
	ns.PYB.Confirm()
	eq(Mock.deleted[1], "guid:0:2:804", "the next pick still works")
end)

test("Delete & Loot re-checks always keep, never offer and the game's quest flags at the click", function()
	local changes = {
		{ "always keep", function(_, api) api.kept[850] = true end },
		{ "never offer", function(ns) ns.PYB.db.never[850] = "Dull Frenzy Scale" end },
		{ "quest item", function(_, _, state) state.bags[0].slots[1].questItem = true end },
		{ "starts a quest", function(_, _, state) state.bags[0].slots[1].startsQuest = 4321 end },
	}
	for _, change in ipairs(changes) do
		local state = Mock.DefaultState()
		Mock.Put(state, 0, 1, 850, 1, DULL)
		local api = FakeBagsNasty({})
		state.bagsNastyAPI = api
		local ns = FullBags(state, 900, BILL)
		eq(ChoiceIDs(ns), "850", change[1] .. ": offered first")
		change[2](ns, api, state)
		ns.PYB.Confirm()
		eq(#Mock.deleted, 0, change[1] .. ": not deleted")
		ok(logHas(ns, change[1]), change[1] .. ": the reason is logged")
		eq(ChoiceIDs(ns), "", change[1] .. ": no longer offered")
	end
end)

test("The game's quest flags: quest items only when BagsNasty says Trash or Sell, starters until done", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL, { questItem = true })
	Mock.Put(state, 0, 2, 851, 1, { name = "Old Letter", quality = 1, sellPrice = 5, classID = 15 }, { startsQuest = 77 })
	local ns = Mock.Login(state)
	local P, all = ns.PYB, ns.PYB.Categories()
	local _, why = P.Eligible(Kit().SlotItem(0, 1), Kit().ItemFacts(850), nil, all, 0, 1)
	eq(why, "QUEST_ITEM", "no verdict: kept")
	ok(P.Eligible(Kit().SlotItem(0, 1), Kit().ItemFacts(850), { action = "DISCARD" }, all, 0, 1),
		"BagsNasty says Trash: may go")
	_, why = P.Eligible(Kit().SlotItem(0, 2), Kit().ItemFacts(851), { action = "DISCARD" }, all, 0, 2)
	eq(why, "QUEST_STARTER", "a starter whose quest is not done stays, whatever the verdict")
	_G.C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 77 end
	ok(P.Eligible(Kit().SlotItem(0, 2), Kit().ItemFacts(851), { action = "DISCARD" }, all, 0, 2),
		"quest done: the starter may go")
end)

test("An older BagsNasty that cannot say when its verdicts are current is not asked for them", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local api = FakeBagsNasty({ [850] = "VENDOR" })
	api.Judged = nil
	state.bagsNastyAPI = api
	local ns = FullBags(state, 900, BILL)
	ok(not ns.PYB.BagsNastyJudges(), "not the judge")
	ok(ns.PYB.Judge() == ns.PYB.Brain, "PackYerBags' own copy of the engine judges instead")
	api.kept[804] = true
	ns.PYB.Refresh()
	ok(not ChoiceIDs(ns):find("804"), "its Always keep list still counts")
end)

test("The open window is redone when BagsNasty says it has new verdicts (BagsNasty with Judged)", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local api = FakeBagsNasty({ [850] = "VENDOR" }, { [850] = true, [804] = true })
	state.bagsNastyAPI = api
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "850,804")
	api.verdicts[850] = "REVIEW"
	ns.PYB.OnVerdictsChanged() -- BagsNasty calls this after each scan
	eq(ChoiceIDs(ns), "804", "the Maybe item is gone from the window")
end)

test("An item BagsNasty has not judged yet is never offered (BagsNasty with Judged)", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local judged = { [804] = true }
	state.bagsNastyAPI = FakeBagsNasty({}, judged)
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "804", "the scale is not judged yet")
	local _, why = ns.PYB.Eligible(Kit().SlotItem(0, 1), Kit().ItemFacts(850), nil, ns.PYB.Categories())
	eq(why, "WAITING")
	judged[850] = true
	ns.PYB.OnVerdictsChanged()
	eq(ChoiceIDs(ns), "850,804", "offered once judged")
end)

test("An item waiting for BagsNasty makes it judge the bags at once, except in combat", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	local judged = {}
	local api = FakeBagsNasty({}, judged)
	local scans = 0
	api.ScanNow = function()
		scans = scans + 1
		judged[850] = true
		_G.PackYerBags.OnVerdictsChanged()
		return true
	end
	state.bagsNastyAPI = api
	state.combat = true
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "", "not judged yet")
	has(_G.PackYerBagsFrame.empty.text, "when combat ends", "in combat the window says when")
	Mock.RunTimers()
	eq(scans, 0, "BagsNasty reads nothing in combat")
	state.combat = false
	ns.PYB.Refresh()
	has(_G.PackYerBagsFrame.empty.text, "still checking", "out of combat: one moment")
	Mock.RunTimers()
	eq(scans, 1, "asked to judge now")
	eq(ChoiceIDs(ns), "850", "offered right after")
end)

test("Nothing is offered while BagsNasty catches up with a change", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	local api = FakeBagsNasty({})
	state.bagsNastyAPI = api
	local ns = FullBags(state, 900, BILL)
	local before = ChoiceIDs(ns)
	ok(before:find("850") and before:find("804"), "BagsNasty is up to date")
	ns.PYB.state.selected = 2 -- the player's own pick
	local picked = ns.PYB.state.choices[2].itemID
	Mock.Put(state, 0, 3, 803, 1, FUR) -- a new item; BagsNasty has not scanned it yet
	api.scanning = true
	Mock.Fire("BAG_UPDATE_DELAYED")
	eq(ChoiceIDs(ns), "", "held while BagsNasty catches up")
	has(_G.PackYerBagsFrame.empty.text, "still checking", "the window says why")
	ns.PYB.Confirm()
	eq(#Mock.deleted, 0, "nothing deleted")
	api.scanning = false
	ns.PYB.OnVerdictsChanged() -- BagsNasty calls this after its scan
	ok(ChoiceIDs(ns):find("803"), "offered again after BagsNasty's scan")
	eq(ns.PYB.state.choices[ns.PYB.state.selected].itemID, picked, "the player's pick is kept")
end)

test("Without BagsNasty its engine runs inside PackYerBags: a new item waits for its scan", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	local ns = FullBags(state, 900, BILL)
	ok(ns.PYB.Brain.active, "the engine runs")
	Mock.Put(state, 0, 2, 804, 1, CLAW)
	Mock.Fire("BAG_UPDATE_DELAYED")
	eq(ChoiceIDs(ns), "850", "held until judged")
	Mock.RunTimers()
	eq(ChoiceIDs(ns), "850,804", "offered after the scan")
end)

test("Without BagsNasty too, profession tools are never offered", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 850, 1, DULL)
	for i, tool in ipairs({ { 2901, "Mining Pick" }, { 5956, "Blacksmith Hammer" }, { 6256, "Fishing Pole" } }) do
		Mock.Put(state, 0, 1 + i, tool[1], 1, { name = tool[2], quality = 1, sellPrice = 2, classID = 2,
			subclassID = 14, maxStack = 1, equipLoc = "INVTYPE_WEAPONMAINHAND" })
	end
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "850", "the tools are worth less, and stay")
end)

-- QuestieDB with four quests: 2001 done (asks for 7001), 2002 in the log (asks for 7002), 2003
-- started by 7003 (not done), 2004 done (its item 7004 summons a creature).
local function QuestState()
	local state = Mock.DefaultState()
	state.questieData = {
		quests = {
			[2001] = { name = "Done Deal", questLevel = 48, objectives = { nil, nil, { { 7001 } } } },
			[2002] = { name = "Still Going", questLevel = 48, objectives = { nil, nil, { { 7002 } } } },
			[2003] = { name = "Not Yet", questLevel = 48, startedBy = { nil, nil, { 7003 } } },
			[2004] = { name = "Called Up", questLevel = 48, objectives = { nil, nil, { { 7004 } } } },
		},
		items = {},
	}
	state.completed[2001], state.completed[2004] = true, true
	state.quests = { { questID = 2002, title = "Still Going", level = 48,
		objectives = { { text = "Ledger: 0/1", type = "item", numFulfilled = 0, numRequired = 1 } } } }
	Mock.Put(state, 0, 1, 7001, 1, { name = "Spent Token", quality = 1, sellPrice = 25, classID = 12 })
	Mock.Put(state, 0, 2, 7002, 1, { name = "Ledger", quality = 1, sellPrice = 10, classID = 12 })
	Mock.Put(state, 0, 3, 7003, 1, { name = "Odd Letter", quality = 1, sellPrice = 5, classID = 12 },
		{ startsQuest = 2003 })
	Mock.Put(state, 0, 4, 7004, 1, { name = "Calling Horn", quality = 1, sellPrice = 30, classID = 12,
		use = "Summon the beast.", spellID = 99, spellName = "Summon Beast" })
	Mock.Put(state, 0, 5, 804, 1, CLAW)
	return state
end

test("Without BagsNasty: its engine inside PackYerBags offers a finished quest leftover, never quest items still needed", function()
	local state = QuestState()
	local ns = FullBags(state, 900, BILL)
	ok(ns.PYB.Brain.active, "the engine runs")
	local verdict = ns.PYB.Verdict(7001)
	eq(verdict and verdict.action, "VENDOR", "finished quest leftover reads Sell")
	eq(ChoiceIDs(ns), "804,7001", "the leftover is offered; the quest in the log, the starter and the summoner are not")
	local _, why = ns.PYB.Eligible(Kit().SlotItem(0, 4), Kit().ItemFacts(7004), ns.PYB.Verdict(7004), nil, 0, 4)
	eq(why, "HOLD_MAYBE", "the summoning item reads Maybe")
end)

test("Without BagsNasty or QuestieDB: quest items are never offered", function()
	local state = QuestState()
	state.questieData = nil
	local ns = FullBags(state, 900, BILL)
	eq(ChoiceIDs(ns), "804", "only the junk")
end)

test("With BagsNasty installed its engine copy in PackYerBags never starts: BagsNasty decides", function()
	local state = QuestState()
	state.bagsNastyAPI = { Verdict = function() return nil end, Judged = function() return true end }
	local ns = FullBags(state, 900, BILL)
	ok(not ns.PYB.Brain.active, "asleep")
	eq(ChoiceIDs(ns), "804", "BagsNasty said nothing about the token, so it stays")
end)

test("Blue items that are not gear are offered only when the player allows it", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 860, 1, { name = "Hakkari Bijou", quality = 3, sellPrice = 0, classID = 12 })
	Mock.Put(state, 0, 2, 861, 1, { name = "Sealed Relic", quality = 3, sellPrice = 100, classID = 12 })
	Mock.Put(state, 0, 3, 841, 1, { name = "Blue Ring", quality = 3, sellPrice = 40, classID = 4, equipLoc = "INVTYPE_FINGER" })
	Mock.Put(state, 0, 4, 804, 1, CLAW)
	state.bagsNastyAPI = FakeBagsNasty({ [860] = "DISCARD", [861] = "VENDOR", [841] = "VENDOR" })
	state.loadedAddons = { BagsNasty = true }
	local ns = FullBags(state, 900, BILL)
	eq(ns.PYB.db.dumpRare, false, "off by default")
	eq(ChoiceIDs(ns), "804", "BagsNasty's Trash and Sell do not let blue items through")
	local _, why = ns.PYB.Eligible(Kit().SlotItem(0, 1), Kit().ItemFacts(860), { action = "DISCARD" },
		ns.PYB.Categories())
	eq(why, "BLUE")
	ns.PYB.OpenSettings("offer")
	local box
	for _, it in ipairs(ns.PYB.settings.pages.offer.items) do
		local label = rawget(it, "frame") and rawget(it.frame, "label")
		if label and tostring(rawget(label, "text")):find("Blue Sell and Trash", 1, true) then
			box = rawget(it, "check")
		end
	end
	ok(box, "a setting for it")
	eq(box.get(), false, "shows off")
	box.scripts.OnClick(box)
	eq(ns.PYB.db.dumpRare, true, "turned on")
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "860,804,861", "now offered; blue gear still follows the gear setting")
end)

test("right-click menus open above our windows, and give the strata back when they close", function()
	local state = Mock.DefaultState()
	FullBags(state, 900, BILL)
	local menu = { strata = "FULLSCREEN_DIALOG", hooks = {} }
	function menu:SetFrameStrata(s) self.strata = s end
	function menu:GetFrameStrata() return self.strata end
	function menu:HookScript(event, fn) self.hooks[event] = fn end
	local built, acquired
	_G.MenuUtil = { CreateContextMenu = function(owner, gen)
		built = owner
		gen(owner, { CreateTitle = function() end, CreateButton = function() end,
			AddMenuAcquiredCallback = function(_, fn) acquired = fn end })
		return menu
	end }
	ok(Kit().ContextMenu("row", function() end), "opened")
	_G.MenuUtil = nil
	eq(built, "row")
	eq(menu.strata, "TOOLTIP", "above FULLSCREEN_DIALOG windows")
	-- A submenu is its own frame, opened later: the game tells the root's callback, which lifts it.
	local sub = { strata = "FULLSCREEN_DIALOG", hooks = {} }
	sub.SetFrameStrata, sub.GetFrameStrata, sub.HookScript = menu.SetFrameStrata, menu.GetFrameStrata, menu.HookScript
	acquired(sub)
	eq(sub.strata, "TOOLTIP", "the submenu too")
	menu.hooks.OnHide(menu)
	eq(menu.strata, "FULLSCREEN_DIALOG", "the shared menu frame gets its strata back")
	eq(Kit().ContextMenu("row", function() end), false, "no menus on this client")
end)

test("Darkmoon Faire turn-ins are offered only when the player allows it, never tickets", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 5134, 5, { name = "Small Furry Paw", quality = 0, sellPrice = 26, classID = 15, maxStack = 10 })
	Mock.Put(state, 0, 2, 19182, 3, { name = "Darkmoon Faire Prize Ticket", quality = 1, sellPrice = 0, classID = 15,
		maxStack = 250 })
	Mock.Put(state, 0, 3, 11590, 2, { name = "Mechanical Repair Kit", quality = 1, sellPrice = 500, classID = 0,
		subclassID = 8, maxStack = 10 })
	Mock.Put(state, 0, 4, 804, 1, CLAW)
	local faire = { action = "KEEP", reasons = { "SEASONAL_QUEST" },
		quests = { { questID = 7899, state = "SEASONAL", why = "Darkmoon Faire" } } }
	local api = FakeBagsNasty({})
	api.Verdict = function(id)
		if id == 5134 or id == 19182 then
			return faire
		elseif id == 11590 then -- also a repeatable Craftsman's Writ
			return { action = "KEEP", reasons = { "SEASONAL_QUEST", "REPEATABLE_QUEST" }, quests = faire.quests }
		end
		return nil
	end
	state.bagsNastyAPI = api
	state.loadedAddons = { BagsNasty = true }
	local ns = FullBags(state, 900, BILL)
	eq(ns.PYB.db.dumpFaire, false, "off by default")
	eq(ChoiceIDs(ns), "804", "faire turn-ins stay")
	ns.PYB.OpenSettings("offer")
	local box
	for _, it in ipairs(ns.PYB.settings.pages.offer.items) do
		local label = rawget(it, "frame") and rawget(it.frame, "label")
		if label and tostring(rawget(label, "text")):find("Darkmoon Faire", 1, true) then
			box = rawget(it, "check")
		end
	end
	ok(box, "a setting for it")
	box.scripts.OnClick(box)
	eq(ns.PYB.db.dumpFaire, true, "turned on")
	ns.PYB.Refresh()
	eq(ChoiceIDs(ns), "804,5134", "paws now offered; tickets and a kit another quest wants stay")
end)

test("Stale verdict repro: a quest accepted while the window is open never costs its item", function()
	for _, mode in ipairs({ "loot", "makeRoom" }) do
		local state = Mock.DefaultState()
		Mock.Put(state, 0, 1, 850, 1, DULL)
		Mock.Put(state, 0, 2, 25, 1, { name = "Worn Shortsword", quality = 1, sellPrice = 7, classID = 2,
			equipLoc = "INVTYPE_WEAPON" })
		local api = FakeBagsNasty({ [850] = "VENDOR" })
		state.bagsNastyAPI = api
		local ns
		if mode == "loot" then
			ns = FullBags(state, 900, BILL)
		else
			ns = Mock.Login(state)
			Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
		end
		ok(ns.PYB.IsShown(), mode .. ": open")
		eq(ns.PYB.state.choices[ns.PYB.state.selected].itemID, 850, mode .. ": the scale is picked")
		-- The player accepts a quest that asks for the scale; BagsNasty's scan says Keep.
		api.scanning = true -- BagsNasty has a scan waiting from here on
		Mock.Fire("QUEST_ACCEPTED", 1, 995001)
		Mock.Fire("QUEST_LOG_UPDATE")
		Mock.Fire("BAG_UPDATE_DELAYED")
		ns.PYB.Confirm() -- pressed before the scan
		eq(#Mock.deleted, 0, mode .. ": nothing deleted before the scan")
		api.verdicts[850] = "KEEP"
		api.scanning = false
		ns.PYB.OnVerdictsChanged() -- BagsNasty calls this after its scan
		eq(ChoiceIDs(ns), "25", mode .. ": the scale is no longer offered")
		ns.PYB.Confirm()
		ok(not DeletedSlot(1, 850), mode .. ": the scale is never deleted")
	end
end)

-- ---------------------------------------------------------------- the kit's menu system

-- A scroll frame and its content that report sizes, so scrolling can be tested.
local function Sized(page, view)
	local at = 0
	page.scroll.GetHeight = function()
		return view
	end
	page.content.GetHeight = function(f)
		return rawget(f, "height") or 0
	end
	page.scroll.GetVerticalScroll = function()
		return at
	end
	page.scroll.SetVerticalScroll = function(_, y)
		at = y
	end
end


test("items offered: default 7, and a saved 3 (the old default) moves to 7 once", function()
	local ns = Mock.Login(Mock.DefaultState())
	eq(ns.PYB.db.choices, 7, "new players get 7")
	local state = Mock.DefaultState()
	state.savedDB = { version = 1, choices = 3 }
	ns = Mock.Login(state)
	eq(ns.PYB.db.choices, 7, "old default moved")
	ns.PYB.db.choices = 3
	state.savedDB = ns.PYB.db
	ns = Mock.Login(state)
	eq(ns.PYB.db.choices, 3, "a 3 picked after the move stays")
	state = Mock.DefaultState()
	state.savedDB = { version = 1, choices = 5 }
	eq(Mock.Login(state).PYB.db.choices, 5, "other picks stay")
end)

test("reset page: only what the page shows goes back to default, and Undo brings it back", function()
	local ns = Mock.Login(Mock.DefaultState())
	local db = ns.PYB.db
	db.choices, db.scale, db.lootMove = 4, 1.3, false -- on the swap page
	db.gear2, db.minimapSwap = true, true -- on other pages
	ns.PYB.OpenSettings("swap")
	local S = ns.PYB.settings
	local b = S.resetButton
	ok(b and b.shown ~= false, "a Reset page button in the footer")
	eq(b.label.text, "Reset page")
	b.scripts.OnClick(b)
	eq(db.choices, 7)
	eq(db.scale, 1)
	eq(db.lootMove, true)
	eq(db.gear2, true, "another page's setting stays")
	eq(db.minimapSwap, true)
	eq(b.label.text, "Undo")
	eq(S.resetSaid.text, "3 settings are back to their defaults.")
	b.scripts.OnClick(b)
	eq(db.choices, 4, "undo")
	eq(db.scale, 1.3)
	eq(db.lootMove, false)
	eq(b.label.text, "Reset page")
	eq(S.resetSaid.text, "Your settings are back.")
	-- Reset, then leave the page: the undo is gone.
	b.scripts.OnClick(b)
	S:Select("offer")
	eq(b.label.text, "Reset page")
	eq(S.resetSaid.text, "")
	eq(db.choices, 7)
	b.scripts.OnClick(b)
	eq(db.gear2, false, "the offer page's own setting")
	eq(S.resetSaid.text, "1 setting is back to its default.")
	S:Select("swap")
	b.scripts.OnClick(b)
	eq(S.resetSaid.text, "This page is already at its defaults.")
	eq(b.label.text, "Reset page")
	-- A page with nothing to reset has no button; neither do search results.
	S:Select("never")
	eq(b.shown, false, "no controls, no button")
	S:Select("swap")
	ok(b.shown ~= false)
	S:Search("minimap")
	eq(b.shown, false, "hidden while searching")
end)

test("settings search: finds rows on every page, a click opens the page and ends the search", function()
	local ns = Mock.Login(Mock.DefaultState())
	ns.PYB.OpenSettings("swap")
	local S = ns.PYB.settings
	local box = S.searchBox
	ok(box, "a search box over the menu")
	box:SetText("m")
	box.scripts.OnTextChanged(box)
	ok(not S.searching, "one letter is not a search")
	eq(box.text, "m", "and the letter stays in the box")
	box:SetText("minimap")
	box.scripts.OnTextChanged(box)
	ok(S.searching, "searching")
	eq(S.frame.title.text, "Search")
	eq(S.pages.swap.scroll.shown, false, "the page gives way to the results")
	local keys, labels = {}, {}
	for _, hit in ipairs(S.hits) do
		keys[hit.key] = true
		labels[hit.label] = hit
	end
	ok(keys.general, "found on a page that was never opened")
	ok(labels["Minimap button"] and labels["Swap the minimap button's clicks"], "both minimap rows")
	ok(labels["/pyb minimap"], "the command too")
	has(S.results.rows[1].label.text, "|cff", "the word is marked in gold")
	-- Every word has to match.
	box:SetText("minimap swap")
	box.scripts.OnTextChanged(box)
	eq(#S.hits, 1, "both words")
	-- Enter goes to the first result.
	box.scripts.OnEnterPressed(box)
	ok(not S.searching, "search over")
	eq(S.current, "general", "its page is open")
	eq(box.text, "", "box emptied")
	ok(S.pages.general.scroll.shown, "page showing")
	-- Nothing found says so; Escape brings the page back.
	box:SetText("zzzz")
	box.scripts.OnTextChanged(box)
	eq(#S.hits, 0)
	ok(S.results.none.shown, "says nothing was found")
	has(S.results.none.text, "zzzz")
	box.scripts.OnEscapePressed(box)
	ok(not S.searching and S.pages.general.scroll.shown, "Escape ends the search")
	eq(S.frame.title.text, "Minimap, log & commands", "title back")
	-- Closing the window ends a search.
	box:SetText("pawn")
	box.scripts.OnTextChanged(box)
	ok(S.searching)
	S:Close()
	ok(not S.searching, "closed with the window")
	eq(ns.PYB.lastError, nil, "no page failed")
end)

test("settings: a window that asks for it lists a long page's sections in the menu", function()
	local ns = Mock.Login(Mock.DefaultState())
	ns.PYB.OpenSettings("swap")
	local S = ns.PYB.settings
	local page = S.pages.swap
	eq(#page.sections, 3, "three sections on the Swap page")
	eq(S.outlineUsed, 0, "a page that fits lists nothing")
	Sized(page, 60)
	page:Layout()
	S:LayoutNav()
	eq(S.outlineUsed, 0, "the menu lists pages only, unless a window asks for its sections")
	S.sectionList = true
	S:LayoutNav()
	eq(S.outlineUsed, 3, "one entry per section")
	eq(S.outline[1].label.text, "When it opens")
	ok(S.outline[1].active and not S.outline[2].active, "the first is in view")
	local second = S.outline[2].button
	second.scripts.OnClick(second)
	ok(page.scroll:GetVerticalScroll() > 0, "a click scrolls there")
	ok(S.outline[2].active and not S.outline[1].active, "and it is marked")
	S:Open("never")
	eq(S.outlineUsed, 0, "gone on a page without sections")
	-- A page whose first section repeats its name would show the same words twice in a row.
	S:Open("swap")
	eq(S.outlineUsed, 3, "listed again")
	page.sections[1].label = page.def.label
	S:LayoutNav()
	eq(S.outlineUsed, 2, "a first section with the page's name is left out, the others stay")
	eq(S.outline[1].label.text, page.sections[2].label)
end)

test("settings: many addons at the foot of the menu wrap into rows under the version", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	K.SetLook("night") -- the icons sit at the foot in this look; the other has tabs
	for i = 1, 9 do
		K.RegisterSuite({ key = "Many" .. i, title = "Many " .. i, icon = "x", open = function() end })
	end
	local S = K.NewSettings({ name = "KitTestManySettings", db = function()
		return {}
	end, header = { text = "Test" }, version = "v9.9.9-test99", suite = "Many1", pages = {
		{ key = "one", label = "One", build = function(page)
			page:Section("First")
		end },
	} })
	S:Open("one")
	ok(#S.suiteButtons >= 8, "every other addon gets an icon")
	local function point(b)
		local a = b.anchors[#b.anchors]
		return a[1], a[2], a[3]
	end
	local where, x1, y1 = point(S.suiteButtons[1])
	eq(where, "TOPRIGHT", "icons sit in rows when they do not fit beside the version")
	local _, x8, y8 = point(S.suiteButtons[8])
	ok(y8 < y1, "the eighth icon starts a second row")
	eq(x8, x1, "at the same right edge")
	for _, b in ipairs(S.suiteButtons) do
		local _, x = point(b)
		ok(x >= -(220 - 12 - 24), "no icon runs out of the left column")
	end
	S:Close()
end)

test("settings: old page keys, the version and the other addons at the foot of the menu", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	local opened, db = 0, {}
	K.RegisterSuite({ key = "Other", title = "Other", icon = "x", open = function()
		opened = opened + 1
	end })
	local S = K.NewSettings({ name = "KitTestSettings", db = function()
		return db
	end, header = { text = "Test" }, version = "v9.9.9", suite = "Mine", pages = {
		{ key = "one", label = "One", build = function(page)
			page:Section("First")
			page:Check("A box", "its note", function()
				return true
			end, function() end)
		end },
		{ key = "two", label = "Two", aliases = { "old" }, build = function(page)
			page:Table({ { "/cmd", "does a thing" } })
		end },
	} })
	K.RegisterSuite({ key = "Mine", title = "Mine", icon = "y", open = function() end })
	S:Open("old")
	eq(S.current, "two", "an old key opens the page it moved to")
	eq(db.settingsPage, "two")
	eq(#S.suiteButtons, 2, "PackYerBags and the other addon, not itself")
	local b = S.suiteButtons[2]
	eq(K.SuiteBadge({ key = "PackYerBags" }), "PYB", "the switcher shows the addon's initials")
	eq(K.SuiteBadge({ key = "GetSent" }), "GS")
	eq(K.SuiteBadge({ key = "PanicProtocol", badge = "PaP" }), "PaP", "or its own badge")
	eq(K.SuiteBadge({ key = "lower" }), "LO", "a key without capitals still gets letters")
	ok(K.BadgeIcon("BagsNasty"):find("badge_BN", 1, true), "the family's addons have a painted badge")
	eq(K.BadgeIcon("Other"), nil, "others get letters on a plain tile")
	b.scripts.OnClick(b)
	eq(opened, 1, "a click opens the other addon's settings")
	ok(not S:IsShown(), "and closes this window")
	S:Open("one")
	local hits = S:Find("thing")
	eq(#hits, 1)
	eq(hits[1].key, "two", "table rows are found")
	eq(#S:Find("note"), 1, "notes are searched")
	eq(#S:Find("first"), 2, "a section finds itself and its rows")
end)

test("settings: one menu for several addons (a guest's pages in its host's window)", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	K.suite = {} -- only this test's addons
	local hostDB, guestDB, on = {}, { box = true }, true
	local H
	H = K.NewSettings({ name = "KitHostSettings", db = function()
		return hostDB
	end, header = { text = "Host" }, suite = "HostAddon", pages = {
		{ group = "HostAddon" },
		{ key = "main", label = "Main", build = function(page)
			page:Toggle("own", "Host box")
		end },
		{ key = "help", label = "Help", build = function() end },
	} })
	local ownOpened = 0
	local function Register()
		K.RegisterSuite({ key = "GuestAddon", title = "GuestAddon", open = function()
			if not K.OpenHosted("GuestAddon") then
				ownOpened = ownOpened + 1
			end
		end, host = "HostAddon", db = function()
			return guestDB
		end, pages = {
			{ group = "GuestAddon", power = { get = function()
				return on
			end, set = function(v)
				on = v
			end } },
			{ key = "mail", label = "Mail", build = function(page)
				page:Toggle("box", "Guest box")
			end },
			{ key = "help", label = "Commands", aliases = { "cmds" }, build = function() end },
		} })
	end
	Register()
	eq(K.HostOf("GuestAddon"), nil, "no host while the host addon is not registered")
	ok(not K.OpenHosted("GuestAddon"), "so the guest opens its own window")
	K.RegisterSuite({ key = "HostAddon", title = "HostAddon", open = function()
		H:Open()
	end, window = function()
		return H
	end })
	K.RegisterSuite({ key = "Other", title = "Other", open = function() end })
	eq(K.HostOf("GuestAddon"), H, "the host's window")
	H:Open()
	eq(H.current, "main", "the host opens on its own page")
	ok(H.navButtons["GuestAddon:mail"] and H.navButtons["GuestAddon:help"] and H.navButtons.help,
		"both addons' pages, two help pages side by side")
	ok(H.navButtons.main:IsShown() and not H.navButtons["GuestAddon:mail"]:IsShown(),
		"only the open addon's pages are listed")
	eq(#H.suiteButtons, 1, "the guest is in the menu, not among the icons at the foot")
	local power
	for _, b in pairs(H.powerButtons) do
		power = b
	end
	ok(power, "the guest's power button is on its heading")
	local head
	for _, it in ipairs(H.navItems) do
		if it.group and it.group.group == "GuestAddon" then
			head = it.head
		end
	end
	head.button.scripts.OnClick(head.button)
	eq(H.current, "GuestAddon:mail", "a click on the guest's heading opens its first page")
	ok(H.navButtons.main:IsShown() and H.navButtons["GuestAddon:mail"]:IsShown(), "the host's pages stay in view")
	H.pages["GuestAddon:mail"].items[1].control.scripts.OnClick(H.pages["GuestAddon:mail"].items[1].control)
	eq(guestDB.box, false, "a guest page saves in the guest's settings")
	eq(hostDB.box, nil, "not in the host's")
	power.scripts.OnClick(power)
	eq(on, false, "the power button turns the guest off")
	ok(H.pages["GuestAddon:mail"].blocker:IsShown(), "and its page takes no clicks")
	power.scripts.OnClick(power)
	H:Close()
	ok(K.OpenHosted("GuestAddon", "cmds"), "the guest opens the host's window")
	eq(H.current, "GuestAddon:help", "on its own page, old keys too")
	ok(K.HostedShown("GuestAddon"))
	ok(K.ToggleHosted("GuestAddon"), "toggle")
	ok(not H:IsShown(), "closes the window while the guest's page shows")
	H:Open("main")
	K.ToggleHosted("GuestAddon")
	eq(H.current, "GuestAddon:mail", "and opens the guest's first page from a host page")
	eq(ownOpened, 0, "the guest's own window never opened")
	eq(hostDB.settingsPage, "GuestAddon:mail")
end)

-- ---------------------------------------------------------------- ideas from other bag helpers

-- Bags of `size` slots in all, every slot taken by Shiny Fish Scales (7c) except `free` of them.
local function TightBags(state, size, free)
	state.bags = { [0] = { size = size, family = 0, slots = {} } }
	for slot = 1, size - free do
		Mock.Put(state, 0, slot, 802, 1, SCALE)
	end
end

local function Shown(name)
	local f = CreateFrame("Frame", name)
	_G[name] = f
	f:Show()
	return f
end

test("At a vendor the window sells the pick instead of deleting it (Sell at a vendor)", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	local ns = Mock.Login(state)
	local sold = {}
	C_Container.UseContainerItem = function(bag, slot)
		sold[#sold + 1] = bag .. ":" .. slot
		state.bags[bag].slots[slot] = nil
	end
	Shown("MerchantFrame")
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	ok(ns.PYB.IsShown(), "open")
	eq(ns.PYB.state.loot.reason, "BUY", "a purchase did not fit")
	local f = _G.PackYerBagsFrame
	eq(f.ok.label.text, "Sell")
	ns.PYB.Confirm()
	eq(sold[1], "0:1", "sold to the vendor")
	eq(#Mock.deleted, 0, "nothing deleted")
	Mock.Fire("BAG_UPDATE_DELAYED")
	ok(logHas(ns, "sold"), "logged as sold")
	ok(not ns.PYB.IsShown(), "closed with a free slot")
	ns.PYB.db.sell = false
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	Mock.Fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
	eq(f.ok.label.text, "Delete", "setting off: deletes as before")
	_G.MerchantFrame = nil
end)

test("Ask twice: Delete needs a second click for the qualities picked", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 806, 1, CLOAK)
	state.savedDB = { version = 1, confirmQuality = 1 }
	local ns = FullBags(state, 900, BILL)
	local f = _G.PackYerBagsFrame
	eq(ns.PYB.state.choices[1].itemID, 806)
	ns.PYB.Confirm()
	eq(#Mock.deleted, 0, "first click only asks")
	eq(f.ok.label.text, "Sure? Delete")
	ns.PYB.Confirm()
	eq(#Mock.deleted, 1, "second click deletes")
	-- Closed between the first click and the moment the question lapses: nothing breaks, and
	-- the next window does not start out asking.
	local state2 = Mock.DefaultState()
	Mock.Put(state2, 0, 1, 806, 1, CLOAK)
	state2.savedDB = { version = 1, confirmQuality = 1 }
	local ns2 = FullBags(state2, 900, BILL)
	ns2.PYB.Confirm()
	ns2.PYB.Close()
	eq(ns2.PYB.state.armed, nil, "closing forgets the question")
	Mock.RunTimers()
	eq(ns2.PYB.lastError, nil, "the lapse timer found a closed window and left it alone")
end)

test("Keep at most: what is beyond the limit may be offered, whatever its kind", function()
	local state = Mock.DefaultState()
	local SHARD = { name = "Soul Shard", quality = 1, sellPrice = 0, classID = 15, maxStack = 1 }
	for slot = 1, 3 do
		Mock.Put(state, 0, slot, 6265, 1, SHARD)
	end
	local ns = FullBags(state, 900, BILL)
	eq(#ns.PYB.state.choices, 0, "no price: never offered")
	ns.PYB.Never()[6265] = "Soul Shard"
	ns.PYB.SetLimit(6265, 1, "Soul Shard")
	eq(ns.PYB.Never()[6265], nil, "a limit takes it off the never offer list")
	eq(#ns.PYB.state.choices, 3, "any one of three may go: two would stay")
	eq(ns.PYB.state.choices[1].kind, "EXTRA")
	eq(ns.PYB.state.choices[1].value, 0)
	ns.PYB.SetLimit(6265, 3, "Soul Shard")
	eq(#ns.PYB.state.choices, 0, "all within the limit")
	ns.PYB.SetLimit(6265, nil)
	eq(ns.PYB.Limit(6265), nil, "removed")
	-- A quest in the log asks for it: the limit does not offer it.
	ns.PYB.Limits()[6265] = { name = "Soul Shard", n = 1 }
	local slot, facts = Kit().SlotItem(0, 1), Kit().ItemFacts(6265)
	local okLimit, kind = ns.PYB.Eligible(slot, facts, nil, nil, 0, 1)
	eq(okLimit, true)
	eq(kind, "EXTRA")
	local held, why = ns.PYB.Eligible(slot, facts, { action = "KEEP", logQuest = { title = "Shards" } }, nil, 0, 1)
	eq(held, false, "a quest in the log needs it")
	eq(why, "HOLD_KEEP")
	eq(ns.PYB.Eligible(slot, facts, { action = "KEEP" }, nil, 0, 1), true, "Keep for another reason: the limit decides")
	-- Never offer, said after the limit (the menu sits on an offered row): it wins.
	ns.PYB.NeverOffer(6265, "Soul Shard")
	held, why = ns.PYB.Eligible(slot, facts, nil, nil, 0, 1)
	eq(held, false, "never offer beats the keep limit")
	eq(why, "NEVER")
	eq(#ns.PYB.state.choices, 0)
	-- The same through BagsNasty's Always keep list.
	ns.PYB.Never()[6265] = nil
	_G.BagsNastyAPI = { IsKept = function(id)
		return id == 6265
	end }
	held, why = ns.PYB.Eligible(slot, facts, nil, nil, 0, 1)
	eq(held, false, "Always keep beats the keep limit")
	eq(why, "KEPT")
	_G.BagsNastyAPI = nil
end)

test("Take the best loot first: money and quest items, then the most valuable; a swap for the rest", function()
	local state = Mock.DefaultState()
	TightBags(state, 4, 1)
	state.items[900], state.items[901], state.items[903] = BILL, HIDE, FUR
	state.loot = { { itemID = 903, count = 1 }, { itemID = 900, count = 1 }, { itemID = 901, count = 1 } }
	local ns = Mock.Login(state)
	Mock.Fire("LOOT_OPENED", false)
	eq(table.concat(Mock.looted, ","), "2", "only the bill (3s) fits")
	ok(ns.PYB.IsShown(), "a swap for the best one left")
	eq(ns.PYB.state.loot.itemID, 901, "the hide (90c)")
	Mock.looted = {}
	state.loot = { { itemID = 903, count = 1 }, { itemID = 900, count = 1, quest = 77 } }
	ns.PYB.Close()
	Mock.Fire("LOOT_OPENED", false)
	eq(table.concat(Mock.looted, ","), "2", "a quest item comes first")
	ns.PYB.Close()
	Mock.looted = {}
	Mock.Fire("LOOT_OPENED", true)
	eq(#Mock.looted, 0, "autoloot: the game takes what fits itself")
	ns.PYB.db.lootBest = false
	Mock.Fire("LOOT_OPENED", false)
	eq(#Mock.looted, 0, "turned off")
end)

test("Open early: with few free slots the window opens on loot, and Just loot takes it", function()
	local state = Mock.DefaultState()
	TightBags(state, 6, 2)
	state.items[900] = BILL
	state.loot = { { itemID = 900, count = 1 } }
	state.savedDB = { version = 1, openAt = 2 }
	local ns = Mock.Login(state)
	Mock.Fire("LOOT_OPENED", false)
	ok(ns.PYB.IsShown(), "opened early")
	ok(ns.PYB.state.loot.early, "marked early")
	local f = _G.PackYerBagsFrame
	eq(f.cancel.label.text, "Just loot")
	ns.PYB.Cancel()
	eq(Mock.looted[1], 1, "looted without a delete")
	eq(#Mock.deleted, 0)
	ns.PYB.db.openAt = 1
	state.loot = { { itemID = 900, count = 1 } }
	Mock.Fire("LOOT_OPENED", false)
	ok(not ns.PYB.IsShown(), "two free is more than one")
end)

test("Quest givers: a note when the rewards won't fit, and Make room keeps the window until they do", function()
	local state = Mock.DefaultState()
	TightBags(state, 4, 0)
	Mock.Put(state, 0, 4, 804, 1, CLAW)
	local ns = Mock.Login(state)
	Shown("QuestFrame")
	Shown("QuestFrameRewardPanel")
	_G.GetQuestID = function()
		return 5
	end
	_G.GetNumQuestRewards = function()
		return 2
	end
	_G.GetNumQuestChoices = function()
		return 0
	end
	_G.GetNumQuestItems = function()
		return 1
	end
	_G.GetQuestItemLink = function(kind, i)
		return kind == "required" and "|Hitem:804::|h[Chipped Claw]|h" or ("|Hitem:" .. (950 + i) .. "::|h[Reward]|h")
	end
	_G.GetQuestItemInfo = function()
		return "x", 1, 1
	end
	Mock.Fire("QUEST_PROGRESS")
	Mock.Fire("QUEST_COMPLETE")
	local note = _G.PackYerBagsQuestNote
	ok(note and note.shown, "the note shows")
	has(note.text.text, "needs a free bag slot", "the claw handed in frees one of two")
	note.button.scripts.OnClick(note.button)
	ok(ns.PYB.IsShown(), "make room")
	eq(ns.PYB.state.loot.reason, "QUEST")
	eq(ns.PYB.state.loot.need, 1)
	ns.PYB.db.questSpace = false
	ns.PYB.UpdateQuestNote()
	ok(not note.shown, "setting off")
	_G.QuestFrame, _G.QuestFrameRewardPanel = nil, nil
end)

test("Full bags at a trade, a Need or Greed roll, or when a quest's item won't fit", function()
	local state = Mock.DefaultState()
	TightBags(state, 4, 1)
	local ns = Mock.Login(state)
	_G.GetTradeTargetItemInfo = function(i)
		return i <= 2 and "Thing" or nil
	end
	Mock.Fire("TRADE_SHOW")
	ok(ns.PYB.IsShown(), "two coming, one free")
	eq(ns.PYB.state.loot.reason, "TRADE")
	eq(ns.PYB.state.loot.need, 2)
	ns.PYB.Close()
	Mock.Put(state, 0, 4, 802, 1, SCALE)
	Mock.Fire("START_LOOT_ROLL", 1)
	eq(ns.PYB.state.loot.reason, "ROLL", "a roll with no room")
	ns.PYB.Close()
	state.loot = { { itemID = 802, count = 1 } }
	Mock.Fire("LOOT_OPENED", true)
	_G.GetGameMessageInfo = function(kind)
		return kind == 401 and "ERR_QUEST_FAILED_BAG_FULL_S" or "OTHER"
	end
	Mock.Fire("UI_ERROR_MESSAGE", 401, "Quest failed: Inventory is full.")
	eq(ns.PYB.state.loot.reason, "ACCEPT", "a quest's item, even with a corpse open")
	_G.GetGameMessageInfo, _G.GetTradeTargetItemInfo = nil, nil
	-- Mail: a failed take from the inbox names its item; a letter the game refused to send does not.
	ns.PYB.Close()
	Mock.Fire("MAIL_FAILED")
	ok(not ns.PYB.IsShown(), "a refused send with full bags offers nothing for deletion")
	Mock.Fire("MAIL_FAILED", 802)
	ok(ns.PYB.IsShown(), "an inbox item that did not fit")
	eq(ns.PYB.state.loot.reason, "MAIL")
end)

test("Auction prices from Auctionator, then auxForever, TradeSkillMaster, Auctioneer and AHDB", function()
	local state = Mock.DefaultState()
	Mock.Login(state)
	local K = Kit()
	_G.AuxForeverAPI = { GetLatestPrice = function(id)
		return id == 1 and 500 or nil, 2
	end }
	_G.TSM_API = { GetCustomPriceValue = function(source, key)
		return source == "DBMarket" and key == "i:2" and 700 or nil
	end }
	local p, age = K.AuctionPrice("PackYerBags", 1)
	eq(p, 500)
	eq(age, 2)
	eq((K.AuctionPrice("PackYerBags", 2)), 700, "TSM when aux has none")
	eq(K.AuctionPrice("PackYerBags", 3), nil)
	eq(table.concat(K.AuctionSources(), ","), "auxForever,TradeSkillMaster")
	_G.AucAdvanced = { API = { GetMarketValue = function(item)
		return tonumber(tostring(item):match("%d+")) == 3 and 900 or nil, 5, 2
	end } }
	_G.GetServerTime = function()
		return 1000000
	end
	_G.AuctionDB = { PlayerHouse = function()
		return "Horde"
	end, LastPrice = function(_, id)
		return id == 4 and { 1000000 - 86400 * 2 - 5, 1100, 1500, 3 } or nil
	end }
	local market, unknown = K.AuctionPrice("PackYerBags", 3)
	eq(market, 900, "Auctioneer's market value")
	eq(unknown, nil, "Auctioneer has no age")
	local lowest, days = K.AuctionPrice("PackYerBags", 4)
	eq(lowest, 1100, "AHDB's lowest price")
	eq(days, 2)
	eq(table.concat(K.AuctionSources(), ","), "auxForever,TradeSkillMaster,Auctioneer,AHDB")
	_G.AuxForeverAPI, _G.TSM_API, _G.AucAdvanced, _G.AuctionDB = nil, nil, nil, nil
	_G.GetServerTime = nil
end)

test("The minimap tooltip and the status page say how many bag slots are free", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	local ns = Mock.Login(state)
	local lines = {}
	local tip = { AddLine = function(_, text)
		lines[#lines + 1] = text
	end }
	ns.PYB.FillTooltip(tip)
	has(table.concat(lines, "\n"), "Free bag slots: 25")
	has(table.concat(ns.PYB.StatusLines(), "\n"), "vendor prices only")
end)

test("Controller: with the gamepad interface on, the window joins its navigation while open", function()
	local state = Mock.DefaultState()
	Mock.Put(state, 0, 1, 802, 1, SCALE)
	local shown, hidden = 0, 0
	state.savedDB = { version = 1 }
	local ns = Mock.Login(state)
	_G.GamepadMode = { FrameControlsManager = {
		FrameShown = function()
			shown = shown + 1
		end,
		FrameHidden = function()
			hidden = hidden + 1
		end,
	} }
	_G.InputUtil = { IsGamepadUIEnabled = function()
		return true
	end }
	local f = CreateFrame("Frame")
	f.HookScript = function(self, script, fn)
		self.scripts[script] = fn
	end
	ns.PYB.Gamepad.Register(f)
	f:Show()
	f.scripts.OnShow(f)
	eq(shown, 1, "joined")
	f:Hide()
	eq(hidden, 1, "left")
	_G.GamepadMode, _G.InputUtil = nil, nil
end)

-- -------------------------------------------------------------------- the look of the menus

-- A settings window with two pages for the look tests: opts over the usual ones.
local function LookWindow(K, name, db, opts)
	local spec = { name = name, db = function()
		return db
	end, header = { text = name }, defaults = { box = true }, pages = {
		{ key = "one", label = "One", build = function(page)
			page:Section("First")
			page:Toggle("box", "A box")
		end },
		{ key = "two", label = "Two", build = function(page)
			page:Section("Second")
			page:Toggle("other", "Another box")
		end },
	} }
	for k, v in pairs(opts or {}) do
		spec[k] = v
	end
	return K.NewSettings(spec)
end

-- How many rows named label the page has.
local function RowsNamed(page, label)
	local n = 0
	for _, row in ipairs(page.index) do
		if row.label == label then
			n = n + 1
		end
	end
	return n
end

-- True when color is made of these three numbers.
local function IsColor(color, r, g, b)
	return math.abs(color[1] - r) < 0.001 and math.abs(color[2] - g) < 0.001 and math.abs(color[3] - b) < 0.001
end

test("look: WoW Forever is the default, and nothing is saved until a player chooses", function()
	Mock.Login(Mock.DefaultState())
	Mock.Fire("PLAYER_ENTERING_WORLD")
	local K, db = Kit(), {}
	eq(K.Look(), "forever")
	ok(IsColor(K.COLORS.bg, 0.095, 0.072, 0.050), "the kit's own colors")
	local S = LookWindow(K, "LookDefault", db)
	S:Open("one")
	eq(db.menuLook, nil, "opening a window saves no look")
	eq(K.SetLook("nonsense"), false, "a look that does not exist is refused")
	eq(K.Look(), "forever")
	S:Close()
end)

test("look: the choice is on the first page, once, and out of the way of the page's own settings", function()
	Mock.Login(Mock.DefaultState())
	local K, db = Kit(), { box = false }
	local S = LookWindow(K, "LookRow", db)
	S:Open("one")
	eq(RowsNamed(S.pages.one, "Menu look"), 1)
	eq(#S.pages.one.sections, 1, "the list on the left names the page's own sections only")
	S:Select("two")
	eq(RowsNamed(S.pages.two, "Menu look"), 0, "not on the other pages")
	S:Select("one")
	S:Refresh()
	eq(RowsNamed(S.pages.one, "Menu look"), 1, "still once")
	local hits = S:Find("menu look")
	eq(#hits, 1, "search finds it")
	eq(hits[1].key, "one")
	K.SetLook("forever")
	S:ResetPage()
	eq(db.box, true, "Reset page resets the page")
	eq(K.Look(), "forever", "but not the look")
	S:Close()
	local off = LookWindow(K, "LookRowOff", {}, { lookPage = false })
	off:Open("one")
	eq(RowsNamed(off.pages.one, "Menu look"), 0, "a window can go without it")
	off:Close()
	local moved = LookWindow(K, "LookRowMoved", {}, { lookPage = "two" })
	moved:Open("two")
	eq(RowsNamed(moved.pages.two, "Menu look"), 1, "or name the page for it")
	eq(RowsNamed(moved.pages.one or { index = {} }, "Menu look"), 0)
	moved:Close()
end)

test("look: the footer's button swaps the look from any page", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	K.SetLook("night")
	local S = LookWindow(K, "LookFooter", {})
	S:Open("two")
	S.lookButton.scripts.OnClick(S.lookButton)
	Mock.RunTimers()
	eq(K.Look(), "forever")
	eq(S.current, "two", "still on the same page")
	S.lookButton.scripts.OnClick(S.lookButton)
	Mock.RunTimers()
	eq(K.Look(), "night", "and back")
	S:Close()
	local off = LookWindow(K, "LookFooterOff", {}, { lookPage = false })
	off:Open("one")
	eq(off.lookButton, nil, "a window can go without it")
	off:Close()
end)

test("look: a click on the row changes it, the last of several quick clicks counts", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	K.SetLook("night")
	local S = LookWindow(K, "LookClick", {})
	S:Open("one")
	Mock.RunTimers()
	local steps = S.pages.one.lookRow.steps
	steps[2].scripts.OnClick(steps[2])
	eq(K.Look(), "night", "waits until the click is over")
	Mock.RunTimers()
	eq(K.Look(), "forever")
	steps = S.pages.one.lookRow.steps
	steps[1].scripts.OnClick(steps[1])
	steps[1].scripts.OnClick(steps[1])
	Mock.RunTimers()
	eq(K.Look(), "forever", "there and back again")
	S:Close()
end)

test("look: a switch keeps the window open, on its page, at its size and place", function()
	Mock.Login(Mock.DefaultState())
	local K, hidden, errors = Kit(), 0, {}
	K.SetLook("night")
	local S = LookWindow(K, "LookLive", {}, { onHide = function()
		hidden = hidden + 1
	end, onError = function(text)
		errors[#errors + 1] = text
	end })
	S:Open("two")
	local old, pages = S.frame, S.pages
	old.GetWidth = function()
		return 901
	end
	old.GetHeight = function()
		return 702
	end
	old.GetPoint = function()
		return "TOPLEFT", nil, "BOTTOMLEFT", 33, 744
	end
	K.SetLook("forever")
	Mock.RunTimers()
	eq(table.concat(errors, "; "), "")
	ok(S.frame ~= old, "built again")
	ok(not old:IsShown(), "the old frames are gone from the screen")
	ok(S:IsShown(), "still open")
	eq(S.current, "two", "on the same page")
	eq(S.frame.sized[1], 901, "as wide")
	eq(S.frame.sized[2], 702, "as high")
	local spot = S.frame.anchors[#S.frame.anchors]
	eq(spot[1], "TOPLEFT")
	eq(spot[4], 33, "in the same place")
	eq(spot[5], 744)
	eq(S.pages, pages, "an addon that kept the pages table still has the right one")
	eq(_G.LookLive, S.frame, "the global name is the window on screen")
	local listed = 0
	for _, name in ipairs(UISpecialFrames) do
		if name == "LookLive" then
			listed = listed + 1
		end
	end
	eq(listed, 1, "Escape closes it, listed once")
	S:Close()
	K.SetLook("night")
	ok(not S:IsShown(), "a closed window stays closed")
	S:Open("one")
	ok(S:IsShown(), "and opens in the new look")
	eq(S.current, "one")
	S:Close()
end)

test("look: colors change in the tables addons already hold, an addon's own palette too", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	K.SetLook("night")
	local held, window, gold = K.COLORS, K.COLORS.bg, { unpack(K.COLORS.gold) }
	local own = { gold = { 0.1, 0.9, 0.1 }, special = { 0.3, 0.4, 0.5 } }
	local S = LookWindow(K, "LookColors", {}, { colors = own })
	S:Open("one")
	local before = { unpack(window) }
	K.SetLook("forever")
	eq(K.COLORS, held, "the same table")
	eq(K.COLORS.bg, window, "with the same colors in it")
	ok(not IsColor(window, before[1], before[2], before[3]), "that now have other values")
	ok(IsColor(own.gold, unpack(K.COLORS.gold)), "the game's gold over the addon's own")
	ok(IsColor(own.special, 0.3, 0.4, 0.5), "a color only the addon knows is left alone")
	K.SetLook("night")
	ok(IsColor(window, unpack(before)), "back as it was")
	ok(IsColor(K.COLORS.gold, unpack(gold)))
	ok(IsColor(own.gold, 0.1, 0.9, 0.1), "the addon's own too")
	S:Close()
end)

test("look: panels, their buttons and text windows follow without being built again", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	K.SetLook("night")
	local pressed = 0
	local P = K.NewPanel({ name = "LookPanel", title = "Panel", width = 400, height = 300, buttons = {
		{ "Do it", 80, function()
			pressed = pressed + 1
		end, primary = true },
	} })
	local flat = K.FlatButton(P.body, "Flat", 90, function()
		pressed = pressed + 1
	end)
	local calls = 0
	K.OnLook(flat, function()
		calls = calls + 1
	end)
	P:Show()
	local T = K.NewTextWindow("LookText")
	T:Show("Text", "some text")
	local frame, text, label = P.frame, T.frame, flat.label
	K.SetLook("forever")
	eq(P.frame, frame, "the same panel")
	ok(P.frame:IsShown() and T.frame:IsShown(), "both still open")
	eq(T.frame, text)
	eq(flat.label, label, "addons reach the same label")
	eq(label.text, "Flat")
	flat.scripts.OnClick(flat)
	eq(pressed, 1, "the button still works")
	eq(calls, 1, "an addon can follow the look itself")
	K.SetLook("night")
	eq(calls, 2)
end)

test("look: the choice is saved with every addon of the family and comes back at login", function()
	local state = Mock.DefaultState()
	local ns = Mock.Login(state)
	local K, other, late = Kit(), {}, nil
	K.RegisterSuite({ key = "LookOther", title = "Other", open = function() end, db = function()
		return other
	end })
	-- An addon whose saved settings are not there yet is no trouble.
	K.RegisterSuite({ key = "LookLate", title = "Late", open = function() end, db = function()
		return late
	end })
	K.SetLook("night")
	eq(ns.PYB.db.menuLook.look, "night")
	eq(other.menuLook.look, "night")
	eq(other.menuLook.at, ns.PYB.db.menuLook.at, "the same choice")
	late = {}
	K.SyncLook()
	eq(late.menuLook.look, "night", "a late one gets it as well")
	-- The next login: a new kit, only the saved settings are left.
	state.savedDB = ns.PYB.db
	Mock.Login(state)
	ok(Kit() ~= K, "a new session")
	eq(Kit().Look(), "forever", "before the first loading screen is over")
	Mock.Fire("PLAYER_ENTERING_WORLD")
	eq(Kit().Look(), "night")
end)

test("look: of several saved choices the newest wins, damaged ones are ignored", function()
	Mock.Login(Mock.DefaultState())
	local K = Kit()
	local old = { menuLook = { look = "forever", at = 100 } }
	local new = { menuLook = { look = "night", at = 200 } }
	local broken = { menuLook = { look = "pink", at = 900 } }
	local text = { menuLook = "forever" }
	for i, db in ipairs({ old, new, broken, text }) do
		K.RegisterSuite({ key = "LookSaved" .. i, title = "Saved", open = function() end, db = function()
			return db
		end })
	end
	K.SyncLook()
	eq(K.Look(), "night", "an addon that was switched off does not bring its old choice back")
	eq(old.menuLook.look, "night")
	eq(old.menuLook.at, 200)
	eq(broken.menuLook.look, "night", "put right")
	eq(text.menuLook.look, "night")
	-- A clock set back: the choice made now still counts as the newest.
	new.menuLook.at = os.time() + 1000000
	K.SyncLook()
	K.SetLook("forever")
	ok(new.menuLook.at > os.time() + 1000000, "later than the choice before it")
	eq(new.menuLook.look, "forever")
	K.SyncLook()
	eq(K.Look(), "forever")
end)

test("look: PackYerBags' own menu opens in both looks, every page", function()
	local ns = Mock.Login(Mock.DefaultState())
	local K = Kit()
	local S = K.SuiteEntry("PackYerBags").window()
	local errors = {}
	S.onError = function(text)
		errors[#errors + 1] = text
	end
	S:Open()
	for _, look in ipairs({ "forever", "night" }) do
		for _, def in ipairs(S.defs) do
			if def.key then
				S:Select(def.key)
				K.SetLook(look == "night" and "forever" or "night")
				K.SetLook(look)
				Mock.RunTimers()
				eq(S.current, def.key)
				ok(S:IsShown())
			end
		end
	end
	eq(table.concat(errors, "; "), "")
	eq(ns.PYB.db.menuLook.look, "night")
	S:Close()
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	os.exit(1)
end
