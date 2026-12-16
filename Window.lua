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

PYB.WIDTH, PYB.WIDTH_MIN, PYB.WIDTH_MAX = 580, 480, 960

-- The window's width (the Settings slider or the corner grip).
function PYB.Width()
	local v = tonumber(PYB.db and PYB.db.width) or PYB.WIDTH
	return math.max(PYB.WIDTH_MIN, math.min(PYB.WIDTH_MAX, math.floor(v + 0.5)))
end

-- Saves the window's width (within WIDTH_MIN and WIDTH_MAX) and redraws an open window.
function PYB.SetWidth(value)
	PYB.db.width = math.max(PYB.WIDTH_MIN, math.min(PYB.WIDTH_MAX, math.floor((tonumber(value) or PYB.WIDTH) + 0.5)))
	if frame and frame:IsShown() and state.loot then
		Render()
	end
end

-- The number of items offered changed: works out the choices again for an open window.
function PYB.Recount()
	if not (frame and frame:IsShown() and state.loot) then
		return
	end
	if state.preview or state.loot.makeRoom then
		state.choices = PYB.Choices(state.loot)
		state.selected = PYB.DefaultPick(state.loot, state.choices)
		Render()
	else
		PYB.Refresh()
	end
end

-- Pins the window's top-left corner at a screen spot (in pixels), whatever its scale.
local function PinTopLeft(f, left, top)
	local es = f:GetEffectiveScale()
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / es, top / es)
end

-- Bottom-right grip: drag sideways for a wider window (more of each name), up or down for
-- fewer or more items offered (1 to 15). The top-left corner stays put; width, count and place
-- are remembered (the same settings as the Swap window page's sliders).
function PYB.SizeGrip(f)
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	local drag
	grip:SetScript("OnMouseDown", function(self)
		local es = f:GetEffectiveScale()
		local left, top = f:GetLeft(), f:GetTop()
		if not (left and top) then
			return
		end
		local x, y = GetCursorPosition()
		drag = { left = left * es, top = top * es, es = es, x = x, y = y, width = PYB.Width(),
			choices = PYB.ChoiceCount() }
		PinTopLeft(f, drag.left, drag.top)
		self:SetScript("OnUpdate", function()
			local cx, cy = GetCursorPosition()
			local width = drag.width + (cx - drag.x) / drag.es
			local rows = drag.choices + math.floor((drag.y - cy) / drag.es / PYB.ROW_STEP + 0.5)
			PYB.SetWidth(width)
			rows = math.max(1, math.min(PYB.CHOICES_MAX, rows))
			if rows ~= PYB.ChoiceCount() then
				PYB.db.choices = rows
				PYB.Recount()
			elseif frame and frame:IsShown() and state.loot then
				Render()
			end
			PinTopLeft(f, drag.left, drag.top)
		end)
	end)
	grip:SetScript("OnMouseUp", function(self)
		self:SetScript("OnUpdate", nil)
		if not drag then
			return
		end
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

-- How many to keep, as the right-click menu offers them.
local LIMITS = { 1, 5, 10, 20 }

-- Right-click menu on a choice: keep this item out of the window from now on, or keep only so
-- many of it (the rest may be offered).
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
		local sub = root:CreateButton(L["Keep at most"])
		for _, n in ipairs(LIMITS) do
			sub:CreateButton(tostring(n), function()
				PYB.SetLimit(c.itemID, n, c.name)
			end)
		end
		if PYB.Limit(c.itemID) then
			root:CreateButton(L["No keep limit"], function()
				PYB.SetLimit(c.itemID, nil)
			end)
		end
	end)
	if not opened then
		PYB.NeverOffer(c.itemID, c.name) -- no menus on this client: right-click is the action
	end
end

-- One window, two sides, under a header with PackYerBags' banner: on the left everything on
-- the corpse (or what needs room), on the right what could go from your bags, the swap in
-- pictures and the buttons. No close button: Cancel (or Esc) closes it.
local PAD = 10
local HEADER_H = 56 -- the banner strip
local GAP = 14
local LEFT_W, RIGHT_W -- the sides' widths, from the window's width (Layout)
local ROW_H = 30
PYB.ROW_STEP = ROW_H + 2 -- each item offered adds this much height
local LOOT_H = 34
local LOOT_MAX = 8 -- loot rows shown at most
local TOP = HEADER_H + PAD + 16 -- first row, below the header and the side labels
local BOTTOM = 104 -- the warning, hint, swap line and buttons under the choices
local SWAP_ICON = 22
local BANNER_W = math.floor(HEADER_H * PYB.BANNER.width / PYB.BANNER.height + 0.5) -- the banner at the strip's height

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
	sub:SetPoint("RIGHT", parent, "RIGHT", -4, 0)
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

-- A selectable row: a soft gold fill when picked and a faint one under the mouse.
local function Selectable(row)
	row.selected = Kit.Tex(row, { C.gold[1], C.gold[2], C.gold[3], 0.16 })
	row.selected:SetAllPoints()
	row.hover = Kit.Tex(row, { 1, 0.9, 0.7, 0.07 })
	row.hover:SetAllPoints()
	row.hover:Hide()
end

-- The i-th choice row (right side), created on first use.
local function ChoiceRow(i)
	local row = frame.rows[i]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, frame)
	row:SetHeight(ROW_H)
	Selectable(row)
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
			state.selected, state.armed = self.index, nil
			Render()
		end
	end)
	row:SetScript("OnEnter", function(self)
		self.hover:Show()
		local c = self.choice
		if c then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetBagItem(c.bag, c.slot)
			GameTooltip:AddLine(L["Right-click: %s, or keep at most a few"]:format(PYB.ProtectLabel():lower()),
				0.6, 0.6, 0.6)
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

-- The i-th loot row (left side), created on first use. Click weighs that item instead.
local function LootRow(i)
	local row = frame.lootRows[i]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, frame)
	row:SetHeight(LOOT_H)
	Selectable(row)
	row.icon, row.name, row.value, row.why = ItemLine(row, 30)
	DragsWindow(row)
	row:SetScript("OnClick", function(self)
		if JustDragged() or not self.item or not self.item.slot then
			return
		end
		if not (state.loot and state.loot.slot == self.item.slot) then
			PYB.Offer(self.item.slot, state.loot and state.loot.early)
		end
	end)
	row:SetScript("OnEnter", function(self)
		self.hover:Show()
		local item = self.item
		if item and not item.makeRoom then
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			if item.slot then
				GameTooltip:SetLootItem(item.slot)
			else
				GameTooltip:SetBagItem(item.bag, item.bagSlot) -- preview
			end
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:Hide()
		GameTooltip:Hide()
	end)
	frame.lootRows[i] = row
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

-- What the button will do, as pictures: the bag item (tinted red, with a red X) on the left, an
-- arrow, the loot on the right, each with its value under it. Freeing a slot shows an empty bag
-- slot on the right instead.
local function SwapLine(parent)
	local swap = CreateFrame("Frame", nil, parent)
	swap:SetSize(200, SWAP_ICON + 16)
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
		GameTooltip:AddLine(PYB.Sells(pick) and L["Sold"] or L["Deleted"], RED[1], RED[2], RED[3])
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

-- The header: PackYerBags' banner on the left, what the window is for and the free bag slots
-- on the right.
local function BuildHeader()
	local header = CreateFrame("Frame", nil, frame)
	header:SetPoint("TOPLEFT", 1, -1)
	header:SetPoint("TOPRIGHT", -1, -1)
	header:SetHeight(HEADER_H)
	Kit.Tex(header, { 0, 0, 0, 0.35 }):SetAllPoints()
	local banner = header:CreateTexture(nil, "ARTWORK")
	banner:SetTexture(PYB.MEDIA .. "banner")
	banner:SetTexCoord(0, PYB.BANNER.width / PYB.BANNER.texWidth, 0, PYB.BANNER.height / PYB.BANNER.texHeight)
	banner:SetSize(BANNER_W, HEADER_H)
	banner:SetPoint("LEFT", 2, 0)
	frame.banner = banner
	local line = Kit.Tex(header, C.gold, "ARTWORK")
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetAlpha(0.5)
	local tagline = Kit.Text(header, 12, C.gold)
	tagline:SetPoint("TOPRIGHT", -PAD - 2, -12)
	tagline:SetJustifyH("RIGHT")
	tagline:SetText(L["Bags full? Swap junk for loot."])
	frame.tagline = tagline
	local free = Kit.Text(header, 11, C.text)
	free:SetPoint("TOPRIGHT", tagline, "BOTTOMRIGHT", 0, -5)
	free:SetJustifyH("RIGHT")
	frame.free = free
	DragsWindow(header)
	header:EnableMouse(true)
	return header
end

-- Creates the window: the header, both sides, the swap line and the buttons. Movable,
-- remembers where it was.
local function BuildFrame()
	local NAME = "PackYerBagsFrame"
	frame = CreateFrame("Frame", NAME, UIParent)
	frame:SetSize(PYB.Width(), TOP + 3 * (ROW_H + 2) + BOTTOM)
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
	frame.rows, frame.lootRows = {}, {}
	frame.header = BuildHeader()

	-- The two sides' labels and the line between them.
	local leftLabel = Kit.Text(frame, 10, C.dim)
	leftLabel:SetPoint("TOPLEFT", PAD + 2, -HEADER_H - PAD)
	frame.leftLabel = leftLabel
	local rightLabel = Kit.Text(frame, 10, C.dim)
	rightLabel:SetText(L["From your bags"])
	frame.rightLabel = rightLabel
	frame.divider = Kit.Tex(frame, C.line, "ARTWORK")
	frame.divider:SetWidth(1)

	-- Under the loot: how many slots the bags have, for a reward that needs more than one.
	local need = Kit.Text(frame, 10, C.dim)
	frame.need = need

	-- Shown in place of the choices when nothing can be offered: what, why (when a setting holds
	-- items back) and a way to the setting.
	local empty = Kit.Text(frame, 12, C.text)
	empty:SetText(L["Nothing in your bags is eligible for swapping."])
	frame.empty = empty
	local emptyWhy = Kit.Text(frame, 10, C.dim)
	emptyWhy:SetPoint("TOPLEFT", empty, "BOTTOMLEFT", 0, -6)
	frame.emptyWhy = emptyWhy
	frame.emptyOpen = Kit.FlatButton(frame, L["What can be offered"], 150, function()
		PYB.OpenSettings("offer")
	end)
	frame.emptyOpen:SetHeight(22)
	frame.emptyOpen:SetPoint("TOPLEFT", emptyWhy, "BOTTOMLEFT", 0, -8)

	-- A warning when everything on offer is worth more than the loot.
	local warn = Kit.Text(frame, 10, RED)
	warn:SetJustifyH("CENTER")
	frame.warn = warn

	-- A hint where the swap shows when nothing is picked yet.
	local note = Kit.Text(frame, 10, C.gold)
	note:SetJustifyH("CENTER")
	note:SetWordWrap(false)
	frame.note = note
	frame.swap = SwapLine(frame)

	-- The kit's footer style: the main action is the one real button, Cancel is quiet words.
	frame.ok = Kit.PrimaryButton(frame, L["Delete & Loot"], 130, function()
		PYB.Confirm()
	end)
	frame.ok:SetHeight(24)
	local cancel = Kit.TextLink(frame, L["Cancel"], function()
		PYB.Cancel()
	end)
	cancel:SetPoint("BOTTOMRIGHT", -PAD - 12, PAD + 1)
	frame.cancel = cancel
	frame.grip = PYB.SizeGrip(frame)
	frame:SetScript("OnHide", function()
		if not state.pending then
			state.loot = nil
		end
	end)
	frame:SetScale(PYB.Scale())
	RestorePosition()
	if PYB.Gamepad then
		PYB.Gamepad.Register(frame)
	end
end

-- Places everything for the window's width: the left side takes two fifths, the right side
-- the rest; rows, labels, the divider, the swap line and the buttons follow.
local function Layout()
	local width = PYB.Width()
	frame:SetWidth(width)
	local inner = width - PAD * 2 - GAP
	LEFT_W = math.floor(inner * 0.4)
	RIGHT_W = inner - LEFT_W
	local x = PAD + LEFT_W + GAP
	for i, row in ipairs(frame.lootRows) do
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", PAD, -TOP - (i - 1) * (LOOT_H + 2))
		row:SetWidth(LEFT_W)
	end
	for i, row in ipairs(frame.rows) do
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", x, -TOP - (i - 1) * (ROW_H + 2))
		row:SetWidth(RIGHT_W)
	end
	frame.rightLabel:ClearAllPoints()
	frame.rightLabel:SetPoint("TOPLEFT", x + 2, -HEADER_H - PAD)
	frame.divider:ClearAllPoints()
	frame.divider:SetPoint("TOPLEFT", PAD + LEFT_W + GAP / 2, -HEADER_H - PAD)
	frame.divider:SetPoint("BOTTOMLEFT", PAD + LEFT_W + GAP / 2, PAD)
	frame.need:SetWidth(LEFT_W - 8)
	frame.empty:ClearAllPoints()
	frame.empty:SetPoint("TOPLEFT", x + 4, -TOP - 6)
	frame.empty:SetWidth(RIGHT_W - 8)
	frame.emptyWhy:SetWidth(RIGHT_W - 8)
	for key, y in pairs({ warn = 82, note = 54 }) do
		local text = frame[key]
		text:ClearAllPoints()
		text:SetPoint("BOTTOMLEFT", x, y)
		text:SetPoint("RIGHT", -PAD, 0)
	end
	frame.swap:ClearAllPoints()
	frame.swap:SetPoint("BOTTOM", frame, "BOTTOMRIGHT", -PAD - RIGHT_W / 2, 40)
	frame.ok:ClearAllPoints()
	frame.ok:SetPoint("BOTTOM", frame, "BOTTOMRIGHT", -PAD - RIGHT_W / 2, PAD)
end

-- What needs room, said on the left: a quest reward, mail, a purchase...
PYB.ROOM_WHY = {
	QUEST = L["A quest reward won't fit."],
	ACCEPT = L["The item this quest gives won't fit."],
	MAIL = L["Your mail won't fit."],
	BUY = L["Your purchase won't fit."],
	TRADE = L["The trade won't fit."],
	ROLL = L["Loot you roll on needs room."],
	OTHER = L["Something didn't fit."],
}

-- The left side: everything on the corpse (the one being weighed picked), or what needs room.
local function RenderLeft(loot, room)
	local list
	if room or state.preview or not loot.slot then
		list = { loot }
	else
		list = PYB.LootList()
		if #list == 0 then
			list = { loot }
		end
	end
	frame.leftLabel:SetText(room and L["Needs room"] or (state.preview and L["Preview"]) or L["On the corpse"])
	local shown = math.min(#list, LOOT_MAX)
	local made = #frame.lootRows
	for i = 1, shown do
		LootRow(i)
	end
	if #frame.lootRows ~= made then
		Layout()
	end
	for i = 1, shown do
		local item = list[i]
		local row = LootRow(i)
		row.item = item
		if item.makeRoom then
			row.icon.Set(item.icon, nil)
			row.name:SetText(L["No room in your bags"])
			row.value:SetText("")
			row.why:SetText(PYB.ROOM_WHY[item.reason or "OTHER"] or PYB.ROOM_WHY.OTHER)
		else
			row.icon.Set(item.icon, item.quality)
			row.name:SetText(Label(item))
			row.value:SetText(Money(item.value))
			row.why:SetText(item.priority or "")
		end
		row.selected:SetShown(item == loot or (item.slot ~= nil and item.slot == loot.slot))
		row:Show()
	end
	for i = shown + 1, #frame.lootRows do
		frame.lootRows[i]:Hide()
		frame.lootRows[i].item = nil
	end
	local needText = ""
	if room and (loot.need or 1) > 1 then
		needText = L["Needs %d free slots. You have %d."]:format(loot.need, PYB.FreeSlots())
	end
	frame.need:ClearAllPoints()
	frame.need:SetPoint("TOPLEFT", PAD + 4, -TOP - shown * (LOOT_H + 2) - 4)
	frame.need:SetText(needText)
	return shown
end

-- The header's free slot count: red at none.
local function RenderFree()
	local n = PYB.FreeSlots()
	frame.free:SetText(L["Free bag slots: %s"]:format(n == 0 and "|cffff6060" .. n .. "|r" or tostring(n)))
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
	local text = L["Nothing in your bags is eligible for swapping."]
	if waiting and Kit.InCombat() then
		text = PYB.BagsNastyJudges() and L["BagsNasty checks your bags again when combat ends."]
			or L["Your bags are checked again when combat ends."]
	elseif waiting then
		text = PYB.BagsNastyJudges() and L["BagsNasty is still checking your bags. One moment."]
			or L["Still checking your bags. One moment."]
	end
	frame.empty:SetText(text)
	frame.empty:Show()
	local why = not waiting and PYB.HeldBack() or nil
	frame.emptyWhy:SetText(why or "")
	frame.emptyWhy:SetShown(why ~= nil)
	frame.emptyOpen:SetShown(why ~= nil)
end

-- The main button's words: Delete & Loot, Delete (freeing a slot), Sell at a vendor, or the
-- second click the "Ask twice" setting wants.
local function ButtonText(pick, room)
	local sell = PYB.Sells(pick)
	if pick and state.armed == state.selected then
		return sell and L["Sure? Sell"] or L["Sure? Delete"]
	end
	if room then
		return sell and L["Sell"] or L["Delete"]
	end
	return sell and L["Sell & Loot"] or L["Delete & Loot"]
end

Render = function()
	local loot = state.loot
	if not loot then
		return -- closed: nothing to draw (a late timer or event may still ask)
	end
	local room = loot.makeRoom
	for i = 1, math.max(#state.choices, 1) do
		ChoiceRow(i) -- made before Layout places them
	end
	Layout()
	local leftRows = RenderLeft(loot, room)
	local height = math.max(PYB.ChoiceCount() * (ROW_H + 2), leftRows * (LOOT_H + 2) + 18)
	frame:SetHeight(TOP + height + BOTTOM)
	RenderFree()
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
	frame.ok.label:SetText(ButtonText(pick, room))
	frame.ok.label:SetTextColor(1, 0.55, 0.5) -- it deletes: a soft red, not the plain button text
	-- Opened early (bags not full yet): the other button takes the loot without deleting anything.
	frame.cancel.label:SetText(loot.early and L["Just loot"] or L["Cancel"])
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
