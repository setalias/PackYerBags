-- A small stand-in for the WoW: Forever client, enough to load PackYerBags and drive its events.
-- Adapted from BagsNasty's tests/mock.lua.
-- Tests describe the game in `Mock.state`, call Mock.Boot(), then fire events and run timers.
-- Update this file whenever the addon starts using a new API.

local Mock = {}

Mock.SECRET = setmetatable({}, { __tostring = function()
	return "<secret>"
end })

local ADDON_FILES -- read from the TOC

local function ReadToc(root)
	local files = {}
	for line in io.lines(root .. (Mock.toc or "PackYerBags.toc")) do
		line = line:gsub("\r", "")
		if line ~= "" and not line:match("^##") and not line:match("^#") then
			files[#files + 1] = line
		end
	end
	return files
end

-- -------------------------------------------------------------------- default world

function Mock.DefaultState()
	return {
		combat = false,
		level = 50,
		class = { "Shaman", "SHAMAN" },
		race = { "Orc", "Orc", 2 },
		faction = "Horde",
		bags = {
			[0] = { size = 16, family = 0, slots = {} },
			[1] = { size = 10, family = 0, slots = {} },
		},
		items = {}, -- [itemID] = { name, quality, ..., loaded = true }
		quests = {}, -- { { questID, title, level, isHeader, objectives = { {text, type, ...} } } }
		completed = {},
		skills = {}, -- [skillLineID] = rank
		apis = {}, -- [ "C_Container.GetContainerItemInfo" ] = false removes it
		metadataVersion = "@project-version@",
	}
end

-- -------------------------------------------------------------------- frames

local frames = {}

local function NewFrame(kind, name)
	local f = { kind = kind, name = name, scripts = {}, events = {}, shown = false, text = "" }
	function f:RegisterEvent(event)
		self.events[event] = true
	end
	function f:UnregisterEvent(event)
		self.events[event] = nil
	end
	function f:SetScript(script, fn)
		self.scripts[script] = fn
		-- As in the game: a key script turns keyboard input on, and keys stop at the frame.
		if fn and (script == "OnKeyDown" or script == "OnKeyUp") then
			self.keyboard = true
		end
	end
	function f:EnableKeyboard(on)
		self.keyboard = on and true or false
	end
	function f:SetPropagateKeyboardInput(on) -- restricted-ok: mock
		self.propagate = on and true or false
	end
	function f:GetScript(script)
		return self.scripts[script]
	end
	-- Anchors, kept so tests can see where a window was placed.
	function f:SetPoint(...)
		local anchors = rawget(self, "anchors") or {}
		anchors[#anchors + 1] = { ... }
		rawset(self, "anchors", anchors)
	end
	function f:ClearAllPoints()
		rawset(self, "anchors", {})
	end
	function f:Show()
		self.shown = true
	end
	function f:Hide()
		self.shown = false
		if self.scripts.OnHide then
			self.scripts.OnHide(self)
		end
	end
	function f:IsShown()
		return self.shown
	end
	function f:SetText(text)
		self.text = text
	end
	function f:GetText()
		return self.text
	end
	function f:SetHeight(h)
		self.height = h
	end
	-- Kept so tests can see how big a window was made.
	function f:SetSize(w, h)
		rawset(self, "sized", { w, h })
	end
	function f:SetJustifyH(h)
		self.justifyH = h
	end
	function f:SetTitle(title)
		self.title = title
	end
	function f:HighlightText()
		self.highlighted = true
	end
	function f:CreateFontString()
		return NewFrame("FontString")
	end
	function f:CreateTexture()
		return NewFrame("Texture")
	end
	function f:GetStringHeight()
		return 12
	end
	function f:GetWidth()
		return 140
	end
	function f:IsVisible()
		return self.shown
	end
	function f:SetAlpha(a)
		self.alpha = a
	end
	function f:SetShown(on)
		if on then
			self:Show()
		else
			self.shown = false
		end
	end
	function f:SetEnabled(on)
		self.enabled = on and true or false
	end
	function f:IsEnabled()
		return rawget(self, "enabled") ~= false
	end
	function f:SetChecked(v)
		self.checked = v and true or false
	end
	function f:GetChecked()
		return self.checked == true
	end
	setmetatable(f, {
		-- Any game method the mock does not model is a no-op. Refresh and Paint are the kit's own
		-- optional fields on its controls (never game methods), so those stay nil when unset.
		__index = function(_, key)
			if key == "Refresh" or key == "Paint" then
				return nil
			end
			return function() end
		end,
	})
	frames[#frames + 1] = f
	if name then
		_G[name] = f
	end
	return f
end

-- Frames that would swallow every key press: keyboard on, keys not passed on.
function Mock.KeyboardTraps()
	local out = {}
	for _, f in ipairs(frames) do
		if rawget(f, "keyboard") and not rawget(f, "propagate") then
			out[#out + 1] = f.name or f.kind
		end
	end
	return out
end

function Mock.Fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then
			f.scripts.OnEvent(f, event, ...)
		end
	end
end

-- -------------------------------------------------------------------- timers

local timers = {}

function Mock.RunTimers()
	local guard = 0
	while #timers > 0 do
		guard = guard + 1
		assert(guard < 100, "timers keep scheduling timers")
		local batch = timers
		timers = {}
		for _, fn in ipairs(batch) do
			fn()
		end
	end
end

function Mock.PendingTimers()
	return #timers
end

-- -------------------------------------------------------------------- client API

local function Maybe(state, path, fn)
	if state.apis[path] == false then
		return nil
	end
	return fn
end

local function Install(state)
	Mock.chat = {}
	Mock.requested = {}
	frames, timers = {}, {}

	_G.issecretvalue = function(v)
		return v == Mock.SECRET
	end
	_G.DEFAULT_CHAT_FRAME = {
		AddMessage = function(_, msg)
			Mock.chat[#Mock.chat + 1] = msg
		end,
	}
	_G.CreateFrame = function(kind, name, _, template)
		local f = NewFrame(kind, name)
		f.template = template
		return f
	end
	_G.UIParent = NewFrame("Frame", "UIParent")
	_G.UISpecialFrames = {}
	-- The AddOn Compartment: entries added with RegisterAddon land in .entries.
	_G.AddonCompartmentFrame = { entries = {} }
	function _G.AddonCompartmentFrame:RegisterAddon(data)
		self.entries[#self.entries + 1] = data
	end
	_G.SlashCmdList = {}
	_G.InCombatLockdown = function()
		return state.combat
	end
	local held = state.held or {}
	_G.IsControlKeyDown = function()
		return held.ctrl == true
	end
	_G.IsAltKeyDown = function()
		return held.alt == true
	end
	_G.IsShiftKeyDown = function()
		return held.shift == true
	end
	_G.time = os.time
	_G.GetTime = function()
		return state.now or 100
	end
	_G.C_Timer = {
		After = function(_, fn)
			timers[#timers + 1] = fn
		end,
	}
	_G.NUM_BAG_SLOTS = 4
	_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
	_G.WOW_PROJECT_ID = 18
	_G.WOW_PROJECT_CAMELOT = 18
	_G.GetBuildInfo = function()
		return "1.60.1", "71139", "Nov 25 2026", 16001
	end
	_G.UnitLevel = function()
		return state.level
	end
	_G.UnitClass = function()
		return state.class[1], state.class[2]
	end
	_G.UnitRace = function()
		return state.race[1], state.race[2], state.race[3]
	end
	_G.UnitFactionGroup = function()
		return state.faction
	end
	_G.UnitName = function()
		return state.name or "Thrallson"
	end
	_G.GetRealmName = function()
		return "Testrealm"
	end
	_G.date = os.date
	-- Forever: keyring at -1, reagent bag 5, character bank tabs 6 to 11 (Mainline layout).
	_G.Enum = state.enum or {
		BagIndex = {
			Keyring = -1, Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5,
			CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, CharacterBankTab_3 = 8,
			CharacterBankTab_4 = 9, CharacterBankTab_5 = 10, CharacterBankTab_6 = 11,
			AccountBankTab_1 = 12, Bankbag = -4,
		},
		BankType = { Character = 0, Account = 2 },
		TooltipDataType = { Item = 0, Spell = 1 },
	}
	_G.BANK_CONTAINER = state.bankContainer
	_G.NUM_BANKBAGSLOTS = state.numBankBagSlots
	_G.C_Bank = {
		FetchPurchasedBankTabIDs = function(bankType)
			if bankType == 0 then
				return state.purchasedTabs or {}
			end
			return {}
		end,
	}
	_G.C_AddOns = {
		GetAddOnMetadata = function(_, field)
			if field == "Version" then
				return state.metadataVersion
			end
		end,
		IsAddOnLoaded = function(name)
			return state.loadedAddons and state.loadedAddons[name] == true
		end,
	}

	local function Bag(bag)
		return state.bags[bag]
	end
	local function Slot(bag, slot)
		local b = Bag(bag)
		return b and b.slots[slot]
	end

	_G.C_Container = {
		GetContainerNumSlots = Maybe(state, "C_Container.GetContainerNumSlots", function(bag)
			local b = Bag(bag)
			return b and b.size or 0
		end),
		GetContainerNumFreeSlots = Maybe(state, "C_Container.GetContainerNumFreeSlots", function(bag)
			local b = Bag(bag)
			if not b then
				return 0, 0
			end
			local used = 0
			for _ in pairs(b.slots) do
				used = used + 1
			end
			return b.size - used, b.family
		end),
		GetContainerItemInfo = Maybe(state, "C_Container.GetContainerItemInfo", function(bag, slot)
			local s = Slot(bag, slot)
			if not s then
				return nil
			end
			local item = state.items[s.itemID] or {}
			return {
				itemID = s.itemID,
				stackCount = s.count,
				hyperlink = s.link or ("|cffffffff|Hitem:" .. s.itemID .. "::::::::|h[" .. tostring(item.name) .. "]|h|r"),
				quality = item.quality,
				iconFileID = 134400,
				isLocked = false,
				isBound = s.bound or false,
				hasNoValue = (item.sellPrice or 0) == 0,
				hasLoot = s.loot or false,
			}
		end),
		GetContainerItemQuestInfo = Maybe(state, "C_Container.GetContainerItemQuestInfo", function(bag, slot)
			local s = Slot(bag, slot)
			return {
				isQuestItem = s and s.questItem or false,
				questID = s and s.startsQuest or nil,
				isActive = false,
			}
		end),
	}
	-- Legacy globals exist only when a test asks for them.
	_G.GetContainerNumSlots = nil
	_G.GetContainerItemInfo = nil
	if state.legacyContainer then
		_G.GetContainerNumSlots = function(bag)
			local b = Bag(bag)
			return b and b.size or 0
		end
		_G.GetContainerItemInfo = function(bag, slot)
			local s = Slot(bag, slot)
			if not s then
				return nil
			end
			return 134400, s.count, false, 1, false, false, "legacylink:" .. s.itemID, false, false, s.itemID, s.bound
		end
	end

	_G.C_Item = {
		GetItemInfo = Maybe(state, "C_Item.GetItemInfo", function(item)
			local id = type(item) == "number" and item or tonumber(tostring(item):match("item:(%d+)"))
			local i = id and state.items[id]
			if not i or i.loaded == false then
				return nil
			end
			return i.name, "link", i.quality, i.itemLevel or 1, i.reqLevel or 0, i.typeName or "Miscellaneous",
				i.subtypeName or "Junk", i.maxStack or 20, i.equipLoc or "", 134400, i.sellPrice or 0, i.classID or 15,
				i.subclassID or 0, i.bindType or 0, 0, nil, i.reagent or false
		end),
		RequestLoadItemDataByID = function(id)
			Mock.requested[id] = (Mock.requested[id] or 0) + 1
		end,
		-- Instant facts come from the client's own files, so they answer even before loading.
		GetItemInfoInstant = function(id)
			local i = state.items[id]
			if not i then
				return nil
			end
			return id, i.typeName or "Miscellaneous", i.subtypeName or "Junk", i.equipLoc or "", 134400,
				i.classID or 15, i.subclassID or 0
		end,
		GetItemSpell = function(id)
			local i = state.items[id]
			if i and i.spellID then
				return i.spellName, i.spellID
			end
			return nil
		end,
	}

	-- Item ids that stay the same while the item exists: "guid:<bag>:<slot>:<itemID>".
	local function GuidAt(bag, slot)
		local s = Slot(bag, slot)
		return s and (s.guid or ("guid:%d:%d:%d"):format(bag, slot, s.itemID)) or nil
	end
	_G.ItemLocation = {
		CreateFromBagAndSlot = function(_, bag, slot)
			return { bag = bag, slot = slot }
		end,
	}
	C_Item.GetItemGUID = function(loc)
		return GuidAt(loc.bag, loc.slot)
	end
	C_Item.IsItemGUIDInInventory = function(guid)
		for bag, b in pairs(state.bags) do
			for slot in pairs(b.slots) do
				if GuidAt(bag, slot) == guid then
					return true
				end
			end
		end
		return false
	end
	-- state.blockDelete: the game ignores the delete (as a blocked call would).
	Mock.deleted = {}
	C_Item.DeleteItem = function(guid) -- restricted-ok: mock
		Mock.deleted[#Mock.deleted + 1] = guid
		if state.blockDelete then
			return
		end
		for bag, b in pairs(state.bags) do
			for slot in pairs(b.slots) do
				if GuidAt(bag, slot) == guid then
					b.slots[slot] = nil
					return
				end
			end
		end
	end
	C_Item.GetItemFamily = function(id)
		local i = state.items[id]
		return i and i.family or 0
	end
	-- Lua 5.1 has no bit library; the game does.
	_G.bit = { band = function(a, b)
		local r, p = 0, 1
		while a > 0 and b > 0 do
			if a % 2 == 1 and b % 2 == 1 then
				r = r + p
			end
			a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
		end
		return r
	end }

	-- The loot window: state.loot = { { itemID = n, count = n }, ... } (nil entries are taken).
	_G.ERR_INV_FULL = "Inventory is full."
	Mock.looted = {}
	_G.GetNumLootItems = function()
		return state.loot and table.maxn(state.loot) or 0
	end
	_G.GetLootSlotLink = function(slot)
		local l = state.loot and state.loot[slot]
		local item = l and state.items[l.itemID]
		return l and ("|cff9d9d9d|Hitem:" .. l.itemID .. "::::::::|h[" .. tostring(item and item.name) .. "]|h|r") or nil
	end
	_G.GetLootSlotInfo = function(slot)
		local l = state.loot and state.loot[slot]
		local item = l and state.items[l.itemID]
		if not l then
			return nil
		end
		return 134400, item and item.name, l.count or 1, nil, item and item.quality, false, l.quest ~= nil, l.quest
	end
	_G.LootSlot = function(slot)
		Mock.looted[#Mock.looted + 1] = slot
		if state.loot then
			state.loot[slot] = nil
		end
	end

	_G.C_QuestLog = {
		GetNumQuestLogEntries = Maybe(state, "C_QuestLog.GetNumQuestLogEntries", function()
			return #state.quests, #state.quests
		end),
		GetInfo = function(index)
			local q = state.quests[index]
			if not q then
				return nil
			end
			return { title = q.title, questID = q.questID, level = q.level, isHeader = q.isHeader or false }
		end,
		GetQuestObjectives = function(questID)
			for _, q in ipairs(state.quests) do
				if q.questID == questID then
					return q.objectives or {}
				end
			end
			return {}
		end,
		IsComplete = function(questID)
			for _, q in ipairs(state.quests) do
				if q.questID == questID then
					return q.complete == true
				end
			end
			return false
		end,
		IsQuestFlaggedCompleted = function(questID)
			return state.completed[questID] == true
		end,
		GetLogIndexForQuestID = function(questID)
			for i, q in ipairs(state.quests) do
				if q.questID == questID then
					return i
				end
			end
			return nil
		end,
		IsRepeatableQuest = function(questID)
			return state.repeatable and state.repeatable[questID] == true or false
		end,
		GetTitleForQuestID = function(questID)
			for _, q in ipairs(state.quests) do
				if q.questID == questID then
					return q.title
				end
			end
			return nil
		end,
	}
	_G.C_SkillInfo = {
		GetSkillLineInfoByID = function(id)
			local rank = state.skills[id]
			if not rank then
				return nil
			end
			return { rank = rank, maxRank = 300 }
		end,
	}
	_G.C_SpecializationInfo = {
		GetSpecialization = function()
			return state.spec
		end,
		GetActiveSpecGroup = function()
			return state.specGroup or 1
		end,
	}
	_G.wipe = function(t)
		for k in pairs(t) do
			t[k] = nil
		end
		return t
	end
	_G.GetRealZoneText = function()
		return state.zone
	end
	_G.C_Map = {
		GetAreaInfo = function(areaID)
			return state.areas and state.areas[areaID]
		end,
		-- state.position = { mapID, x, y } (0 to 1): the player stands on that map.
		GetPlayerMapPosition = function(mapID)
			local p = state.position
			if not p or p[1] ~= mapID then
				return nil
			end
			return { GetXY = function()
				return p[2], p[3]
			end }
		end,
	}
	_G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
	_G.C_TooltipInfo = {
		GetItemByID = function(id)
			local i = state.items[id]
			if not i or i.loaded == false then
				return nil
			end
			local lines = { { leftText = i.name } }
			for _, text in ipairs(i.tip or {}) do -- other tooltip lines ("Conjured Item", "Already known")
				lines[#lines + 1] = { leftText = text }
			end
			if i.use then
				lines[#lines + 1] = { leftText = "|cff00ff00Use: " .. i.use .. "|r" }
			end
			return { type = 0, id = id, lines = lines }
		end,
	}
	_G.C_Reputation = {
		GetFactionDataByID = function(id)
			local name = state.factions and state.factions[id]
			return name and { factionID = id, name = name } or nil
		end,
	}
	_G.GetActiveTalentGroup = nil
	_G.GetNumTalentTabs = state.talents and function()
		return #state.talents[1]
	end or nil
	_G.GetTalentTabInfo = state.talents and function(tab, _, _, group)
		local t = state.talents[group or 1][tab]
		-- Wrath-style returns: id, name, description, icon, pointsSpent, background
		return 260 + tab, t[1], "A tree.", 136048, t[2], "Shaman" .. t[1]
	end or nil
	-- Tooltips: post calls are kept so tests can run them on a fake tooltip.
	Mock.tooltipCalls = {}
	_G.TooltipDataProcessor = {
		AddTooltipPostCall = function(kind, fn)
			Mock.tooltipCalls[#Mock.tooltipCalls + 1] = { kind = kind, fn = fn }
		end,
	}
	_G.GameTooltip = NewFrame("GameTooltip", "GameTooltip")
	_G.Minimap = NewFrame("Minimap", "Minimap")
	Mock.settings = { categories = {}, opened = nil }
	_G.Settings = {
		RegisterCanvasLayoutCategory = function(panel, name)
			local category = { panel = panel, name = name }
			function category:GetID()
				return name
			end
			return category
		end,
		RegisterCanvasLayoutSubcategory = function(parent, panel, name)
			local category = { panel = panel, name = name, parent = parent }
			function category:GetID()
				return name
			end
			Mock.settings.subcategories = Mock.settings.subcategories or {}
			table.insert(Mock.settings.subcategories, category)
			return category
		end,
		RegisterAddOnCategory = function(category)
			Mock.settings.categories[#Mock.settings.categories + 1] = category
		end,
		OpenToCategory = function(id)
			Mock.settings.opened = id
		end,
	}
	if state.questieData then
		Mock.InstallQuestie(state, state.questieData)
	else
		_G.QuestDB, _G.ItemDB, _G.NpcDB = nil, nil, nil
	end
	_G.LibQuestieDB = state.questie
	_G.QuestieLoader = state.questieLoader -- the Questie addon, when a test installs one
	_G.Auctionator = state.auctionator
	_G.Baganator = state.baganator
	_G.PackYerBagsDB = state.savedDB
	_G.BagsNastyDB = state.bagsNastyDB
	_G.BagsNastyAPI = state.bagsNastyAPI
	_G.BagsNasty_PackConfirm = state.oldBagsNastyConfirm
	_G.LibStub, _G.PackYerBags = nil, nil
end

-- -------------------------------------------------------------------- QuestieDB

-- A QuestieDB stand-in with its public API: LibQuestieDB, QuestDB, ItemDB, NpcDB.
-- data = { quests = { [id] = { field = value } }, items = {...}, npcs = {...},
--          raceMaskById = {...}, classKeys = {...}, contract = 5 }
local function Entity(rows)
	return {
		GetAll = function(id, keys)
			local row = rows[id]
			if not row then
				return nil
			end
			local out = {}
			for i, key in ipairs(keys) do
				out[i] = row[key]
			end
			return out
		end,
		GetAllIds = function()
			local ids = {}
			for id in pairs(rows) do
				ids[#ids + 1] = id
			end
			table.sort(ids)
			return ids
		end,
	}
end

function Mock.InstallQuestie(state, data)
	local contract = data.contract or 5
	state.questie = {
		contractVersion = contract,
		readMode = "baked",
		RequireContract = function(need)
			if need <= contract then
				return true
			end
			return false, "contract " .. contract
		end,
		Support = {
			Get = function(name)
				if name == "ZoneDB" then
					return { private = { areaIdToUiMapId = data.uiMaps or {} } }
				end
			end,
		},
		Enum = {
			raceMaskById = data.raceMaskById or { [2] = 2, [5] = 16, [1] = 1 },
			factionRaceMasks = data.factionRaceMasks or { Alliance = 77, Horde = 178 },
			classKeys = data.classKeys or { SHAMAN = 64, WARRIOR = 1, MAGE = 128 },
		},
	}
	_G.QuestDB = Entity(data.quests or {})
	_G.ItemDB = Entity(data.items or {})
	_G.NpcDB = Entity(data.npcs or {})
end

-- -------------------------------------------------------------------- boot

-- Loads every file the TOC lists into a fresh namespace. Returns the namespace.
function Mock.Boot(state, root)
	root = root or Mock.root or "./"
	Mock.state = state or Mock.DefaultState()
	Install(Mock.state)
	ADDON_FILES = ADDON_FILES or ReadToc(root)
	local ns = {}
	for _, file in ipairs(ADDON_FILES) do
		local chunk, err = loadfile(root .. file:gsub("\\", "/"))
		assert(chunk, err)
		chunk(Mock.addon or "PackYerBags", ns)
	end
	Mock.ns = ns
	return ns
end

-- Boot, log in, and let the first scan run.
function Mock.Login(state, root)
	local ns = Mock.Boot(state, root)
	Mock.Fire("PLAYER_LOGIN")
	Mock.RunTimers()
	return ns
end

function Mock.TocFiles(root)
	return ReadToc(root or Mock.root or "./")
end

-- Puts an item in a slot (and defines it, if it is new).
function Mock.Put(state, bag, slot, itemID, count, item, extra)
	if item then
		state.items[itemID] = item
	end
	local s = { itemID = itemID, count = count }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	state.bags[bag].slots[slot] = s
	return s
end

return Mock
