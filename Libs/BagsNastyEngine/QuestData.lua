-- QuestData: everything BagsNasty asks of QuestieDB, through its public API only
-- (LibQuestieDB / QuestDB / ItemDB / NpcDB, documented contract 4). No QuestieDB data is
-- bundled; when QuestieDB is missing or too old, quest conclusions are switched off and quest
-- items read REVIEW.
--
-- After login the item-to-quest index is built in slices (a few hundred quests per frame,
-- paused in combat). Until it is complete, no verdict that allows getting rid of an item is
-- given.
--
-- Link roles (how an item relates to a quest):
--   objective  QuestDB.objectives[3]          an item the quest asks you to collect
--   use        QuestDB.objectives[6][i][3]    an item used for a spell objective
--   required   QuestDB.requiredSourceItems    carried but not an objective
--   provided   QuestDB.sourceItemId           handed out when the quest is accepted
--   starts     QuestDB.startedBy[3], ItemDB.startQuest, and the client's own slot flag
--   related    ItemDB.relatedQuests
--   makes      BagsNasty's own list (ItemData.lua): a piece used to make the quest's item
--   summons    BagsNasty's own list: an item that calls up the quest's creature
--   reward     ItemDB.questRewards (QuestData.RewardOf), added by the engine only when no quest
--              needs the item
--
-- Quest-chain rules are adapted from KW Quest Trash by Krool (MIT); see THIRD_PARTY_NOTICES.md.

local _, ns = ...

local QuestData = {}
ns.QuestData = QuestData

local CONTRACT = 4
local SLICE = 250 -- quests indexed per frame
local PREREQ_DEPTH = 6

local index = {
	state = "idle", -- idle | building | ready | unavailable
	reason = nil,
	byItem = {}, -- [itemID] = { {questID, role}, ... }
	text = {}, -- [questID] = lowercased name and objective text, for items QuestieDB names only there
	titles = {}, -- [lowercased quest name] = questID
	missions = {}, -- [lowercased "duskwood mission iv"] = questID, from "Duskwood Mission IV: Ogre Intelligence"
	position = 0,
	total = 0,
}
QuestData.index = index

local questCache = {} -- [questID] = static facts from QuestieDB (or false when unknown)
local npcCache = {}

local Number, String = ns.Number, ns.String

-- -------------------------------------------------------------------- provider

-- LibQuestieDB when it is installed and new enough, else nil and why (shown to the player).
function QuestData.Provider()
	local lib = LibQuestieDB
	if type(lib) ~= "table" then
		return nil, "QuestieDB is not installed."
	end
	if type(lib.RequireContract) ~= "function" then
		return nil, "QuestieDB is too old."
	end
	local ok, passed, message = pcall(lib.RequireContract, CONTRACT)
	if not ok or passed ~= true then
		return nil, "QuestieDB is too old" .. (ok and message and (": " .. tostring(message)) or ".")
	end
	if type(QuestDB) ~= "table" or type(ItemDB) ~= "table" then
		return nil, "QuestieDB did not load its data."
	end
	return lib
end

-- -------------------------------------------------------------------- index

-- Adds an item-to-quest link to the index (one per quest; the first role found wins).
local function AddLink(itemID, questID, role)
	itemID, questID = Number(itemID), Number(questID)
	if not itemID or itemID == 0 or not questID or questID == 0 then
		return
	end
	local list = index.byItem[itemID]
	if not list then
		list = {}
		index.byItem[itemID] = list
	end
	for _, link in ipairs(list) do
		if link[1] == questID then
			return -- one link per quest; the first role found wins
		end
	end
	list[#list + 1] = { questID, role }
end

local INDEX_FIELDS = { "objectives", "requiredSourceItems", "sourceItemId", "startedBy", "name", "objectivesText" }

-- Indexes one quest: every item it asks for, uses, needs, hands out or is started by, plus
-- its name and objective text for name searches.
local function IndexQuest(questID)
	local ok, v = pcall(QuestDB.GetAll, questID, INDEX_FIELDS)
	if not ok or type(v) ~= "table" then
		return
	end
	local objectives, required, provided, startedBy = v[1], v[2], v[3], v[4]
	local name = String(v[5])
	if name then
		local parts = { name }
		for _, line in ipairs(type(v[6]) == "table" and v[6] or {}) do
			parts[#parts + 1] = String(line)
		end
		index.text[questID] = table.concat(parts, " | "):lower()
		index.titles[name:lower()] = index.titles[name:lower()] or questID
		local mission = name:lower():match("^(.- mission [ivxl]+):")
		if mission then
			index.missions[mission] = index.missions[mission] or questID
		end
	end
	if type(objectives) == "table" then
		for _, o in ipairs(objectives[3] or {}) do
			if type(o) == "table" then
				AddLink(o[1], questID, "objective")
			end
		end
		for _, o in ipairs(objectives[6] or {}) do
			if type(o) == "table" and Number(o[3]) and o[3] ~= 0 then
				AddLink(o[3], questID, "use")
			end
		end
	end
	for _, itemID in ipairs(type(required) == "table" and required or {}) do
		AddLink(itemID, questID, "required")
	end
	if Number(provided) and provided ~= 0 then
		AddLink(provided, questID, "provided")
	end
	if type(startedBy) == "table" then
		for _, itemID in ipairs(startedBy[3] or {}) do
			AddLink(itemID, questID, "starts")
		end
	end
end

-- What each quest hands out: [questID] = { itemID, ... }, from ItemDB.questRewards. QuestieDB
-- keeps rewardIndex on the item, so every item is read once, in slices, after the quest index is
-- done. Until then (and for quests it lists no reward for) QuestData.RewardItems says nothing.
local rewardIndex = { state = "idle", byQuest = {}, position = 0, total = 0 }
QuestData.rewards = rewardIndex

local function RewardStep()
	if rewardIndex.state ~= "building" then
		return
	end
	if ns.InCombat() then
		C_Timer.After(1, RewardStep)
		return
	end
	local ids = rewardIndex.ids
	local last = math.min(rewardIndex.position + SLICE, rewardIndex.total)
	for i = rewardIndex.position + 1, last do
		local ok, v = pcall(ItemDB.GetAll, ids[i], { "questRewards" })
		for _, questID in ipairs(ok and type(v) == "table" and type(v[1]) == "table" and v[1] or {}) do
			questID = Number(questID)
			if questID and questID ~= 0 then
				local list = rewardIndex.byQuest[questID] or {}
				rewardIndex.byQuest[questID] = list
				list[#list + 1] = ids[i]
			end
		end
	end
	rewardIndex.position = last
	if last >= rewardIndex.total then
		rewardIndex.state, rewardIndex.ids = "ready", nil
		return
	end
	C_Timer.After(0, RewardStep)
end

-- Starts reading quest rewardIndex (once the quest index is ready). Safe to call more than once.
local function StartRewards()
	if rewardIndex.state ~= "idle" or type(ItemDB) ~= "table" or type(ItemDB.GetAllIds) ~= "function" then
		return
	end
	local ok, ids = pcall(ItemDB.GetAllIds)
	if not ok or type(ids) ~= "table" then
		rewardIndex.state = "unavailable"
		return
	end
	rewardIndex.ids, rewardIndex.total, rewardIndex.position = ids, #ids, 0
	rewardIndex.state = "building"
	C_Timer.After(0, RewardStep)
end

-- The names of the items a quest hands out, in item ID order, or nil when QuestieDB lists none
-- (or has not been read yet). It does not say whether you get them all or pick one.
function QuestData.RewardItems(questID)
	local list = rewardIndex.state == "ready" and rewardIndex.byQuest[questID]
	if not list then
		return nil
	end
	local names = {}
	for _, itemID in ipairs(list) do
		local ok, v = pcall(ItemDB.GetAll, itemID, { "name" })
		names[#names + 1] = ok and type(v) == "table" and String(v[1]) or nil
	end
	return #names > 0 and names or nil
end

-- Indexes the next slice of quests, then reschedules itself until done. Waits out combat.
local function Step()
	if index.state ~= "building" then
		return
	end
	if ns.InCombat() then
		C_Timer.After(1, Step) -- combat first: wait
		return
	end
	local ids = index.ids
	local last = math.min(index.position + SLICE, index.total)
	for i = index.position + 1, last do
		IndexQuest(ids[i])
	end
	index.position = last
	if last >= index.total then
		index.state = "ready"
		index.ids = nil
		wipe(questCache)
		ns.Notify("QUEST_INDEX_READY")
		StartRewards()
		return
	end
	C_Timer.After(0, Step)
end

-- Starts the background index build. Safe to call more than once.
function QuestData.Start()
	if index.state == "building" or index.state == "ready" then
		return
	end
	local lib, reason = QuestData.Provider()
	if not lib then
		index.state, index.reason = "unavailable", reason
		ns.Log(reason .. " Quest items you are not questing for read Maybe until it is installed."
			.. " BagsNasty still learns from your quest log.")
		return
	end
	local ok, ids = pcall(QuestDB.GetAllIds)
	if not ok or type(ids) ~= "table" then
		index.state, index.reason = "unavailable", "QuestieDB did not list its quests."
		return
	end
	index.ids, index.total, index.position = ids, #ids, 0
	index.state, index.reason = "building", nil
	C_Timer.After(0, Step)
end

-- True once the index is complete.
function QuestData.IsReady()
	return index.state == "ready"
end

-- -------------------------------------------------------------------- lookups

-- Quests that name an item only in their text ("Bring 20 Shrunken Heads to Nimboya"), for items
-- QuestieDB lists under no quest's objectives. A quest item matches anywhere in the quest's name or
-- objective text; anything else only a quest of exactly its name. At most 3, in quest order.
local namedCache = {}
local MIN_NAME = 5

function QuestData.NamedBy(name, questClass)
	name = String(name)
	if not name or #name < MIN_NAME or index.state ~= "ready" then
		return {}
	end
	local key = (questClass and "q:" or "o:") .. name:lower()
	local hit = namedCache[key]
	if hit then
		return hit
	end
	local lower = name:lower()
	local out = {}
	local exact = index.titles[lower]
	if exact then
		out[1] = exact
	end
	if questClass then
		local found = {}
		for questID, text in pairs(index.text) do
			if questID ~= exact and text:find(lower, 1, true) then
				found[#found + 1] = questID
			end
		end
		table.sort(found)
		for _, questID in ipairs(found) do
			if #out >= 3 then
				break
			end
			out[#out + 1] = questID
		end
	end
	namedCache[key] = out
	return out
end

-- Every quest linked to an item: { {questID, role}, ... }. Adds the quest the client says the
-- item starts, when given. name and questClass (optional) let a quest that only names the item in
-- its text count, as a last resort.
-- [itemID] = { questID, role }: links QuestieDB misses, each checked by hand.
QuestData.HAND_LINKS = {
	[13536] = { 5321, "use" }, -- Horn of Awakening (Kerlonian's Chest): The Sleeper Has Awakened
	-- Severed Legashi Horn: handed to Ekkal (Azshara) for the repeatable "Legashi Horns". QuestieDB
	-- lists that quest with no objectives; the item's own text names the Blackmaw furbolgs.
	[235256] = { 86747, "objective" },
}
-- The pieces of the quests BagsNasty knows itself (HandData.lua, loaded after this file).
local function HandLink(itemID)
	local link = QuestData.HAND_LINKS[itemID]
	if link then
		return link
	end
	for questID, quest in pairs(ns.HandData and ns.HandData.QUESTS or {}) do
		for _, piece in ipairs(quest.pieces) do
			if piece.item == itemID then
				return { questID, "objective" }
			end
		end
	end
	return nil
end

function QuestData.LinksFor(itemID, clientStartsQuest, depth, name, questClass)
	local out = {}
	local seen = {}
	-- byName: only a name ties the item to the quest (the engine never lets that free it).
	local function Add(questID, role, byName)
		questID = Number(questID)
		if questID and questID ~= 0 and not seen[questID] then
			seen[questID] = true
			out[#out + 1] = { questID, role, byName = byName or nil }
		end
	end
	for _, link in ipairs(index.byItem[itemID] or {}) do
		Add(link[1], link[2])
	end
	if QuestData.Provider() then
		local ok, v = pcall(ItemDB.GetAll, itemID, { "startQuest", "relatedQuests" })
		if ok and type(v) == "table" then
			Add(v[1], "starts")
			for _, questID in ipairs(type(v[2]) == "table" and v[2] or {}) do
				Add(questID, "related")
			end
		end
	end
	Add(clientStartsQuest, "starts")
	-- What the player's own quest log taught us (works without QuestieDB).
	if ns.Learn then
		for _, link in ipairs(ns.Learn.LinksFor(itemID)) do
			-- "provided" on a reward that is no quest item, or that is kept for its own use (Student
			-- Fodder), was learned by mistake: it came from the quest turned in just before this one
			-- was accepted.
			local questItem = questClass and not (ns.HandData and ns.HandData.KEPT_FOR[itemID])
			if link[2] ~= "provided" or questItem or not QuestData.RewardOf(itemID) then
				-- "objective": an item in the bags had the name a quest log objective asked for.
				Add(link[1], link[2], link[2] == "objective")
			end
		end
	end
	-- Our own list, only when nothing above knows the item: a piece used to make another item
	-- (map fragments joined into a treasure map) follows the quests of what it makes.
	local product = #out == 0 and QuestData.Product(itemID)
	if product and (depth or 0) < 3 then
		-- A piece of a summoning item (Sacred Mallet -> Mallet of Zul'Farrak) is a summoning item too.
		for _, link in ipairs(QuestData.LinksFor(product, nil, (depth or 0) + 1)) do
			Add(link[1], link[2] == "summons" and "summons" or "makes", link.byName)
		end
	end
	-- A summoning item follows the quests of what the summoned creature drops.
	local summon = #out == 0 and QuestData.Summon(itemID)
	if summon and summon.drops and (depth or 0) < 3 then
		for _, link in ipairs(QuestData.LinksFor(summon.drops, nil, (depth or 0) + 1)) do
			Add(link[1], "summons", link.byName)
		end
	end
	-- Delivered in the same quest as an item QuestieDB does link (sealed supply crates).
	local same = #out == 0 and ns.ItemData and ns.ItemData.sameAs and ns.ItemData.sameAs[itemID]
	if same and (depth or 0) < 3 then
		for _, link in ipairs(QuestData.LinksFor(same, nil, (depth or 0) + 1)) do
			Add(link[1], link[2], link.byName)
		end
	end
	-- Checked by hand: items QuestieDB does not link to the quest that uses them.
	local hand = #out == 0 and HandLink(itemID)
	if hand then
		Add(hand[1], hand[2])
		-- Marked, so the engine keeps the link when the game files the item as a trade good.
		if out[1] then
			out[1].hand = true
		end
	end
	-- Season of Discovery mission papers: "Nightmare Incursions: Duskwood Mission IV" starts the quest
	-- "Duskwood Mission IV: Ogre Intelligence"; "Deputization Authorization: ..." shares it.
	if #out == 0 and type(name) == "string" then
		local lower = name:lower()
		local mission, role = lower:match("^nightmare incursions: (.- mission [ivxl]+)$"), "starts"
		if not mission then
			mission, role = lower:match("^deputization authorization: (.- mission [ivxl]+)$"), "use"
		end
		if mission and index.missions[mission] then
			Add(index.missions[mission], role)
		end
	end
	if #out == 0 and name then
		for _, questID in ipairs(QuestData.NamedBy(name, questClass)) do
			Add(questID, "named", true)
		end
	end
	return out
end

-- True when a creature drops an item that a quest in the log (Compat.QuestLog) still asks for.
function QuestData.Drops(quest, npcID)
	if not QuestData.Provider() then
		return false
	end
	local ok, v = pcall(QuestDB.GetAll, quest.questID, { "objectives" })
	local wanted = ok and type(v) == "table" and type(v[1]) == "table" and v[1][3]
	if type(wanted) ~= "table" then
		return false
	end
	for _, o in ipairs(wanted) do
		local itemID = type(o) == "table" and Number(o[1])
		local found, item = pcall(ItemDB.GetAll, itemID, { "name", "npcDrops" })
		if itemID and found and type(item) == "table" and type(item[2]) == "table" then
			-- The log says by name which items are collected already.
			local name, finished = String(item[1]), false
			for _, objective in ipairs(quest.objectives) do
				if name and objective.itemName and objective.itemName:lower() == name:lower() then
					finished = objective.finished
				end
			end
			for _, id in ipairs(finished and {} or item[2]) do
				if id == npcID then
					return true
				end
			end
		end
	end
	return false
end

-- The quest that hands out an item as its reward (QuestieDB ItemDB.questRewards), or nil. Used only
-- when no quest needs the item: then it is a keepsake or a tool, not something to turn in.
function QuestData.RewardOf(itemID)
	if type(ItemDB) ~= "table" or not QuestData.Provider() then
		return nil
	end
	local ok, v = pcall(ItemDB.GetAll, itemID, { "questRewards" })
	local rewards = ok and type(v) == "table" and v[1]
	if type(rewards) ~= "table" then
		return nil
	end
	for _, questID in ipairs(rewards) do
		questID = Number(questID)
		if questID and questID ~= 0 then
			return questID
		end
	end
	return nil
end

-- True when QuestieDB lists a vendor that sells the item (ItemDB.vendors): anyone can buy more,
-- so a quest that uses it (bait for a fishing quest) does not make it a quest item.
function QuestData.SoldByVendor(itemID)
	if type(ItemDB) ~= "table" or not QuestData.Provider() then
		return false
	end
	local ok, v = pcall(ItemDB.GetAll, itemID, { "vendors" })
	local vendors = ok and type(v) == "table" and v[1]
	return type(vendors) == "table" and next(vendors) ~= nil
end

-- What a summoning item calls up, from BagsNasty's own list: { npc, drops } or nil.
function QuestData.Summon(itemID)
	local data = ns.ItemData
	return data and data.summons and data.summons[itemID] or nil
end

-- Where to look for an NPC. QuestieDB lists spawn points per zone and, for NPCs that walk, a
-- path ("waypoints") per zone. Three things make a single point wrong:
-- * A walker's spawn is only where its path starts: point at the path's middle instead (the
--   path point nearest the centre of the area it covers). Short shuffles (under SPREAD) are
--   ignored.
-- * Some NPCs stand in several spots in a zone (nine Night Watch Guards): keep them all and pick
--   the nearest once the player is in that zone (QuestData.Here).
-- * Some stand in several zones (festival NPCs, the Darkmoon Faire): keep them all and use the
--   zone the player is in (QuestData.Here).
local SPREAD = 1.5

-- The usable {x, y} points of a QuestieDB spawn list (it writes -1, -1 inside instances).
local function Valid(points)
	local out = {}
	for _, pt in ipairs(type(points) == "table" and points or {}) do
		local x, y = type(pt) == "table" and Number(pt[1]), type(pt) == "table" and Number(pt[2])
		if x and y and x >= 0 and y >= 0 then
			out[#out + 1] = { x, y }
		end
	end
	return out
end

-- How far apart the points are (the larger of width and height) and their centre x, y.
local function Span(points)
	local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
	for _, pt in ipairs(points) do
		minX, maxX = math.min(minX, pt[1]), math.max(maxX, pt[1])
		minY, maxY = math.min(minY, pt[2]), math.max(maxY, pt[2])
	end
	return math.max(maxX - minX, maxY - minY), (minX + maxX) / 2, (minY + maxY) / 2
end

-- The point nearest to x, y.
local function Nearest(points, x, y)
	local best, bx, by
	for _, pt in ipairs(points) do
		local d = (pt[1] - x) ^ 2 + (pt[2] - y) ^ 2
		if not best or d < best then
			best, bx, by = d, pt[1], pt[2]
		end
	end
	return bx, by
end

-- One zone's spot: { x, y, patrols, spots } (spots only when they are far apart), or nil when the
-- NPC is inside an instance there (QuestieDB writes -1, -1).
local function Spot(points, paths)
	local spawns = Valid(points)
	if #spawns == 0 then
		return nil
	end
	local spot = { x = spawns[1][1], y = spawns[1][2], patrols = false }
	if #spawns > 1 and Span(spawns) >= SPREAD then
		spot.spots = spawns
		return spot
	end
	local walk = {}
	for _, path in ipairs(type(paths) == "table" and paths or {}) do
		for _, pt in ipairs(Valid(path)) do
			walk[#walk + 1] = pt
		end
	end
	if #walk > 0 then
		walk[#walk + 1] = spawns[1]
		local span, cx, cy = Span(walk)
		if span >= SPREAD then
			spot.x, spot.y = Nearest(walk, cx, cy)
			spot.patrols = true
		end
	end
	return spot
end

-- zoneID, x, y, patrols, spots, zones. zones (every zone it stands in, by zoneID) only when there
-- are more than one.
local function Place(spawns, waypoints, zoneID)
	if type(spawns) ~= "table" then
		return zoneID, nil, nil, false
	end
	waypoints = type(waypoints) == "table" and waypoints or {}
	local zones, count = {}, 0
	for zid, points in pairs(spawns) do
		zid = Number(zid)
		local spot = zid and Spot(points, waypoints[zid])
		if spot then
			zones[zid], count = spot, count + 1
		end
	end
	if not zones[zoneID] then
		-- No spawn in the NPC's own zone: use the lowest zone a spawn is listed under.
		local first
		for zid in pairs(zones) do
			first = (not first or zid < first) and zid or first
		end
		if not first then
			-- Inside an instance only: keep the zone the spawn is listed under, without a point.
			return Number(next(spawns)) or zoneID, nil, nil, false
		end
		zoneID = first
	end
	local spot = zones[zoneID]
	return zoneID, spot.x, spot.y, spot.patrols, spot.spots, count > 1 and zones or nil
end

-- A zone's name in the client's language, or nil.
local function AreaName(zoneID)
	if zoneID and zoneID ~= 0 and type(C_Map) == "table" and type(C_Map.GetAreaInfo) == "function" then
		local ok, name = pcall(C_Map.GetAreaInfo, zoneID)
		return ok and String(name) or nil
	end
	return nil
end

-- The player's position on a zone's map (0 to 100), or nil when the player is not in that zone
-- or the game will not say (inside an instance).
local function PlayerAt(zoneID)
	local M = C_Map
	if type(M) ~= "table" or type(M.GetPlayerMapPosition) ~= "function" then
		return nil
	end
	local mapID = QuestData.UiMapID(zoneID)
	if not mapID then
		return nil
	end
	local ok, x, y = pcall(function()
		local pos = M.GetPlayerMapPosition(mapID, "player")
		if pos then
			return pos:GetXY()
		end
	end)
	x, y = ok and Number(x), ok and Number(y)
	if not x or not y or x <= 0 or y <= 0 or x >= 1 or y >= 1 then
		return nil
	end
	return x * 100, y * 100
end

-- Where to look right now, for a place from QuestData.Turnin or QuestData.Creature: the zone the
-- player is in when the NPC stands there too, and the spot nearest the player when it stands in
-- several. A copy with zone, zoneID, x and y set, plus:
--   spotCount (several spots), nearest (x, y is the one nearest the player; otherwise x, y is
--   just one of them), alsoIn (the other zone's name) or alsoCount (other zones), when the player
--   is in none of its zones.
function QuestData.Here(t)
	if type(t) ~= "table" or not (t.spots or t.zones) then
		return t
	end
	local out = {}
	for k, v in pairs(t) do
		out[k] = v
	end
	local px, py = PlayerAt(out.zoneID)
	if t.zones then
		local ids = {}
		for zid in pairs(t.zones) do
			ids[#ids + 1] = zid
		end
		table.sort(ids)
		if not px then
			for _, zid in ipairs(ids) do
				local x, y = PlayerAt(zid)
				if x then
					local z = t.zones[zid]
					out.zoneID, out.zone = zid, AreaName(zid) or out.zone
					out.x, out.y, out.patrols, out.spots = z.x, z.y, z.patrols, z.spots
					px, py = x, y
					break
				end
			end
		end
		if not px then
			local others = {}
			for _, zid in ipairs(ids) do
				if zid ~= out.zoneID then
					others[#others + 1] = zid
				end
			end
			out.alsoIn = #others == 1 and AreaName(others[1]) or nil
			out.alsoCount = #others
		end
	end
	if out.spots then
		out.spotCount = #out.spots
		if px then
			out.x, out.y = Nearest(out.spots, px, py)
			out.nearest = true
		end
	end
	return out
end

-- A creature's name, level, rank and where to find it, from QuestieDB, with the list's name as a
-- fallback. { name, level, elite, zone, x, y } or nil.
function QuestData.Creature(npcID)
	local data = ns.ItemData
	local out = { name = data and data.npcNames and data.npcNames[npcID] }
	if type(NpcDB) == "table" and QuestData.Provider() then
		local ok, v = pcall(NpcDB.GetAll, npcID, { "name", "minLevel", "rank", "zoneID", "spawns", "waypoints" })
		if ok and type(v) == "table" then
			out.name = String(v[1]) or out.name
			out.level = Number(v[2])
			out.elite = (Number(v[3]) or 0) > 0
			local zoneID = Number(v[4])
			out.zone = AreaName(zoneID)
			out.zoneID, out.x, out.y, out.patrols, out.spots, out.zones = Place(v[5], v[6], zoneID)
		end
	end
	return out.name and out or nil
end

-- The game's map ID (UiMapID) for a QuestieDB zone (AreaID), from QuestieDB's own Forever table
-- (LibQuestieDB.Support), for waypoints. nil when unknown.
local uiMaps
function QuestData.UiMapID(areaID)
	if not uiMaps then
		uiMaps = {}
		local lib = LibQuestieDB
		local support = type(lib) == "table" and type(lib.Support) == "table" and lib.Support
		local ok, zones = pcall(function()
			return support and support.Get("ZoneDB")
		end)
		local private = ok and type(zones) == "table" and type(zones.private) == "table" and zones.private or {}
		-- The main table first, then QuestieDB's overrides on top.
		for _, key in ipairs({ "areaIdToUiMapId", "areaIdToUiMapIdOverride" }) do
			local data = private[key]
			if type(data) == "string" and type(loadstring) == "function" then
				local chunk = loadstring(data)
				local okLoad, t = pcall(chunk or error)
				data = okLoad and t or nil
			end
			if type(data) == "table" then
				for area, map in pairs(data) do
					uiMaps[area] = map
				end
			end
		end
	end
	local map = Number(uiMaps[areaID])
	return map and map > 0 and map or nil
end

-- The item a piece is used to make, from BagsNasty's own list (ItemData.lua), or nil.
function QuestData.Product(itemID)
	local data = ns.ItemData
	return data and data.makes and data.makes[itemID] or nil
end

-- A product's name: the client's own (localized) when loaded, otherwise the list's.
function QuestData.ProductName(productID)
	local facts = productID and ns.Compat.ItemFacts(productID)
	if facts and facts.name then
		return facts.name
	end
	local data = ns.ItemData
	return data and data.names and data.names[productID] or nil
end

local QUEST_FIELDS = {
	"name", "questLevel", "requiredLevel", "requiredRaces", "requiredClasses", "exclusiveTo",
	"breadcrumbForQuestId", "requiredMaxLevel", "availableUntilCompleted", "preQuestGroup",
	"preQuestSingle", "specialFlags", "questFlags", "zoneOrSort", "requiredSkill",
	"requiredMinRep", "reputationReward", "finishedBy", "startedBy", "objectives", "parentQuest",
}

-- Our own facts for a quest (HandData.QUESTS), or nil.
function QuestData.HandQuest(questID)
	local quests = ns.HandData and ns.HandData.QUESTS
	return quests and quests[questID] or nil
end

-- The client's name for a zone, or the fallback when it has none.
function QuestData.ZoneName(zoneID, fallback)
	return AreaName(zoneID) or fallback
end

-- Static facts for a quest, from QuestieDB or our own list, or nil when neither knows it.
function QuestData.StaticQuest(questID)
	local hit = questCache[questID]
	if hit ~= nil then
		return hit or nil
	end
	local facts = false
	if QuestData.Provider() then
		local ok, v = pcall(QuestDB.GetAll, questID, QUEST_FIELDS)
		if ok and type(v) == "table" then
			facts = {}
			for i, field in ipairs(QUEST_FIELDS) do
				facts[field] = v[i]
			end
		end
	end
	-- A quest QuestieDB does not have yet, from our own list.
	local hand = QuestData.HandQuest(questID)
	if hand and not (facts and facts.name) then
		facts = hand.facts
	end
	questCache[questID] = facts
	return facts or nil
end

-- QuestSort ids (negative zoneOrSort) and the heading the completed quests list files them under.
local SORT_NAMES = {
	[-1] = "Epic", [-22] = "Seasonal", [-24] = "Herbalism", [-61] = "Warlock", [-81] = "Warrior",
	[-82] = "Shaman", [-101] = "Fishing", [-121] = "Blacksmithing", [-141] = "Paladin", [-161] = "Mage",
	[-162] = "Rogue", [-181] = "Alchemy", [-182] = "Leatherworking", [-201] = "Engineering",
	[-261] = "Hunter", [-262] = "Priest", [-263] = "Druid", [-264] = "Tailoring", [-284] = "Special",
	[-304] = "Cooking", [-324] = "First Aid", [-344] = "Legendary", [-364] = "Darkmoon Faire",
	[-365] = "Ahn'Qiraj War", [-366] = "Lunar Festival", [-367] = "Reputation", [-368] = "Invasion",
	[-369] = "Midsummer", [-370] = "Brewfest", [-666] = "Camping",
}

-- Leftover names on quests that never shipped ("<UNUSED>", "REUSE ME", "[DEPRECATED] ...").
local function Placeholder(name)
	local upper = name:upper()
	return name:find("^%s*<") ~= nil or upper:find("UNUSED", 1, true) ~= nil or upper:find("REUSE", 1, true) ~= nil
		or upper:find("DEPRECATED", 1, true) ~= nil or upper:find("^%s*ZZ") ~= nil
end

-- Every quest the character has turned in, for /bn quests: a list of { questID, name, level,
-- heading } (name and level nil when neither QuestieDB nor the game knows the quest; heading is
-- the zone or quest category, nil when not known), or nil when the client will not say.
function QuestData.Completed()
	local ids = ns.Compat.CompletedQuestIDs()
	if not ids then
		return nil
	end
	local list = {}
	for _, questID in ipairs(ids) do
		local static = QuestData.StaticQuest(questID)
		local q = { questID = questID }
		if static then
			q.name, q.level = static.name, static.questLevel
			local zone = static.zoneOrSort
			if type(zone) == "number" and zone > 0 then
				q.heading = AreaName(zone) or ("Zone " .. zone)
			elseif type(zone) == "number" and zone < 0 then
				q.heading = SORT_NAMES[zone] or "Other"
			end
		end
		q.name = q.name or ns.Compat.QuestTitle(questID) or (ns.Learn and ns.Learn.QuestName(questID))
		if q.name and Placeholder(q.name) then
			q.name, q.level, q.heading = nil, nil, nil -- a hidden flag with a leftover name
		end
		list[#list + 1] = q
	end
	return list
end

-- Everything the engine needs about one quest, static and live, or nil when QuestieDB does not
-- know it (the engine then reads it as NO_DATA, but active and completed still come from the
-- client).
function QuestData.Quest(questID)
	local static = QuestData.StaticQuest(questID)
	local q = {
		questID = questID,
		inDB = static ~= nil,
		completed = ns.Compat.QuestCompleted(questID),
		active = ns.Compat.QuestActive(questID),
		clientRepeatable = ns.Compat.QuestRepeatable(questID),
	}
	if static then
		for k, v in pairs(static) do
			q[k] = v
		end
	end
	if not q.name then
		q.name = ns.Compat.QuestTitle(questID)
	end
	if not q.name and ns.Learn then
		q.name = ns.Learn.QuestName(questID)
	end
	return q
end

-- A game object a quest is handed in at (a chest, a grave): { name, zoneID, spawns }, or false.
local objectCache = {}
local function TurninObject(objectID)
	local hit = objectCache[objectID]
	if hit == nil then
		hit = false
		if type(ObjectDB) == "table" and type(ObjectDB.GetAll) == "function" then
			local ok, v = pcall(ObjectDB.GetAll, objectID, { "name", "zoneID", "spawns" })
			if ok and type(v) == "table" and String(v[1]) then
				hit = { name = String(v[1]), zoneID = Number(v[2]), spawns = v[3] }
			end
		end
		objectCache[objectID] = hit
	end
	return hit
end

-- Who takes the quest in: { name, subName, zone, x, y } for the first NPC friendly to the
-- player's faction, else the first game object it is handed in at (a chest), or nil. Never an
-- NPC of the other side.
function QuestData.Turnin(questID, faction)
	local hand = QuestData.HandQuest(questID)
	if hand then
		local t = hand.turnin
		return { name = t.name, place = t.place, zone = AreaName(t.zoneID), zoneID = t.zoneID, x = t.x, y = t.y }
	end
	local q = QuestData.StaticQuest(questID)
	local finishers = q and type(q.finishedBy) == "table" and q.finishedBy or {}
	local npcs = type(finishers[1]) == "table" and type(NpcDB) == "table" and finishers[1] or {}
	local side = faction == "Horde" and "H" or (faction == "Alliance" and "A" or nil)
	local best
	for _, npcID in ipairs(npcs) do
		local npc = npcCache[npcID]
		if npc == nil then
			local ok, v = pcall(NpcDB.GetAll, npcID, { "name", "subName", "zoneID", "spawns", "friendlyToFaction", "waypoints" })
			npc = false
			if ok and type(v) == "table" and String(v[1]) then
				npc = {
					name = v[1], subName = String(v[2]), zoneID = Number(v[3]), spawns = v[4], side = String(v[5]),
					waypoints = v[6],
				}
			end
			npcCache[npcID] = npc
		end
		if npc then
			local friendly = not side or not npc.side or npc.side == "AH" or npc.side == side
			if friendly then
				best = npc
				break
			end
		end
	end
	if not best then
		for _, objectID in ipairs(type(finishers[2]) == "table" and finishers[2] or {}) do
			best = TurninObject(objectID) or nil
			if best then
				break
			end
		end
	end
	if not best then
		return nil
	end
	local zoneID, x, y, patrols, spots, zones = Place(best.spawns, best.waypoints, best.zoneID)
	zoneID = Number(zoneID)
	return {
		name = best.name, subName = best.subName, zone = AreaName(zoneID), zoneID = zoneID, x = x, y = y,
		patrols = patrols, spots = spots, zones = zones,
	}
end

-- A faction's name, or nil.
-- English names for factions the client will not name until you have met them.
QuestData.FACTION_NAMES = {
	[21] = "Booty Bay", [47] = "Ironforge", [54] = "Gnomeregan", [59] = "Thorium Brotherhood",
	[68] = "Undercity", [69] = "Darnassus", [72] = "Stormwind", [76] = "Orgrimmar", [81] = "Thunder Bluff",
	[87] = "Bloodsail Buccaneers", [92] = "Gelkis Clan Centaur", [93] = "Magram Clan Centaur",
	[270] = "Zandalar Tribe", [349] = "Ravenholdt", [369] = "Gadgetzan", [470] = "Ratchet",
	[509] = "The League of Arathor", [510] = "The Defilers", [529] = "Argent Dawn", [530] = "Darkspear Trolls",
	[576] = "Timbermaw Hold", [577] = "Everlook", [589] = "Wintersaber Trainers", [609] = "Cenarion Circle",
	[729] = "Frostwolf Clan", [730] = "Stormpike Guard", [749] = "Hydraxian Waterlords", [809] = "Shen'dralar",
	[889] = "Warsong Outriders", [890] = "Silverwing Sentinels", [910] = "Brood of Nozdormu",
	[67] = "Horde", [469] = "Alliance", [70] = "Syndicate", [169] = "Steamwheedle Cartel",
	[471] = "Wildhammer Clan", [909] = "Darkmoon Faire",
}

function QuestData.FactionName(factionID)
	local R = C_Reputation
	if type(R) == "table" and type(R.GetFactionDataByID) == "function" then
		local ok, data = pcall(R.GetFactionDataByID, factionID)
		if ok and type(data) == "table" and String(data.name) then
			return String(data.name)
		end
	end
	return QuestData.FACTION_NAMES[factionID]
end

-- The context the engine reads: quest facts on demand, cached for one assessment pass.
function QuestData.Context(snapshot)
	local cache = {}
	local ctx = {
		available = QuestData.Provider() ~= nil,
		ready = QuestData.IsReady(),
		reason = index.reason,
		character = snapshot.character,
		questLog = snapshot.questLog,
	}
	function ctx.Quest(questID)
		local q = cache[questID]
		if not q then
			q = QuestData.Quest(questID)
			cache[questID] = q
		end
		return q
	end
	function ctx.Links(itemID, clientStartsQuest, name, questClass)
		return QuestData.LinksFor(itemID, clientStartsQuest, nil, name, questClass)
	end
	function ctx.RewardOf(itemID)
		return QuestData.RewardOf(itemID)
	end
	function ctx.Turnin(questID)
		return QuestData.Turnin(questID, snapshot.character and snapshot.character.faction)
	end
	-- How many of an item the character carries (bags and keyring, not the bank).
	local carried
	function ctx.Carried(itemID)
		if not carried then
			carried = {}
			for _, g in ipairs(type(snapshot.groups) == "table" and snapshot.groups or {}) do
				if g.itemID then
					carried[g.itemID] = (carried[g.itemID] or 0) + (tonumber(g.count) or 0)
				end
			end
		end
		return carried[itemID] or 0
	end
	-- QuestieDB's own enums (LibQuestieDB.Enum, not the game's Enum table).
	local function LibEnum(name)
		local lib = LibQuestieDB
		local enums = type(lib) == "table" and lib["Enum"]
		return type(enums) == "table" and type(enums[name]) == "table" and enums[name] or nil
	end
	-- "Alliance" or "Horde" when a race mask only lets that faction take the quest, else nil.
	function ctx.FactionOnly(mask)
		local masks = LibEnum("factionRaceMasks")
		local A, H = masks and Number(masks.Alliance), masks and Number(masks.Horde)
		if type(mask) ~= "number" or not A or not H then
			return nil
		end
		local HasBit = ns.Engine.HasBit
		local function Meets(other)
			local bit = 1
			while bit <= other and bit <= mask do
				if HasBit(other, bit) and HasBit(mask, bit) then
					return true
				end
				bit = bit * 2
			end
			return false
		end
		local alliance, horde = Meets(A), Meets(H)
		if alliance and not horde then
			return "Alliance"
		elseif horde and not alliance then
			return "Horde"
		end
		return nil
	end
	-- The race's name when a race mask lets exactly one race take the quest, else nil.
	function ctx.RaceName(mask)
		local masks = LibEnum("raceMaskById")
		if type(mask) ~= "number" or not masks then
			return nil
		end
		local only
		for raceID, bit in pairs(masks) do
			if Number(bit) and ns.Engine.HasBit(mask, bit) then
				if only then
					return nil
				end
				only = raceID
			end
		end
		return only and ns.Compat.RaceName(only) or nil
	end
	function ctx.RaceMask()
		local raceID = snapshot.character and snapshot.character.raceID
		local masks = LibEnum("raceMaskById")
		return raceID and masks and Number(masks[raceID]) or nil
	end
	function ctx.ClassMask()
		local classFile = snapshot.character and snapshot.character.classFile
		local keys = LibEnum("classKeys")
		local key = classFile == "DEATHKNIGHT" and "DEATH_KNIGHT" or classFile
		return key and keys and Number(keys[key]) or nil
	end
	return ctx
end

QuestData.PREREQ_DEPTH = PREREQ_DEPTH

ns.Listen("LOGIN", function()
	QuestData.Start()
end)

ns.Listen("QUEST_INDEX_READY", function()
	ns.RequestScan("quest index ready")
end)
