-- Assess: runs the engine over a snapshot (bags, keyring and bank) and over single items for
-- tooltips. The engine stays pure; this module hands it the game's facts. Marks.lua (always
-- keep) and Wording.lua (sentences, export, summaries) add to the same ns.Assess table.
--
-- snapshot.assessment = {
--   entries = { { group, location, result }, ... },   every group that got a verdict
--   counts  = { KEEP = n, USE = n, ... , none = n },
--   byItem  = { [itemID] = result },  carried copy preferred over the bank's
--   quest   = { state, reason, position, total },     the quest index when this ran
-- }

local _, ns = ...

local Assess = {}
ns.Assess = Assess

-- What the player reads. The engine's codes stay KEEP, TOOL, USE, REVIEW, VENDOR, DISCARD.
-- Translated where the host addon has a translation table (ns.L).
local L = ns.L or setmetatable({}, { __index = function(_, k)
	return k
end })
Assess.LABELS = {
	KEEP = L["Keep"],
	TOOL = L["Tool"],
	USE = L["Use"],
	REVIEW = L["Maybe"],
	VENDOR = L["Sell"],
	DISCARD = L["Trash"],
}

-- Tooltip colors per verdict (r, g, b).
Assess.COLORS = {
	KEEP = { 0.4, 0.85, 0.4 },
	TOOL = { 0.76, 0.8, 0.88 }, -- steel
	USE = { 0.35, 0.75, 1 },
	REVIEW = { 1, 0.82, 0 },
	VENDOR = { 0.85, 0.65, 0.4 },
	DISCARD = { 1, 0.4, 0.4 },
}

-- The engine settings from the saved settings.
function Assess.Settings()
	local db = ns.db or {}
	local threshold = tonumber(db.outleveledThreshold)
	if threshold == nil then
		threshold = ns.Engine.DEFAULTS.outleveledThreshold
	end
	return { outleveledThreshold = threshold }
end

-- true when any stack is soulbound, false when all known ones are not, nil when unknown.
local function FirstBound(stacks)
	local known
	for _, stack in ipairs(stacks or {}) do
		if stack.isBound == true then
			return true
		elseif stack.isBound == false then
			known = false
		end
	end
	return known
end

-- Adds what the item's tooltip says (Use: line, conjured, class only, already known, readable,
-- quest item, begins a quest, crafting reagent) and the spell it casts.
local function WithTooltip(item)
	local tip = item.loaded and ns.Compat.TooltipFacts(item.itemID)
	if tip then
		item.useText = tip.use
		item.conjured = tip.conjured
		item.classRestricted = tip.classRestricted
		item.otherClass = tip.otherClass
		item.classes = tip.classes
		item.known = tip.known
		item.readable = tip.readable
		item.questItem = item.questItem or tip.questItem
		item.beginsQuest = tip.beginsQuest
		item.isCraftingReagent = item.isCraftingReagent or tip.craftingReagent
	end
	if item.loaded and item.itemID then
		item.soldByVendor = ns.QuestData.SoldByVendor(item.itemID)
		item.spellName = ns.Compat.ItemSpell(item.itemID)
	end
	return item
end

-- true when the game says a stack holds loot (a lockbox, a bag of coins), else nil.
local function AnyLoot(stacks)
	for _, stack in ipairs(stacks or {}) do
		if stack.hasLoot == true then
			return true
		end
	end
	return nil
end

-- The engine's view of one group of stacks.
function Assess.ItemFromGroup(group, location)
	local facts = group.item
	local first = group.stacks and group.stacks[1] or {}
	local quest = group.quest
	return WithTooltip({
		itemID = group.itemID,
		name = facts and facts.name,
		loaded = facts ~= nil,
		classID = facts and facts.classID,
		subclassID = facts and facts.subclassID,
		quality = (facts and facts.quality) or first.quality,
		isBound = FirstBound(group.stacks),
		sellPrice = facts and facts.sellPrice,
		isCraftingReagent = facts and facts.isCraftingReagent,
		equipLoc = facts and facts.equipLoc,
		reqLevel = facts and facts.reqLevel,
		maxStack = facts and facts.maxStack,
		startsQuest = quest and quest.questID or nil,
		questItem = quest and quest.isQuestItem or nil,
		location = location or first.location,
		count = group.count,
		hasLoot = AnyLoot(group.stacks),
	})
end

-- One assessment context per snapshot, reused by tooltips until the next scan.
local current = { generation = nil, ctx = nil, extra = {} }

-- The quest context for this snapshot, built once per scan; also clears the per-item cache.
local function ContextFor(snapshot)
	if current.generation ~= snapshot.generation or not current.ctx then
		current.generation = snapshot.generation
		current.ctx = ns.QuestData.Context(snapshot)
		current.extra = {}
	end
	return current.ctx
end

-- Say "sell on auction" instead of "sell to vendor" only when it clearly pays: Auctionator saw the item in
-- the last few days, and after the house's cut it fetches well over the vendor price. Bound items
-- cannot be listed. No price is shown here; Auctionator already prints its own above.
Assess.AUCTION_MAX_AGE = 3 -- days
Assess.AUCTION_MARGIN = 1.5 -- times the vendor price, after the cut
Assess.AUCTION_CUT = 0.05

function Assess.MarkAuction(result, item)
	if ns.db and ns.db.auction == false then
		return
	end
	if not result or result.action ~= "VENDOR" or item.isBound == true or (item.sellPrice or 0) <= 0 then
		return
	end
	local price, age = ns.Compat.AuctionPrice(item.itemID)
	if price and age and age <= Assess.AUCTION_MAX_AGE
		and price * (1 - Assess.AUCTION_CUT) >= item.sellPrice * Assess.AUCTION_MARGIN then
		result.auction = true
	end
end

-- Judges every group in the bags, keyring and bank and stores the result as
-- snapshot.assessment (shape at the top of this file).
function Assess.Run(snapshot)
	local ctx = ContextFor(snapshot)
	local settings = Assess.Settings()
	local out = {
		entries = {},
		counts = { none = 0 },
		byItem = {},
		seen = {}, -- [itemID] = true for every item this scan looked at, verdict or not
		quest = {
			state = ns.QuestData.index.state,
			reason = ns.QuestData.index.reason,
			position = ns.QuestData.index.position,
			total = ns.QuestData.index.total,
		},
	}
	local function Run(groups, location)
		for _, group in ipairs(groups or {}) do
			out.seen[group.itemID] = true
			local item = Assess.ItemFromGroup(group, location)
			local result = ns.Engine.Assess(item, ctx, settings)
			Assess.MarkAuction(result, item)
			result = Assess.ApplyMark(result, group.itemID)
			if result.action then
				out.entries[#out.entries + 1] = { group = group, location = item.location, result = result }
				out.counts[result.action] = (out.counts[result.action] or 0) + 1
				if not out.byItem[group.itemID] or out.byItem[group.itemID].location == "bank" then
					out.byItem[group.itemID] = result
				end
			else
				out.counts.none = out.counts.none + 1
			end
		end
	end
	Run(snapshot.groups, nil)
	Run(snapshot.bank and snapshot.bank.groups, "bank")
	snapshot.assessment = out
	return out
end

-- The verdict for any item id: from the last scan when the player has it, otherwise worked out
-- now (out of combat only) for items seen elsewhere, such as loot or a quest reward. nil when
-- there is nothing to say.
function Assess.ForItem(itemID)
	local snapshot = ns.snapshot
	if not snapshot or type(itemID) ~= "number" then
		return nil
	end
	local known = snapshot.assessment and snapshot.assessment.byItem[itemID]
	if known then
		return known
	end
	ContextFor(snapshot)
	local cached = current.extra[itemID]
	if cached ~= nil then
		return Assess.ApplyMark(cached or nil, itemID)
	end
	if ns.InCombat() then
		return nil -- combat first: no new reads
	end
	local facts = ns.Compat.ItemFacts(itemID)
	if not facts then
		return nil -- not loaded yet; the next hover asks again
	end
	local item = {
		itemID = itemID,
		name = facts.name,
		loaded = true,
		classID = facts.classID,
		subclassID = facts.subclassID,
		quality = facts.quality,
		isBound = nil, -- not in the bags: binding not known
		sellPrice = facts.sellPrice,
		isCraftingReagent = facts.isCraftingReagent,
		equipLoc = facts.equipLoc,
		reqLevel = facts.reqLevel,
		maxStack = facts.maxStack,
	}
	WithTooltip(item)
	local result = ns.Engine.Assess(item, current.ctx, Assess.Settings())
	Assess.MarkAuction(result, item)
	if not result.action then
		result = false
	end
	current.extra[itemID] = result
	return Assess.ApplyMark(result or nil, itemID)
end

-- Rescans that cannot turn a verdict the last scan gave into a wrong one: bags changing, quest
-- progress, item data arriving, the bank. An item the last scan saw keeps its verdict through
-- them (a new item has none yet). Any other reason (a quest taken, turned in or dropped, a level,
-- a skill, the options) holds every verdict until the next scan.
Assess.MINOR_RESCAN = {
	BAG_UPDATE_DELAYED = true,
	QUEST_LOG_UPDATE = true,
	PLAYERBANKSLOTS_CHANGED = true,
	["item data"] = true,
	["bank opened"] = true,
	["after combat"] = true,
}

-- Notes why a rescan was asked for (scan is the host's scanState): a reason not in MINOR_RESCAN
-- marks the last scan's verdicts stale until the next scan clears it.
function Assess.NoteRescan(scan, reason)
	if type(scan) == "table" and not Assess.MINOR_RESCAN[reason] then
		scan.stale = true
	end
end

-- True when the last scan looked at this item (verdict or not), quest data was ready, and nothing
-- since could have changed its verdict (Assess.NoteRescan). Until then nothing should act on it.
function Assess.Judged(itemID)
	local a = ns.snapshot and ns.snapshot.assessment
	local scan = ns.scanState
	if not a or not a.seen or (scan and scan.stale) then
		return false
	end
	local quest = a.quest and a.quest.state
	if quest == "idle" or quest == "building" then
		return false
	end
	return a.seen[itemID] == true
end
