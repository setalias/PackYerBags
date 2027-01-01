-- Engine: decides what to do with an item. Pure: it reads only the item facts and the context it
-- is handed (quest facts, the quest log, the character, settings) and never calls the game, so
-- every rule is testable without a client.
--
--   Engine.Assess(item, ctx, settings) -> assessment
--
-- Rules add reason codes. A reason can propose an action and can veto getting rid of the item.
-- After all rules ran, vetoes remove VENDOR and DISCARD, and the most protective action left
-- wins: KEEP > TOOL > USE > REVIEW > VENDOR > DISCARD. A new rule can only add a proposal or a veto, so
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

Engine.ORDER = { "KEEP", "TOOL", "USE", "REVIEW", "VENDOR", "DISCARD" }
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

local Data = ns.HandData
-- The hand-checked lists (HandData.lua), under the names the rules and the tools use.
Engine.RETIRED = Data.RETIRED
Engine.HAND = Data.HAND
Engine.PROTECTED = Data.PROTECTED
Engine.KEPT_FOR = Data.KEPT_FOR
Engine.TOOLS = Data.TOOLS
Engine.QUEST_GEAR = Data.QUEST_GEAR
Engine.REWARD_NOTES = Data.REWARD_NOTES
Engine.TURNIN_REWARD_NOTES = Data.TURNIN_REWARD_NOTES
Engine.SEASONAL_QUESTS = Data.SEASONAL_QUESTS
Engine.TURNIN_NEEDS = Data.TURNIN_NEEDS
local EVENT_SORTS = Data.EVENT_SORTS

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

-- The quest a repeatable quest is a step of (QuestieDB's parentQuest), or nil: when it has none,
-- when QuestieDB does not know the parent, or when the parent itself repeats.
function Engine.StepOf(q, ctx)
	if not Nonzero(q.parentQuest) then
		return nil
	end
	local parent = ctx.Quest(q.parentQuest)
	if not parent or not parent.inDB or HasBit(parent.specialFlags, SPECIAL_REPEATABLE) then
		return nil
	end
	return parent
end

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
		-- A step of another quest (hand Unbagwa a Gorilla Fang to call Mokk, for Stranglethorn
		-- Fever): it repeats only until that quest is done, then it is over like any other.
		local parent = Engine.StepOf(q, ctx)
		if parent then
			if parent.completed then
				return "COMPLETED"
			end
			return "REPEATABLE", "step"
		end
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
	-- a profession tool (Engine.ToolLine): its own verdict, never sold, thrown away or swapped out
	PROFESSION_TOOL = { action = "TOOL", veto = true, confidence = "High" },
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
	-- a quest gave it, no quest needs it, it does something: still just a reward, the player decides
	QUEST_REWARD_USE = { action = "REVIEW", veto = true, confidence = "Medium" },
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
		classID = item.classID, -- the game's item class (Overlay tells goods from quest pieces)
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

-- True for a quest-class item: its use (a marker to place, a disguise for a quest) only served
-- the quest (Beacon Torch: "Place in the doorway ... (2 Min Cooldown)"). Once every quest that
-- uses it is over it has no use left (that is what BagsNasty is for).
-- Summoners are not this: the creature they call still drops loot.
local function SpentQuestTool(item)
	return item.classID == CLASS_QUEST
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
-- far below the character's level is outgrown and goes the same way, and so does gear that only
-- drops to be handed in (QUEST_GEAR); other gear is the player's call. Materials were kept by an
-- earlier rule. Never trash, the player's call instead: summoning and reusable items, items tied
-- to the quest by name only, and mission goods. Usable goods get no action at all (nil), like
-- materials.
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
	-- A quest-class tool is used up with its quests (SpentQuestTool) and goes on below.
	local reuse = Reusable(item)
	if reuse == "reuse" and SpentQuestTool(item) then
		reuse = nil
	end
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
	if Equippable(item) and not Engine.QUEST_GEAR[result.itemID] then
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

local CLASS_WEAPON, SUBCLASS_FISHING_POLE = 2, 20

-- The why line of a profession tool (a mining pick, a fishing pole, a blacksmith hammer), or nil
-- for any other item. Tools are listed by hand (Engine.TOOLS); every fishing pole is one.
function Engine.ToolLine(item)
	local line = Engine.TOOLS[item.itemID]
	if not line and item.classID == CLASS_WEAPON and item.subclassID == SUBCLASS_FISHING_POLE
		and not Engine.PROTECTED[item.itemID] then
		line = Data.TOOL_POLE
	end
	return line
end

-- Step 1: what the player set, profession tools, items that always stay, and the quest log itself. An objective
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
	result.tool = Engine.ToolLine(item)
	if result.tool then
		Add(result, "PROFESSION_TOOL")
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
		-- link.hand: checked by hand (QuestData.HAND_LINKS), so the quest really takes this item.
		if q.active or link.hand or (q.inDB and Engine.EventOf(link[1], q) == "Darkmoon Faire") then
			kept[#kept + 1] = link
		end
	end
	return kept, links
end

-- True when a protected item (Engine.PROTECTED, Engine.KEPT_FOR) is only used along the way of a
-- quest: it was handed out with it or helps with it, and stays with the player (Evergreen Pouch,
-- Dalaran Sewer Key). Only a quest that asks for the item takes it (Frostwolf Insignia).
local function OwnUse(itemID, role)
	return Engine.PROTECTED[itemID] ~= nil and role ~= "objective" and role ~= "starts"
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
			tool = OwnUse(result.itemID, role) or nil, -- used along the way, never handed in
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
		if why == "step" then
			local parent = Engine.StepOf(q, ctx)
			result.quests[#result.quests].stepOf = parent
				and { questID = q.parentQuest, name = parent.name, questLevel = Level(parent.questLevel) } or nil
		end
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
	-- Something to open (a lockbox, a pack of supplies): never thrown away with what is inside.
	if item.hasLoot then
		Add(result, "OPEN_IT")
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

-- Fires the hand-checked note for an item in Engine.HAND (its others entry when the item is for
-- another class). Returns true when there is one.
function Engine.HandNote(result, item)
	local hand = Engine.HAND[item.itemID]
	if not hand then
		return false
	end
	if item.otherClass and hand.others then
		hand = hand.others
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

-- No quest needs the item, but one handed it out: a reward (a sleeping bag, a torch). Maybe:
-- the player decides, with a word on its use when it has one. Returns true when it was one.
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

-- What a quest asks to be handed in: { [itemID] = count }, money (copper or nil), or nil when
-- that is not known for sure. A hand entry (TURNIN_NEEDS) wins. Otherwise QuestieDB's item
-- objectives, only when each gives its count (it often does not, and never lists gold).
local function TurninNeeds(questID, q)
	local hand = Engine.TURNIN_NEEDS and Engine.TURNIN_NEEDS[questID]
	if hand then
		return hand.items, hand.money
	end
	local objectives = q.objectives
	if type(objectives) ~= "table" then
		return nil
	end
	for kind, list in pairs(objectives) do
		if kind ~= 3 and type(list) == "table" and next(list) ~= nil then
			return nil
		end
	end
	local items = objectives[3]
	if type(items) ~= "table" or next(items) == nil then
		return nil
	end
	local out = {}
	for _, entry in pairs(items) do
		local id = type(entry) == "table" and entry[1] or nil
		local need = type(entry) == "table" and tonumber(entry[2]) or nil
		if type(id) ~= "number" or not need then
			return nil
		end
		out[id] = (out[id] or 0) + need
	end
	return out, nil
end

-- A repeatable turn-in (Libram of Resilience, Arcanum quests) the character can hand in right
-- now: this item is carried, everything the quest asks for is known (TurninNeeds) and carried in
-- the numbers asked, with the gold, the same NPC gives and takes it, and nothing the character
-- can't be sure of stands in the way (level, prerequisites, a skill or reputation).
function Engine.RepeatNow(questID, item, ctx)
	local q = ctx.Quest(questID)
	if not q or not ctx.Carried or item.location == "bank" then
		return false
	end
	if not (ctx.character and ctx.character.level) or Unmet(q, ctx) then
		return false
	end
	local needs, money = TurninNeeds(questID, q)
	if not needs or not needs[item.itemID] then
		return false
	end
	if money and (tonumber(ctx.character.money) or 0) < money then
		return false
	end
	for id, need in pairs(needs) do
		if ctx.Carried(id) < need then
			return false
		end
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

-- True when taking this banked item out would finish a quest in the log (one the item is
-- delivered for): nothing else is still open, and the bank holds enough of it. The log only
-- counts what is carried, so such a quest reads unfinished while the item sits in the bank.
-- An open objective that names another item, or is not an item at all, means no. One the game
-- gives no name for, or a log that lists nothing open, is taken to be this item.
local function BankFinishes(entry, item)
	if item.location ~= "bank" or type(item.name) ~= "string" then
		return false
	end
	for _, o in ipairs(type(entry.objectives) == "table" and entry.objectives or {}) do
		if type(o) == "table" and o.finished ~= true then
			local missing = (tonumber(o.need) or 1) - (tonumber(o.have) or 0)
			if type(o.itemName) == "string" and o.itemName:lower() ~= item.name:lower() then
				return false
			end
			if (o.type ~= nil and o.type ~= "item") or missing > (tonumber(item.count) or 0) then
				return false
			end
		end
	end
	return true
end

-- The turn-in NPC when the item can be handed in right now, else nil. Three cases only, so the
-- bag mark never sends anyone on a wasted trip: a quest in the log the game calls complete, one
-- that only waits for this item to come out of the bank (BankFinishes; fromBank is set), or a
-- delivery quest the item finishes on the spot (see DeliverNow).
function Engine.ReadyTurnin(result, item, ctx)
	if not ctx.Turnin then
		return nil
	end
	for _, q in ipairs(result.quests) do
		local ready = false
		if DELIVERED_ROLES[q.role] and not q.tool then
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
				ready = ready or (entry ~= nil and BankFinishes(entry, item))
			elseif q.role == "objective" and (q.state == "OPEN" or q.state == "OUTLEVELED") then
				ready = Engine.DeliverNow(q.questID, item, ctx)
			elseif q.role == "objective" and q.state == "REPEATABLE" then
				ready = Engine.RepeatNow(q.questID, item, ctx)
			end
		end
		if ready then
			local t = ctx.Turnin(q.questID)
			if t then
				t.questID = q.questID
				t.questName = q.name
				t.fromBank = item.location == "bank" or nil -- take it out first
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
			if q.state == wanted and not q.tool then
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
