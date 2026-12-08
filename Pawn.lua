-- PackYerBags gear upgrades: asks Pawn (when installed) whether an item beats what the character
-- wears. Upgrades in the bags are never offered; an upgrade on the corpse always gets a pick.

local _, ns = ...
local PYB = ns.PYB
local Kit = LibStub("ForeverKit-1")

local Number = Kit.Number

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
PYB.PawnReady = PawnReady

-- Pawn's scales as { { name, label } }, visible ones first, or an empty list without Pawn.
function PYB.PawnScales()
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
	for _, s in ipairs(PYB.PawnScales()) do
		if s.name == name then
			return s.label
		end
	end
	return name
end
PYB.ScaleLabel = ScaleLabel

-- The scales to judge loot with: the one or two picked in Settings, else Pawn's visible scales.
function PYB.UpgradeScales()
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
	for _, s in ipairs(PYB.PawnScales()) do
		if s.visible then
			picked[#picked + 1] = s.name
		end
	end
	return picked
end

-- Is this item an upgrade over what the character wears, on one of the chosen Pawn scales?
-- Returns { scale = label, percent = 0.08 } for the best scale, or nil.
function PYB.UpgradeFor(link)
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
	for _, scale in ipairs(PYB.UpgradeScales()) do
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
