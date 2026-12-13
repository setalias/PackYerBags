-- PackYerBags beyond the bags-full error: taking the best loot first when not all of it fits,
-- opening early when few slots are left, a note at quest givers when a reward won't fit, and
-- full bags at a trade, a Need or Greed roll or the mailbox's Open All. Every one of them only
-- opens the window; nothing is deleted or sold without the button.

local _, ns = ...
local PYB = ns.PYB
local L = PYB.L
local Kit = LibStub("ForeverKit-1")

local Number = Kit.Number
local C = Kit.COLORS

-- True when a game frame exists and is on screen.
local function Shown(name)
	local f = _G[name]
	return type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() == true
end

-- True when "Also for quest rewards, mail, trades, rolls and purchases" lets the window open.
local function RoomOn()
	return PYB.Enabled() and PYB.db.makeRoom ~= false and not PYB.IsShown() and not PYB.state.pending
end

-- -------------------------------------------------------------------- loot

-- The game's loot slot kinds: 1 is an item; money and currency need no bag slot.
local LOOT_ITEM = 1

-- The loot window opened by hand (not autoloot: then the game takes what fits itself, and a
-- bags-full error opens the window for the rest). When not all of it fits and "Take the best loot
-- first" is on: takes money, quest items and the most valuable items that fit, then offers a swap
-- for the best one left. When it all fits but the bags are down to "Open early"'s count: offers a
-- swap for the best item, with "Just loot" beside it.
function PYB.OnLootOpened(autoLoot)
	if not PYB.Enabled() or Kit.Known(autoLoot) == true or PYB.IsShown() or PYB.state.pending then
		return
	end
	local plan = PYB.LootPlan()
	if #plan.left > 0 then
		if PYB.db.lootBest == false then
			return
		end
		local n = type(GetNumLootItems) == "function" and Number(GetNumLootItems()) or 0
		for slot = 1, n do
			local kind = type(GetLootSlotType) == "function" and Number(GetLootSlotType(slot)) or nil
			if kind and kind ~= LOOT_ITEM and kind ~= 0 then
				LootSlot(slot)
			end
		end
		for _, item in ipairs(plan.take) do
			LootSlot(item.slot)
		end
		PYB.Log((L["%s: took the best loot first, %d item(s) did not fit."]):format(PYB.NAME, #plan.left))
		PYB.Offer(plan.left[1].slot)
		return
	end
	local openAt = Number(PYB.db.openAt) or 0
	if openAt <= 0 or PYB.FreeSlots() > openAt then
		return
	end
	for _, item in ipairs(PYB.BestFirst(plan.take)) do
		if PYB.NeedsSlot(item.itemID, item.count) then
			PYB.Offer(item.slot, true)
			return
		end
	end
end

-- -------------------------------------------------------------------- quest givers

local note -- the strip under the quest window
local questID, freedByTurnIn -- what the quest's turn-in frees, worked out on its progress page

-- The quest window's rewards: how many free slots they need, counting a choice as one and
-- leaving out rewards that stack onto what the bags hold.
function PYB.RewardSlots()
	local need = 0
	local count = type(GetNumQuestRewards) == "function" and Number(GetNumQuestRewards()) or 0
	for i = 1, count do
		local link = type(GetQuestItemLink) == "function" and GetQuestItemLink("reward", i)
		local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		local _, _, n = GetQuestItemInfo("reward", i)
		if not itemID or PYB.NeedsSlot(itemID, Number(n) or 1) then
			need = need + 1
		end
	end
	local choices = type(GetNumQuestChoices) == "function" and Number(GetNumQuestChoices()) or 0
	for i = 1, choices do
		local link = type(GetQuestItemLink) == "function" and GetQuestItemLink("choice", i)
		local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		local _, _, n = GetQuestItemInfo("choice", i)
		if not itemID or PYB.NeedsSlot(itemID, Number(n) or 1) then
			need = need + 1
			break
		end
	end
	return need
end

-- The slots a turn-in frees: items the quest takes all of. Read on the progress page, where
-- the game lists them.
function PYB.TurnInFrees()
	local freed = 0
	local count = type(GetNumQuestItems) == "function" and Number(GetNumQuestItems()) or 0
	for i = 1, count do
		local link = type(GetQuestItemLink) == "function" and GetQuestItemLink("required", i)
		local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		local _, _, n = GetQuestItemInfo("required", i)
		if itemID and PYB.CountInBags(itemID) <= (Number(n) or 0) then
			for _, bag in ipairs(Kit.CarriedBags()) do
				for slotIndex = 1, Kit.NumSlots(bag) do
					local slot = Kit.SlotItem(bag, slotIndex)
					if slot and slot.itemID == itemID then
						freed = freed + 1
					end
				end
			end
		end
	end
	return freed
end

-- The strip under the quest window: what won't fit and a Make room button.
local function Note()
	if note then
		return note
	end
	local parent = _G.QuestFrame
	note = CreateFrame("Frame", "PackYerBagsQuestNote", parent)
	note:SetSize(300, 34)
	note:SetPoint("TOP", parent, "BOTTOM", 0, -4)
	Kit.Tex(note, C.bg):SetAllPoints()
	Kit.Outline(note, C.border)
	note:SetFrameStrata("HIGH")
	local icon = note:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(PYB.ICON)
	icon:SetSize(22, 22)
	icon:SetPoint("LEFT", 6, 0)
	note.text = Kit.Text(note, 11, C.text)
	note.text:SetPoint("LEFT", icon, "RIGHT", 7, 0)
	note.text:SetPoint("RIGHT", -100, 0)
	note.button = Kit.FlatButton(note, L["Make room"], 86, function()
		PYB.MakeRoom("QUEST", note.need)
	end)
	note.button:SetHeight(22)
	note.button:SetPoint("RIGHT", -6, 0)
	note:Hide()
	return note
end

-- Shows the strip when the quest window's rewards need more slots than the bags have (after
-- the turn-in), hides it otherwise.
function PYB.UpdateQuestNote()
	local frame = _G.QuestFrame
	if type(frame) ~= "table" or not PYB.Enabled() or PYB.db.questSpace == false or not Shown("QuestFrame")
		or not Shown("QuestFrameRewardPanel") then
		if note then
			note:Hide()
		end
		return
	end
	local current = type(GetQuestID) == "function" and Number(GetQuestID()) or nil
	local freed = (current ~= nil and current == questID) and freedByTurnIn or 0
	local need = PYB.RewardSlots() - freed
	local free = PYB.FreeSlots()
	if need <= 0 or free >= need then
		if note then
			note:Hide()
		end
		return
	end
	local n = Note()
	n.need = need
	n.text:SetText((need == 1 and L["The reward needs a free bag slot. You have %d."]
		or L["The rewards need %d free bag slots. You have %d."]):format(need == 1 and free or need, free))
	n:Show()
end

-- -------------------------------------------------------------------- trades, rolls, mail

-- Items the other player puts in the trade (the last slot is "will not be traded").
local function TradeItems()
	local n = 0
	if type(GetTradeTargetItemInfo) ~= "function" then
		return 0
	end
	for i = 1, 6 do
		if GetTradeTargetItemInfo(i) then
			n = n + 1
		end
	end
	return n
end

-- Open All at the mailbox does nothing with full bags: offer room instead.
local function HookOpenAll()
	local button = _G.OpenAllMail
	if type(button) ~= "table" or type(button.HookScript) ~= "function" or button.pybHooked then
		return
	end
	button.pybHooked = true
	button:HookScript("OnClick", function()
		if RoomOn() and PYB.FreeSlots() == 0 then
			PYB.MakeRoom("MAIL")
		end
	end)
end

-- -------------------------------------------------------------------- events

-- At login (from Swap.lua's PYB.Setup): listens for all of the above.
function PYB.SetupWatch()
	PYB.On("LOOT_OPENED", function(_, autoLoot)
		pcall(PYB.OnLootOpened, autoLoot)
	end)
	PYB.On("QUEST_PROGRESS", function()
		questID = type(GetQuestID) == "function" and Number(GetQuestID()) or nil
		freedByTurnIn = PYB.TurnInFrees()
	end)
	for _, event in ipairs({ "QUEST_COMPLETE", "BAG_UPDATE_DELAYED" }) do
		PYB.On(event, function()
			PYB.UpdateQuestNote()
		end)
	end
	PYB.On("QUEST_FINISHED", function()
		if note then
			note:Hide()
		end
	end)
	for _, event in ipairs({ "TRADE_SHOW", "TRADE_TARGET_ITEM_CHANGED" }) do
		PYB.On(event, function()
			local incoming = TradeItems()
			if RoomOn() and incoming > 0 and PYB.FreeSlots() < incoming then
				PYB.MakeRoom("TRADE", incoming)
			end
		end)
	end
	PYB.On("START_LOOT_ROLL", function()
		if RoomOn() and PYB.FreeSlots() == 0 then
			PYB.MakeRoom("ROLL")
		end
	end)
	PYB.On("MAIL_SHOW", function()
		HookOpenAll()
	end)
	-- Only a failed take from the inbox names an item. A letter the game refused to send fires
	-- the same event with nothing: that is no reason to offer anything for deletion.
	PYB.On("MAIL_FAILED", function(_, itemID)
		if itemID and RoomOn() and PYB.FreeSlots() == 0 then
			PYB.MakeRoom("MAIL")
		end
	end)
end
