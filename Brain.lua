-- Brain: BagsNasty's decision engine, running unseen inside PackYerBags when BagsNasty is not
-- installed. PackYerBags then makes the same keep-or-dump calls BagsNasty would (finished quest
-- leftovers, quest starters, summoning items, keys, items QuestieDB does not know...), without
-- any of BagsNasty's tooltips, windows or bag marks.
--
-- The engine files in Libs/BagsNastyEngine are an exact copy of BagsNasty's (Compat, Scanner,
-- ItemData, QuestData, Learn, HandData, Engine, Assess, Marks), synced from the BagsNasty repository by its
-- tools/sync-to-packyerbags.sh and never edited here. This file is their host: it gives them the
-- helpers, saved table, events and scan scheduler BagsNasty's Core.lua gives them there, and
-- answers PackYerBags with the same three questions BagsNastyAPI answers (Verdict, Judged,
-- IsKept).
--
-- With BagsNasty installed (BagsNastyAPI.Verdict exists) the brain never starts: BagsNasty is
-- the authority. The bundled copy of PackYerBags inside BagsNasty does not load these files.
-- QuestieDB is read at runtime when installed; none of its data is bundled.

local _, ns = ...
local PYB = ns.PYB
local Kit = LibStub("ForeverKit-1")

local Brain = { active = false }
PYB.Brain = Brain

-- -------------------------------------------------------------------- helpers (BagsNasty Core)

ns.IsSecret = Kit.IsSecret
ns.Known = Kit.Known
ns.Number = Kit.Number
ns.String = Kit.String
ns.InCombat = Kit.InCombat
ns.Now = Kit.Now
ns.PlainText = Kit.PlainText

-- Text with the game's color codes taken out.
function ns.StripColors(text)
	return Kit.StripColors(text)
end

-- How many entries a table has (any keys).
function ns.Count(t)
	local n = 0
	for _ in pairs(t or {}) do
		n = n + 1
	end
	return n
end

-- The engine settings BagsNasty saves, at BagsNasty's defaults (PackYerBags shows no setting
-- for them).
ns.DEFAULTS = {
	outleveledThreshold = 10, -- grey (low level) quests read Maybe; same as BagsNasty
	auction = true, -- Auctionator prices count
}

-- The engine's notes go to PackYerBags' log (/pyb log), only while the brain runs.
function ns.Log(message)
	if Brain.active then
		PYB.Log(message)
	end
end

-- An engine error, in PackYerBags' log.
function ns.Fault(text)
	PYB.Fault("decisions: " .. tostring(text))
end

-- BagsNasty's /bn debug lines: not shown here.
function ns.Debug() end

-- Game events, through PackYerBags' own event hub.
function ns.On(event, handler)
	PYB.On(event, handler)
end

-- This character's record in the brain's saved table (bank copy, quest log learnings).
function ns.CharRecord(key)
	key = key or (ns.snapshot and ns.snapshot.characterKey)
	if not key or not ns.db then
		return nil
	end
	ns.db.chars = type(ns.db.chars) == "table" and ns.db.chars or {}
	local chars = ns.db.chars
	if chars[key] == nil then
		-- Saved before the key carried the surname ("Name-?"): the record moves to the full key.
		local old = (key:match("^([^%-]+)%-") or "") .. "-?"
		if old ~= key and chars[old] ~= nil then
			chars[key], chars[old] = chars[old], nil
		end
	end
	chars[key] = type(chars[key]) == "table" and chars[key] or {}
	return chars[key]
end

-- Messages between engine modules (not game events).
local listeners = {}

-- Calls fn(...) whenever a module sends message with ns.Notify.
function ns.Listen(message, fn)
	listeners[message] = listeners[message] or {}
	table.insert(listeners[message], fn)
end

-- Tells every listener; each runs under pcall.
function ns.Notify(message, ...)
	for _, fn in ipairs(listeners[message] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok then
			ns.Fault(message .. ": " .. tostring(err))
		end
	end
end

-- -------------------------------------------------------------------- scans

local SCAN_DELAY = 0.5 -- seconds; bag and quest events come in bursts

local scanState = { queued = false, waitingForCombat = false, stale = true, token = 0 }
ns.scanState = scanState

-- Judges the bags now, unless the player is in combat: then after combat.
function ns.ScanNow()
	if not Brain.active then
		return nil
	end
	if ns.InCombat() then
		scanState.waitingForCombat = true
		return nil
	end
	scanState.queued = false
	scanState.waitingForCombat = false
	scanState.stale = false
	local snapshot = ns.Scanner.Build()
	local ok, err = pcall(ns.Assess.Run, snapshot)
	if not ok then
		ns.Fault("assessment: " .. tostring(err))
	end
	ns.snapshot = snapshot
	ns.Notify("SNAPSHOT_UPDATED", snapshot)
	if type(PYB.OnVerdictsChanged) == "function" then
		local okWindow, why = pcall(PYB.OnVerdictsChanged)
		if not okWindow then
			ns.Fault("window: " .. tostring(why))
		end
	end
	return snapshot
end

-- Asks for a scan soon. Many requests in a short burst become one scan. reason: the event or
-- the engine's word for why (Assess.NoteRescan: only some reasons hold the verdicts meanwhile).
function ns.RequestScan(reason)
	if not Brain.active then
		return
	end
	ns.Assess.NoteRescan(scanState, reason)
	if ns.InCombat() then
		scanState.waitingForCombat = true
		return
	end
	scanState.token = scanState.token + 1
	local token = scanState.token
	scanState.queued = true
	C_Timer.After(SCAN_DELAY, function()
		if token == scanState.token then
			ns.ScanNow()
		end
	end)
end

-- Events that change what the player carries or what the quest log asks for (BagsNasty's).
Brain.RESCAN_EVENTS = {
	"BAG_UPDATE_DELAYED",
	"QUEST_LOG_UPDATE",
	"QUEST_TURNED_IN",
	"QUEST_REMOVED",
	"PLAYER_LEVEL_UP",
	"SKILL_LINES_CHANGED",
	"PLAYERBANKSLOTS_CHANGED",
}

-- The brain's saved table: PackYerBagsDB.brain, with BagsNasty's engine defaults filled in.
local function BrainDB()
	local db = PYB.db
	if type(db.brain) ~= "table" then
		db.brain = {}
	end
	local brain = db.brain
	for key, value in pairs(ns.DEFAULTS) do
		if type(brain[key]) ~= type(value) then
			brain[key] = value
		end
	end
	if brain.chars ~= nil and type(brain.chars) ~= "table" then
		brain.chars = nil
	end
	return brain
end

-- Starts the brain at login, only in the standalone addon and only without BagsNasty. Returns
-- true when it started.
function Brain.Start()
	if Brain.active or not PYB.standalone or PYB.BagsNastyJudges() or not ns.Assess then
		return false
	end
	ns.db = BrainDB()
	Brain.active = true
	for _, event in ipairs(Brain.RESCAN_EVENTS) do
		ns.On(event, function(e)
			ns.RequestScan(e)
		end)
	end
	-- An item the client had not loaded yet has arrived: rescan when the last scan waited on it.
	ns.On("GET_ITEM_INFO_RECEIVED", function(_, itemID)
		local snap = ns.snapshot
		if snap and snap.waiting and itemID and snap.waiting[itemID] then
			ns.RequestScan("item data")
		end
	end)
	ns.On("BANKFRAME_OPENED", function()
		ns.bankOpen = true
		ns.RequestScan("bank opened")
	end)
	ns.On("BANKFRAME_CLOSED", function()
		ns.bankOpen = false
	end)
	ns.On("PLAYER_REGEN_ENABLED", function()
		if scanState.waitingForCombat then
			scanState.waitingForCombat = false
			ns.RequestScan("after combat")
		end
	end)
	ns.Notify("LOGIN")
	ns.RequestScan("login")
	return true
end

-- -------------------------------------------------------------------- what PackYerBags asks

-- The engine's result for an item from the last scan ({ action = "DISCARD" | "VENDOR" |
-- "KEEP" | ... }), or nil. Same as BagsNastyAPI.Verdict.
function Brain.Verdict(itemID)
	local a = ns.snapshot and ns.snapshot.assessment
	return a and a.byItem and a.byItem[itemID] or nil
end

-- True when the last scan looked at this item and nothing since could have changed its verdict
-- (a quest taken or dropped, a level, quest data still loading). As BagsNastyAPI.Judged.
function Brain.Judged(itemID)
	return ns.Assess.Judged(itemID)
end

-- Judges the bags right now instead of after the usual short wait. Not in combat. True when it
-- scanned. As BagsNastyAPI.ScanNow.
function Brain.ScanNow()
	return ns.ScanNow() ~= nil
end

-- True when the item is on the engine's always sell list (empty unless filled elsewhere).
function Brain.IsSold(itemID)
	return ns.Assess ~= nil and ns.Assess.SellMarked ~= nil and ns.Assess.SellMarked(itemID) == true
end

-- True when the item is on the engine's always keep list (empty unless filled elsewhere).
function Brain.IsKept(itemID)
	return ns.Assess ~= nil and ns.Assess.Marked(itemID) == true
end
