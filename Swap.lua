-- PackYerBags swap window: the window itself, Delete & Loot (delete the picked item, then loot),
-- the game's loot window and the events. The rules it uses are in Rules.lua.

local ADDON, ns = ...
local PYB = ns.PYB
local Kit = LibStub("ForeverKit-1")

local Pack = PYB

-- -------------------------------------------------------------------- money text

-- Money with the game's coin icons where the client offers them, else "1g 2s 3c".
local function Money(copper)
	local C = C_CurrencyInfo
	local fn = (type(C) == "table" and C.GetCoinTextureString) or GetCoinTextureString
	if type(fn) == "function" then
		local ok, text = pcall(fn, copper)
		if ok and type(text) == "string" and text ~= "" then
			return text
		end
	end
	return Kit.MoneyText(copper)
end
Pack.Money = Money

-- "2s 48c", or "2s 48c (62c each)" for a stack.
local function Worth(item)
	local text = Money(item.value)
	if (item.count or 1) > 1 then
		text = text .. " (" .. Money(math.floor(item.value / item.count + 0.5)) .. " each)"
	end
	return text
end

-- An item's link (or escaped name), with " x5" for a stack.
local function Label(item)
	local text = item.link or Kit.EscapeText(item.name or ("item " .. item.itemID))
	if (item.count or 1) > 1 then
		text = text .. " x" .. item.count
	end
	return text
end

-- -------------------------------------------------------------------- window

local frame
local state = { loot = nil, choices = {}, selected = nil, pending = nil }
Pack.state = state -- for tests

local Render, SwapLine -- forward

-- The window's size as a scale, 0.5 to 1.5 (the Settings slider or the corner grip).
function Pack.Scale()
	local v = tonumber(PYB.db and PYB.db.scale) or 1
	return math.max(Pack.SCALE_MIN, math.min(Pack.SCALE_MAX, v))
end

-- Saves the window size (steps of 5%, within SCALE_MIN and SCALE_MAX) and applies it.
function Pack.SetScale(value)
	value = math.floor((tonumber(value) or 1) * 20 + 0.5) / 20 -- steps of 5%
	PYB.db.scale = math.max(Pack.SCALE_MIN, math.min(Pack.SCALE_MAX, value))
	if frame then
		frame:SetScale(Pack.Scale())
	end
end

-- Pins the window's top-left corner at a screen spot (in pixels), whatever its scale.
local function PinTopLeft(f, left, top)
	local es = f:GetEffectiveScale()
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / es, top / es)
end

-- Bottom-right grip: drag it to scale the whole window evenly (same as the Settings slider).
-- The top-left corner stays put; the new size and place are remembered.
function Pack.ScaleGrip(f)
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	local drag
	grip:SetScript("OnMouseDown", function(self)
		local es = f:GetEffectiveScale()
		local left, top, right, bottom = f:GetLeft(), f:GetTop(), f:GetRight(), f:GetBottom()
		if not (left and top and right and bottom) then
			return
		end
		drag = { left = left * es, top = top * es, w = (right - left) * es, h = (top - bottom) * es,
			scale = Pack.Scale(), now = Pack.Scale() }
		PinTopLeft(f, drag.left, drag.top)
		self:SetScript("OnUpdate", function()
			local x, y = GetCursorPosition()
			local grow = math.max((x - drag.left) / drag.w, (drag.top - y) / drag.h)
			drag.now = math.max(Pack.SCALE_MIN, math.min(Pack.SCALE_MAX, drag.scale * grow))
			f:SetScale(drag.now)
			PinTopLeft(f, drag.left, drag.top)
		end)
	end)
	grip:SetScript("OnMouseUp", function(self)
		self:SetScript("OnUpdate", nil)
		if not drag then
			return
		end
		Pack.SetScale(drag.now) -- rounds to 5% and saves
		PinTopLeft(f, drag.left, drag.top)
		Kit.SavePoint(PYB.db, f, "point")
		drag = nil
		PYB.Changed()
	end)
	return grip
end

-- Where the player last dragged the window, or just above the middle of the screen.
local function RestorePosition()
	if not Kit.RestorePoint(PYB.db, frame, "point") then
		frame:ClearAllPoints()
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	end
end

-- Right-click on a choice: never offer that item again; the next cheapest takes its place.
function Pack.NeverOffer(itemID, name)
	Pack.Never()[itemID] = name or ("item " .. itemID)
	PYB.Log(("%s: never offering %s again."):format(Pack.NAME,
		Kit.EscapeText(name or ("item " .. itemID))))
	PYB.Changed()
	if frame and frame:IsShown() then
		Pack.Refresh()
	end
end

-- Right-click menu on a choice: never offer this item again.
local function ChoiceMenu(row)
	local c = row.choice
	if not c then
		return
	end
	local M = _G.MenuUtil
	if type(M) ~= "table" or type(M.CreateContextMenu) ~= "function" then
		Pack.NeverOffer(c.itemID, c.name) -- no menus on this client: right-click is the action
		return
	end
	M.CreateContextMenu(row, function(_, root)
		root:CreateTitle(c.name or ("item " .. c.itemID))
		root:CreateButton("Never offer this item", function()
			Pack.NeverOffer(c.itemID, c.name)
		end)
	end)
end

-- A plain, compact panel: the loot on top, the three choices under it, the note and two buttons.
-- No title bar or close button: Cancel (or Esc) closes it.
local PAD, WIDTH = 8, 330
local ROW_W, ROW_H = WIDTH - PAD * 2, 30
local ROWS_TOP = 50 -- below the loot row and its divider
local HEIGHT = 240 -- with three choice rows; each row more or less adds or takes ROW_H + 2
local SWAP_ICON = 22

-- Icon, name (left) and value (right) on one line; used for the loot and for each choice.
local function ItemLine(parent, size)
	local icon = parent:CreateTexture(nil, "ARTWORK")
	icon:SetSize(size, size)
	icon:SetPoint("LEFT", 2, 0)
	local value = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	value:SetPoint("RIGHT", -4, 0)
	value:SetJustifyH("RIGHT")
	local name = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	name:SetPoint("RIGHT", value, "LEFT", -6, 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	return icon, name, value
end

local moving, movedAt -- a row drag in progress / when the last one ended

-- Lets the window be dragged from a row too. A drag never counts as a click on the row.
local function DragsWindow(row)
	row:RegisterForDrag("LeftButton")
	row:SetScript("OnDragStart", function()
		moving = true
		frame:StartMoving()
	end)
	row:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		Kit.SavePoint(PYB.db, frame, "point")
		moving, movedAt = nil, GetTime()
	end)
end

-- True right after a drag, so the mouse-up that ends it is not taken as a click.
local function JustDragged()
	return moving or (movedAt ~= nil and GetTime() - movedAt < 0.2)
end

-- The i-th choice row, created on first use.
local function ChoiceRow(i)
	local row = frame.rows[i]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, frame)
	row:SetSize(ROW_W, ROW_H)
	row:SetPoint("TOPLEFT", PAD, -ROWS_TOP - (i - 1) * (ROW_H + 2))
	row.selected = row:CreateTexture(nil, "BACKGROUND")
	row.selected:SetAllPoints()
	row.selected:SetColorTexture(1, 0.82, 0, 0.22)
	row.icon, row.name, row.value = ItemLine(row, 26)
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	DragsWindow(row)
	row:SetScript("OnClick", function(self, button)
		if JustDragged() then
			return
		end
		if button == "RightButton" then
			ChoiceMenu(self)
		else
			state.selected = self.index
			Render()
		end
	end)
	row:SetScript("OnEnter", function(self)
		local c = self.choice
		if c then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetBagItem(c.bag, c.slot)
			GameTooltip:AddLine("Right-click: never offer this item", 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	frame.rows[i] = row
	return row
end

-- One side of the swap line: an icon with its value under it. The value runs outward from the
-- icon's outer edge (left side: right-aligned, right side: left-aligned), so the two values never
-- meet in the middle however long they are. Hover shows the item.
local function SwapSide(parent, anchor, x)
	local side = CreateFrame("Button", nil, parent)
	side:SetSize(SWAP_ICON, SWAP_ICON)
	side:SetPoint(anchor, parent, "TOP", x, 0)
	side.icon = side:CreateTexture(nil, "ARTWORK")
	side.icon:SetAllPoints()
	side.value = side:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	local left = anchor == "TOPRIGHT"
	side.value:SetPoint(left and "TOPRIGHT" or "TOPLEFT", side, left and "BOTTOMRIGHT" or "BOTTOMLEFT", 0, -2)
	side.value:SetJustifyH(left and "RIGHT" or "LEFT")
	side.value:SetWordWrap(false)
	side:SetScript("OnEnter", function(self)
		if self.ShowItem then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			self.ShowItem()
			GameTooltip:Show()
		end
	end)
	side:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	return side
end

-- What Delete & Loot will do, as pictures: the bag item (tinted red, with a red X) on the left,
-- an arrow, the loot on the right, each with its value under it. Freeing a slot shows an empty
-- bag slot on the right instead.
function SwapLine(parent)
	local swap = CreateFrame("Frame", nil, parent)
	swap:SetSize(ROW_W, SWAP_ICON + 16)
	swap:SetPoint("BOTTOM", 0, 36)
	swap.out = SwapSide(swap, "TOPRIGHT", -20)
	swap.out.icon:SetDesaturated(true)
	swap.out.icon:SetVertexColor(1, 0.45, 0.45)
	local x = swap.out:CreateTexture(nil, "OVERLAY")
	x:SetTexture(PYB.MEDIA .. "trash")
	x:SetSize(12, 12)
	x:SetPoint("BOTTOMRIGHT", 3, -3)
	swap.out.value:SetTextColor(1, 0.4, 0.4)
	swap["in"] = SwapSide(swap, "TOPLEFT", 20)
	swap["in"].value:SetTextColor(0.45, 0.9, 0.45)
	local arrow = swap:CreateTexture(nil, "ARTWORK")
	arrow:SetTexture(PYB.MEDIA .. "arrow")
	arrow:SetSize(20, 20)
	arrow:SetPoint("TOP", 0, -1)
	arrow:SetVertexColor(1, 0.82, 0)
	swap.arrow = arrow
	swap:Hide()
	return swap
end

-- Fills the swap line for the picked bag item and the loot (or a free slot).
local function ShowSwap(pick, loot, room)
	local swap = frame.swap
	swap.out.icon:SetTexture(pick.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	-- Totals only here: the rows above already show the price each.
	swap.out.value:SetText(Money(pick.value))
	swap.out.ShowItem = function()
		GameTooltip:SetBagItem(pick.bag, pick.slot)
		GameTooltip:AddLine("Deleted", 1, 0.4, 0.4)
	end
	local gain = swap["in"]
	if room then
		gain.icon:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
		gain.value:SetText("Free slot")
		gain.ShowItem = nil
	else
		gain.icon:SetTexture(loot.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		gain.value:SetText(Money(loot.value))
		gain.ShowItem = function()
			if loot.slot then
				GameTooltip:SetLootItem(loot.slot)
			else
				GameTooltip:SetBagItem(loot.bag, loot.bagSlot)
			end
		end
	end
	swap.pick, swap.loot = pick, loot -- for tests
	swap:Show()
end

-- Creates the window: the loot line, the choice rows, the swap line and the Delete & Loot and
-- Cancel buttons. Movable, remembers where it was.
local function BuildFrame()
	local NAME = "PackYerBagsFrame"
	frame = CreateFrame("Frame", NAME, UIParent, "BackdropTemplate")
	frame:SetSize(WIDTH, HEIGHT)
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		frame:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
		frame:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	end
	frame:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window (DIALOG) when previewed from it
	frame:SetToplevel(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		Kit.SavePoint(PYB.db, self, "point")
	end)
	frame:SetClampedToScreen(true)
	frame:Hide()
	table.insert(UISpecialFrames, NAME)
	frame.rows = {}

	-- Top: the loot. Hover for its tooltip.
	local lootRow = CreateFrame("Button", nil, frame)
	lootRow:SetSize(ROW_W, 36)
	lootRow:SetPoint("TOPLEFT", PAD, -PAD)
	lootRow.icon, lootRow.name, lootRow.value = ItemLine(lootRow, 32)
	lootRow.name:ClearAllPoints()
	lootRow.name:SetPoint("TOPLEFT", lootRow.icon, "TOPRIGHT", 6, -2)
	lootRow.name:SetPoint("RIGHT", lootRow.value, "LEFT", -6, 0)
	local why = lootRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	why:SetPoint("BOTTOMLEFT", lootRow.icon, "BOTTOMRIGHT", 6, 2)
	why:SetPoint("RIGHT", -4, 0)
	why:SetJustifyH("LEFT")
	why:SetWordWrap(false)
	lootRow:SetScript("OnEnter", function(self)
		local loot = state.loot
		if loot and not loot.makeRoom then
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			if loot.slot then
				GameTooltip:SetLootItem(loot.slot)
			else
				GameTooltip:SetBagItem(loot.bag, loot.bagSlot) -- preview
			end
			GameTooltip:Show()
		end
	end)
	lootRow:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	DragsWindow(lootRow)
	lootRow:SetScript("OnClick", function()
		if not JustDragged() then
			Pack.NextLoot()
		end
	end)
	frame.lootButton = lootRow
	frame.lootName, frame.lootValue, frame.lootWhy = lootRow.name, lootRow.value, why

	local divider = frame:CreateTexture(nil, "ARTWORK")
	divider:SetColorTexture(1, 1, 1, 0.15)
	divider:SetHeight(1)
	divider:SetPoint("TOPLEFT", PAD, -ROWS_TOP + 4)
	divider:SetPoint("TOPRIGHT", -PAD, -ROWS_TOP + 4)

	-- Shown in place of the choices when nothing can be offered.
	local empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("TOPLEFT", PAD + 4, -ROWS_TOP - 6)
	empty:SetWidth(ROW_W - 8)
	empty:SetJustifyH("LEFT")
	empty:SetText("Nothing in your bags is eligible for swapping.")
	frame.empty = empty

	-- A warning when everything on offer is worth more than the loot.
	local warn = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	warn:SetPoint("BOTTOMLEFT", PAD, 78)
	warn:SetPoint("RIGHT", -PAD, 0)
	warn:SetJustifyH("CENTER")
	warn:SetTextColor(1, 0.4, 0.4)
	frame.warn = warn

	-- A hint where the swap shows when nothing is picked yet.
	local note = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	note:SetPoint("BOTTOMLEFT", PAD, 50)
	note:SetPoint("RIGHT", -PAD, 0)
	note:SetJustifyH("CENTER")
	note:SetWordWrap(false)
	frame.note = note
	frame.swap = SwapLine(frame)

	local ok = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	ok:SetSize(120, 22)
	ok:SetPoint("BOTTOM", 0, PAD + 2)
	ok:SetText("Delete & Loot")
	ok:SetScript("OnClick", function()
		Pack.Confirm()
	end)
	frame.ok = ok
	local cancel = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	cancel:SetSize(70, 22)
	cancel:SetPoint("BOTTOMRIGHT", -PAD - 10, PAD + 2)
	cancel:SetText("Cancel")
	cancel:SetScript("OnClick", function()
		Pack.Cancel()
	end)
	frame.grip = Pack.ScaleGrip(frame)
	frame:SetScript("OnHide", function()
		if not state.pending then
			state.loot = nil
		end
	end)
	frame:SetScale(Pack.Scale())
	RestorePosition()
end

Render = function()
	local loot = state.loot
	frame:SetHeight(HEIGHT + (Pack.ChoiceCount() - 3) * (ROW_H + 2))
	local room = loot.makeRoom
	frame.ok:SetText(room and "Delete" or "Delete & Loot")
	frame.lootButton.icon:SetTexture(loot.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	frame.lootName:SetText(room and "No room in your bags" or Label(loot))
	frame.lootValue:SetText(room and "" or Worth(loot))
	local switch = ""
	if not room and loot.slot and not state.preview then
		local slots, at = Pack.LootSlots(), 1
		for i, s in ipairs(slots) do
			if s == loot.slot then
				at = i
			end
		end
		if #slots > 1 then
			switch = ("|cff999999Item %d of %d, click to switch|r"):format(at, #slots)
		end
	end
	frame.lootWhy:SetText(room and "A quest reward, mail or purchase did not fit. Free a slot:"
		or loot.priority or switch)
	for i, c in ipairs(state.choices) do
		local row = ChoiceRow(i)
		row.index, row.choice = i, c
		row.icon:SetTexture(c.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		row.name:SetText(Label(c))
		-- Red when deleting it would lose money.
		local losing = not room and not loot.priority and c.value >= loot.value
		row.value:SetText(losing and ("|cffff6060" .. Worth(c) .. "|r") or Worth(c))
		if i == state.selected then
			row.selected:Show()
		else
			row.selected:Hide()
		end
		row:Show()
	end
	for i = #state.choices + 1, #frame.rows do
		frame.rows[i]:Hide()
		frame.rows[i].choice = nil
	end
	local n = #state.choices
	if n == 0 then
		frame.empty:SetText(Pack.waiting and (PYB.BagsNastyJudges() and "BagsNasty is still checking your bags. One moment."
			or "Still checking your bags. One moment.")
			or "Nothing in your bags is eligible for swapping.")
		frame.empty:Show()
	else
		frame.empty:Hide()
	end
	if n > 0 and not room and not loot.priority and state.choices[1].value >= loot.value then
		frame.warn:SetText("All worth more than the loot. Pick one only if you mean it.")
	else
		frame.warn:SetText("")
	end
	local pick = state.selected and state.choices[state.selected]
	frame.note:SetText(not pick and n > 0 and "Click an item to pick it." or "")
	if pick then
		ShowSwap(pick, loot, room)
	else
		frame.swap:Hide()
	end
	if state.preview then
		frame.warn:SetText("|cffaaaaaaPreview: nothing is deleted. Close it with Cancel.|r")
		frame.ok:Disable()
	elseif pick then
		frame.ok:Enable()
	else
		frame.ok:Disable()
	end
end

-- Works out the choices again (bags changed, an item was set to never offer). Closes the window
-- only when the loot is gone.
function Pack.Refresh()
	if state.preview then
		return
	end
	local loot = state.loot
	if loot and not loot.makeRoom then
		loot = Pack.LootItem(loot.slot)
	end
	if not loot or loot.link ~= state.loot.link then
		Pack.Close()
		return
	end
	local keep = state.choices[state.selected] or state.waitPick
	state.loot = loot
	state.choices = Pack.Choices(loot)
	state.selected = Pack.DefaultPick(loot, state.choices)
	-- Keep the player's pick if it is still on offer, also through a wait for BagsNasty.
	for i, c in ipairs(state.choices) do
		if keep and c.bag == keep.bag and c.slot == keep.slot and c.itemID == keep.itemID then
			state.selected = i
		end
	end
	state.waitPick = Pack.waiting and #state.choices == 0 and keep or nil
	Render()
end

-- BagsNasty has new verdicts (it calls this after each scan, or PackYerBags' wait for it ended):
-- works out the open window's choices again, so it never shows an item BagsNasty now keeps.
function PYB.OnVerdictsChanged()
	if Pack.IsShown() and not state.pending and not state.preview then
		Pack.Refresh()
	end
end

-- Click on the loot row: weigh the next item in the loot window instead (wraps around), so the
-- player can pick the loot from Pack Yer Bags itself.
function Pack.NextLoot()
	local loot = state.loot
	if not loot or not loot.slot or state.pending or state.preview then
		return
	end
	local slots = Pack.LootSlots()
	if #slots < 2 then
		return
	end
	local nextSlot = slots[1]
	for i, s in ipairs(slots) do
		if s == loot.slot then
			nextSlot = slots[i % #slots + 1]
		end
	end
	Pack.Offer(nextSlot)
end

-- Opens the window for one loot slot. Returns true when it opened.
function Pack.Offer(slot)
	local loot = Pack.LootItem(slot)
	if not loot then
		return false
	end
	local choices = Pack.Choices(loot)
	if not frame then
		BuildFrame()
	end
	state.preview, state.waitPick = false, nil
	state.loot, state.choices, state.selected = loot, choices, Pack.DefaultPick(loot, choices)
	Render()
	frame:Show()
	frame:Raise()
	return true
end

-- Bags full outside a loot window (quest reward, mail, purchase, craft): offer to delete the
-- cheapest junk to free one normal bag slot. Nothing is looted afterwards; the player tries again.
function Pack.MakeRoom()
	local room = { makeRoom = true, value = 0, family = 0, icon = "Interface\\Icons\\INV_Misc_Bag_08" }
	if not frame then
		BuildFrame()
	end
	state.preview, state.waitPick = false, nil
	state.loot, state.choices = room, Pack.Choices(room)
	state.selected = Pack.DefaultPick(room, state.choices)
	Render()
	frame:Show()
	frame:Raise()
end

-- Shows the window as it would look, using the most valuable item in your bags as the loot.
-- Nothing can be deleted from it.
function Pack.Preview()
	local C = Kit
	local best
	for _, bag in ipairs(C.CarriedBags()) do
		for slotIndex = 1, C.NumSlots(bag) do
			local slot = C.SlotItem(bag, slotIndex)
			local facts = slot and C.ItemFacts(slot.itemID)
			local value = facts and Pack.Value(slot.itemID, slot.count, facts, slot.isBound)
			if value and (not best or value > best.value) then
				best = { bag = bag, bagSlot = slotIndex, itemID = slot.itemID, link = slot.link, name = facts.name,
					icon = slot.icon, count = slot.count or 1, value = value, family = Kit.ItemFamily(slot.itemID) }
			end
		end
	end
	if not best then
		PYB.Print(("%s: put something in your bags to preview the window."):format(Pack.NAME))
		return
	end
	if not frame then
		BuildFrame()
	end
	state.preview = true
	state.loot, state.choices = best, Pack.Choices(best)
	state.selected = Pack.DefaultPick(best, state.choices)
	Render()
	frame:Show()
	frame:Raise()
end

-- The Cancel button: closes the window, and the game's loot window with it when the window was
-- for loot, so one Cancel leaves the corpse.
function Pack.Cancel()
	local fromLoot = state.loot ~= nil and not state.loot.makeRoom and not state.preview
	Pack.Close()
	if fromLoot and Pack.lootOpen and type(CloseLoot) == "function" then
		pcall(CloseLoot)
	end
end

-- Closes the window and forgets the loot it was for.
function Pack.Close()
	state.preview = false
	state.loot = nil
	if frame then
		frame:Hide()
	end
end

-- True while the window is open.
function Pack.IsShown()
	return frame ~= nil and frame:IsShown()
end

-- -------------------------------------------------------------------- delete, then loot

-- Reports why a swap did not happen and shows the window's current state again.
-- The reason goes to the log, and to the window's note line while the window is open.
local function Fail(message)
	state.pending = nil
	PYB.Log(("%s: %s"):format(Pack.NAME, message))
	if Pack.IsShown() and state.loot then
		Render()
		frame.warn:SetText("|cffff6060" .. message:gsub("^%l", string.upper) .. "|r")
	end
end

-- The Delete & Loot button. Checks once more that the bag slot still holds the same item, that it
-- may still be offered (BagsNasty's verdict now, always keep, never offer, quest flags,
-- settings) and that the loot is still there. Deletes that exact item (by its unique id, so a
-- bag that shifted can never cost a different item), then loots once the game confirms it.
function Pack.Confirm()
	local loot, pick = state.loot, state.choices[state.selected]
	if state.pending or state.preview or not loot or not pick then
		return
	end
	if not loot.makeRoom then
		local now = Pack.LootItem(loot.slot)
		if not now or now.link ~= loot.link then
			Pack.Close()
			Fail("the loot is gone, nothing was deleted.")
			return
		end
	end
	local slot = Kit.SlotItem(pick.bag, pick.slot)
	local guid = Pack.ItemGUID(pick.bag, pick.slot)
	if not slot or slot.itemID ~= pick.itemID or (slot.count or 1) ~= pick.count or not guid then
		Fail("your bags changed, have another look.")
		Pack.Refresh()
		return
	end
	local facts = Kit.ItemFacts(slot.itemID)
	local still, why = Pack.Eligible(slot, facts, PYB.Verdict(slot.itemID), nil, pick.bag, pick.slot)
	if not still then
		Pack.Refresh()
		Fail(("%s was not deleted: %s. Have another look."):format(Label(pick), why or "not on offer now"))
		return
	end
	local C = C_Item
	-- restricted-ok: only checks that the function exists.
	if type(C) ~= "table" or type(C.DeleteItem) ~= "function" then
		Fail("this game client does not let addons delete items.")
		return
	end
	state.pending = { guid = guid, pick = pick, loot = loot, started = GetTime() }
	-- If the game blocks the delete (in combat, say), ADDON_ACTION_BLOCKED or the timeout reports it.
	-- restricted-ok: only ever runs from the Delete & Loot button, the player's own click.
	local ok, err = pcall(C.DeleteItem, guid)
	if not ok then
		Fail("the game refused the delete (" .. tostring(err) .. "). Nothing was deleted.")
		return
	end
	frame.ok:Disable()
	C_Timer.After(Pack.WAIT, function()
		if state.pending and state.pending.guid == guid then
			Fail(("the game did not delete %s. Nothing was deleted."):format(Label(pick)))
			if frame:IsShown() then
				Pack.Refresh()
			end
		end
	end)
end

-- Bags changed. If a delete is waiting and the item is gone, loot.
function Pack.OnBagsChanged()
	local p = state.pending
	if not p then
		if Pack.IsShown() then
			Pack.Refresh()
		end
		return
	end
	local inBags = Pack.GUIDInBags(p.guid)
	if inBags == nil then
		local slot = Kit.SlotItem(p.pick.bag, p.pick.slot)
		inBags = slot ~= nil and slot.itemID == p.pick.itemID
	end
	if inBags then
		return
	end
	state.pending = nil
	if p.loot.makeRoom then
		PYB.Log(("%s: deleted %s (%s). One slot free: try again."):format(Pack.NAME, Label(p.pick),
			Kit.MoneyText(p.pick.value)))
		Pack.Close()
		return
	end
	local stillThere = Pack.LootItem(p.loot.slot)
	if stillThere and stillThere.link == p.loot.link then
		LootSlot(p.loot.slot)
		PYB.Log(("%s: deleted %s (%s), looting %s (%s)."):format(Pack.NAME, Label(p.pick),
			Kit.MoneyText(p.pick.value), Label(p.loot), Kit.MoneyText(p.loot.value)))
	else
		PYB.Log(("%s: deleted %s, but the loot window closed before %s could be looted."):format(
			Pack.NAME, Label(p.pick), Label(p.loot)))
	end
	Pack.Close()
end

-- -------------------------------------------------------------------- the game's loot window

-- The game's loot window (LootFrame, "Items"): drag it by its title or edges and it opens there
-- every time after, also with "Open loot window at mouse" on. The setting "Drag the game's loot
-- window" (or PackYerBags switched off) turns it off; then the game places it again.
function Pack.SetupLootWindow()
	local lf = _G.LootFrame
	if type(lf) ~= "table" or type(lf.HookScript) ~= "function" or type(hooksecurefunc) ~= "function" then
		return
	end
	local function On()
		return Pack.Enabled() and PYB.db.lootMove ~= false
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

-- -------------------------------------------------------------------- events

-- At login: remembers which loot slot was clicked, and offers the window when the game says
-- the bags are full.
function Pack.Setup()
	pcall(Pack.SetupLootWindow)
	if type(hooksecurefunc) == "function" and type(LootSlot) == "function" then
		hooksecurefunc("LootSlot", function(slot)
			Pack.lastLootSlot = slot
		end)
	end
	PYB.On("LOOT_OPENED", function()
		Pack.lootOpen, Pack.lastLootSlot = true, nil
	end)
	PYB.On("LOOT_CLOSED", function()
		Pack.lootOpen, Pack.lastLootSlot = false, nil
		if not state.pending then
			Pack.Close()
		end
	end)
	PYB.On("UI_ERROR_MESSAGE", function(_, _, message)
		if not Pack.Enabled() or state.pending or message ~= ERR_INV_FULL then
			return
		end
		if not Pack.lootOpen then
			if PYB.db.makeRoom ~= false and not Pack.IsShown() then
				Pack.MakeRoom()
			end
			return
		end
		local slot = Pack.StuckSlot()
		if slot and not (Pack.IsShown() and state.loot and state.loot.slot == slot) then
			Pack.Offer(slot)
		end
	end)
	PYB.On("BAG_UPDATE_DELAYED", function()
		Pack.OnBagsChanged()
	end)
	for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE" }) do
		PYB.On(event, function()
			pcall(Pack.ScanProfession)
		end)
	end
	PYB.On("ADDON_ACTION_BLOCKED", function(_, addon, what)
		if addon == ADDON and state.pending then
			Fail(("the game blocked the delete (%s). Nothing was deleted."):format(tostring(what)))
		end
	end)
	PYB.On("ADDON_ACTION_FORBIDDEN", function(_, addon, what)
		if addon == ADDON and state.pending then
			Fail(("the game blocked the delete (%s). Nothing was deleted."):format(tostring(what)))
		end
	end)
end
