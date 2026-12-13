-- PackYerBags and the game's loot window: reading what is on the corpse (PYB.LootItem,
-- PYB.StuckSlot, PYB.LootSlots) and letting the player drag the loot window itself.

local _, ns = ...
local PYB = ns.PYB
local L = PYB.L
local Kit = LibStub("ForeverKit-1")

local Number, String = Kit.Number, Kit.String

-- PYB.lootOpen: the game's loot window is open. PYB.lastLootSlot: the slot clicked last.
PYB.lootOpen, PYB.lastLootSlot = false, nil

-- The loot window slot as { slot, itemID, link, name, icon, count, value, family }, or nil when
-- it holds no item (money, currency, already taken) or its value cannot be worked out.
function PYB.LootItem(slot)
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
	local icon, name, count, _, quality, _, isQuestItem, questID = GetLootSlotInfo(slot)
	local facts = Kit.ItemFacts(itemID)
	local value = facts and PYB.Value(itemID, Number(count), facts, facts.bindType == 1)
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
		quality = Number(quality) or facts.quality,
		value = value,
		family = Kit.ItemFamily(itemID),
	}
	-- A quest in the log wants it: worth taking whatever its price.
	if Kit.Known(isQuestItem) == true then
		questID = Number(questID)
		local title = questID and Kit.QuestTitle(questID)
		loot.quest = true
		loot.priority = title and L["Needed for %s"]:format("|cffffd100" .. Kit.EscapeText(title) .. "|r")
			or L["Needed for a quest"]
	else
		local upgrade = PYB.UpgradeFor(link)
		if upgrade then
			loot.upgrade = true
			loot.priority = ("|cff40ff40" .. L["Upgrade: +%d%% %s"] .. "|r"):format(math.floor(upgrade.percent * 100 + 0.5),
				Kit.EscapeText(upgrade.scale))
		end
	end
	return loot
end

-- The loot slot the player just tried to take: the one clicked last if it still holds an item,
-- otherwise the first item left in the window (autoloot takes items without a click).
function PYB.StuckSlot()
	if PYB.lastLootSlot and PYB.LootItem(PYB.lastLootSlot) then
		return PYB.lastLootSlot
	end
	local n = type(GetNumLootItems) == "function" and Number(GetNumLootItems()) or 0
	for slot = 1, n do
		if PYB.LootItem(slot) then
			return slot
		end
	end
	return nil
end

-- The loot window's slots that hold an item Pack Yer Bags can weigh, in order.
function PYB.LootSlots()
	local slots = {}
	local n = type(GetNumLootItems) == "function" and Number(GetNumLootItems()) or 0
	for slot = 1, n do
		if PYB.LootItem(slot) then
			slots[#slots + 1] = slot
		end
	end
	return slots
end

-- Every item in the loot window Pack Yer Bags can weigh, as PYB.LootItem gives them, in order.
function PYB.LootList()
	local out = {}
	local n = type(GetNumLootItems) == "function" and Number(GetNumLootItems()) or 0
	for slot = 1, n do
		local item = PYB.LootItem(slot)
		if item then
			out[#out + 1] = item
		end
	end
	return out
end

-- Loot items in the order to take them when not all fit: what a quest needs, then gear
-- upgrades, then the most valuable. A new list; items is left as it was.
function PYB.BestFirst(items)
	local out = {}
	for i, item in ipairs(items) do
		out[i] = item
	end
	local function rank(item)
		return item.quest and 1 or (item.upgrade and 2) or 3
	end
	table.sort(out, function(a, b)
		local ra, rb = rank(a), rank(b)
		if ra ~= rb then
			return ra < rb
		end
		if a.value ~= b.value then
			return a.value > b.value
		end
		return a.slot < b.slot
	end)
	return out
end

-- What fits of the loot, best first: { take = items with room (they stack onto what you have,
-- or a free slot is left for them), left = the rest }. Profession bags take only their own kind.
function PYB.LootPlan()
	local bags = {}
	for _, bag in ipairs(Kit.CarriedBags()) do
		local free, family = Kit.FreeSlots(bag)
		if free and free > 0 then
			bags[#bags + 1] = { free = free, family = family or 0 }
		end
	end
	-- A free slot for an item of this family: its own profession bag first, then an ordinary one.
	local function Room(family)
		for _, b in ipairs(bags) do
			if b.free > 0 and b.family ~= 0 and (family or 0) ~= 0 and PYB.Fits(b.family, family) then
				b.free = b.free - 1
				return true
			end
		end
		for _, b in ipairs(bags) do
			if b.free > 0 and b.family == 0 then
				b.free = b.free - 1
				return true
			end
		end
		return false
	end
	local plan = { take = {}, left = {} }
	for _, item in ipairs(PYB.BestFirst(PYB.LootList())) do
		if not PYB.NeedsSlot(item.itemID, item.count) or Room(item.family) then
			plan.take[#plan.take + 1] = item
		else
			plan.left[#plan.left + 1] = item
		end
	end
	return plan
end

-- The game's loot window (LootFrame, "Items"): drag it by its title or edges and it opens there
-- every time after, also with "Open loot window at mouse" on. The setting "Drag the game's loot
-- window" (or PackYerBags switched off) turns it off; then the game places it again.
function PYB.SetupLootWindow()
	local lf = _G.LootFrame
	if type(lf) ~= "table" or type(lf.HookScript) ~= "function" or type(hooksecurefunc) ~= "function" then
		return
	end
	local function On()
		return PYB.Enabled() and PYB.db.lootMove ~= false
	end
	lf:SetMovable(true)
	lf:RegisterForDrag("LeftButton")
	lf:HookScript("OnDragStart", function(self)
		if On() then
			self:StartMoving()
		end
	end)
	lf:HookScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if self.SetUserPlaced then
			self:SetUserPlaced(false) -- our saved spot, not the game's layout cache
		end
		if On() then
			Kit.SavePoint(PYB.db, self, "lootPoint")
		end
	end)
	if type(lf.Open) == "function" then
		hooksecurefunc(lf, "Open", function(self)
			if On() then
				Kit.RestorePoint(PYB.db, self, "lootPoint")
			end
		end)
	end
end
