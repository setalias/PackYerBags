-- API compatibility layer. Every read of bags, items, quests and the character goes through
-- here, so the rest of the addon never depends on which API generation the client offers.
-- Each wrapper returns normalized tables with secret values removed, and records which path it
-- took so /bn diag can report it.

local _, ns = ...

local Compat = {}
ns.Compat = Compat

local Known, Number, String = ns.Known, ns.Number, ns.String

-- [name] = "modern" | "legacy" | "missing" | "error" (BankBags: "tabs" | "legacy" | "missing"),
-- the last path each wrapper took.
Compat.paths = {}

-- Records which path a wrapper took, for /bn diag.
local function Note(name, path)
	Compat.paths[name] = path
end

-- A function from a C_ namespace (C_Container.GetContainerNumSlots), or nil when the client
-- lacks it.
local function Fn(namespace, name)
	local t = _G[namespace]
	if type(t) == "table" and type(t[name]) == "function" then
		return t[name]
	end
	return nil
end

-- A global function by name, or nil.
local function Global(name)
	local f = _G[name]
	if type(f) == "function" then
		return f
	end
	return nil
end

-- pcall that drops pcall's own flag: the function's results, or nothing on error.
local function Try(name, fn, ...)
	local results = { pcall(fn, ...) }
	if not results[1] then
		Note(name, "error")
		ns.Fault(name .. ": " .. tostring(results[2]))
		return
	end
	return unpack(results, 2, table.maxn(results))
end

-- Calls fn(...) under pcall: its first result, or nil when fn is missing or fails. For quick
-- yes/no lookups that /bn diag does not need to track.
local function Ask(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, value = pcall(fn, ...)
	return ok and Known(value) or nil
end

-- -------------------------------------------------------------------- bags

-- Bag ids the character carries: the backpack (0), the equipped bags and, where the client has
-- one, the reagent bag. The keyring is listed apart (Compat.KeyringBag).
function Compat.CarriedBags()
	local last = Number(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or Number(NUM_BAG_SLOTS) or 4
	local bags = {}
	for bag = 0, last do
		bags[#bags + 1] = bag
	end
	return bags
end

-- Forever has a keyring (Enum.BagIndex.Keyring, -1). nil on a client without one.
function Compat.KeyringBag()
	local index = type(Enum) == "table" and Enum.BagIndex
	if type(index) == "table" then
		return Number(index.Keyring)
	end
	return nil
end

-- The character's own bank containers (never the warband/account bank), whether or not the
-- bank is open. Their contents can only be read while the bank window is open.
-- Two client generations exist: bank tabs (Enum.BagIndex.CharacterBankTab_N, plus the tabs the
-- client says were bought) and the older bank slot container plus bank bags. Both are asked.
function Compat.BankBags()
	local seen, bags = {}, {}
	local carried = {}
	for _, bag in ipairs(Compat.CarriedBags()) do
		carried[bag] = true
	end
	local function Add(bag)
		bag = Number(bag)
		if bag and not seen[bag] and not carried[bag] and bag ~= Compat.KeyringBag() then
			seen[bag] = true
			bags[#bags + 1] = bag
		end
	end
	local index = type(Enum) == "table" and Enum.BagIndex
	local hasTabs = false
	if type(index) == "table" then
		for name, bag in pairs(index) do
			name = tostring(name)
			-- "Bankbag" is the row of bag slots on the bank window (it holds the bags themselves).
			if name:find("Bank") and not name:find("Account") and not name:find("Warband")
				and name ~= "Bankbag" then
				Add(bag)
				if name:find("CharacterBankTab") then
					hasTabs = true
				end
			end
		end
	end
	local fetch = Fn("C_Bank", "FetchPurchasedBankTabIDs")
	local bankType = type(Enum) == "table" and type(Enum.BankType) == "table" and Enum.BankType.Character
	if fetch and bankType then
		local ids = Try("BankBags", fetch, bankType)
		if type(ids) == "table" and not ns.IsSecret(ids) then
			for _, bag in ipairs(ids) do
				Add(bag)
				hasTabs = true
			end
		end
	end
	if hasTabs then
		Note("BankBags", "tabs")
	else
		-- Older layout: the bank's own slots (BANK_CONTAINER, -1 there) and bank bags after the
		-- carried bags. Only used when the client has no bank tabs, since -1 is the keyring on Forever.
		local legacy = Number(BANK_CONTAINER)
		if legacy and legacy ~= Compat.KeyringBag() then
			Add(legacy)
		end
		local first = (Number(NUM_BAG_SLOTS) or 4) + 1
		for bag = first, first + (Number(NUM_BANKBAGSLOTS) or 0) - 1 do
			Add(bag)
		end
		Note("BankBags", #bags > 0 and "legacy" or "missing")
	end
	table.sort(bags)
	return bags
end

-- How many slots a bag has (0 for none or unknown).
function Compat.NumSlots(bag)
	local fn = Fn("C_Container", "GetContainerNumSlots")
	local path = "modern"
	if not fn then
		fn, path = Global("GetContainerNumSlots"), "legacy"
	end
	if not fn then
		Note("NumSlots", "missing")
		return 0
	end
	Note("NumSlots", path)
	return Number(Try("NumSlots", fn, bag)) or 0
end

-- Free slots and the bag family (0 = holds anything; other values are specialty bags).
function Compat.FreeSlots(bag)
	local fn = Fn("C_Container", "GetContainerNumFreeSlots")
	local path = "modern"
	if not fn then
		fn, path = Global("GetContainerNumFreeSlots"), "legacy"
	end
	if not fn then
		Note("FreeSlots", "missing")
		return nil, nil
	end
	Note("FreeSlots", path)
	local free, family = Try("FreeSlots", fn, bag)
	return Number(free), Number(family)
end

-- What sits in one bag slot, or nil when the slot is empty or the client will not say.
-- { itemID, count, link, quality, icon, isLocked, isBound, hasNoValue }
function Compat.SlotItem(bag, slot)
	local fn = Fn("C_Container", "GetContainerItemInfo")
	if fn then
		Note("SlotItem", "modern")
		local info = Try("SlotItem", fn, bag, slot)
		if type(info) ~= "table" or ns.IsSecret(info) then
			return nil
		end
		local itemID = Number(info.itemID)
		if not itemID then
			return nil
		end
		return {
			itemID = itemID,
			count = Number(info.stackCount),
			link = String(info.hyperlink),
			quality = Number(info.quality),
			icon = Known(info.iconFileID),
			isLocked = Known(info.isLocked) == true,
			isBound = Known(info.isBound),
			hasNoValue = Known(info.hasNoValue),
			hasLoot = Known(info.hasLoot),
		}
	end
	fn = Global("GetContainerItemInfo")
	if fn then
		Note("SlotItem", "legacy")
		local icon, count, locked, quality, _, lootable, link, _, noValue, itemID, bound = Try("SlotItem", fn, bag, slot)
		itemID = Number(itemID)
		if not itemID then
			return nil
		end
		return {
			itemID = itemID,
			count = Number(count),
			link = String(link),
			quality = Number(quality),
			icon = Known(icon),
			isLocked = Known(locked) == true,
			isBound = Known(bound),
			hasNoValue = Known(noValue),
			hasLoot = Known(lootable),
		}
	end
	Note("SlotItem", "missing")
	return nil
end

-- The client's own quest flags for a bag slot: { isQuestItem, questID, isActive } or nil.
function Compat.SlotQuestInfo(bag, slot)
	local fn = Fn("C_Container", "GetContainerItemQuestInfo")
	if fn then
		Note("SlotQuestInfo", "modern")
		local info = Try("SlotQuestInfo", fn, bag, slot)
		if type(info) ~= "table" or ns.IsSecret(info) then
			return nil
		end
		local questID = Number(info.questID)
		return {
			isQuestItem = Known(info.isQuestItem) == true,
			questID = (questID and questID > 0) and questID or nil,
			isActive = Known(info.isActive) == true,
		}
	end
	fn = Global("GetContainerItemQuestInfo")
	if fn then
		Note("SlotQuestInfo", "legacy")
		local isQuestItem, questID, isActive = Try("SlotQuestInfo", fn, bag, slot)
		questID = Number(questID)
		return {
			isQuestItem = Known(isQuestItem) == true,
			questID = (questID and questID > 0) and questID or nil,
			isActive = Known(isActive) == true,
		}
	end
	Note("SlotQuestInfo", "missing")
	return nil
end

-- -------------------------------------------------------------------- items

-- The item ID in a bag slot, or nil for an empty slot.
function Compat.ItemIDAt(bag, slot)
	if not bag or not slot then
		return nil
	end
	return Number(Ask(Fn("C_Container", "GetContainerItemID"), bag, slot))
end

-- -------------------------------------------------------------------- group loot rolls

-- [the game's roll state number] = "need" | "greed" | "wait" (has not picked yet) | "pass".
local function RollStates()
	local E = type(_G.Enum) == "table" and _G.Enum.EncounterLootDropRollState or {}
	return {
		[E.NeedMainSpec or 0] = "need",
		[E.NeedOffSpec or 1] = "need",
		[E.Transmog or 2] = "greed",
		[E.Greed or 3] = "greed",
		[E.NoRoll or 4] = "wait",
		[E.Pass or 5] = "pass",
	}
end

-- One rolled item from the game's loot history as plain values, or nil when it cannot be read.
-- { id, encounterID, key, link, startTime, duration, allPassed, winner (true once won),
--   picked (true once you chose Need, Greed or Pass),
--   rows = { { name, hidden (true: the name is the secret value hiddenName, which must not even
--   be tested), hiddenName, class, isSelf, state, roll, winner } } }
local function CleanDrop(encounterID, info)
	if type(info) ~= "table" then
		return nil
	end
	local key, link = Number(info.lootListKey), String(info.itemHyperlink)
	if not (key and link) then
		return nil
	end
	local states = RollStates()
	local mine = states[Number(info.playerRollState) or -1]
	local rows = {}
	for _, r in ipairs(type(info.rollInfos) == "table" and info.rollInfos or {}) do
		-- In dungeons and fights the game hides players' names from addons, but still lets a text
		-- line show them: such a name goes to the line untouched and is never read or compared.
		local hidden = type(r) == "table" and ns.IsSecret(r.playerName)
		local name = type(r) == "table" and String(r.playerName) or nil
		local state = (hidden or name) and states[Number(r.state) or -1]
		if state then
			local row = {
				name = name or "",
				hidden = hidden,
				class = String(r.playerClass),
				isSelf = Known(r.isSelf) == true,
				state = state,
				roll = Number(r.roll),
				winner = Known(r.isWinner) == true,
			}
			if hidden then
				row.hiddenName = r.playerName
			end
			rows[#rows + 1] = row
		end
	end
	return {
		id = encounterID .. ":" .. key,
		encounterID = encounterID,
		key = key,
		link = link,
		startTime = Number(info.startTime),
		duration = Number(info.duration),
		allPassed = Known(info.allPassed) == true,
		picked = mine and mine ~= "wait" or false,
		winner = type(info.winner) == "table",
		rows = rows,
	}
end

-- One item being rolled for (see CleanDrop), or nil.
function Compat.LootDrop(encounterID, key)
	if not (Number(encounterID) and Number(key)) then
		return nil
	end
	return CleanDrop(encounterID, Ask(Fn("C_LootHistory", "GetSortedInfoForDrop"), encounterID, key))
end

-- Every rolled item the loot history holds for one fight, or for all of them without an id.
function Compat.LootDrops(encounterID)
	local out = {}
	local ids = { encounterID }
	if not encounterID then
		for _, e in ipairs(Ask(Fn("C_LootHistory", "GetAllEncounterInfos")) or {}) do
			ids[#ids + 1] = type(e) == "table" and Number(e.encounterID) or nil
		end
	end
	for _, id in ipairs(ids) do
		for _, info in ipairs(Ask(Fn("C_LootHistory", "GetSortedDropsForEncounter"), id) or {}) do
			out[#out + 1] = CleanDrop(id, info)
		end
	end
	return out
end

-- The loot history's clock, the one a drop's startTime is measured on. Nil when unknown.
function Compat.LootTime()
	return Number(Ask(Fn("C_LootHistory", "GetLootHistoryTime")))
end

-- The rolls you can still answer: { { id, link, duration } }.
function Compat.OpenRolls()
	local out = {}
	for _, id in ipairs(Ask(Global("GetActiveLootRollIDs")) or {}) do
		id = Number(id)
		local link = id and String(Ask(Global("GetLootRollItemLink"), id))
		if link then
			out[#out + 1] = { id = id, link = link, duration = Number(Ask(Fn("C_Loot", "GetLootRollDuration"), id)) }
		end
	end
	return out
end

-- True when one of the game's own Need/Greed/Pass windows is up for this roll.
function Compat.RollWindowUp(rollID)
	for i = 1, tonumber(_G.NUM_GROUP_LOOT_FRAMES) or 4 do
		local frame = _G["GroupLootFrame" .. i]
		if frame and frame:IsVisible() and frame.rollID == rollID then
			return true
		end
	end
	return false
end

-- A spare Need/Greed/Pass window made from the game's own template, or nil when it cannot be
-- built. The game's four frames are left alone: they sit in the same managed column as the extra
-- action button, and opening them from an addon could block that button in a fight.
function Compat.NewRollWindow()
	local ok, frame = pcall(CreateFrame, "Frame", nil, UIParent, "MKBGroupLootFrameTemplate")
	if not (ok and frame) then
		Note("NewRollWindow", "missing")
		return nil
	end
	-- The template also listens for the loot master's menu, which the game's own frames handle.
	local registry = _G.EventRegistry
	if type(registry) == "table" and registry.UnregisterFrameEventAndCallback then
		pcall(registry.UnregisterFrameEventAndCallback, registry, "OPEN_MASTER_LOOT_LIST", frame)
	end
	frame:SetScript("OnEvent", function(self, event, rollID)
		if event == "CANCEL_ALL_LOOT_ROLLS" or (event == "CANCEL_LOOT_ROLL" and rollID == self.rollID) then
			self:Hide()
		end
	end)
	return frame
end

-- Puts a roll (see OpenRolls) in a window from NewRollWindow. True when it is up.
function Compat.FillRollWindow(frame, roll)
	-- The window does sums with the time left: a hidden or missing value would throw errors.
	if not Number(Ask(Global("GetLootRollTimeLeft"), roll.id)) or Ask(Global("GetLootRollItemInfo"), roll.id) == nil then
		return false
	end
	frame.rollID = roll.id
	frame.rollTime = roll.duration or 60000
	frame.Timer:SetMinMaxValues(0, frame.rollTime)
	local ok, err = pcall(frame.Show, frame)
	if not ok then
		ns.Fault("FillRollWindow: " .. tostring(err))
	end
	return ok
end

-- What a rolled item's link shows: its name (read from the link itself while the client has not
-- loaded the item), icon and quality (nil when unknown).
function Compat.LinkFacts(link)
	local name, quality, icon
	local info = Fn("C_Item", "GetItemInfo") or Global("GetItemInfo")
	if info then
		local ok, n, _, q = pcall(info, link)
		if ok then
			name, quality = String(n), Number(q)
		end
	end
	local instant = Fn("C_Item", "GetItemInfoInstant") or Global("GetItemInfoInstant")
	if instant then
		local ok, _, _, _, _, texture = pcall(instant, link)
		icon = ok and Known(texture) or nil
	end
	return name or (type(link) == "string" and link:match("%[(.-)%]")) or "?",
		icon or "Interface\\Icons\\INV_Misc_QuestionMark", quality
end

-- -------------------------------------------------------------------- item facts

-- An item's icon, or the question mark icon when the client does not say.
function Compat.ItemIcon(itemID)
	return Ask(Fn("C_Item", "GetItemIconByID"), itemID) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- The bag family bits of an item (which special bags take it), 0 when unknown.
function Compat.ItemFamily(itemID)
	return Number(Ask(Fn("C_Item", "GetItemFamily"), itemID)) or 0
end

-- "|cffrrggbb" for an item quality, white when unknown.
function Compat.QualityCode(quality)
	local fn = Fn("C_Item", "GetItemQualityColor")
	if type(quality) == "number" and fn then
		local ok, _, _, _, hex = pcall(fn, quality)
		if ok and type(hex) == "string" then
			return "|c" .. hex
		end
	end
	return "|cffffffff"
end

-- Static facts about an item, or nil when the client has not loaded it yet. A nil answer also
-- asks the client to load it; GET_ITEM_INFO_RECEIVED follows.
-- { name, quality, itemLevel, reqLevel, typeName, subtypeName, maxStack, equipLoc,
--   sellPrice, classID, subclassID, bindType, isCraftingReagent }
function Compat.ItemFacts(item)
	local fn = Fn("C_Item", "GetItemInfo")
	local path = "modern"
	if not fn then
		fn, path = Global("GetItemInfo"), "legacy"
	end
	if not fn then
		Note("ItemFacts", "missing")
		return nil
	end
	Note("ItemFacts", path)
	local name, _, quality, itemLevel, reqLevel, typeName, subtypeName, maxStack, equipLoc, _, sellPrice,
		classID, subclassID, bindType, _, _, isCraftingReagent = Try("ItemFacts", fn, item)
	name = String(name)
	if not name then
		Compat.RequestItem(item)
		return nil
	end
	return {
		name = name,
		quality = Number(quality),
		itemLevel = Number(itemLevel),
		reqLevel = Number(reqLevel),
		typeName = String(typeName),
		subtypeName = String(subtypeName),
		maxStack = Number(maxStack),
		equipLoc = String(equipLoc),
		sellPrice = Number(sellPrice),
		classID = Number(classID),
		subclassID = Number(subclassID),
		bindType = Number(bindType),
		isCraftingReagent = Known(isCraftingReagent),
	}
end

-- Asks the client to load an item's data. Accepts an item id or a link.
function Compat.RequestItem(item)
	local itemID = type(item) == "number" and item or nil
	if not itemID and type(item) == "string" then
		itemID = tonumber(item:match("item:(%d+)"))
	end
	local fn = Fn("C_Item", "RequestLoadItemDataByID")
	if fn and itemID then
		Try("RequestItem", fn, itemID)
	end
end

-- True when the item in a bag slot belongs to an equipment set (the game's Equipment Manager),
-- false when it does not, nil when the client will not say.
function Compat.InEquipmentSet(bag, slot)
	local fn = Fn("C_Container", "GetContainerItemEquipmentSetInfo")
	if not fn then
		return nil
	end
	local ok, inSet = pcall(fn, bag, slot)
	if not ok or Known(inSet) == nil then
		return nil
	end
	return inSet == true
end

-- True inside a dungeon, raid, battleground or arena; false in the open world; nil when the
-- client will not say.
function Compat.InInstance()
	local fn = Global("IsInInstance")
	if not fn then
		return nil
	end
	local ok, inside = pcall(fn)
	if not ok or Known(inside) == nil then
		return nil
	end
	return inside == true
end

-- True only when the game says plainly that this item's look is one the player can still
-- collect and has not: a known appearance, not yet collected, and collectable by this
-- character. Anything the client cannot answer reads false.
function Compat.NewAppearance(link)
	local info = Fn("C_TransmogCollection", "GetItemInfo")
	local has = Fn("C_TransmogCollection", "PlayerHasTransmogByItemInfo")
	if not link or not info or not has then
		return false
	end
	local ok, appearanceID, sourceID = pcall(info, link)
	if not ok or not Number(appearanceID) or not Number(sourceID) then
		return false
	end
	local okHas, owned = pcall(has, link)
	if not okHas or owned ~= false then
		return false
	end
	local can = Fn("C_TransmogCollection", "PlayerCanCollectSource")
	if can then
		local okCan, hasData, canCollect = pcall(can, sourceID)
		if okCan and hasData == true and canCollect == false then
			return false
		end
	end
	return true
end

-- -------------------------------------------------------------------- quests

-- True when the character has turned the quest in.
function Compat.QuestCompleted(questID)
	return Ask(Fn("C_QuestLog", "IsQuestFlaggedCompleted"), questID) == true
end

-- Every quest the character has turned in, as a list of quest ids (the game's hidden flags
-- included), or nil when the client will not say. Takes a list or an id -> true map.
function Compat.CompletedQuestIDs()
	local all = Ask(Fn("C_QuestLog", "GetAllCompletedQuestIDs")) or Ask(Global("GetQuestsCompleted"))
	if type(all) ~= "table" then
		return nil
	end
	local ids = {}
	if #all > 0 then
		for _, questID in ipairs(all) do
			ids[#ids + 1] = Number(questID)
		end
	else
		for questID, done in pairs(all) do
			if done then
				ids[#ids + 1] = Number(questID)
			end
		end
	end
	return ids
end

-- True when the quest is in the quest log.
function Compat.QuestActive(questID)
	return Number(Ask(Fn("C_QuestLog", "GetLogIndexForQuestID"), questID)) ~= nil
end

-- True when the client calls the quest repeatable.
function Compat.QuestRepeatable(questID)
	return Ask(Fn("C_QuestLog", "IsRepeatableQuest"), questID) == true
end

-- What the client says a quest in the log pays: { items = { name, ... }, money = copper, xp = n },
-- or nil when the quest is not in the log or the client has none of the quest log reward calls.
-- Items are the fixed rewards first, then the ones to choose from. A name the client has not
-- loaded yet is left out (the next hover has it).
function Compat.QuestRewards(questID)
	if not Compat.QuestActive(questID) then
		return nil
	end
	local numFixed, fixed = Global("GetNumQuestLogRewards"), Global("GetQuestLogRewardInfo")
	local numChoice, choice = Global("GetNumQuestLogChoices"), Global("GetQuestLogChoiceInfo")
	local money, xp = Global("GetQuestLogRewardMoney"), Global("GetQuestLogRewardXP")
	if not (fixed or choice or money or xp) then
		return nil
	end
	local out = { items = {}, money = Number(Ask(money, questID)) or 0, xp = Number(Ask(xp, questID)) or 0 }
	local seen = {}
	local function Names(count, info)
		if not info then
			return
		end
		for i = 1, math.min(count or 0, 10) do
			local name = String(Ask(info, i, questID))
			if name and name ~= "" and not seen[name] then
				seen[name] = true
				out.items[#out.items + 1] = name
			end
		end
	end
	Names(Number(Ask(numFixed, questID)), fixed)
	Names(Number(Ask(numChoice, questID)), choice)
	return out
end

-- Copper as the game writes money (coin icons), or "1g 2s 3c" when the client cannot.
function Compat.CoinText(copper)
	local text = String(Ask(Fn("C_CurrencyInfo", "GetCoinTextureString"), copper))
		or String(Ask(Global("GetCoinTextureString"), copper))
	if text then
		return text
	end
	local g, sv, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local parts = {}
	if g > 0 then
		parts[#parts + 1] = g .. "g"
	end
	if sv > 0 then
		parts[#parts + 1] = sv .. "s"
	end
	if c > 0 or #parts == 0 then
		parts[#parts + 1] = c .. "c"
	end
	return table.concat(parts, " ")
end

-- A quest's title as the client knows it, or nil.
function Compat.QuestTitle(questID)
	return String(Ask(Fn("C_QuestLog", "GetTitleForQuestID"), questID))
end

-- "Name: 3/8" (classic wording) or "3/8 Name" (modern wording). Returns name, have, need, or nil
-- for objectives that are not counted (kill or event text without a count still returns nil).
function Compat.ParseObjective(text)
	if type(text) ~= "string" then
		return nil
	end
	local name, have, need = text:match("^(.-)%s*:%s*(%d+)%s*/%s*(%d+)%s*$")
	if not name then
		have, need, name = text:match("^(%d+)%s*/%s*(%d+)%s+(.-)%s*$")
	end
	if not name or name == "" then
		return nil
	end
	return name, tonumber(have), tonumber(need)
end

-- A quest's objectives from the log: { { text, type, finished, have, need, ... }, ... }.
local function Objectives(questID)
	local fn = Fn("C_QuestLog", "GetQuestObjectives")
	if not fn then
		Note("QuestObjectives", "missing")
		return {}
	end
	Note("QuestObjectives", "modern")
	local list = Try("QuestObjectives", fn, questID)
	local out = {}
	if type(list) ~= "table" or ns.IsSecret(list) then
		return out
	end
	for _, o in ipairs(list) do
		if type(o) == "table" then
			local text = String(o.text)
			local name, have, need = Compat.ParseObjective(text)
			out[#out + 1] = {
				text = text,
				type = String(o.type),
				finished = Known(o.finished) == true,
				have = Number(o.numFulfilled) or have,
				need = Number(o.numRequired) or need,
				itemName = (String(o.type) == "item" or String(o.type) == nil) and name or nil,
			}
		end
	end
	return out
end

-- True when the game calls the quest in the log complete (ready to turn in).
local function IsComplete(questID)
	local fn = Fn("C_QuestLog", "IsComplete")
	if fn then
		return Known(Try("IsComplete", fn, questID)) == true
	end
	return false
end

-- The quests in the log: { questID, title, level, frequency, isComplete, objectives = {...} }.
function Compat.QuestLog()
	local count = Fn("C_QuestLog", "GetNumQuestLogEntries")
	local info = Fn("C_QuestLog", "GetInfo")
	if not count or not info then
		Note("QuestLog", "missing")
		return {}
	end
	Note("QuestLog", "modern")
	local entries = Number(Try("QuestLog", count)) or 0
	local quests = {}
	for index = 1, entries do
		local q = Try("QuestLog", info, index)
		if type(q) == "table" and not ns.IsSecret(q) and Known(q.isHeader) ~= true then
			local questID = Number(q.questID)
			if questID and questID > 0 then
				quests[#quests + 1] = {
					questID = questID,
					title = String(q.title),
					level = Number(q.level),
					frequency = Number(q.frequency),
					isComplete = IsComplete(questID),
					objectives = Objectives(questID),
				}
			end
		end
	end
	return quests
end

-- -------------------------------------------------------------------- character

-- Profession skill lines worth reading. Forever adds a second line for each gathering
-- profession; both are read and reported, since either one may carry the rank.
Compat.PROFESSION_LINES = {
	[129] = "First Aid",
	[164] = "Blacksmithing",
	[165] = "Leatherworking",
	[171] = "Alchemy",
	[182] = "Herbalism",
	[185] = "Cooking",
	[186] = "Mining",
	[197] = "Tailoring",
	[202] = "Engineering",
	[333] = "Enchanting",
	[356] = "Fishing",
	[393] = "Skinning",
	[2944] = "Herbalism (Forever)",
	[2946] = "Mining (Forever)",
	[2947] = "Skinning (Forever)",
}

-- The character's profession skills: { [skillLineID] = { rank, maxRank } }.
function Compat.Skills()
	local fn = Fn("C_SkillInfo", "GetSkillLineInfoByID")
	local skills = {}
	if not fn then
		Note("Skills", "missing")
		return skills
	end
	Note("Skills", "modern")
	for id in pairs(Compat.PROFESSION_LINES) do
		local info = Try("Skills", fn, id)
		if type(info) == "table" and not ns.IsSecret(info) then
			local rank = Number(info.rank)
			if rank and rank > 0 then
				skills[id] = { rank = rank, maxRank = Number(info.maxRank) }
			end
		end
	end
	return skills
end

-- The recipes learned in the open profession window: skillLine, { [recipeID] = { name =,
-- reagents = { [itemID] = count } } }. Nil when the window shows someone else's profession
-- (a link, a guild list, an NPC) or nothing is listed yet. Out of combat only.
function Compat.ProfessionRecipes()
	local T = _G.C_TradeSkillUI
	if type(T) ~= "table" or (type(InCombatLockdown) == "function" and InCombatLockdown()) then
		return nil
	end
	for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
		if type(T[name]) == "function" and T[name]() then
			return nil
		end
	end
	if type(T.GetRecipeInfo) ~= "function" or type(T.GetRecipeSchematic) ~= "function" then
		Note("ProfessionRecipes", "missing")
		return nil
	end
	local base = type(T.GetBaseProfessionInfo) == "function" and Try("ProfessionRecipes", T.GetBaseProfessionInfo)
	local skillLine = type(base) == "table" and Number(base.professionID)
	local ids = (type(T.GetAllRecipeIDs) == "function" and Try("ProfessionRecipes", T.GetAllRecipeIDs))
		or (type(T.GetFilteredRecipeIDs) == "function" and Try("ProfessionRecipes", T.GetFilteredRecipeIDs))
	if not skillLine or type(ids) ~= "table" or #ids == 0 then
		return nil
	end
	Note("ProfessionRecipes", "modern")
	local recipes = {}
	for _, id in ipairs(ids) do
		local info = Try("ProfessionRecipes", T.GetRecipeInfo, id)
		local name = type(info) == "table" and String(info.name)
		if name and info.learned and not ns.IsSecret(name) then
			local schematic = Try("ProfessionRecipes", T.GetRecipeSchematic, id, false)
			local reagents = {}
			for _, slot in ipairs(type(schematic) == "table" and schematic.reagentSlotSchematics or {}) do
				local count = Number(slot.quantityRequired) or 1
				for _, reagent in ipairs(slot.reagents or {}) do
					local itemID = Number(reagent.itemID)
					if itemID then
						reagents[itemID] = count
					end
				end
			end
			recipes[id] = { name = name, reagents = reagents }
		end
	end
	return skillLine, recipes
end

-- What an item's own tooltip says that matters for a verdict: { use = the "Use:" line or nil,
-- conjured, classRestricted, otherClass (not for the player's class), classes, known ("Already known") },
-- or nil when the tooltip is not ready.
-- Cached per item for the session, except "known", which changes when the player learns it.
local factsCache = {}

-- Text without color codes, or nil.
local function Plain(text)
	return text and ns.StripColors(text)
end

-- True when "Mage, Warlock" (a tooltip's Classes: list) names the player's own class.
local function ForPlayerClass(list)
	local mine = type(UnitClass) == "function" and String((UnitClass("player")))
	if not mine then
		return true -- cannot tell: do not call it someone else's
	end
	for name in list:gmatch("[^,]+") do
		if Plain(name):match("^%s*(.-)%s*$") == mine then
			return true
		end
	end
	return false
end

-- True when text begins with prefix (a non-empty string).
local function StartsWith(text, prefix)
	return prefix ~= nil and prefix ~= "" and text:sub(1, #prefix) == prefix
end

-- What an item's own tooltip says that the item API does not: { use (the Use: line),
-- conjured, classRestricted, otherClass, classes, known, learnable, readable, questItem (the
-- "Quest Item" line), beginsQuest ("This Item Begins a Quest"), craftingReagent }, or nil.
-- Cached per item, except for learnable items, whose "already known" can change.
function Compat.TooltipFacts(itemID)
	local hit = factsCache[itemID]
	if hit ~= nil and (hit == false or not hit.learnable) then
		return hit or nil
	end
	local fn = Fn("C_TooltipInfo", "GetItemByID")
	if not fn then
		Note("UseText", "missing")
		return nil
	end
	local data = Try("UseText", fn, itemID)
	if type(data) ~= "table" or type(data.lines) ~= "table" or #data.lines == 0 then
		return nil
	end
	Note("UseText", "modern")
	local usePrefix = String(ITEM_SPELL_TRIGGER_ONUSE) or "Use:"
	local classesPrefix = (String(ITEM_CLASSES_ALLOWED) or "Classes: %s"):gsub("%%s.*$", "")
	local known = String(ITEM_SPELL_KNOWN) or "Already known"
	local conjured = String(ITEM_CONJURED) or "Conjured Item"
	local readable = String(ITEM_READABLE) or "<Right Click to Read>"
	local questItem = String(ITEM_BIND_QUEST) or "Quest Item"
	local beginsQuest = String(ITEM_STARTS_QUEST) or "This Item Begins a Quest"
	local reagent = String(PROFESSIONS_USED_IN_COOKING) or "Crafting Reagent"
	local out = { conjured = false, classRestricted = false, known = false }
	for _, line in ipairs(data.lines) do
		local text = type(line) == "table" and Plain(String(line.leftText))
		if text then
			if not out.use and StartsWith(text, usePrefix) then
				-- "|4singular:plural;" grammar codes: keep the plural.
				out.use = text:gsub("|4[^:;]*:([^;]*);", "%1")
			elseif text == conjured then
				out.conjured = true
			elseif StartsWith(text, classesPrefix) then
				out.classRestricted = true
				out.otherClass = not ForPlayerClass(text:sub(#classesPrefix + 1))
				out.classes = text:sub(#classesPrefix + 1)
			elseif text == known then
				out.known = true
			elseif text == readable or text:find("Right Click to Read", 1, true) or text:find("can be read", 1, true) then
				-- Forever's tooltips say "<This item can be read>".
				out.readable = true
			elseif text == questItem then
				out.questItem = true
			elseif text == beginsQuest then
				out.beginsQuest = true
			elseif text == reagent then
				out.craftingReagent = true
			end
		end
	end
	factsCache[itemID] = out
	return out
end

-- Remembers that an item teaches something, so its "Already known" is read fresh each time.
function Compat.MarkLearnable(itemID)
	local hit = factsCache[itemID]
	if type(hit) == "table" then
		hit.learnable = true
	end
end

-- The name of the spell an item casts when used ("Summon Myzrael"), or nil. Many quest items
-- show no Use: line, only this.
function Compat.ItemSpell(itemID)
	local fn = Fn("C_Item", "GetItemSpell")
	if not fn then
		Note("ItemSpell", "missing")
		return nil
	end
	Note("ItemSpell", "modern")
	return String((Try("ItemSpell", fn, itemID)))
end

-- The item's "Use:" line from its tooltip, or nil.
function Compat.UseText(itemID)
	local facts = Compat.TooltipFacts(itemID)
	return facts and facts.use or nil
end

-- Auctionator's last seen auction price (copper) and its age in days, or nil. Read through its
-- public API v1 only; nothing when Auctionator is not installed or has never seen the item.
local AUCTIONATOR_CALLER = "BagsNasty"

-- Auctionator's last price for an item and how many days old it is, or nil without
-- Auctionator or a price.
function Compat.AuctionPrice(itemID)
	local lib = type(Auctionator) == "table" and type(Auctionator.API) == "table" and Auctionator.API.v1
	if type(lib) ~= "table" or type(itemID) ~= "number" then
		return nil
	end
	local priceFn, ageFn, key = lib.GetAuctionPriceByItemID, lib.GetAuctionAgeByItemID, itemID
	if type(priceFn) ~= "function" then
		priceFn, ageFn, key = lib.GetAuctionPriceByItemLink, lib.GetAuctionAgeByItemLink, "item:" .. itemID
	end
	if type(priceFn) ~= "function" then
		Note("AuctionPrice", "missing")
		return nil
	end
	local price = Number(Try("AuctionPrice", priceFn, AUCTIONATOR_CALLER, key))
	if not price or price <= 0 then
		return nil
	end
	Note("AuctionPrice", "modern")
	local age = type(ageFn) == "function" and Number(Try("AuctionPrice", ageFn, AUCTIONATOR_CALLER, key)) or nil
	return price, age
end

-- Dual spec. Forever keeps two spec slots (talent groups); the client's GetSpecialization
-- answers the active slot (1 or 2), not which talent tree it is. So this reads the active slot,
-- then the points spent in each talent tree of that slot, best effort. The player can name each
-- slot with /bn spec, which wins over what is read here.
function Compat.SpecGroup()
	local fn = Fn("C_SpecializationInfo", "GetActiveSpecGroup") or Global("GetActiveTalentGroup")
	if not fn then
		Note("SpecGroup", "missing")
		return nil
	end
	Note("SpecGroup", "modern")
	return Number(Try("SpecGroup", fn))
end

-- Talent trees of one slot: { { name, points }, ... }, or nil when the client has no tree API.
-- GetTalentTabInfo's returns differ between client versions, so the name is the first string
-- and the points are the first whole number after it.
function Compat.TalentTrees(group)
	local count, info = Global("GetNumTalentTabs"), Global("GetTalentTabInfo")
	if not count or not info then
		Note("TalentTrees", "missing")
		return nil
	end
	local n = Number(Try("TalentTrees", count)) or 0
	local trees = {}
	for tab = 1, math.min(n, 4) do
		local results = { Try("TalentTrees", info, tab, false, false, group) }
		local name, points
		for i = 1, table.maxn(results) do
			local v = ns.Known(results[i])
			if not name and type(v) == "string" and v ~= "" and not v:find("[\\/]") then
				name = v
			elseif name and not points and type(v) == "number" and v >= 0 and v <= 100 and v % 1 == 0 then
				points = v
			end
		end
		if name then
			trees[#trees + 1] = { name = name, points = points }
		end
	end
	Note("TalentTrees", #trees > 0 and "legacy" or "empty")
	return #trees > 0 and trees or nil
end

-- { group, trees = { [group] = trees }, main = { [group] = tree name with the most points } }.
function Compat.Specialization()
	local spec = { group = Compat.SpecGroup(), trees = {}, main = {} }
	for group = 1, 2 do
		local trees = Compat.TalentTrees(group)
		if trees then
			spec.trees[group] = trees
			local best
			for _, tree in ipairs(trees) do
				if (tree.points or 0) > 0 and (not best or tree.points > best.points) then
					best = tree
				end
			end
			spec.main[group] = best and best.name or nil
		end
	end
	return spec
end

-- "Name-Realm" ("Name-Surname" on Forever), used only to keep each character's saved record
-- apart. Never exported.
function Compat.CharacterKey()
	local name = String(UnitName("player"))
	local realm = String(type(GetRealmName) == "function" and GetRealmName() or nil)
	if not name or name == "Unknown" then
		return nil
	end
	if not realm and type(UnitFullName) == "function" then
		-- Forever has no realm names: a character is its first name and its surname, and
		-- UnitFullName gives the surname where other clients give the realm.
		local _, surname = UnitFullName("player")
		surname = String(surname)
		realm = surname ~= "" and surname or nil
	end
	return name .. "-" .. (realm or "?")
end

-- The zone the player is in, by the name the map uses ("Undercity"), or nil.
function Compat.PlayerZone()
	local fn = Global("GetRealZoneText")
	if not fn then
		return nil
	end
	local ok, name = pcall(fn)
	return ok and String(name) or nil
end

-- A race's name in the client's language ("Tauren"), or nil.
function Compat.RaceName(raceID)
	local info = Ask(Fn("C_CreatureInfo", "GetRaceInfo"), raceID)
	return type(info) == "table" and String(info.raceName) or nil
end

-- -------------------------------------------------------------------- gear

-- What the character wears: { { slot = 1..19, link, itemID }, ... } in slot order, empty
-- slots left out. Only for the gear export.
function Compat.EquippedGear()
	local fn = Global("GetInventoryItemLink")
	if not fn then
		Note("EquippedGear", "missing")
		return {}
	end
	Note("EquippedGear", "modern")
	local gear = {}
	for slot = 1, 19 do
		local link = String(Try("EquippedGear", fn, "player", slot))
		local itemID = link and tonumber(link:match("item:(%d+)"))
		if itemID then
			gear[#gear + 1] = { slot = slot, link = link, itemID = itemID }
		end
	end
	return gear
end

-- An item's real level from its link (upgrades count), or nil.
function Compat.ItemLevel(link)
	return Number(Ask(Fn("C_Item", "GetDetailedItemLevelInfo"), link))
end

-- The name of the gem in socket index (1-4) of an item link, or nil.
function Compat.GemName(link, index)
	return String(Ask(Fn("C_Item", "GetItemGem"), link, index))
end

-- The character's first name, for the gear export only (other exports leave it out).
function Compat.PlayerName()
	local name = String(UnitName("player"))
	return name ~= "Unknown" and name or nil
end

-- The character's level, class, race, faction, skills and spec slots, secret values left out.
function Compat.Character()
	local _, classFile = UnitClass("player")
	local raceName, raceFile, raceID = UnitRace("player")
	local faction = UnitFactionGroup("player")
	return {
		level = Number(UnitLevel("player")),
		classFile = String(classFile),
		className = String((UnitClass("player"))),
		raceID = Number(raceID),
		raceName = String(raceName),
		raceFile = String(raceFile),
		faction = String(faction),
		skills = Compat.Skills(),
		specialization = Compat.Specialization(),
		money = Number(Global("GetMoney") and Global("GetMoney")()), -- copper
	}
end

-- -------------------------------------------------------------------- client

-- The client's version, build, interface number and project, for exports and /bn diag.
function Compat.ClientInfo()
	local version, build, _, interface = GetBuildInfo()
	return {
		version = String(version),
		build = String(build),
		interface = Number(interface),
		projectID = Number(WOW_PROJECT_ID),
		isForever = WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT,
	}
end

-- True when the named addon is loaded.
function Compat.IsAddOnLoaded(name)
	local fn = Fn("C_AddOns", "IsAddOnLoaded") or Global("IsAddOnLoaded")
	if not fn then
		return false
	end
	return Known(Try("IsAddOnLoaded", fn, name)) == true
end
