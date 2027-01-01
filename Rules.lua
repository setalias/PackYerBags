-- PackYerBags: when your bags are full and you try to loot something, a small window offers
-- the cheapest junk in your bags, with what each is worth. The cheapest is picked for you when it
-- is worth less than the loot; when everything is worth more, the window says so and picks
-- nothing. Press Delete & Loot: that one item is deleted and the loot is picked up. Cancel leaves
-- the loot.
--
-- Nothing is ever deleted without that button press. The player picks what can be offered
-- (PYB.Categories): weapons and armor by quality (grey and white by default, never epic or
-- better), white trade goods and cooking materials, white consumables, and grey junk plus items
-- BagsNasty (when installed) judged Trash or Sell (blue ones only when the player allows it).
-- Anything on BagsNasty's Always sell list is offered first, like junk.
-- Never: gear Pawn calls an upgrade, equipment set pieces, looks not yet collected, materials
-- that still give skill points, bags, gems, recipes, quivers, keys, pets, mounts, holiday
-- items, locked items, items with no vendor price, anything BagsNasty says to Keep, Tool, Use or
-- Maybe or has not judged yet, quest starters, quest items BagsNasty did not call Trash or
-- Sell, anything marked to always keep, and anything on the never-offer list (right-click an
-- item in the window). Delete & Loot checks all of it again.
--
-- This file: the rules (PYB.Eligible, PYB.Value, PYB.Choices), plain functions tests drive
-- without frames. The window is in Swap.lua.

local _, ns = ...
local PYB = ns.PYB
local L = PYB.L
local Kit = LibStub("ForeverKit-1")

PYB.CHOICES, PYB.CHOICES_MAX = 7, 15 -- how many bag items the window offers: default, most

-- How many bag items the window offers (the setting, 1 to CHOICES_MAX).
function PYB.ChoiceCount()
	local n = math.floor(tonumber(PYB.db and PYB.db.choices) or PYB.CHOICES)
	return math.max(1, math.min(PYB.CHOICES_MAX, n))
end
PYB.AUCTION_DAYS = 7 -- Auctionator prices older than this are ignored
PYB.AUCTION_CUT = 0.95 -- what an auction pays after the house's cut
PYB.WAIT = 3 -- seconds to wait for the game to confirm a delete
PYB.ARMED = 4 -- seconds the "Sure?" button waits for its second click
PYB.SCALE_MIN, PYB.SCALE_MAX = 0.5, 1.5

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

-- BagsNasty verdicts that mean "get rid of it" -> the kind of offer (PYB.KIND).
local DUMP = { DISCARD = "TRASH", VENDOR = "SELL" }
-- Verdicts that mean "hold on to it": never offered -> why not (PYB.WHY).
local HOLD = { KEEP = "HOLD_KEEP", TOOL = "HOLD_TOOL", USE = "HOLD_USE", REVIEW = "HOLD_MAYBE" }

-- Why an item is not offered: PYB.Eligible's codes and what the log and window say for each.
PYB.WHY = {
	UNKNOWN = L["unknown item"],
	LOCKED = L["locked"],
	NEVER = L["never offer"],
	KEPT = L["always keep"],
	WAITING = L["BagsNasty has not checked it yet"],
	HOLD_KEEP = L["BagsNasty says Keep"],
	HOLD_TOOL = L["BagsNasty says Tool"],
	HOLD_USE = L["BagsNasty says Use"],
	HOLD_MAYBE = L["BagsNasty says Maybe"],
	QUEST_STARTER = L["starts a quest"],
	QUEST_ITEM = L["quest item"],
	PROTECTED = L["protected kind of item"],
	EPIC = L["epic or better"],
	NO_PRICE = L["no vendor price"],
	GEAR_OFF = L["gear of this quality is off"],
	GEAR_DUNGEON = L["gear only in dungeons"],
	GEAR_SET = L["equipment set"],
	GEAR_UPGRADE = L["gear upgrade"],
	GEAR_LOOK = L["look not collected"],
	BLUE = L["blue item"],
	JUNK_OFF = L["junk is off"],
	GOODS_OFF = L["trade goods are off"],
	GOODS = L["trade goods"],
	SKILL = L["still gives skill points"],
	FOOD_OFF = L["consumables are off"],
	FOOD = L["consumable"],
	DUMP_OFF = L["Sell and Trash items are off"],
	NOT_JUNK = L["not junk"],
	LIMIT = L["within your keep limit"],
}

-- What kind of offer an item is: PYB.Eligible's codes. `tier` orders the window: Trash and grey
-- junk first, then everything else together, cheapest first, so 25c Cave Moss comes before a
-- Sell item worth a gold. `order` breaks a tie in value (Sell before things still worth having).
-- `label` is the quiet word on the item's row.
PYB.KIND = {
	TRASH = { tier = 1, order = 1, label = L["Trash"] },
	JUNK = { tier = 1, order = 1, label = L["Junk"] },
	SELL = { tier = 2, order = 1, label = L["Sell"] },
	GOODS = { tier = 2, order = 2, label = L["Material"] },
	FAIRE = { tier = 2, order = 2, label = L["Faire turn-in"] },
	FOOD = { tier = 2, order = 2, label = L["Consumable"] },
	GEAR = { tier = 2, order = 2, label = L["Gear"] },
	EXTRA = { tier = 1, order = 1, label = L["Extra"] },
	SOLD = { tier = 1, order = 1, label = L["Always sell"] },
}

-- -------------------------------------------------------------------- settings

-- True when the swap window may be offered (the setting is on).
function PYB.Enabled()
	return PYB.db ~= nil and PYB.db.enabled ~= false
end

-- db.never[itemID] = item name: items the player said never to offer.
function PYB.Never()
	local db = PYB.db
	if not db then
		return {}
	end
	if type(db.never) ~= "table" then
		db.never = {}
	end
	return db.never
end

-- db.limits[itemID] = { name, n }: keep at most n of the item; the rest may be offered.
function PYB.Limits()
	local db = PYB.db
	if not db then
		return {}
	end
	if type(db.limits) ~= "table" then
		db.limits = {}
	end
	return db.limits
end

-- The most of an item the player keeps (their "Keep at most"), or nil when no limit is set.
function PYB.Limit(itemID)
	local entry = PYB.Limits()[itemID]
	local n = type(entry) == "table" and tonumber(entry.n) or nil
	return n and n >= 0 and math.floor(n) or nil
end

-- Sets "Keep at most n" for an item (nil n removes it). An item with a limit leaves the never
-- offer list: the limit says what may go.
function PYB.SetLimit(itemID, n, name)
	if not n then
		PYB.Limits()[itemID] = nil
	else
		PYB.Limits()[itemID] = { name = name, n = n }
		PYB.Never()[itemID] = nil
		PYB.Log((L["%s: keeping at most %d of %s."]):format(PYB.NAME, n,
			Kit.EscapeText(name or L["item %d"]:format(itemID))))
	end
	PYB.Changed()
	if PYB.Refresh and PYB.IsShown and PYB.IsShown() then
		PYB.Refresh()
	end
end

-- How many of an item the carried bags hold.
function PYB.CountInBags(itemID)
	local total = 0
	for _, bag in ipairs(Kit.CarriedBags()) do
		for slotIndex = 1, Kit.NumSlots(bag) do
			local slot = Kit.SlotItem(bag, slotIndex)
			if slot and slot.itemID == itemID then
				total = total + (slot.count or 1)
			end
		end
	end
	return total
end

-- Free bag slots an item of this family can use (nil or 0: an ordinary item, so ordinary bags
-- only). Profession bags count only for their own kind.
function PYB.FreeSlots(family)
	local total = 0
	for _, bag in ipairs(Kit.CarriedBags()) do
		local free, bagFamily = Kit.FreeSlots(bag)
		if free and free > 0 and ((bagFamily or 0) == 0 or ((family or 0) ~= 0 and PYB.Fits(bagFamily, family))) then
			total = total + free
		end
	end
	return total
end

-- True when count more of an item would need a bag slot of their own: the stacks already in the
-- bags cannot take them all.
function PYB.NeedsSlot(itemID, count)
	local facts = Kit.ItemFacts(itemID)
	local maxStack = facts and facts.maxStack or 1
	if maxStack <= 1 then
		return true
	end
	local room = 0
	for _, bag in ipairs(Kit.CarriedBags()) do
		for slotIndex = 1, Kit.NumSlots(bag) do
			local slot = Kit.SlotItem(bag, slotIndex)
			if slot and slot.itemID == itemID then
				room = room + math.max(0, maxStack - (slot.count or 1))
			end
		end
	end
	return room < (count or 1)
end

-- True when deleting this choice needs a second click: the "Ask twice" setting covers its quality.
function PYB.MustConfirm(choice)
	local from = tonumber(PYB.db and PYB.db.confirmQuality) or 5
	return choice ~= nil and from < 5 and (choice.quality or 1) >= from
end

-- -------------------------------------------------------------------- rules

local IsGear = Kit.Equippable

-- What the player lets Pack Yer Bags offer (settings page "What can be offered"):
-- { gear = { [quality] = true }, gearDungeon, tradeGoods, consumables, dump }. overrides, when
-- given, replace single fields (for tests and previews).
function PYB.Categories(overrides)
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
function PYB.FaireOnly(verdict)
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
		return "GEAR_SET"
	end
	if PYB.UpgradeFor(slot.link) then
		return "GEAR_UPGRADE"
	end
	if Kit.NewAppearance(slot.link) then
		return "GEAR_LOOK"
	end
	return nil
end

-- May this bag item be offered for deletion? `slot` is Kit.SlotItem's answer for bag, slotIndex,
-- `facts` Kit.ItemFacts', `verdict` BagsNasty's result for the item (or nil), `cats`
-- PYB.Categories() (read from the settings when left out). Returns true and what kind of offer
-- it is (a PYB.KIND code), or false and why not (a PYB.WHY code).
function PYB.Eligible(slot, facts, verdict, cats, bag, slotIndex)
	if not slot or not facts then
		return false, "UNKNOWN"
	end
	cats = cats or PYB.Categories()
	local itemID = slot.itemID
	if slot.isLocked then
		return false, "LOCKED"
	end
	-- The player's own "never" comes before everything, a keep limit included: the limit can only
	-- be set on an item that is on offer, so a never or Always keep beside it was said later.
	if PYB.Never()[itemID] then
		return false, "NEVER"
	end
	if PYB.AlwaysKept(itemID) then
		return false, "KEPT"
	end
	-- BagsNasty's Always sell: the player wants it gone, so it goes first, like junk.
	if PYB.AlwaysSold(itemID) then
		return true, "SOLD"
	end
	-- "Keep at most": the player said how many to keep, so what is beyond it may go, whatever
	-- its kind. Quests come first all the same: a quest starter stays until its quest is done,
	-- and an item a quest in the log asks for (or the game flags as a quest item) stays while
	-- BagsNasty has not called it Trash or Sell. Not before BagsNasty has looked at it.
	local limit = PYB.Limit(itemID)
	if limit then
		if not PYB.Judged(itemID) then
			return false, "WAITING"
		end
		local dump = DUMP[verdict and verdict.action] ~= nil
		if not dump and type(verdict) == "table" and verdict.logQuest ~= nil then
			return false, "HOLD_KEEP"
		end
		local quest = bag and slotIndex and PYB.QuestFlag(bag, slotIndex, dump)
		if quest then
			return false, quest
		end
		if PYB.CountInBags(itemID) - (slot.count or 1) >= limit then
			return true, "EXTRA"
		end
		return false, "LIMIT"
	end
	if not PYB.Judged(itemID) then
		return false, "WAITING"
	end
	local action = verdict and verdict.action
	-- Darkmoon Faire turn-ins, when the player allows them: only ones a vendor pays for, never
	-- quest-class items (tickets, decks and cards stay).
	local faire = cats.faire and facts.classID ~= CLASS_QUEST and (facts.sellPrice or 0) > 0
		and PYB.FaireOnly(verdict)
	if HOLD[action] and not faire then
		return false, HOLD[action]
	end
	local quest = bag and slotIndex and PYB.QuestFlag(bag, slotIndex, DUMP[action])
	if quest then
		return false, quest
	end
	if NEVER_CLASS[facts.classID] or (facts.classID == CLASS_MISC and NEVER_MISC[facts.subclassID or -1]) then
		return false, "PROTECTED"
	end
	local quality = slot.quality or facts.quality
	if quality and quality >= 4 then
		return false, "EPIC"
	end
	-- No vendor price: odd items (event tokens, quest leftovers) are only offered when BagsNasty
	-- itself judged them Trash or Sell.
	if (facts.sellPrice or 0) <= 0 and not DUMP[action] then
		return false, "NO_PRICE"
	end
	-- What BagsNasty called Trash or Sell is offered as that; grey is junk.
	local dumpKind = DUMP[action] or (quality == 0 and "JUNK") or nil
	if IsGear(facts) then
		if not cats.gear[quality or -1] then
			return false, "GEAR_OFF"
		end
		if cats.gearDungeon and Kit.InInstance() ~= true then
			return false, "GEAR_DUNGEON"
		end
		local kept = KeptGear(slot, bag, slotIndex)
		if kept then
			return false, kept
		end
		return true, dumpKind or "GEAR"
	end
	-- Blue and better that is not gear: only when the player allows it.
	if (quality or 0) >= 3 and not cats.rare then
		return false, "BLUE"
	end
	if quality == 0 then
		if facts.classID == CLASS_QUEST and not DUMP[action] then
			return false, "QUEST_ITEM"
		end
		if not cats.dump then
			return false, "JUNK_OFF"
		end
		return true, dumpKind
	end
	-- Materials (cloth, herbs, meat, fish...) by the trade goods setting, whatever BagsNasty says:
	-- a finished quest does not make a crafting material junk. On Forever many cooking
	-- ingredients (Stringy Wolf Meat, Meaty Bat Wing) are filed as white stackable Miscellaneous
	-- junk, so those count as materials too.
	local misc = facts.classID == CLASS_MISC and (facts.subclassID or 0) == 0 and (facts.maxStack or 1) > 1
	if facts.classID == CLASS_TRADE_GOODS or facts.isCraftingReagent == true or misc then
		if not cats.tradeGoods then
			return false, "GOODS_OFF"
		end
		if quality ~= 1 or slot.isBound then
			return false, "GOODS"
		end
		if PYB.SkillMaterial(itemID, facts) then
			return false, "SKILL"
		end
		return true, dumpKind or (faire and "FAIRE") or "GOODS"
	end
	-- Food, drink, potions, scrolls: everyday white ones only, by the consumables setting.
	if facts.classID == CLASS_CONSUMABLE then
		if not cats.consumables then
			return false, "FOOD_OFF"
		end
		if (quality or 1) > 1 then
			return false, "FOOD"
		end
		return true, dumpKind or "FOOD"
	end
	if DUMP[action] then
		if not cats.dump then
			return false, "DUMP_OFF"
		end
		return true, dumpKind
	end
	return false, "NOT_JUNK"
end

-- The game's own quest flags for a bag slot, as a reason not to offer it, or nil. A quest starter
-- is kept until its quest is done. A quest item only goes when BagsNasty called it Trash or Sell
-- (dump true).
function PYB.QuestFlag(bag, slotIndex, dump)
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
			return "QUEST_STARTER"
		end
	end
	if Kit.Known(info.isQuestItem) == true and not dump then
		return "QUEST_ITEM"
	end
	return nil
end

-- What a stack is worth in copper: the better of its vendor price and a recent auction price
-- after the house's cut (bound items cannot be listed). nil when neither is known.
function PYB.Value(itemID, count, facts, bound)
	local unit = facts and facts.sellPrice or nil
	if not bound then
		local price, age = Kit.AuctionPrice(PYB.NAME, itemID)
		if price and (age == nil or age <= PYB.AUCTION_DAYS) then
			local auction = math.floor(price * PYB.AUCTION_CUT)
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
function PYB.Fits(bagFamily, itemFamily)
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
function PYB.ItemGUID(bag, slot)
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
function PYB.GUIDInBags(guid)
	local C = C_Item
	if type(C) == "table" and type(C.IsItemGUIDInInventory) == "function" then
		local ok, inBags = pcall(C.IsItemGUIDInInventory, guid)
		if ok then
			return inBags == true
		end
	end
	return nil
end

-- -------------------------------------------------------------------- choices

-- Every bag item that may be offered to make room for `loot` ({ itemID, family }): { bag, slot,
-- itemID, link, name, icon, count, value, kind, tier, order }. Junk comes first: Trash and grey
-- junk, cheapest first; then Sell items, materials, consumables and gear together, cheapest
-- first (a Sell item first at the same value). PYB.waiting: true when an item was held back only
-- because BagsNasty has not judged it yet. PYB.held: how many items each reason (PYB.WHY code) held back.
function PYB.Candidates(loot)
	local C = Kit
	local cats = PYB.Categories()
	local out, held = {}, {}
	for _, bag in ipairs(C.CarriedBags()) do
		local _, family = C.FreeSlots(bag)
		if PYB.Fits(family, loot.family) then
			for slotIndex = 1, C.NumSlots(bag) do
				local slot = C.SlotItem(bag, slotIndex)
				if slot and slot.itemID ~= loot.itemID then
					local facts = C.ItemFacts(slot.itemID)
					local eligible, why = PYB.Eligible(slot, facts, PYB.Verdict(slot.itemID), cats, bag, slotIndex)
					local value = eligible and (PYB.Value(slot.itemID, slot.count, facts, slot.isBound)
						or (why == "EXTRA" and 0 or nil))
					local quality = slot.quality or facts.quality
					if value then
						out[#out + 1] = {
							bag = bag,
							slot = slotIndex,
							itemID = slot.itemID,
							link = slot.link,
							name = facts.name,
							icon = slot.icon,
							quality = quality,
							count = slot.count or 1,
							value = value,
							kind = why,
							-- grey is junk whatever BagsNasty calls it (it says Sell for most greys)
							tier = quality == 0 and 1 or PYB.KIND[why] and PYB.KIND[why].tier or 2,
							order = PYB.KIND[why] and PYB.KIND[why].order or 2,
						}
					elseif not eligible then
						held[why] = (held[why] or 0) + 1
					end
				end
			end
		end
	end
	PYB.held = held
	PYB.waiting = held.WAITING ~= nil
	if PYB.waiting then
		PYB.HurryJudge()
	end
	table.sort(out, function(a, b)
		if a.tier ~= b.tier then
			return a.tier < b.tier
		end
		if a.value ~= b.value then
			return a.value < b.value
		end
		if a.order ~= b.order then
			return a.order < b.order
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

-- An item waits for the judge (BagsNasty, or PackYerBags' copy of its engine): ask it to judge
-- the bags now rather than after its usual short wait. The new verdicts redo the open window
-- (PYB.OnVerdictsChanged). Out of combat only, on the next frame, at most once a second.
local hurriedAt = -math.huge
function PYB.HurryJudge()
	local judge = PYB.Judge()
	local now = GetTime()
	if not judge or type(judge.ScanNow) ~= "function" or Kit.InCombat() or now - hurriedAt < 1 then
		return
	end
	hurriedAt = now
	C_Timer.After(0, function()
		pcall(judge.ScanNow)
	end)
end

-- Settings that hold items back -> the window's line when nothing can be offered (%d items).
-- { code, one item, several items }
local HELD_BY_SETTING = {
	{ "GEAR_OFF", L["%d gear item is held back by your quality settings."],
		L["%d gear items are held back by your quality settings."] },
	{ "GEAR_DUNGEON", L["%d gear item is only offered in dungeons."], L["%d gear items are only offered in dungeons."] },
	{ "GOODS_OFF", L["%d trade good is held back: trade goods are off."],
		L["%d trade goods are held back: trade goods are off."] },
	{ "FOOD_OFF", L["%d consumable is held back: consumables are off."],
		L["%d consumables are held back: consumables are off."] },
	{ "JUNK_OFF", L["%d junk item is held back: junk is off."], L["%d junk items are held back: junk is off."] },
	{ "DUMP_OFF", L["%d Sell or Trash item is held back: that setting is off."],
		L["%d Sell or Trash items are held back: that setting is off."] },
}

-- When the last PYB.Candidates found items a setting holds back: one line naming the setting
-- that holds the most ("14 gear items are held back by your quality settings."). nil when no
-- setting is in the way.
function PYB.HeldBack()
	local best, text
	for _, entry in ipairs(HELD_BY_SETTING) do
		local n = PYB.held and PYB.held[entry[1]] or 0
		if n > 0 and (not best or n > best) then
			best, text = n, (n == 1 and entry[2] or entry[3]):format(n)
		end
	end
	return text
end

-- True when deleting this choice for the loot loses no money: it is worth less, or the loot is
-- wanted whatever its price (a quest needs it, a gear upgrade, or a slot must be freed).
function PYB.Cheaper(loot, choice)
	return loot.priority ~= nil or loot.makeRoom == true or choice.value < loot.value
end

-- The first candidates in order, at most PYB.ChoiceCount(), whatever they are worth: the window
-- shows them even when they are all worth more than the loot (then nothing is picked for the
-- player). When none of those is worth less than the loot but a later candidate is, the cheapest
-- such one takes the last place, so a swap that loses nothing is never hidden.
function PYB.Choices(loot)
	local all, out, n = PYB.Candidates(loot), {}, PYB.ChoiceCount()
	local cheaper
	for i, c in ipairs(all) do
		if i <= n then
			out[i] = c
			cheaper = cheaper or PYB.Cheaper(loot, c)
		elseif cheaper then
			break
		elseif PYB.Cheaper(loot, c) and (not out.extra or c.value < out.extra.value) then
			out.extra = c
		end
	end
	if out.extra then
		out[#out] = out.extra
		out.extra = nil
	end
	return out
end

-- The pick made for the player: the first choice that loses no money (PYB.Cheaper). nil when
-- every choice is worth more than the loot.
function PYB.DefaultPick(loot, choices)
	for i, c in ipairs(choices) do
		if PYB.Cheaper(loot, c) then
			return i
		end
	end
	return nil
end
