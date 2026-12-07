-- PackYerBags: when your bags are full and you try to loot something, a small window offers
-- the cheapest junk in your bags, with what each is worth. The cheapest is picked for you when it
-- is worth less than the loot; when everything is worth more, the window says so and picks
-- nothing. Press Delete & Loot: that one item is deleted and the loot is picked up. Cancel leaves
-- the loot.
--
-- Nothing is ever deleted without that button press. The player picks what can be offered
-- (Pack.Categories): weapons and armor by quality (grey and white by default, never epic or
-- better), white trade goods and cooking materials, white consumables, and grey junk plus items
-- BagsNasty (when installed) judged Trash or Sell (blue ones only when the player allows it).
-- Never: gear Pawn calls an upgrade, equipment set pieces, looks not yet collected, materials
-- that still give skill points, bags, gems, recipes, quivers, keys, pets, mounts, holiday
-- items, locked items, items with no vendor price, anything BagsNasty says to Keep, Use or
-- Maybe or has not judged yet, quest starters, quest items BagsNasty did not call Trash or
-- Sell, anything marked to always keep, and anything on the never-offer list (right-click an
-- item in the window). Delete & Loot checks all of it again.
--
-- This file: the rules (Pack.Eligible, Pack.Value, Pack.Choices), plain functions tests drive
-- without frames. The window is in Swap.lua.

local _, ns = ...
local PYB = ns.PYB
local Kit = LibStub("ForeverKit-1")

local Pack = PYB

Pack.CHOICES, Pack.CHOICES_MAX = 3, 10 -- how many bag items the window offers: default, most

-- How many bag items the window offers (the setting, 1 to CHOICES_MAX).
function Pack.ChoiceCount()
	local n = math.floor(tonumber(PYB.db and PYB.db.choices) or Pack.CHOICES)
	return math.max(1, math.min(Pack.CHOICES_MAX, n))
end
Pack.AUCTION_DAYS = 7 -- Auctionator prices older than this are ignored
Pack.AUCTION_CUT = 0.95 -- what an auction pays after the house's cut
Pack.WAIT = 3 -- seconds to wait for the game to confirm a delete
Pack.SCALE_MIN, Pack.SCALE_MAX = 0.5, 1.5

local Number, String = Kit.Number, Kit.String

-- Item classes that are never offered, whatever their quality.
local NEVER_CLASS = {
	[1] = true, -- containers (bags)
	[3] = true, -- gems
	[9] = true, -- recipes
	[11] = true, -- quivers and ammo pouches
	[13] = true, -- keys
	[17] = true, -- battle pets
}
-- Miscellaneous subclasses that are never offered: companion pets, holiday items, mounts.
local NEVER_MISC = { [2] = true, [3] = true, [5] = true }
local CLASS_TRADE_GOODS = 7
local CLASS_CONSUMABLE = 0
local CLASS_QUEST = 12
local CLASS_MISC = 15

-- BagsNasty verdicts that mean "get rid of it".
local DUMP = { DISCARD = true, VENDOR = true }
-- Verdicts that mean "hold on to it": never offered. Value: the label players see.
local HOLD = { KEEP = "Keep", USE = "Use", REVIEW = "Maybe" }
-- Eligible's reason for an item BagsNasty has not judged yet.
Pack.WAITING = "BagsNasty has not checked it yet"

-- -------------------------------------------------------------------- settings

-- True when the swap window may be offered (the setting is on).
function Pack.Enabled()
	return PYB.db ~= nil and PYB.db.enabled ~= false
end

-- db.never[itemID] = item name: items the player said never to offer.
function Pack.Never()
	local db = PYB.db
	if not db then
		return {}
	end
	if type(db.never) ~= "table" then
		db.never = {}
	end
	return db.never
end

-- -------------------------------------------------------------------- rules

local IsGear = Kit.Equippable

-- What the player lets Pack Yer Bags offer (settings page "What can be offered"):
-- { gear = { [quality] = true }, gearDungeon, tradeGoods, consumables, dump }. overrides, when
-- given, replace single fields (for tests and previews).
function Pack.Categories(overrides)
	local db = PYB.db or {}
	local cats = {
		gear = {
			[0] = db.gear0 ~= false,
			[1] = db.gear1 ~= false,
			[2] = db.gear2 == true,
			[3] = db.gear3 == true,
		},
		gearDungeon = db.gearDungeon == true,
		tradeGoods = db.tradeGoods ~= false,
		consumables = db.consumables ~= false,
		dump = db.dump ~= false,
		rare = db.dumpRare == true, -- blue (and better) items that are not gear
		faire = db.dumpFaire == true, -- Darkmoon Faire turn-ins
	}
	for k, v in pairs(overrides or {}) do
		cats[k] = v
	end
	return cats
end

-- True when BagsNasty keeps the item only because the Darkmoon Faire takes it for tickets: Keep,
-- every reason is a Darkmoon Faire quest, and no quest of any other kind is still ahead or in the
-- log.
function Pack.FaireOnly(verdict)
	if type(verdict) ~= "table" or verdict.action ~= "KEEP" or type(verdict.reasons) ~= "table"
		or #verdict.reasons == 0 then
		return false
	end
	for _, code in ipairs(verdict.reasons) do
		if code ~= "SEASONAL_QUEST" then
			return false
		end
	end
	for _, q in ipairs(type(verdict.quests) == "table" and verdict.quests or {}) do
		if q.state == "SEASONAL" and q.why ~= "Darkmoon Faire" then
			return false
		end
	end
	return true
end

-- Gear that is never offered, whatever its quality: something Pawn calls an upgrade, a piece of
-- an equipment set, or a look the player has not collected yet. Returns a reason or nil.
local function KeptGear(slot, bag, slotIndex)
	if bag and slotIndex and Kit.InEquipmentSet(bag, slotIndex) then
		return "equipment set"
	end
	if Pack.UpgradeFor(slot.link) then
		return "gear upgrade"
	end
	if Kit.NewAppearance(slot.link) then
		return "look not collected"
	end
	return nil
end

-- May this bag item be offered for deletion? `slot` is Kit.SlotItem's answer for bag, slotIndex,
-- `facts` Kit.ItemFacts', `verdict` BagsNasty's result for the item (or nil), `cats`
-- Pack.Categories() (read from the settings when left out). Returns true, or false and a short
-- reason (for tests and debug).
function Pack.Eligible(slot, facts, verdict, cats, bag, slotIndex)
	if not slot or not facts then
		return false, "unknown item"
	end
	cats = cats or Pack.Categories()
	local itemID = slot.itemID
	if slot.isLocked then
		return false, "locked"
	end
	if Pack.Never()[itemID] then
		return false, "never offer"
	end
	if PYB.AlwaysKept(itemID) then
		return false, "always keep"
	end
	if not PYB.Judged(itemID) then
		return false, Pack.WAITING
	end
	local action = verdict and verdict.action
	-- Darkmoon Faire turn-ins, when the player allows them: only ones a vendor pays for, never
	-- quest-class items (tickets, decks and cards stay).
	local faire = cats.faire and facts.classID ~= CLASS_QUEST and (facts.sellPrice or 0) > 0
		and Pack.FaireOnly(verdict)
	if HOLD[action] and not faire then
		return false, "BagsNasty says " .. HOLD[action]
	end
	local quest = bag and slotIndex and Pack.QuestFlag(bag, slotIndex, DUMP[action])
	if quest then
		return false, quest
	end
	if NEVER_CLASS[facts.classID] or (facts.classID == CLASS_MISC and NEVER_MISC[facts.subclassID or -1]) then
		return false, "protected kind of item"
	end
	local quality = slot.quality or facts.quality
	if quality and quality >= 4 then
		return false, "epic or better"
	end
	-- No vendor price: odd items (event tokens, quest leftovers) are only offered when BagsNasty
	-- itself judged them Trash or Sell.
	if (facts.sellPrice or 0) <= 0 and not DUMP[action] then
		return false, "no vendor price"
	end
	if IsGear(facts) then
		if not cats.gear[quality or -1] then
			return false, "gear of this quality is off"
		end
		if cats.gearDungeon and Kit.InInstance() ~= true then
			return false, "gear only in dungeons"
		end
		local kept = KeptGear(slot, bag, slotIndex)
		if kept then
			return false, kept
		end
		return true
	end
	-- Blue and better that is not gear: only when the player allows it.
	if (quality or 0) >= 3 and not cats.rare then
		return false, "blue item"
	end
	if quality == 0 then
		if facts.classID == CLASS_QUEST and not DUMP[action] then
			return false, "quest item"
		end
		if not cats.dump then
			return false, "junk is off"
		end
		return true
	end
	-- Materials (cloth, herbs, meat, fish...) by the trade goods setting, whatever BagsNasty says:
	-- a finished quest does not make a crafting material junk. On Forever many cooking
	-- ingredients (Stringy Wolf Meat, Meaty Bat Wing) are filed as white stackable Miscellaneous
	-- junk, so those count as materials too.
	local misc = facts.classID == CLASS_MISC and (facts.subclassID or 0) == 0 and (facts.maxStack or 1) > 1
	if facts.classID == CLASS_TRADE_GOODS or facts.isCraftingReagent == true or misc then
		if not cats.tradeGoods or quality ~= 1 or slot.isBound then
			return false, "trade goods"
		end
		if Pack.SkillMaterial(itemID, facts) then
			return false, "still gives skill points"
		end
		return true
	end
	-- Food, drink, potions, scrolls: everyday white ones only, by the consumables setting.
	if facts.classID == CLASS_CONSUMABLE then
		if not cats.consumables or (quality or 1) > 1 then
			return false, "consumable"
		end
		return true
	end
	if DUMP[action] then
		if not cats.dump then
			return false, "Sell and Trash items are off"
		end
		return true
	end
	return false, "not junk"
end

-- The game's own quest flags for a bag slot, as a reason not to offer it, or nil. A quest starter
-- is kept until its quest is done. A quest item only goes when BagsNasty called it Trash or Sell
-- (dump true).
function Pack.QuestFlag(bag, slotIndex, dump)
	local C = C_Container
	if type(C) ~= "table" or type(C.GetContainerItemQuestInfo) ~= "function" then
		return nil
	end
	local ok, info = pcall(C.GetContainerItemQuestInfo, bag, slotIndex)
	if not ok or type(info) ~= "table" or Kit.IsSecret(info) then
		return nil
	end
	local questID = Number(info.questID)
	if questID and questID > 0 then
		local Q = C_QuestLog
		local done = type(Q) == "table" and type(Q.IsQuestFlaggedCompleted) == "function"
			and select(2, pcall(Q.IsQuestFlaggedCompleted, questID))
		if Kit.Known(done) ~= true then
			return "starts a quest"
		end
	end
	if Kit.Known(info.isQuestItem) == true and not dump then
		return "quest item"
	end
	return nil
end

-- What a stack is worth in copper: the better of its vendor price and a recent auction price
-- after the house's cut (bound items cannot be listed). nil when neither is known.
function Pack.Value(itemID, count, facts, bound)
	local unit = facts and facts.sellPrice or nil
	if not bound then
		local price, age = Kit.AuctionPrice(PYB.NAME, itemID)
		if price and (age == nil or age <= Pack.AUCTION_DAYS) then
			local auction = math.floor(price * Pack.AUCTION_CUT)
			if not unit or auction > unit then
				unit = auction
			end
		end
	end
	if not unit then
		return nil
	end
	return unit * math.max(count or 1, 1)
end

-- Can freeing a slot in a bag of this family make room for an item of this family? Family 0
-- bags hold anything; profession bags (herbs, ore, enchanting...) only hold their own kind.
function Pack.Fits(bagFamily, itemFamily)
	if not bagFamily or bagFamily == 0 then
		return true
	end
	if not itemFamily or itemFamily == 0 then
		return false
	end
	local band = type(bit) == "table" and bit.band
	return band ~= nil and band(bagFamily, itemFamily) ~= 0
end

-- The unique ID of the item in a bag slot, so a delete can check it is still the same item.
function Pack.ItemGUID(bag, slot)
	local C = C_Item
	if type(ItemLocation) ~= "table" or type(C) ~= "table" or type(C.GetItemGUID) ~= "function" then
		return nil
	end
	local ok, guid = pcall(function()
		return C.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot))
	end)
	return ok and String(guid) or nil
end

-- True when that exact item is still in the bags, false when gone, nil when the game will not say.
function Pack.GUIDInBags(guid)
	local C = C_Item
	if type(C) == "table" and type(C.IsItemGUIDInInventory) == "function" then
		local ok, inBags = pcall(C.IsItemGUIDInInventory, guid)
		if ok then
			return inBags == true
		end
	end
	return nil
end

-- -------------------------------------------------------------------- skill-up materials

-- Materials that still give profession skill points are never offered, even with trade goods on.
-- Opening a profession window records the reagents of every learned recipe that is not grey yet
-- (per character, per profession). Until a profession's window has been opened, every material of
-- its kind is kept instead: herbs for Alchemy, cloth for Tailoring, and so on.
local MATERIAL_KINDS = { -- skill line -> trade goods subclasses it uses
	[171] = { [9] = true, [10] = true }, -- Alchemy: herbs, elemental
	[164] = { [7] = true, [10] = true }, -- Blacksmithing: metal and stone, elemental
	[202] = { [1] = true, [7] = true, [10] = true }, -- Engineering: parts, metal and stone, elemental
	[197] = { [5] = true, [10] = true }, -- Tailoring: cloth, elemental
	[165] = { [6] = true, [10] = true }, -- Leatherworking: leather, elemental
	[333] = { [12] = true, [10] = true }, -- Enchanting
	[185] = { [8] = true }, -- Cooking: meat and fish
	[129] = { [5] = true }, -- First Aid: cloth
}

-- This character's saved list of trade goods that still give skill points.
local function SkillRecord()
	local record = PYB.CharRecord()
	if not record then
		return nil
	end
	record.skillMats = type(record.skillMats) == "table" and record.skillMats or {}
	return record.skillMats
end

-- Does this material still give skill points in one of the character's professions?
function Pack.SkillMaterial(itemID, facts)
	local mats = SkillRecord() or {}
	for skillLine in pairs(Kit.Skills()) do
		local scanned = mats[skillLine]
		if type(scanned) == "table" then
			if scanned[itemID] then
				return true
			end
		else
			local kinds = MATERIAL_KINDS[skillLine]
			if kinds and facts and facts.classID == CLASS_TRADE_GOODS and kinds[facts.subclassID] then
				return true
			end
		end
	end
	return false
end

-- Records the reagents of learned, not yet grey recipes in the open profession window.
function Pack.ScanProfession()
	local T = C_TradeSkillUI
	if type(T) ~= "table" or Kit.InCombat() then
		return
	end
	for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
		if type(T[name]) == "function" and T[name]() then
			return -- someone else's profession
		end
	end
	local base = type(T.GetBaseProfessionInfo) == "function" and T.GetBaseProfessionInfo()
	local skillLine = type(base) == "table" and Number(base.professionID)
	local ids = (type(T.GetAllRecipeIDs) == "function" and T.GetAllRecipeIDs())
		or (type(T.GetFilteredRecipeIDs) == "function" and T.GetFilteredRecipeIDs())
	if not skillLine or type(ids) ~= "table" or #ids == 0 then
		return
	end
	local found = {}
	for _, id in ipairs(ids) do
		local info = T.GetRecipeInfo(id)
		local difficulty = type(info) == "table" and Number(info.relativeDifficulty)
		if info and info.learned ~= false and difficulty and difficulty < 3 then -- 3 = trivial (grey)
			local schematic = T.GetRecipeSchematic(id, false)
			for _, reagentSlot in ipairs(type(schematic) == "table" and schematic.reagentSlotSchematics or {}) do
				for _, reagent in ipairs(reagentSlot.reagents or {}) do
					local itemID = Number(reagent.itemID)
					if itemID then
						found[itemID] = true
					end
				end
			end
		end
	end
	local mats = SkillRecord()
	if mats then
		mats[skillLine] = found
	end
end

-- -------------------------------------------------------------------- gear upgrades (Pawn)

-- Inventory slots an item can go in, by its equip location.
local SLOTS = {
	INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
	INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
	INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
	INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
	INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
	INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
	INVTYPE_RELIC = { 18 },
}

-- True when Pawn is loaded and ready to compare gear.
local function PawnReady()
	local ready = _G.PawnIsReady
	if type(ready) ~= "function" then
		return false
	end
	local ok, yes = pcall(ready)
	return ok and yes == true and type(_G.PawnGetAllScalesEx) == "function"
		and type(_G.PawnGetItemData) == "function" and type(_G.PawnGetSingleValueFromItem) == "function"
end
Pack.PawnReady = PawnReady

-- Pawn's scales as { { name, label } }, visible ones first, or an empty list without Pawn.
function Pack.PawnScales()
	local out = {}
	if not PawnReady() then
		return out
	end
	local ok, list = pcall(_G.PawnGetAllScalesEx)
	for _, s in ipairs(ok and type(list) == "table" and list or {}) do
		out[#out + 1] = { name = s.Name, label = s.LocalizedName or s.Name, visible = s.IsVisible }
	end
	return out
end

-- A Pawn scale's display name.
local function ScaleLabel(name)
	for _, s in ipairs(Pack.PawnScales()) do
		if s.name == name then
			return s.label
		end
	end
	return name
end
Pack.ScaleLabel = ScaleLabel

-- The scales to judge loot with: the one or two picked in Settings, else Pawn's visible scales.
function Pack.UpgradeScales()
	local picked = {}
	for _, key in ipairs({ "pawn1", "pawn2" }) do
		local name = PYB.db and PYB.db[key]
		if type(name) == "string" and name ~= "" then
			picked[#picked + 1] = name
		end
	end
	if #picked > 0 then
		return picked
	end
	for _, s in ipairs(Pack.PawnScales()) do
		if s.visible then
			picked[#picked + 1] = s.name
		end
	end
	return picked
end

-- Is this item an upgrade over what the character wears, on one of the chosen Pawn scales?
-- Returns { scale = label, percent = 0.08 } for the best scale, or nil.
function Pack.UpgradeFor(link)
	if not link or not PawnReady() or not (PYB.db and PYB.db.upgrades ~= false) then
		return nil
	end
	local ok, item = pcall(_G.PawnGetItemData, link)
	if not ok or type(item) ~= "table" then
		return nil
	end
	local slots = SLOTS[item.InvType or ""]
	if not slots then
		return nil
	end
	if type(_G.PawnIsArmorBestTypeForPlayer) == "function" and not _G.PawnIsArmorBestTypeForPlayer(item) then
		return nil
	end
	local best
	for _, scale in ipairs(Pack.UpgradeScales()) do
		local okNew, new = pcall(_G.PawnGetSingleValueFromItem, item, scale)
		new = okNew and Number(new) or 0
		if new > 0 then
			local current
			for _, slot in ipairs(slots) do
				local worn = type(_G.PawnGetItemDataForInventorySlot) == "function"
					and select(2, pcall(_G.PawnGetItemDataForInventorySlot, slot)) or nil
				local value = 0
				if type(worn) == "table" then
					local okOld, old = pcall(_G.PawnGetSingleValueFromItem, worn, scale)
					value = okOld and Number(old) or 0
				end
				if current == nil or value < current then
					current = value -- two slots (rings, trinkets): beat the weaker one
				end
			end
			current = current or 0
			if new > current then
				local percent = current > 0 and (new - current) / current or 1
				if not best or percent > best.percent then
					best = { scale = ScaleLabel(scale), percent = percent }
				end
			end
		end
	end
	return best
end

-- Every bag item that may be offered to make room for `loot` ({ itemID, family }), cheapest
-- first: { bag, slot, itemID, link, name, icon, count, value, guid }. Pack.waiting: true when an
-- item was held back only because BagsNasty has not judged it yet.
function Pack.Candidates(loot)
	local C = Kit
	local cats = Pack.Categories()
	local out = {}
	Pack.waiting = false
	for _, bag in ipairs(C.CarriedBags()) do
		local _, family = C.FreeSlots(bag)
		if Pack.Fits(family, loot.family) then
			for slotIndex = 1, C.NumSlots(bag) do
				local slot = C.SlotItem(bag, slotIndex)
				if slot and slot.itemID ~= loot.itemID then
					local facts = C.ItemFacts(slot.itemID)
					local eligible, why = Pack.Eligible(slot, facts, PYB.Verdict(slot.itemID), cats, bag, slotIndex)
					Pack.waiting = Pack.waiting or why == Pack.WAITING
					if eligible then
						local value = Pack.Value(slot.itemID, slot.count, facts, slot.isBound)
						if value then
							out[#out + 1] = {
								bag = bag,
								slot = slotIndex,
								itemID = slot.itemID,
								link = slot.link,
								name = facts.name,
								icon = slot.icon,
								count = slot.count or 1,
								value = value,
							}
						end
					end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.value ~= b.value then
			return a.value < b.value
		end
		if a.count ~= b.count then
			return a.count < b.count
		end
		if a.bag ~= b.bag then
			return a.bag < b.bag
		end
		return a.slot < b.slot
	end)
	return out
end

-- The cheapest candidates, at most Pack.ChoiceCount(), whatever they are worth: the window shows
-- them even when they are all worth more than the loot (then nothing is picked for the player).
function Pack.Choices(loot)
	local out = {}
	for _, c in ipairs(Pack.Candidates(loot)) do
		out[#out + 1] = c
		if #out >= Pack.ChoiceCount() then
			break
		end
	end
	return out
end

-- The first choice is picked for the player only when it is worth less than the loot.
-- Loot needed for a quest, a gear upgrade, or "make room" (no loot) picks the cheapest anyway.
function Pack.DefaultPick(loot, choices)
	if choices[1] and (loot.priority or loot.makeRoom or choices[1].value < loot.value) then
		return 1
	end
	return nil
end

-- -------------------------------------------------------------------- loot window

-- Pack.lootOpen: the game's loot window is open. Pack.lastLootSlot: the slot clicked last.
Pack.lootOpen, Pack.lastLootSlot = false, nil

-- The loot window slot as { slot, itemID, link, name, icon, count, value, family }, or nil when
-- it holds no item (money, currency, already taken) or its value cannot be worked out.
function Pack.LootItem(slot)
	if not slot or type(GetLootSlotLink) ~= "function" or type(GetLootSlotInfo) ~= "function" then
		return nil
	end
	if type(GetNumLootItems) == "function" and slot > (Number(GetNumLootItems()) or 0) then
		return nil
	end
	local link = String(GetLootSlotLink(slot))
	local itemID = link and tonumber(link:match("item:(%d+)"))
	if not itemID then
		return nil
	end
	local icon, name, count, _, _, _, isQuestItem, questID = GetLootSlotInfo(slot)
	local facts = Kit.ItemFacts(itemID)
	local value = facts and Pack.Value(itemID, Number(count), facts, facts.bindType == 1)
	if not value then
		return nil
	end
	local loot = {
		slot = slot,
		itemID = itemID,
		link = link,
		name = String(name) or facts.name,
		icon = icon,
		count = Number(count) or 1,
		value = value,
		family = Kit.ItemFamily(itemID),
	}
	-- A quest in the log wants it: worth taking whatever its price.
	if Kit.Known(isQuestItem) == true then
		questID = Number(questID)
		local title = questID and Kit.QuestTitle(questID)
		loot.priority = "Needed for " .. (title and ("|cffffd100" .. Kit.EscapeText(title) .. "|r") or "a quest")
	else
		local upgrade = Pack.UpgradeFor(link)
		if upgrade then
			loot.priority = ("|cff40ff40Upgrade: +%d%% %s|r"):format(math.floor(upgrade.percent * 100 + 0.5),
				Kit.EscapeText(upgrade.scale))
		end
	end
	return loot
end

-- The loot slot the player just tried to take: the one clicked last if it still holds an item,
-- otherwise the first item left in the window (autoloot takes items without a click).
function Pack.StuckSlot()
	if Pack.lastLootSlot and Pack.LootItem(Pack.lastLootSlot) then
		return Pack.lastLootSlot
	end
	local n = type(GetNumLootItems) == "function" and Number(GetNumLootItems()) or 0
	for slot = 1, n do
		if Pack.LootItem(slot) then
			return slot
		end
	end
	return nil
end

-- The loot window's slots that hold an item Pack Yer Bags can weigh, in order.
function Pack.LootSlots()
	local slots = {}
	local n = type(GetNumLootItems) == "function" and Number(GetNumLootItems()) or 0
	for slot = 1, n do
		if Pack.LootItem(slot) then
			slots[#slots + 1] = slot
		end
	end
	return slots
end

