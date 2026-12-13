-- PackYerBags with a controller: on Forever with the gamepad interface turned on, the swap
-- window joins the game's own controller navigation while it is open, so the D-pad moves
-- between its rows and buttons. Everywhere else (keyboard and mouse, other clients) nothing here
-- does anything. Combat locks addon calls to the navigation, so those wait until it ends.

local _, ns = ...
local PYB = ns.PYB

local Gamepad = {}
PYB.Gamepad = Gamepad

local windows = {} -- frames that join the navigation while shown
local waiting = false -- a change held back by combat

-- The game's controller frame manager, or nil without the gamepad interface.
local function Manager()
	local mode = _G.GamepadMode
	local manager = type(mode) == "table" and mode.FrameControlsManager or nil
	return type(manager) == "table" and manager or nil
end

-- True when the player is using the gamepad interface right now.
function Gamepad.Active()
	local util = _G.InputUtil
	if not Manager() or type(util) ~= "table" or type(util.IsGamepadUIEnabled) ~= "function" then
		return false
	end
	local ok, on = pcall(util.IsGamepadUIEnabled)
	return ok and on == true
end

-- True while combat locks addon calls to the controller navigation.
local function Locked()
	local R = _G.C_RestrictedActions
	if type(R) == "table" and type(R.IsAddOnRestrictionActive) == "function" and type(Enum) == "table"
		and type(Enum.AddOnRestrictionType) == "table" then
		local ok, on = pcall(R.IsAddOnRestrictionActive, Enum.AddOnRestrictionType.Combat)
		if ok then
			return on == true
		end
	end
	return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

-- Tells the navigation that a window opened or closed.
function Gamepad.Sync(frame)
	local manager = Manager()
	if not manager then
		return
	end
	if Locked() then
		waiting = true
		return
	end
	local fn = frame:IsShown() and Gamepad.Active() and manager.FrameShown or manager.FrameHidden
	if type(fn) == "function" then
		pcall(fn, manager, frame)
	end
end

-- Lets a window join the navigation whenever it is shown.
function Gamepad.Register(frame)
	if windows[frame] or not Manager() then
		return
	end
	windows[frame] = true
	frame:HookScript("OnShow", Gamepad.Sync)
	frame:HookScript("OnHide", Gamepad.Sync)
end

-- After combat: what was held back happens now.
PYB.On("PLAYER_REGEN_ENABLED", function()
	if waiting then
		waiting = false
		for frame in pairs(windows) do
			Gamepad.Sync(frame)
		end
	end
end)
