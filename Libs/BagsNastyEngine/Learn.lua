-- Learn: remembers, per account, which items each quest asked for or handed out while it was in
-- the player's quest log. It needs no outside data, so it covers quests QuestieDB does not know
-- (Forever's own) and players without QuestieDB. After the quest is turned in, the engine reads
-- these links like any other: the client says the quest is done, so its items can go.
--
-- BagsNastyDB.learned = {
--   items  = { [itemID] = { [questID] = "objective" | "provided" } },
--   quests = { [questID] = title },
-- }
--
-- objective: an item in the bags whose name matches an item objective of a quest in the log.
-- provided:  a quest-looking item that showed up in the bags within a few seconds of accepting a
--            quest. A reward is not: accepting the next quest right after a turn-in puts the last
--            quest's rewards in the bags at the same moment.

local _, ns = ...

local Learn = {}
ns.Learn = Learn

Learn.PROVIDED_WINDOW = 10 -- seconds after accepting a quest

local accepted = {} -- { questID, at, afterTurnin, before = { [itemID] = true } }
local turnedInAt -- when a quest was last turned in

-- The learned links, account-wide in BagsNastyDB: { items = { [itemID] = { [questID] = role } },
-- quests = { [questID] = name } }. nil before the database loads.
local function Store()
	if not ns.db then
		return nil
	end
	local learned = ns.db.learned
	if type(learned) ~= "table" then
		learned = {}
		ns.db.learned = learned
	end
	learned.items = type(learned.items) == "table" and learned.items or {}
	learned.quests = type(learned.quests) == "table" and learned.quests or {}
	return learned
end

-- Records that a quest asked for or handed out an item (the first role seen stays).
local function Remember(store, itemID, questID, role, title)
	if type(itemID) ~= "number" or type(questID) ~= "number" or questID <= 0 then
		return
	end
	local links = store.items[itemID]
	if not links then
		links = {}
		store.items[itemID] = links
	end
	if not links[questID] then
		links[questID] = role
	end
	if title and not store.quests[questID] then
		store.quests[questID] = title
	end
end

-- The set of item IDs the player carries in this snapshot.
local function CarriedIDs(snapshot)
	local ids = {}
	for _, group in ipairs(snapshot and snapshot.groups or {}) do
		ids[group.itemID] = true
	end
	return ids
end

-- Only items that look like quest hand-outs count, so loot picked up in the same moment is never
-- tied to the quest: quest-class items, or soulbound ones vendors will not buy. Right after a
-- turn-in (afterTurnin) those may be its rewards, so only quest-class items count.
function Learn.LooksHandedOut(group, afterTurnin)
	local facts = group.item
	if not facts then
		return false
	end
	if facts.classID == 12 then
		return true
	elseif afterTurnin then
		return false
	end
	local bound = false
	for _, stack in ipairs(group.stacks or {}) do
		if stack.isBound == true then
			bound = true
		end
	end
	return bound and (facts.sellPrice or 0) == 0
end

-- Reads one snapshot: quest log objectives against the bags, and items new since an accept.
function Learn.FromSnapshot(snapshot)
	local store = Store()
	if not store or not snapshot then
		return
	end
	local log = snapshot.questLog or {}
	local titles = {}
	for _, quest in ipairs(log.quests or {}) do
		titles[quest.questID] = quest.title
	end
	local wanted = log.objectiveItems or {}
	for _, group in ipairs(snapshot.groups or {}) do
		local name = group.item and group.item.name
		local entry = name and wanted[name:lower()]
		if entry then
			Remember(store, group.itemID, entry.questID, "objective", entry.title or titles[entry.questID])
		end
	end
	if accepted.questID then
		if ns.Now() - accepted.at > Learn.PROVIDED_WINDOW then
			accepted.questID = nil
		else
			for _, group in ipairs(snapshot.groups or {}) do
				if not accepted.before[group.itemID] and Learn.LooksHandedOut(group, accepted.afterTurnin) then
					Remember(store, group.itemID, accepted.questID, "provided", titles[accepted.questID])
				end
			end
		end
	end
end

-- Learned links for an item: { {questID, role}, ... }.
function Learn.LinksFor(itemID)
	local store = Store()
	local out = {}
	local links = store and store.items[itemID]
	if type(links) == "table" then
		for questID, role in pairs(links) do
			out[#out + 1] = { questID, role }
		end
		table.sort(out, function(a, b)
			return a[1] < b[1]
		end)
	end
	return out
end

-- A quest's name as the quest log showed it, or nil.
function Learn.QuestName(questID)
	local store = Store()
	return store and ns.String(store.quests[questID]) or nil
end

-- How many items and quests have been learned.
function Learn.Count()
	local store = Store()
	return ns.Count(store and store.items), ns.Count(store and store.quests)
end

ns.Listen("SNAPSHOT_UPDATED", function(snapshot)
	Learn.FromSnapshot(snapshot)
end)

ns.Listen("LOGIN", function()
	ns.On("QUEST_TURNED_IN", function()
		turnedInAt = ns.Now()
	end)
	ns.On("QUEST_ACCEPTED", function(_, a, b)
		-- Modern clients pass the quest id; older ones pass the log index first.
		local questID = ns.Number(b) or ns.Number(a)
		if not questID or questID <= 0 then
			return
		end
		accepted.questID = questID
		accepted.at = ns.Now()
		accepted.afterTurnin = turnedInAt ~= nil and accepted.at - turnedInAt <= Learn.PROVIDED_WINDOW
		accepted.before = CarriedIDs(ns.snapshot)
		ns.RequestScan("quest accepted")
	end)
end)
