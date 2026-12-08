-- PackYerBags swap window: the frame, its rows and what it shows (PYB.Window). It only draws
-- PYB.state; Swap.lua decides what is in it and does the deleting.

local _, ns = ...
local PYB = ns.PYB
local Kit = LibStub("ForeverKit-1")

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
PYB.Money = Money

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
PYB.Label = Label

-- -------------------------------------------------------------------- window

local frame
local state = { loot = nil, choices = {}, selected = nil, pending = nil }
PYB.state = state -- shared with Swap.lua, and for tests

local Render, SwapLine -- forward

-- The window's size as a scale, 0.5 to 1.5 (the Settings slider or the corner grip).
function PYB.Scale()
	local v = tonumber(PYB.db and PYB.db.scale) or 1
	return math.max(PYB.SCALE_MIN, math.min(PYB.SCALE_MAX, v))
end

-- Saves the window size (steps of 5%, within SCALE_MIN and SCALE_MAX) and applies it.
function PYB.SetScale(value)
	value = math.floor((tonumber(value) or 1) * 20 + 0.5) / 20 -- steps of 5%
	PYB.db.scale = math.max(PYB.SCALE_MIN, math.min(PYB.SCALE_MAX, value))
	if frame then
		frame:SetScale(PYB.Scale())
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
function PYB.ScaleGrip(f)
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
			scale = PYB.Scale(), now = PYB.Scale() }
		PinTopLeft(f, drag.left, drag.top)
		self:SetScript("OnUpdate", function()
			local x, y = GetCursorPosition()
			local grow = math.max((x - drag.left) / drag.w, (drag.top - y) / drag.h)
			drag.now = math.max(PYB.SCALE_MIN, math.min(PYB.SCALE_MAX, drag.scale * grow))
			f:SetScale(drag.now)
			PinTopLeft(f, drag.left, drag.top)
		end)
	end)
	grip:SetScript("OnMouseUp", function(self)
		self:SetScript("OnUpdate", nil)
		if not drag then
			return
		end
		PYB.SetScale(drag.now) -- rounds to 5% and saves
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

-- Right-click menu on a choice: never offer this item again.
local function ChoiceMenu(row)
	local c = row.choice
	if not c then
		return
	end
	local opened = Kit.ContextMenu(row, function(_, root)
		root:CreateTitle(c.name or ("item " .. c.itemID))
		root:CreateButton("Never offer this item", function()
			PYB.NeverOffer(c.itemID, c.name)
		end)
	end)
	if not opened then
		PYB.NeverOffer(c.itemID, c.name) -- no menus on this client: right-click is the action
	end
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
			PYB.NextLoot()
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
		PYB.Confirm()
	end)
	frame.ok = ok
	local cancel = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	cancel:SetSize(70, 22)
	cancel:SetPoint("BOTTOMRIGHT", -PAD - 10, PAD + 2)
	cancel:SetText("Cancel")
	cancel:SetScript("OnClick", function()
		PYB.Cancel()
	end)
	frame.grip = PYB.ScaleGrip(frame)
	frame:SetScript("OnHide", function()
		if not state.pending then
			state.loot = nil
		end
	end)
	frame:SetScale(PYB.Scale())
	RestorePosition()
end

Render = function()
	local loot = state.loot
	frame:SetHeight(HEIGHT + (PYB.ChoiceCount() - 3) * (ROW_H + 2))
	local room = loot.makeRoom
	frame.ok:SetText(room and "Delete" or "Delete & Loot")
	frame.lootButton.icon:SetTexture(loot.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	frame.lootName:SetText(room and "No room in your bags" or Label(loot))
	frame.lootValue:SetText(room and "" or Worth(loot))
	local switch = ""
	if not room and loot.slot and not state.preview then
		local slots, at = PYB.LootSlots(), 1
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
		frame.empty:SetText(PYB.waiting and (PYB.BagsNastyJudges() and "BagsNasty is still checking your bags. One moment."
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

-- -------------------------------------------------------------------- for Swap.lua

local Window = {}
PYB.Window = Window

-- Draws PYB.state and shows the window on top (made on first use).
function Window.Show()
	if not frame then
		BuildFrame()
	end
	Render()
	frame:Show()
	frame:Raise()
end

-- Draws PYB.state again in the open window.
function Window.Render()
	if frame then
		Render()
	end
end

-- Hides the window.
function Window.Hide()
	if frame then
		frame:Hide()
	end
end

-- True while the window is open.
function Window.IsShown()
	return frame ~= nil and frame:IsShown()
end

-- A red line above the buttons (why a swap did not happen).
function Window.Warn(message)
	if frame then
		frame.warn:SetText("|cffff6060" .. message .. "|r")
	end
end

-- Delete & Loot was pressed: the button is off until the game answers.
function Window.Busy()
	if frame then
		frame.ok:Disable()
	end
end
