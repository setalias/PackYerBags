-- PackYerBags: shared table, saved settings, the log, events and start-up.
--
-- PackYerBags ships two ways: as its own addon (folder PackYerBags, saved in PackYerBagsDB) and
-- bundled inside BagsNasty (folder BagsNasty\Libs\PackYerBags, saved in BagsNastyDB.pyb).
-- Every file keeps its state in ns.PYB, so the bundled copy never touches BagsNasty's own
-- names. Only one copy runs: when the standalone addon is loaded it wins, and the bundled copy
-- stays asleep. The running copy publishes itself as the global PackYerBags.
-- Nothing reads the game at file scope.

local ADDON, ns = ...
local Kit = LibStub("ForeverKit-1")

local PYB = ns.PYB or {}
ns.PYB = PYB

PYB.NAME = "PackYerBags"
PYB.ADDON = ADDON -- the folder this copy loaded from ("PackYerBags" or "BagsNasty")
PYB.standalone = ADDON == "PackYerBags"
PYB.DB_VERSION = 1
-- Where PackYerBags' own textures live in this copy.
PYB.MEDIA = PYB.standalone and "Interface\\AddOns\\PackYerBags\\media\\"
	or ("Interface\\AddOns\\" .. ADDON .. "\\Libs\\PackYerBags\\media\\")
PYB.ICON = "Interface\\Icons\\INV_Misc_Bag_08"

-- -------------------------------------------------------------------- saved settings

-- Every saved setting and its default.
PYB.DEFAULTS = {
	enabled = true, -- offer a swap when bags are full while looting
	makeRoom = true, -- also when a quest reward, mail or purchase won't fit
	lootMove = true, -- the game's loot window can be dragged and opens where it was left
	-- What can be offered. Gear by quality (0 grey to 3 blue; epic and up never).
	gear0 = true,
	gear1 = true,
	gear2 = false,
	gear3 = false,
	gearDungeon = false, -- gear only inside dungeons and raids
	tradeGoods = true, -- white trade goods and cooking materials
	consumables = true, -- white food, drink, potions, scrolls
	dump = true, -- grey junk and items BagsNasty says to Sell or Trash
	dumpRare = false, -- also blue (non-gear) items BagsNasty says to Sell or Trash
	dumpFaire = false, -- also Darkmoon Faire turn-ins (paws, tails, crafted ticket goods)
	scale = 1, -- swap window size (0.5 to 1.5)
	choices = 3, -- how many bag items the window offers (1 to 10)
	upgrades = true, -- mark Pawn gear upgrades (scales in pawn1 / pawn2)
	minimapHide = false,
}

-- BagsNasty 2.0's flat setting names -> PackYerBags' own.
PYB.FROM_BAGSNASTY = {
	pack = "enabled",
	packMakeRoom = "makeRoom",
	lootMove = "lootMove",
	packGear0 = "gear0",
	packGear1 = "gear1",
	packGear2 = "gear2",
	packGear3 = "gear3",
	packGearDungeon = "gearDungeon",
	packTradeGoods = "tradeGoods",
	packConsumables = "consumables",
	packDump = "dump",
	packScale = "scale",
	packUpgrades = "upgrades",
	packPawn1 = "pawn1",
	packPawn2 = "pawn2",
	packNever = "never",
	packPoint = "point",
	lootPoint = "lootPoint",
}

-- A deep copy of a saved value.
local function Copy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = Copy(v)
	end
	return out
end

-- PackYerBags' settings as BagsNasty kept them: its own table (BagsNastyDB.pyb, from a
-- BagsNasty with PackYerBags bundled), else BagsNasty 2.0's flat pack* settings and each
-- character's skill-up materials. nil when BagsNasty has none (or is not loaded).
function PYB.FromBagsNasty(bn)
	if type(bn) ~= "table" then
		return nil
	end
	if type(bn.pyb) == "table" then
		return Copy(bn.pyb)
	end
	local out, found = {}, false
	for from, to in pairs(PYB.FROM_BAGSNASTY) do
		if bn[from] ~= nil then
			out[to] = Copy(bn[from])
			found = true
		end
	end
	for key, record in pairs(type(bn.chars) == "table" and bn.chars or {}) do
		if type(record) == "table" and type(record.skillMats) == "table" then
			out.chars = out.chars or {}
			out.chars[key] = { skillMats = Copy(record.skillMats) }
			found = true
		end
	end
	return found and out or nil
end

-- Fills in missing settings. A table from an unknown format is set aside (kept under
-- `previous`) rather than read, so a bad file can never break loading.
local function Prepare(db)
	if type(db) ~= "table" then
		db = {}
	end
	if db.version ~= nil and db.version ~= PYB.DB_VERSION then
		db = { previous = db }
	end
	db.version = PYB.DB_VERSION
	for key, value in pairs(PYB.DEFAULTS) do
		if db[key] == nil then
			db[key] = value
		end
	end
	if type(db.never) ~= "table" then
		db.never = {}
	end
	return db
end

-- The standalone addon's settings (PackYerBagsDB). The first time, PackYerBags' settings and
-- never-offer list come over from BagsNasty when it is loaded.
function PYB.InitStandaloneDB()
	local db = PackYerBagsDB
	if type(db) ~= "table" then
		db = PYB.FromBagsNasty(BagsNastyDB) or {}
		db.importedFromBagsNasty = next(db) ~= nil or nil
	end
	PackYerBagsDB = Prepare(db)
	PYB.db = PackYerBagsDB
	return PYB.db
end

-- The bundled copy's settings, inside BagsNasty's (host.pyb). The first time, BagsNasty 2.0's
-- flat pack* settings move in.
function PYB.InitHostedDB(host)
	if type(host.pyb) ~= "table" then
		host.pyb = PYB.FromBagsNasty(host) or {}
	end
	host.pyb = Prepare(host.pyb)
	PYB.db = host.pyb
	return PYB.db
end

-- This character's saved record (skill-up materials), or nil before the game knows who it is.
function PYB.CharRecord()
	local key = Kit.CharacterKey()
	local db = PYB.db
	if not key or not db then
		return nil
	end
	db.chars = type(db.chars) == "table" and db.chars or {}
	db.chars[key] = type(db.chars[key]) == "table" and db.chars[key] or {}
	return db.chars[key]
end

-- -------------------------------------------------------------------- log and chat

local PREFIX = "|cffffd100PackYerBags:|r "

-- A chat line with the PackYerBags prefix. Only for answers to typed commands.
function PYB.Print(message)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. message)
end

-- Adds a line to the log (/pyb log). Swaps and errors go here instead of chat.
function PYB.Log(message)
	Kit.Log(PYB.db, message)
end

-- Records an error in the log.
function PYB.Fault(text)
	PYB.lastError = text
	PYB.Log("Error: " .. text)
end

-- Turns all of PackYerBags on or off: the swap window and the loot window dragging.
function PYB.SetEnabled(on)
	PYB.db.enabled = on and true or false
	if not on and PYB.Close then
		PYB.Close()
	end
	PYB.Changed()
end

-- Listeners told when a setting changes, so open settings windows reload (PYB.Changed).
PYB.watchers = PYB.watchers or {}

-- Reloads every open settings page that shows PackYerBags' settings.
function PYB.Changed()
	for _, fn in ipairs(PYB.watchers) do
		pcall(fn)
	end
end

-- -------------------------------------------------------------------- BagsNasty

-- True when BagsNasty is installed and gives verdicts (BagsNastyAPI.Verdict).
function PYB.BagsNastyJudges()
	local api = _G.BagsNastyAPI
	return type(api) == "table" and type(api.Verdict) == "function"
end

-- Who judges items: BagsNasty when installed (BagsNastyAPI), else PackYerBags' own copy of
-- BagsNasty's engine once it runs (Brain.lua), else nobody (nil): then only the game's own
-- flags count.
function PYB.Judge()
	if PYB.BagsNastyJudges() then
		return _G.BagsNastyAPI
	end
	local brain = PYB.Brain
	if type(brain) == "table" and brain.active then
		return brain
	end
	return nil
end

-- BagsNasty's verdict for an item ({ action = "DISCARD" | "VENDOR" | "KEEP" | ... }), from
-- BagsNasty or PackYerBags' copy of its engine (PYB.Judge), else nil.
function PYB.Verdict(itemID)
	local judge = PYB.Judge()
	if judge then
		local ok, verdict = pcall(judge.Verdict, itemID)
		return ok and type(verdict) == "table" and verdict or nil
	end
	return nil
end

-- Has BagsNasty judged this item in its latest scan? Without BagsNasty's verdicts (not installed,
-- or 2.0 with none) PackYerBags' own rules decide, so always true. A BagsNasty that can say
-- (BagsNastyAPI.Judged) is asked. Otherwise false while BagsNasty may still be catching up with a
-- bag or quest change (PYB.settling): an item it has not judged yet is never offered.
function PYB.Judged(itemID)
	local api = PYB.Judge()
	if not api then
		return true
	end
	if type(api.Judged) == "function" then
		local ok, judged = pcall(api.Judged, itemID)
		return ok and judged == true
	end
	return not PYB.settling
end

-- Events after which BagsNasty scans again (its RESCAN_EVENTS, plus a quest accepted). Its scan
-- runs half a second after the last one, and waits while in combat.
PYB.RESCAN_EVENTS = { "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
	"QUEST_REMOVED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }
PYB.SETTLE = 1 -- seconds after the last of those before BagsNasty's verdicts count again
PYB.settling = false
local settleToken = 0

-- A bag or quest change: BagsNasty's verdicts may be out of date until it has scanned again.
-- An open window is redone at once, so it shows the wait.
function PYB.Unsettle()
	local was = PYB.settling
	PYB.settling = true
	if not was and PYB.OnVerdictsChanged then
		PYB.OnVerdictsChanged()
	end
	settleToken = settleToken + 1
	local token = settleToken
	C_Timer.After(PYB.SETTLE, function()
		-- One more step, so this always runs after BagsNasty's own scan timer.
		C_Timer.After(0, function()
			if token == settleToken then
				PYB.Settle()
			end
		end)
	end)
end

-- BagsNasty has had time to scan: its verdicts count again and an open window is redone. It
-- does not scan in combat, so this waits for combat to end.
function PYB.Settle()
	if Kit.InCombat() then
		return -- combat's end unsettles again (PYB.WatchBagsNasty)
	end
	PYB.settling = false
	if PYB.OnVerdictsChanged then
		PYB.OnVerdictsChanged()
	end
end

-- Follows the changes BagsNasty rescans for, so PackYerBags knows when its verdicts may be old.
-- Also waits for BagsNasty's first scan after login.
function PYB.WatchBagsNasty()
	for _, event in ipairs(PYB.RESCAN_EVENTS) do
		PYB.On(event, PYB.Unsettle)
	end
	PYB.On("PLAYER_REGEN_ENABLED", function()
		if PYB.settling then
			PYB.Unsettle()
		end
	end)
	PYB.Unsettle()
end

-- True when the player marked the item "always keep" in BagsNasty.
function PYB.AlwaysKept(itemID)
	local api = _G.BagsNastyAPI
	if type(api) ~= "table" or type(api.IsKept) ~= "function" then
		api = PYB.Judge()
	end
	if api and type(api.IsKept) == "function" then
		local ok, kept = pcall(api.IsKept, itemID)
		return ok and kept == true
	end
	return false
end

-- True when BagsNasty (any version) is loaded.
function PYB.HasBagsNasty()
	return not PYB.standalone or Kit.IsAddOnLoaded("BagsNasty") -- the bundled copy runs inside it
end

-- BagsNasty 2.0 has its own Pack Yer Bags built in (no BagsNastyAPI yet). Two copies would
-- open two windows, so the standalone addon switches the built-in one off. Returns true when
-- it did.
function PYB.QuietOldBagsNasty()
	if not PYB.standalone or _G.BagsNastyAPI ~= nil or type(_G.BagsNasty_PackConfirm) ~= "function" then
		return false
	end
	local bn = BagsNastyDB
	if type(bn) ~= "table" or bn.pack == false then
		return false
	end
	bn.pack = false
	PYB.Log("BagsNasty's built-in Pack Yer Bags is switched off: this addon runs it now. "
		.. "Update BagsNasty to get rid of the old copy.")
	return true
end

-- -------------------------------------------------------------------- start-up

PYB.On = Kit.NewEvents(function(text)
	PYB.Fault(text)
end)

-- Starts the copy that runs: settings, the swap window's events, options, slash command.
local function Start()
	PYB.running = true
	_G.PackYerBags = PYB
	for _, setup in ipairs({ PYB.WatchBagsNasty, PYB.Setup, PYB.SetupOptions }) do
		local ok, err = pcall(setup)
		if not ok then
			PYB.Fault("setup: " .. tostring(err))
		end
	end
end

-- The standalone addon starts at login.
if PYB.standalone then
	PYB.On("PLAYER_LOGIN", function()
		PYB.InitStandaloneDB()
		PYB.QuietOldBagsNasty()
		Start()
		-- Without BagsNasty, its engine runs here unseen (Brain.lua).
		if PYB.Brain then
			local ok, err = pcall(PYB.Brain.Start)
			if not ok then
				PYB.Fault("decisions: " .. tostring(err))
			end
		end
	end)
end

-- BagsNasty calls this at login with its saved settings. The bundled copy starts only when the
-- standalone addon is not loaded. Returns true when it started.
function PYB.StartBundled(host)
	if PYB.standalone or PYB.running or Kit.IsAddOnLoaded("PackYerBags") then
		return false
	end
	PYB.InitHostedDB(host)
	Start()
	return true
end
