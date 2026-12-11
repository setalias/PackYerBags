-- PackYerBags swap window: the frame, its rows and what it shows (PYB.Window). It only draws
-- PYB.state; Swap.lua decides what is in it and does the deleting. Drawn in the settings window's
-- look (the kit's colors, flat buttons and thin outlines).

local _, ns = ...
local PYB = ns.PYB
local L = PYB.L
local Kit = LibStub("ForeverKit-1")

local C = Kit.COLORS
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local RED = { 1, 0.4, 0.4 }

-- -------------------------------------------------------------------- money text

-- Money with the game's coin icons where the client offers them, else "1g 2s 3c".
local function Money(copper)
	local CI = C_CurrencyInfo
	local fn = (type(CI) == "table" and CI.GetCoinTextureString) or GetCoinTextureString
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
		text = L["%s (%s each)"]:format(text, Money(math.floor(item.value / item.count + 0.5)))
	end
	return text
end

-- An item's link (or escaped name), with " x5" for a stack.
local function Label(item)
	local text = item.link or Kit.EscapeText(item.name or L["item %d"]:format(item.itemID))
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

local Render -- forward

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

-- Right-click menu on a choice: keep this item out of the window from now on.
local function ChoiceMenu(row)
	local c = row.choice
	if not c then
		return
	end
	local opened = Kit.ContextMenu(row, function(_, root)
		root:CreateTitle(c.name or L["item %d"]:format(c.itemID))
		root:CreateButton(PYB.ProtectLabel(), function()
			PYB.NeverOffer(c.itemID, c.name)
		end)
	end)
	if not opened then
		PYB.NeverOffer(c.itemID, c.name) -- no menus on this client: right-click is the action
	end
end

-- A plain, compact panel: the loot on top, the choices under it, the swap in pictures and two
-- buttons. No title bar or close button: Cancel (or Esc) closes it.
local PAD, WIDTH = 10, 330
local ROW_W, ROW_H = WIDTH - PAD * 2, 30
local ROWS_TOP = 54 -- below the loot row and its divider
local HEIGHT = 250 -- with three choice rows; each row more or less adds or takes ROW_H + 2
local SWAP_ICON = 22

-- An item's quality color as r, g, b, or the kit's border color when the client does not say.
local function QualityColor(quality)
	local colors = _G.ITEM_QUALITY_COLORS
	local c = type(colors) == "table" and quality and colors[quality]
	if type(c) == "table" and type(c.r) == "number" then
		return c.r, c.g, c.b
	end
	return C.border[1], C.border[2], C.border[3]
end

-- An item icon with a thin outline in the item's quality color. icon.Set(texture, quality).
local function Icon(parent, size)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size, size)
	local icon = holder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) -- trims the game icon's own border
	local paint = Kit.Outline(holder, C.border)
	holder.icon = icon
	holder.Set = function(texture, quality)
		icon:SetTexture(texture or QUESTION)
		local r, g, b = QualityColor(quality)
		paint({ r, g, b, 0.9 })
	end
	return holder
end

-- Icon, name (left) and value (right) on one line, with a quiet second line under the name; used
-- for the loot and for each choice.
local function ItemLine(parent, size)
	local icon = Icon(parent, size)
	icon:SetPoint("LEFT", 2, 0)
	local value = Kit.Text(parent, 11, C.text)
	value:SetPoint("TOPRIGHT", -4, -3)
	value:SetJustifyH("RIGHT")
	local name = Kit.Text(parent, 12, C.text)
	name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 7, -1)
	name:SetPoint("RIGHT", value, "LEFT", -6, 0)
	name:SetWordWrap(false)
	local sub = Kit.Text(parent, 10, C.dim)
	sub:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 7, 1)
	sub:SetWordWrap(false)
	return icon, name, value, sub
end

-- A flat button's on or off state: off is dimmed and takes no clicks.
local function SetOn(button, on)
	button:SetEnabled(on)
	button:SetAlpha(on and 1 or 0.4)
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
	row.selected = Kit.Tex(row, { C.gold[1], C.gold[2], C.gold[3], 0.16 })
	row.selected:SetAllPoints()
	row.hover = Kit.Tex(row, { 1, 0.9, 0.7, 0.07 })
	row.hover:SetAllPoints()
	row.hover:Hide()
	row.icon, row.name, row.value, row.kind = ItemLine(row, 26)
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
		self.hover:Show()
		local c = self.choice
		if c then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetBagItem(c.bag, c.slot)
			GameTooltip:AddLine(L["Right-click: %s"]:format(PYB.ProtectLabel():lower()), 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:Hide()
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
	side.value = Kit.Text(side, 10, C.text)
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
local function SwapLine(parent)
	local swap = CreateFrame("Frame", nil, parent)
	swap:SetSize(ROW_W, SWAP_ICON + 16)
	swap:SetPoint("BOTTOM", 0, 40)
	swap.out = SwapSide(swap, "TOPRIGHT", -20)
	swap.out.icon:SetDesaturated(true)
	swap.out.icon:SetVertexColor(1, 0.45, 0.45)
	local x = swap.out:CreateTexture(nil, "OVERLAY")
	x:SetTexture(PYB.MEDIA .. "trash")
	x:SetSize(12, 12)
	x:SetPoint("BOTTOMRIGHT", 3, -3)
	swap.out.value:SetTextColor(RED[1], RED[2], RED[3])
	swap["in"] = SwapSide(swap, "TOPLEFT", 20)
	swap["in"].value:SetTextColor(0.45, 0.9, 0.45)
	local arrow = swap:CreateTexture(nil, "ARTWORK")
	arrow:SetTexture(PYB.MEDIA .. "arrow")
	arrow:SetSize(20, 20)
	arrow:SetPoint("TOP", 0, -1)
	arrow:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
	swap.arrow = arrow
	swap:Hide()
	return swap
end

-- Fills the swap line for the picked bag item and the loot (or a free slot).
local function ShowSwap(pick, loot, room)
	local swap = frame.swap
	swap.out.icon:SetTexture(pick.icon or QUESTION)
	-- Totals only here: the rows above already show the price each.
	swap.out.value:SetText(Money(pick.value))
	swap.out.ShowItem = function()
		GameTooltip:SetBagItem(pick.bag, pick.slot)
		GameTooltip:AddLine(L["Deleted"], RED[1], RED[2], RED[3])
	end
	local gain = swap["in"]
	if room then
		gain.icon:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
		gain.value:SetText(L["Free slot"])
		gain.ShowItem = nil
	else
		gain.icon:SetTexture(loot.icon or QUESTION)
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

-- A small arrow button (the kit's chevron, turned): steps through the loot. dir -1 or 1.
local function Stepper(parent, dir)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(16, 16)
	local chevron = b:CreateTexture(nil, "OVERLAY")
	chevron:SetTexture(Kit.MEDIA .. "chevron")
	chevron:SetAllPoints()
	chevron:SetRotation(dir * math.pi / 2) -- the chevron points down; a quarter turn makes < or >
	chevron:SetVertexColor(C.dim[1], C.dim[2], C.dim[3])
	b:SetScript("OnEnter", function()
		chevron:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
	end)
	b:SetScript("OnLeave", function()
		chevron:SetVertexColor(C.dim[1], C.dim[2], C.dim[3])
	end)
	b:SetScript("OnClick", function()
		PYB.StepLoot(dir)
	end)
	return b
end

-- Creates the window: the loot line, the choice rows, the swap line and the Delete & Loot and
-- Cancel buttons. Movable, remembers where it was.
local function BuildFrame()
	local NAME = "PackYerBagsFrame"
	frame = CreateFrame("Frame", NAME, UIParent)
	frame:SetSize(WIDTH, HEIGHT)
	Kit.Tex(frame, C.bg):SetAllPoints()
	Kit.Outline(frame, C.border)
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

	-- Top: the loot. Hover for its tooltip. With several items on the corpse, < > steps through them.
	local lootRow = CreateFrame("Button", nil, frame)
	lootRow:SetSize(ROW_W, 36)
	lootRow:SetPoint("TOPLEFT", PAD, -PAD)
	lootRow.icon, lootRow.name, lootRow.value, lootRow.why = ItemLine(lootRow, 34)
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
	frame.lootButton = lootRow
	frame.lootName, frame.lootValue, frame.lootWhy = lootRow.name, lootRow.value, lootRow.why
	frame.lootNext = Stepper(lootRow, 1)
	frame.lootNext:SetPoint("BOTTOMRIGHT", -2, 0)
	frame.lootAt = Kit.Text(lootRow, 10, C.dim)
	frame.lootAt:SetPoint("RIGHT", frame.lootNext, "LEFT", -2, 0)
	frame.lootPrev = Stepper(lootRow, -1)
	frame.lootPrev:SetPoint("RIGHT", frame.lootAt, "LEFT", -2, 0)
	lootRow.why:SetPoint("RIGHT", frame.lootPrev, "LEFT", -6, 0)

	local divider = Kit.Tex(frame, C.line, "ARTWORK")
	divider:SetHeight(1)
	divider:SetPoint("TOPLEFT", PAD, -ROWS_TOP + 4)
	divider:SetPoint("TOPRIGHT", -PAD, -ROWS_TOP + 4)

	-- Shown in place of the choices when nothing can be offered: what, why (when a setting holds
	-- items back) and a way to the setting.
	local empty = Kit.Text(frame, 12, C.text)
	empty:SetPoint("TOPLEFT", PAD + 4, -ROWS_TOP - 6)
	empty:SetWidth(ROW_W - 8)
	empty:SetText(L["Nothing in your bags is eligible for swapping."])
	frame.empty = empty
	local emptyWhy = Kit.Text(frame, 10, C.dim)
	emptyWhy:SetPoint("TOPLEFT", empty, "BOTTOMLEFT", 0, -6)
	emptyWhy:SetWidth(ROW_W - 8)
	frame.emptyWhy = emptyWhy
	frame.emptyOpen = Kit.FlatButton(frame, L["What can be offered"], 150, function()
		PYB.OpenSettings("offer")
	end)
	frame.emptyOpen:SetHeight(22)
	frame.emptyOpen:SetPoint("TOPLEFT", emptyWhy, "BOTTOMLEFT", 0, -8)

	-- A warning when everything on offer is worth more than the loot.
	local warn = Kit.Text(frame, 10, RED)
	warn:SetPoint("BOTTOMLEFT", PAD, 82)
	warn:SetPoint("RIGHT", -PAD, 0)
	warn:SetJustifyH("CENTER")
	frame.warn = warn

	-- A hint where the swap shows when nothing is picked yet.
	local note = Kit.Text(frame, 10, C.gold)
	note:SetPoint("BOTTOMLEFT", PAD, 54)
	note:SetPoint("RIGHT", -PAD, 0)
	note:SetJustifyH("CENTER")
	note:SetWordWrap(false)
	frame.note = note
	frame.swap = SwapLine(frame)

	frame.ok = Kit.FlatButton(frame, L["Delete & Loot"], 120, function()
		PYB.Confirm()
	end)
	frame.ok:SetHeight(24)
	frame.ok:SetPoint("BOTTOM", 0, PAD)
	frame.ok.label:SetTextColor(1, 0.55, 0.5) -- it deletes: a soft red, not the plain button text
	local cancel = Kit.FlatButton(frame, L["Cancel"], 64, function()
		PYB.Cancel()
	end)
	cancel:SetHeight(24)
	cancel:SetPoint("BOTTOMRIGHT", -PAD - 8, PAD)
	frame.cancel = cancel
	frame.grip = PYB.ScaleGrip(frame)
	frame:SetScript("OnHide", function()
		if not state.pending then
			state.loot = nil
		end
	end)
	frame:SetScale(PYB.Scale())
	RestorePosition()
end

-- The loot row: the item (or "No room"), why it is wanted, and the < 1 of 3 > stepper when the
-- corpse holds several items.
local function RenderLoot(loot, room)
	frame.lootButton.icon.Set(loot.icon, not room and loot.quality or nil)
	frame.lootName:SetText(room and L["No room in your bags"] or Label(loot))
	frame.lootValue:SetText(room and "" or Worth(loot))
	frame.lootWhy:SetText(room and L["A quest reward, mail or purchase did not fit."] or loot.priority or "")
	local slots, at = {}, 1
	if not room and loot.slot and not state.preview then
		slots = PYB.LootSlots()
		for i, s in ipairs(slots) do
			if s == loot.slot then
				at = i
			end
		end
	end
	local several = #slots > 1
	frame.lootAt:SetText(several and (L["%d of %d"]):format(at, #slots) or "")
	frame.lootPrev:SetShown(several)
	frame.lootNext:SetShown(several)
end

-- The empty state: nothing to offer (and which setting holds items back), or still checking.
local function RenderEmpty(n)
	if n > 0 then
		frame.empty:Hide()
		frame.emptyWhy:Hide()
		frame.emptyOpen:Hide()
		return
	end
	local waiting = PYB.waiting
	frame.empty:SetText(waiting and (PYB.BagsNastyJudges() and L["BagsNasty is still checking your bags. One moment."]
		or L["Still checking your bags. One moment."])
		or L["Nothing in your bags is eligible for swapping."])
	frame.empty:Show()
	local why = not waiting and PYB.HeldBack() or nil
	frame.emptyWhy:SetText(why or "")
	frame.emptyWhy:SetShown(why ~= nil)
	frame.emptyOpen:SetShown(why ~= nil)
end

Render = function()
	local loot = state.loot
	frame:SetHeight(HEIGHT + (PYB.ChoiceCount() - 3) * (ROW_H + 2))
	local room = loot.makeRoom
	frame.ok.label:SetText(room and L["Delete"] or L["Delete & Loot"])
	RenderLoot(loot, room)
	local anyCheaper = false
	for i, c in ipairs(state.choices) do
		local row = ChoiceRow(i)
		row.index, row.choice = i, c
		row.icon.Set(c.icon, c.quality)
		row.name:SetText(Label(c))
		row.kind:SetText(PYB.KIND[c.kind] and PYB.KIND[c.kind].label or "")
		-- Red when deleting it would lose money.
		local cheaper = PYB.Cheaper(loot, c)
		anyCheaper = anyCheaper or cheaper
		row.value:SetText(cheaper and Worth(c) or ("|cffff6060" .. Worth(c) .. "|r"))
		row.selected:SetShown(i == state.selected)
		row:Show()
	end
	for i = #state.choices + 1, #frame.rows do
		frame.rows[i]:Hide()
		frame.rows[i].choice = nil
	end
	local n = #state.choices
	RenderEmpty(n)
	frame.warn:SetTextColor(RED[1], RED[2], RED[3])
	frame.warn:SetText(n > 0 and not anyCheaper and L["All worth more than the loot. Pick one only if you mean it."] or "")
	local pick = state.selected and state.choices[state.selected]
	frame.note:SetText(not pick and n > 0 and L["Click an item to pick it."] or "")
	if pick then
		ShowSwap(pick, loot, room)
	else
		frame.swap:Hide()
	end
	if state.preview then
		frame.warn:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
		frame.warn:SetText(L["Preview: nothing is deleted. Close it with Cancel."])
	end
	SetOn(frame.ok, pick ~= nil and not state.preview and not state.pending)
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
		frame.warn:SetTextColor(RED[1], RED[2], RED[3])
		frame.warn:SetText(message)
	end
end

-- Delete & Loot was pressed: the button is off until the game answers.
function Window.Busy()
	if frame then
		SetOn(frame.ok, false)
	end
end
