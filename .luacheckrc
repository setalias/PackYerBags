std = "lua51"
max_line_length = 120
-- Libs/BagsNastyEngine is checked in its own repository (setalias/bagsnasty).
exclude_files = { "tools/**", ".luacheckrc", "Libs/LibStub/**", "Libs/BagsNastyEngine/**" }

-- Globals the addon defines.
globals = {
	"PackYerBagsDB",
	"PackYerBags",
	"SLASH_PACKYERBAGS1",
	"SLASH_PACKYERBAGS2",
	"SlashCmdList",
	"PackYerBags_OnCompartmentClick",
	"PackYerBags_OnCompartmentEnter",
	"PackYerBags_OnCompartmentLeave",
	"PackYerBags_Confirm",
	"BINDING_HEADER_PACKYERBAGS",
	"BINDING_NAME_PACKYERBAGS_CONFIRM",
	-- Read from BagsNasty when it is installed; BagsNasty 2.0's built-in swap is switched off.
	"BagsNastyDB",
}

-- Game API the addon reads.
read_globals = {
	"GetLocale",
	-- The kit's block list check (Kit.IsBlocked).
	"UnitFullName",
	"UnitName",
	"GetNormalizedRealmName",
	"GetRealmName",
	"UNKNOWNOBJECT",
	"GOLD_AMOUNT_SYMBOL",
	"SILVER_AMOUNT_SYMBOL",
	"COPPER_AMOUNT_SYMBOL",
	"LibStub",
	"issecretvalue",
	"C_TradeSkillUI",
	"C_AddOns",
	"C_CurrencyInfo",
	"C_Item",
	"C_Container",
	"C_QuestLog",
	"C_Timer",
	"CreateFrame",
	"UIParent",
	"UISpecialFrames",
	"DEFAULT_CHAT_FRAME",
	"InCombatLockdown",
	"Minimap",
	"GameTooltip",
	"PlaySound",
	"SOUNDKIT",
	"GetCursorPosition",
	"Auctionator",
	"IsControlKeyDown",
	"ButtonFrameTemplate_HidePortrait",
	"NUM_BAG_SLOTS",
	"NUM_TOTAL_EQUIPPED_BAG_SLOTS",
	"date",
	"wipe",
	"GetTime",
	"unpack",
	"hooksecurefunc",
	"GetNumLootItems",
	"GetLootSlotInfo",
	"GetLootSlotLink",
	"LootSlot",
	"CloseLoot",
	"ERR_INV_FULL",
	"ItemLocation",
	"GetCoinTextureString",
	"bit",
	"Enum",
	"GetGameMessageInfo",
	"GetLootSlotType",
	"GetNumQuestChoices",
	"GetNumQuestItems",
	"GetNumQuestRewards",
	"GetQuestID",
	"GetQuestItemInfo",
	"GetQuestItemLink",
	"GetTradeTargetItemInfo",
}

-- Translations: one text per line, however long. In the code, a translated text stays one
-- string too (the translation table is keyed by it): mark such a line "-- luacheck: no max line length".
files["Locales/**"] = { max_line_length = false }

files["tests/**"] = {
	globals = { "_G" },
	allow_defined_top = true,
	max_line_length = false,
	ignore = { "111", "112", "113", "122", "142", "143", "212" },
}
