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
		loot.priority = title and L["Needed for %s"]:format("|cffffd100" .. Kit.EscapeText(title) .. "|r")
			or L["Needed for a quest"]
	else
		local upgrade = PYB.UpgradeFor(link)
		if upgrade then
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
