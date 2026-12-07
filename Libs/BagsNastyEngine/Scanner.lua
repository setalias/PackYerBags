-- Scanner: the one module that reads inventory, bank, quest log and character state. It turns
-- the game's answers into a snapshot, a plain table that the rest of the addon (Assess and the
-- engine included) reads without touching the game. All game calls go through Compat.
--
-- snapshot = {
--   generation, time,
--   client    = Compat.ClientInfo(),
--   character = Compat.Character(),
--   bags      = { { bag, size, free, family }, ... },   carried bags only
--   capacity  = { total, used, free, specialty },        carried bags only
--   stacks    = { stack, ... },  carried bags and keyring; stack.location = "bags" | "keyring"
--   groups    = { { key, itemID, link, count, stacks, item, quest }, ... }, carried, by link
--   bank      = { status = "live" | "saved" | "unseen", seenAt, bags, capacity, stacks, groups },
--   questLog  = { quests = {...}, objectiveItems = { [lowercase name] = { questID, title, have, need } } },
--   waiting   = { [itemID] = true }, items the client has not loaded yet
--   pendingItems = number of stacks still waiting,
-- }
-- stack = { bag, slot, location, itemID, link, count, quality, isLocked, isBound, hasNoValue,
--           icon, loaded, item = Compat.ItemFacts(...), quest = Compat.SlotQuestInfo(...) }
--
-- The bank can only be read while its window is open. Each time it is, its contents are saved
-- for the character, and later scans show that saved copy with the time it was seen. A bank
-- never opened is "unseen", never "empty".

local _, ns = ...

local Scanner = {}
ns.Scanner = Scanner

local generation = 0

-- Adds the item's facts to a stack, or notes that the client has not loaded the item yet.
local function AttachFacts(snapshot, stack)
	local facts = ns.Compat.ItemFacts(stack.link or stack.itemID)
	stack.item = facts
	stack.loaded = facts ~= nil
	if not facts then
		snapshot.waiting[stack.itemID] = true
		snapshot.pendingItems = snapshot.pendingItems + 1
	end
end

-- Reads every slot of the given bags. Returns stacks, bag entries and capacity.
local function ScanContainers(snapshot, bags, location)
	local Compat = ns.Compat
	local stacks, entries = {}, {}
	local capacity = { total = 0, used = 0, free = 0, specialty = 0 }
	for _, bag in ipairs(bags) do
		local size = Compat.NumSlots(bag)
		if size > 0 then
			local free, family = Compat.FreeSlots(bag)
			entries[#entries + 1] = { bag = bag, size = size, free = free, family = family }
			capacity.total = capacity.total + size
			if family and family ~= 0 then
				capacity.specialty = capacity.specialty + size
			end
			local used = 0
			for slot = 1, size do
				local item = Compat.SlotItem(bag, slot)
				if item then
					used = used + 1
					local stack = {
						bag = bag,
						slot = slot,
						location = location,
						itemID = item.itemID,
						link = item.link,
						count = item.count,
						quality = item.quality,
						isLocked = item.isLocked,
						isBound = item.isBound,
						hasNoValue = item.hasNoValue,
						hasLoot = item.hasLoot,
						icon = item.icon,
						quest = Compat.SlotQuestInfo(bag, slot),
						specialtyBag = family ~= nil and family ~= 0,
					}
					AttachFacts(snapshot, stack)
					stacks[#stacks + 1] = stack
				end
			end
			capacity.used = capacity.used + used
			capacity.free = capacity.free + (size - used)
		end
	end
	return stacks, entries, capacity
end

-- Groups stacks of the same item. The key is the item link where known, so items with different
-- suffixes, enchants or item levels stay apart; otherwise the item id.
function Scanner.Group(stacks)
	local groups, byKey = {}, {}
	for _, stack in ipairs(stacks) do
		local key = stack.link or ("item:" .. stack.itemID)
		local group = byKey[key]
		if not group then
			group = {
				key = key,
				itemID = stack.itemID,
				link = stack.link,
				count = 0,
				stacks = {},
				item = stack.item,
				quest = stack.quest,
			}
			byKey[key] = group
			groups[#groups + 1] = group
		end
		if stack.count then
			group.count = group.count + stack.count
		else
			group.countUnknown = true -- the client did not say how many are in a stack
		end
		group.stacks[#group.stacks + 1] = stack
		group.item = group.item or stack.item
	end
	return groups
end

-- -------------------------------------------------------------------- bank

local SAVED_FIELDS = { "bag", "slot", "itemID", "link", "count", "quality", "isBound" }

-- This character's saved record (see ns.CharRecord).
local function CharRecord(snapshot)
	return ns.CharRecord(snapshot.characterKey)
end

-- Keeps a copy of the bank as seen now, for scans while the bank is closed.
local function SaveBank(snapshot, bank)
	local record = CharRecord(snapshot)
	if not record then
		return
	end
	local saved = { seenAt = bank.seenAt, bags = bank.bags, capacity = bank.capacity, stacks = {} }
	for _, stack in ipairs(bank.stacks) do
		local copy = {}
		for _, field in ipairs(SAVED_FIELDS) do
			copy[field] = stack[field]
		end
		if stack.quest then
			copy.quest = { isQuestItem = stack.quest.isQuestItem, questID = stack.quest.questID }
		end
		saved.stacks[#saved.stacks + 1] = copy
	end
	record.bank = saved
end

-- The saved bank copy, or an "unseen" bank when this character never opened it.
local function LoadBank(snapshot)
	local record = CharRecord(snapshot)
	local saved = record and record.bank
	if type(saved) ~= "table" or type(saved.stacks) ~= "table" then
		return { status = "unseen", stacks = {}, bags = {} }
	end
	local bank = {
		status = "saved",
		seenAt = saved.seenAt,
		bags = saved.bags or {},
		capacity = saved.capacity,
		stacks = {},
	}
	for _, s in ipairs(saved.stacks) do
		if type(s) == "table" and type(s.itemID) == "number" then
			local stack = { location = "bank" }
			for _, field in ipairs(SAVED_FIELDS) do
				stack[field] = s[field]
			end
			stack.quest = s.quest
			AttachFacts(snapshot, stack)
			bank.stacks[#bank.stacks + 1] = stack
		end
	end
	return bank
end

-- The bank: read live while its window is open (and saved), otherwise the saved copy.
local function ScanBank(snapshot)
	local bank
	if ns.bankOpen then
		local stacks, entries, capacity = ScanContainers(snapshot, ns.Compat.BankBags(), "bank")
		bank = {
			status = "live",
			seenAt = snapshot.time,
			bags = entries,
			capacity = capacity,
			stacks = stacks,
		}
		SaveBank(snapshot, bank)
	else
		bank = LoadBank(snapshot)
	end
	bank.groups = Scanner.Group(bank.stacks)
	snapshot.bank = bank
end

-- -------------------------------------------------------------------- quest log

-- The quest log, plus every item an objective names, by lowercase name.
local function ScanQuestLog(snapshot)
	local quests = ns.Compat.QuestLog()
	local objectiveItems = {}
	for _, quest in ipairs(quests) do
		for _, objective in ipairs(quest.objectives) do
			if objective.itemName then
				objectiveItems[objective.itemName:lower()] = {
					questID = quest.questID,
					title = quest.title,
					have = objective.have,
					need = objective.need,
				}
			end
		end
	end
	snapshot.questLog = { quests = quests, objectiveItems = objectiveItems }
end

-- -------------------------------------------------------------------- build

-- Reads everything once and returns a new snapshot (shape at the top of this file).
function Scanner.Build()
	generation = generation + 1
	local Compat = ns.Compat
	local snapshot = {
		generation = generation,
		time = type(time) == "function" and time() or nil,
		client = Compat.ClientInfo(),
		character = Compat.Character(),
		characterKey = Compat.CharacterKey(),
		waiting = {},
		pendingItems = 0,
	}
	local stacks, bags, capacity = ScanContainers(snapshot, Compat.CarriedBags(), "bags")
	snapshot.bags, snapshot.capacity = bags, capacity
	local keyring = Compat.KeyringBag()
	if keyring then
		local keys, keyBags = ScanContainers(snapshot, { keyring }, "keyring")
		snapshot.keyring = keyBags[1]
		for _, stack in ipairs(keys) do
			stacks[#stacks + 1] = stack
		end
	end
	snapshot.stacks = stacks
	snapshot.groups = Scanner.Group(stacks)
	ScanBank(snapshot)
	ScanQuestLog(snapshot)
	return snapshot
end
