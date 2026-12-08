-- PackYerBags skill-up materials: trade goods that still give profession skill points are never
-- offered. Plain functions, driven by tests without frames.

local _, ns = ...
local PYB = ns.PYB
local Kit = LibStub("ForeverKit-1")

local Number = Kit.Number
local CLASS_TRADE_GOODS = 7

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
function PYB.SkillMaterial(itemID, facts)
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
function PYB.ScanProfession()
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
