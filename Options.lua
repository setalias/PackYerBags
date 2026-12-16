-- PackYerBags options: its own settings window, the log window, the minimap button, the AddOn
-- Compartment entry, a small page under Options > AddOns, the key binding and /pyb.
-- Only the copy that runs sets these up (PYB.SetupOptions, from Core.lua's Start).

local _, ns = ...
local PYB = ns.PYB
local L = PYB.L
local Kit = LibStub("ForeverKit-1")

-- -------------------------------------------------------------------- windows

-- PackYerBags' own settings window, made on first use.
function PYB.Settings()
	if not PYB.settings then
		PYB.settings = Kit.NewSettings({
			name = "PackYerBagsSettings",
			db = function()
				return PYB.db
			end,
			-- The banner ships with the addon of its own; the copy inside BagsNasty has none.
			header = PYB.standalone and { texture = PYB.MEDIA .. "banner", width = 1024, height = 332, texWidth = 1024,
				texHeight = 512, margin = 4, x = 8, fadeFrom = 0.7 } or { text = "PackYerBags" },
			pages = PYB.OWN_PAGES,
			onError = PYB.Fault,
			version = Kit.Version(PYB.ADDON),
			suite = "PackYerBags",
		})
		PYB.watchers[#PYB.watchers + 1] = function()
			PYB.settings:Refresh()
		end
	end
	return PYB.settings
end

-- Opens PackYerBags' settings window, on page key or the last page shown.
function PYB.OpenSettings(key)
	if PYB.Hosted() then
		_G.BagsNastyAPI.OpenSettings(key or "swap")
		return
	end
	-- With BagsNasty running, PackYerBags' pages sit in its menu (one window for the bag addons).
	if Kit.OpenHosted("PackYerBags", key) then
		return
	end
	PYB.Settings():Open(key)
end

-- True when BagsNasty (2.1.0 or later) shows PackYerBags in its own window and minimap button,
-- so the standalone addon adds no second icon, compartment entry or window of its own.
function PYB.Hosted()
	return PYB.standalone and type(_G.BagsNastyAPI) == "table" and type(_G.BagsNastyAPI.OpenSettings) == "function"
end

local textWindow

-- The log (/pyb log) in a copyable text window.
function PYB.ShowLog()
	textWindow = textWindow or Kit.NewTextWindow("PackYerBagsTextWindow")
	local log = PYB.db and PYB.db.log or {}
	local text = #log > 0 and table.concat(log, "\n") or L["Nothing logged yet."]
	textWindow:Show((L["PackYerBags: Log (%d of %d lines)"]):format(#log, Kit.LOG_MAX), text)
end

-- -------------------------------------------------------------------- minimap and compartment

-- The minimap and AddOn Compartment tooltip.
local function FillTooltip(tooltip)
	tooltip:AddLine("PackYerBags")
	tooltip:AddLine(PYB.Enabled() and L["Swaps on: offered when your bags are full."] or L["Swaps off."], 1, 1, 1, true)
	local free = PYB.FreeSlots()
	tooltip:AddLine(L["Free bag slots: %s"]:format(free == 0 and "|cffff6060" .. free .. "|r" or tostring(free)), 1, 1, 1)
	tooltip:AddLine(" ")
	local swapped = PYB.db and PYB.db.minimapSwap
	tooltip:AddLine(swapped and L["Left-click: preview the swap window"] or L["Left-click: settings"], 0.7, 0.7, 0.7)
	tooltip:AddLine(swapped and L["Right-click: settings"] or L["Right-click: preview the swap window"], 0.7, 0.7, 0.7)
end
PYB.FillTooltip = FillTooltip

-- Left-click opens settings, right-click shows the preview. The "Swap the minimap button's
-- clicks" setting turns them around. The same click again closes what it opened.
local function Click(button)
	local right = button == "RightButton"
	if PYB.db and PYB.db.minimapSwap then
		right = not right
	end
	if right then
		if PYB.IsShown() and PYB.state.preview then
			PYB.Close()
		else
			PYB.Preview()
		end
	elseif not Kit.ToggleHosted("PackYerBags") then
		PYB.Settings():Toggle()
	end
end
PYB.Click = Click

-- Shows or hides the minimap button per the setting.
function PYB.UpdateMinimap()
	if PYB.minimap then
		PYB.minimap:Update()
	end
end

-- The AddOn Compartment entry, added at start (not in the TOC) so it can be left out when
-- BagsNasty hosts PackYerBags.
function PYB.AddCompartment()
	local compartment = _G.AddonCompartmentFrame
	if not (compartment and compartment.RegisterAddon) then
		return
	end
	compartment:RegisterAddon({
		text = PYB.NAME,
		icon = PYB.BADGE,
		func = function(_, input)
			Click(input and input.buttonName)
		end,
		funcOnEnter = function(button)
			GameTooltip:SetOwner(button, "ANCHOR_LEFT")
			FillTooltip(GameTooltip)
			GameTooltip:Show()
		end,
		funcOnLeave = function()
			GameTooltip:Hide()
		end,
	})
	PYB.compartment = true
end

if PYB.standalone then
	-- Key Bindings > AddOns > PackYerBags (Bindings.xml). A key press counts as the player's own
	-- action, like the button.
	BINDING_HEADER_PACKYERBAGS = "PackYerBags"
	BINDING_NAME_PACKYERBAGS_CONFIRM = L["Delete & Loot"]

	-- The key binding: press Delete & Loot.
	function PackYerBags_Confirm()
		if PYB.running and PYB.IsShown() then
			PYB.Confirm()
		end
	end
end

-- -------------------------------------------------------------------- Options > AddOns

-- A small page under Options > AddOns that opens PackYerBags' own window. Returns false on a
-- client without the Settings API.
function PYB.CreateAddOnsPage()
	local S = _G.Settings
	if type(S) ~= "table" or type(S.RegisterCanvasLayoutCategory) ~= "function"
		or type(S.RegisterAddOnCategory) ~= "function" then
		return false
	end
	local panel = CreateFrame("Frame")
	-- Created hidden: a frame created shown gets no OnShow the first time the game shows it.
	panel:Hide()
	panel.name = "PackYerBags"
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("PackYerBags")
	local info = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	info:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	info:SetText(L["Settings have their own window. Also on the minimap button and /pyb."])
	local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	open:SetSize(160, 26)
	open:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 0, -14)
	open:SetText(L["Open settings"])
	-- Closing the game's settings from addon code is blocked, so the window opens on top of it.
	open:SetScript("OnClick", function()
		PYB.OpenSettings()
	end)
	PYB.addOnsButton = open -- for tests
	S.RegisterAddOnCategory(S.RegisterCanvasLayoutCategory(panel, panel.name))
	return true
end

-- -------------------------------------------------------------------- /pyb

-- /pyb on|off: offer swaps or not.
local function Toggle(arg)
	if arg == "on" or arg == "off" then
		PYB.SetEnabled(arg == "on")
	end
	PYB.Print(PYB.Enabled() and L["swaps are on. /pyb on|off changes it."] or L["swaps are off. /pyb on|off changes it."])
end

-- /pyb help: every command in chat.
local function Help()
	PYB.Print(L["/pyb - settings"])
	PYB.Print(L["/pyb on|off - offer a swap when your bags are full, or not"])
	PYB.Print(L["/pyb preview - the swap window with what's in your bags (nothing is deleted)"])
	PYB.Print(L["/pyb log - swaps and errors"])
	PYB.Print(L["/pyb minimap - show or hide the minimap button"])
end

PYB.COMMANDS = {
	[""] = function()
		PYB.OpenSettings()
	end,
	options = function()
		PYB.OpenSettings()
	end,
	on = Toggle,
	off = Toggle,
	preview = function()
		PYB.Preview()
	end,
	log = PYB.ShowLog,
	minimap = function()
		if PYB.Hosted() or not PYB.OwnButton() then
			PYB.Print(L["BagsNasty's minimap button opens PackYerBags."])
			return
		end
		PYB.db.minimapHide = not PYB.db.minimapHide
		PYB.UpdateMinimap()
		PYB.Changed()
		PYB.Print(PYB.db.minimapHide and L["minimap button hidden. /pyb minimap shows it."] or L["minimap button shown."])
	end,
	help = Help,
}

-- Runs a /pyb command line.
function PYB.Command(line)
	if Kit.IsBlocked() then
		return
	end
	local cmd = ((line or ""):match("^%s*(%S*)") or ""):lower()
	local fn = PYB.COMMANDS[cmd]
	if fn then
		fn(cmd)
	else
		Help()
	end
end

-- -------------------------------------------------------------------- setup

-- At start: the slash command, the minimap button and, for the standalone addon, the Options >
-- AddOns page. A failure is logged, never thrown.
function PYB.SetupOptions()
	SLASH_PACKYERBAGS1 = "/pyb"
	SLASH_PACKYERBAGS2 = "/packyerbags"
	SlashCmdList.PACKYERBAGS = PYB.Command
	if PYB.Hosted() then
		return -- an older BagsNasty's window, minimap button and options page cover it
	end
	-- The other Forever addons' settings windows offer this one at the foot of their menu.
	-- With BagsNasty running, its window lists PackYerBags' pages under their own heading
	-- (host, pages), and PackYerBags opens that window instead of its own.
	Kit.RegisterSuite({ key = "PackYerBags", title = "PackYerBags", icon = PYB.BADGE, open = function()
		PYB.OpenSettings()
	end, window = PYB.Settings, host = "BagsNasty", pages = PYB.OWN_PAGES, db = function()
		return PYB.db
	end })
	PYB.watchers[#PYB.watchers + 1] = function()
		local host = Kit.HostOf("PackYerBags")
		if host then
			host:Refresh()
		end
	end
	if not PYB.standalone then
		return -- built into BagsNasty: its menu is the only door, no button or page of its own
	end
	local ok, err = pcall(PYB.CreateAddOnsPage)
	if not ok then
		PYB.Fault("options: " .. tostring(err))
	end
	if not PYB.OwnButton() then
		return -- BagsNasty's button is the one door
	end
	ok, err = pcall(PYB.AddCompartment)
	if not ok then
		PYB.Fault("compartment: " .. tostring(err))
	end
	ok, err = pcall(function()
		PYB.minimap = Kit.NewMinimapButton({
			name = "PackYerBags",
			icon = PYB.BADGE,
			db = function()
				return PYB.db
			end,
			onClick = Click,
			tooltip = FillTooltip,
		})
	end)
	if not ok then
		PYB.Fault("minimap: " .. tostring(err))
	end
end

