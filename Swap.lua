-- PackYerBags swaps: when the window opens (PYB.Offer, PYB.MakeRoom, PYB.Preview), Delete & Loot
-- (delete the picked item, then loot) and the events. The rules are in Rules.lua, the window
-- itself in Window.lua.

local ADDON, ns = ...
local PYB = ns.PYB
local L = PYB.L
local Kit = LibStub("ForeverKit-1")

local state = PYB.state
local Window = PYB.Window
local Label = PYB.Label

-- BagsNasty's way to put an item on its Always keep list (BagsNastyAPI.Keep), or nil: an older
-- BagsNasty, or none. With it, one list covers both addons.
local function KeepInBagsNasty()
	local api = _G.BagsNastyAPI
	return type(api) == "table" and type(api.Keep) == "function" and api.Keep or nil
end

-- What right-click on a choice does, as the menu says it: with BagsNasty the item joins its
-- Always keep list, otherwise PackYerBags' own never-offer list.
function PYB.ProtectLabel()
	return KeepInBagsNasty() and L["Always keep this item"] or L["Never offer this item"]
end

-- Right-click on a choice: never offer that item again; the next one takes its place. With
-- BagsNasty it goes on BagsNasty's Always keep list (one list for both), else on PackYerBags'
-- own never-offer list.
function PYB.NeverOffer(itemID, name)
	local label = Kit.EscapeText(name or L["item %d"]:format(itemID))
	local keep = KeepInBagsNasty()
	if keep and pcall(keep, itemID, name) and PYB.AlwaysKept(itemID) then
		PYB.Log((L["%s: %s is now on BagsNasty's Always keep list."]):format(PYB.NAME, label))
	else
		PYB.Never()[itemID] = name or L["item %d"]:format(itemID)
		PYB.Log((L["%s: never offering %s again."]):format(PYB.NAME, label))
	end
	PYB.Changed()
	if Window.IsShown() then
		PYB.Refresh()
	end
end

-- Works out the choices again (bags changed, an item was set to never offer). Closes the window
-- only when the loot is gone.
function PYB.Refresh()
	if state.preview then
		return
	end
	local loot = state.loot
	if loot and not loot.makeRoom then
		local early = loot.early
		loot = PYB.LootItem(loot.slot)
		if loot then
			loot.early = early
		end
	end
	if not loot or loot.link ~= state.loot.link then
		PYB.Close()
		return
	end
	local keep = state.choices[state.selected] or state.waitPick
	state.loot = loot
	state.choices = PYB.Choices(loot)
	state.selected = PYB.DefaultPick(loot, state.choices)
	-- Keep the player's pick if it is still on offer, also through a wait for BagsNasty.
	for i, c in ipairs(state.choices) do
		if keep and c.bag == keep.bag and c.slot == keep.slot and c.itemID == keep.itemID then
			state.selected = i
		end
	end
	state.waitPick = PYB.waiting and #state.choices == 0 and keep or nil
	Window.Render()
end

-- BagsNasty has new verdicts (it calls this after each scan, or PackYerBags' wait for it ended):
-- works out the open window's choices again, so it never shows an item BagsNasty now keeps.
function PYB.OnVerdictsChanged()
	if PYB.IsShown() and not state.pending and not state.preview then
		PYB.Refresh()
	end
end

-- The < and > beside the loot: weigh the previous or next item in the loot window instead (wraps
-- around), so the player can pick the loot from PackYerBags itself. dir is -1 or 1.
function PYB.StepLoot(dir)
	local loot = state.loot
	if not loot or not loot.slot or state.pending or state.preview then
		return
	end
	local slots = PYB.LootSlots()
	if #slots < 2 then
		return
	end
	local at = 1
	for i, s in ipairs(slots) do
		if s == loot.slot then
			at = i
		end
	end
	PYB.Offer(slots[(at - 1 + dir) % #slots + 1], loot.early)
end

-- After a swap's loot has left the loot window: tries the next item still on the corpse, so the
-- player does not have to click each one. The game takes it if it fits (it stacks, say);
-- otherwise it reports full bags and the window opens again for that item.
function PYB.LootNext(cleared)
	if not PYB.chain or cleared ~= PYB.chain then
		return
	end
	PYB.chain = nil
	if not PYB.Enabled() or not PYB.lootOpen or state.pending or Window.IsShown() then
		return
	end
	local nextSlot = PYB.LootSlots()[1]
	if nextSlot then
		LootSlot(nextSlot)
	end
end

-- Opens the window for one loot slot. early: opened before the bags are full (the "Open early"
-- setting), so the other button takes the loot without a delete. Returns true when it opened.
function PYB.Offer(slot, early)
	PYB.chain = nil
	local loot = PYB.LootItem(slot)
	if not loot then
		return false
	end
	loot.early = early or nil
	local choices = PYB.Choices(loot)
	state.preview, state.waitPick, state.armed = false, nil, nil
	state.loot, state.choices, state.selected = loot, choices, PYB.DefaultPick(loot, choices)
	Window.Show()
	return true
end

-- What the bags are full for, when it is not loot: the window that is open (PYB.ROOM_WHY's codes).
function PYB.RoomReason()
	local function Shown(name)
		local f = _G[name]
		return type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() == true
	end
	if Shown("MerchantFrame") then
		return "BUY"
	elseif Shown("QuestFrame") then
		return "QUEST"
	elseif Shown("MailFrame") or Shown("OpenMailFrame") then
		return "MAIL"
	elseif Shown("TradeFrame") then
		return "TRADE"
	end
	return "OTHER"
end

-- True when the window sells the pick rather than deleting it: a vendor is open, the "Sell at a
-- vendor" setting is on, the window frees a slot (not loot) and the vendor pays for the item.
function PYB.Sells(pick)
	if not pick or not state.loot or not state.loot.makeRoom or PYB.db.sell == false or state.preview then
		return false
	end
	local merchant = _G.MerchantFrame
	if type(merchant) ~= "table" or type(merchant.IsShown) ~= "function" or not merchant:IsShown() then
		return false
	end
	local facts = Kit.ItemFacts(pick.itemID)
	return facts ~= nil and (facts.sellPrice or 0) > 0
end

-- Bags full outside a loot window (quest reward, mail, purchase, trade, roll): offer the
-- cheapest junk to free a normal bag slot. Nothing is looted afterwards; the player tries again.
-- reason: a PYB.ROOM_WHY code (worked out from the open windows when left out). need: how many
-- free slots are wanted in all; the window stays until there are that many.
function PYB.MakeRoom(reason, need)
	local room = { makeRoom = true, value = 0, family = 0, icon = PYB.ICON, reason = reason or PYB.RoomReason(),
		need = math.max(1, need or 1) }
	state.preview, state.waitPick, state.armed = false, nil, nil
	state.loot, state.choices = room, PYB.Choices(room)
	state.selected = PYB.DefaultPick(room, state.choices)
	Window.Show()
end

-- Shows the window as it would look, using the most valuable item in your bags as the loot.
-- Nothing can be deleted from it.
function PYB.Preview()
	local C = Kit
	local best
	for _, bag in ipairs(C.CarriedBags()) do
		for slotIndex = 1, C.NumSlots(bag) do
			local slot = C.SlotItem(bag, slotIndex)
			local facts = slot and C.ItemFacts(slot.itemID)
			local value = facts and PYB.Value(slot.itemID, slot.count, facts, slot.isBound)
			if value and (not best or value > best.value) then
				best = { bag = bag, bagSlot = slotIndex, itemID = slot.itemID, link = slot.link, name = facts.name,
					icon = slot.icon, count = slot.count or 1, value = value, family = Kit.ItemFamily(slot.itemID),
					quality = slot.quality or facts.quality }
			end
		end
	end
	if not best then
		PYB.Print((L["%s: put something in your bags to preview the window."]):format(PYB.NAME))
		return
	end
	state.preview = true
	state.loot, state.choices = best, PYB.Choices(best)
	state.selected = PYB.DefaultPick(best, state.choices)
	Window.Show()
end

-- The Cancel button: closes the window, and the game's loot window with it when the window was
-- for loot, so one Cancel leaves the corpse.
function PYB.Cancel()
	local loot = state.loot
	local fromLoot = loot ~= nil and not loot.makeRoom and not state.preview
	if fromLoot and loot.early then
		-- Opened early: this button is "Just loot". The bags still have room.
		PYB.Close()
		if loot.slot and type(LootSlot) == "function" then
			LootSlot(loot.slot)
		end
		return
	end
	PYB.Close()
	if fromLoot and PYB.lootOpen and type(CloseLoot) == "function" then
		pcall(CloseLoot)
	end
end

-- Closes the window and forgets the loot it was for.
function PYB.Close()
	state.preview = false
	state.loot, state.armed = nil, nil
	Window.Hide()
end

-- True while the window is open.
function PYB.IsShown()
	return Window.IsShown()
end

-- -------------------------------------------------------------------- delete, then loot

-- Reports why a swap did not happen and shows the window's current state again.
-- The reason goes to the log, and to the window's note line while the window is open.
local function Fail(message)
	state.pending = nil
	PYB.Log(("%s: %s"):format(PYB.NAME, message))
	if PYB.IsShown() and state.loot then
		Window.Render()
		Window.Warn((message:gsub("^%l", string.upper)))
	end
end

-- The Delete & Loot button. Checks once more that the bag slot still holds the same item, that it
-- may still be offered (BagsNasty's verdict now, always keep, never offer, quest flags,
-- settings) and that the loot is still there. Deletes that exact item (by its unique id, so a
-- bag that shifted can never cost a different item), then loots once the game confirms it.
function PYB.Confirm()
	local loot, pick = state.loot, state.choices[state.selected]
	if state.pending or state.preview or not loot or not pick then
		return
	end
	if not loot.makeRoom then
		local now = PYB.LootItem(loot.slot)
		if not now or now.link ~= loot.link then
			PYB.Close()
			Fail(L["the loot is gone, nothing was deleted."])
			return
		end
	end
	local slot = Kit.SlotItem(pick.bag, pick.slot)
	local guid = PYB.ItemGUID(pick.bag, pick.slot)
	if not slot or slot.itemID ~= pick.itemID or (slot.count or 1) ~= pick.count or not guid then
		Fail(L["your bags changed, have another look."])
		PYB.Refresh()
		return
	end
	local facts = Kit.ItemFacts(slot.itemID)
	local still, why = PYB.Eligible(slot, facts, PYB.Verdict(slot.itemID), nil, pick.bag, pick.slot)
	if not still then
		PYB.Refresh()
		Fail((L["%s was not deleted: %s. Have another look."]):format(Label(pick), PYB.WHY[why] or L["not on offer now"]))
		return
	end
	-- "Ask twice": the first click only arms the button.
	if PYB.MustConfirm(pick) and state.armed ~= state.selected then
		state.armed = state.selected
		Window.Render()
		local armed = state.selected
		C_Timer.After(PYB.ARMED, function()
			if state.armed == armed then
				state.armed = nil
				if PYB.IsShown() and state.loot then -- the window may have closed meanwhile
					Window.Render()
				end
			end
		end)
		return
	end
	state.armed = nil
	if PYB.Sells(pick) then
		local CC = C_Container
		local use = type(CC) == "table" and CC.UseContainerItem or _G.UseContainerItem
		if type(use) ~= "function" then
			Fail(L["this game client does not let addons sell items."])
			return
		end
		state.pending = { guid = guid, pick = pick, loot = loot, started = GetTime(), sold = true }
		-- restricted-ok: only ever runs from the button, the player's own click, at an open vendor.
		local okSell, errSell = pcall(use, pick.bag, pick.slot)
		if not okSell then
			Fail(L["the game refused the sale (%s). Nothing was sold."]:format(tostring(errSell)))
			return
		end
		Window.Busy()
		C_Timer.After(PYB.WAIT, function()
			if state.pending and state.pending.guid == guid then
				Fail((L["the vendor did not take %s. Nothing was sold."]):format(Label(pick)))
				if Window.IsShown() then
					PYB.Refresh()
				end
			end
		end)
		return
	end
	local C = C_Item
	-- restricted-ok: only checks that the function exists.
	if type(C) ~= "table" or type(C.DeleteItem) ~= "function" then
		Fail(L["this game client does not let addons delete items."])
		return
	end
	state.pending = { guid = guid, pick = pick, loot = loot, started = GetTime() }
	-- If the game blocks the delete (in combat, say), ADDON_ACTION_BLOCKED or the timeout reports it.
	-- restricted-ok: only ever runs from the Delete & Loot button, the player's own click.
	local ok, err = pcall(C.DeleteItem, guid)
	if not ok then
		Fail(L["the game refused the delete (%s). Nothing was deleted."]:format(tostring(err)))
		return
	end
	Window.Busy()
	C_Timer.After(PYB.WAIT, function()
		if state.pending and state.pending.guid == guid then
			Fail((L["the game did not delete %s. Nothing was deleted."]):format(Label(pick)))
			if Window.IsShown() then
				PYB.Refresh()
			end
		end
	end)
end

-- Bags changed. If a delete is waiting and the item is gone, loot.
function PYB.OnBagsChanged()
	local p = state.pending
	if not p then
		if PYB.IsShown() then
			PYB.Refresh()
		end
		return
	end
	local inBags = PYB.GUIDInBags(p.guid)
	if inBags == nil then
		local slot = Kit.SlotItem(p.pick.bag, p.pick.slot)
		inBags = slot ~= nil and slot.itemID == p.pick.itemID
	end
	if inBags then
		return
	end
	state.pending = nil
	if p.loot.makeRoom then
		PYB.Log(((p.sold and L["%s: sold %s (%s). One slot free: try again."])
			or L["%s: deleted %s (%s). One slot free: try again."]):format(PYB.NAME, Label(p.pick),
			Kit.MoneyText(p.pick.value)))
		-- A reward that needs more than one slot: stay until there are enough.
		if PYB.FreeSlots() < (p.loot.need or 1) and state.loot == p.loot then
			PYB.Refresh()
			return
		end
		PYB.Close()
		return
	end
	local stillThere = PYB.LootItem(p.loot.slot)
	if stillThere and stillThere.link == p.loot.link then
		PYB.chain = p.loot.slot -- once it is in the bags, the next item on the corpse is tried
		LootSlot(p.loot.slot)
		PYB.Log((L["%s: deleted %s (%s), looting %s (%s)."]):format(PYB.NAME, Label(p.pick),
			Kit.MoneyText(p.pick.value), Label(p.loot), Kit.MoneyText(p.loot.value)))
	else
		PYB.Log((L["%s: deleted %s, but the loot window closed before %s could be looted."]):format(
			PYB.NAME, Label(p.pick), Label(p.loot)))
	end
	PYB.Close()
end

-- -------------------------------------------------------------------- events

-- At login: remembers which loot slot was clicked, and offers the window when the game says
-- the bags are full.
function PYB.Setup()
	pcall(PYB.SetupLootWindow)
	if type(hooksecurefunc) == "function" and type(LootSlot) == "function" then
		hooksecurefunc("LootSlot", function(slot)
			PYB.lastLootSlot = slot
		end)
	end
	PYB.On("LOOT_OPENED", function()
		PYB.lootOpen, PYB.lastLootSlot = true, nil
	end)
	PYB.On("LOOT_SLOT_CLEARED", function(_, slot)
		PYB.LootNext(slot)
	end)
	PYB.On("LOOT_CLOSED", function()
		PYB.lootOpen, PYB.lastLootSlot, PYB.chain = false, nil, nil
		if not state.pending then
			PYB.Close()
		end
	end)
	PYB.On("UI_ERROR_MESSAGE", function(_, kind, message)
		if not PYB.Enabled() or state.pending then
			return
		end
		-- "<Quest> failed: Inventory is full." when accepting a quest that hands out an item.
		local questFull = type(GetGameMessageInfo) == "function"
			and select(2, pcall(GetGameMessageInfo, kind)) == "ERR_QUEST_FAILED_BAG_FULL_S"
		if message ~= ERR_INV_FULL and not questFull then
			return
		end
		if not PYB.lootOpen or questFull then
			if PYB.db.makeRoom ~= false and not PYB.IsShown() then
				PYB.MakeRoom(questFull and "ACCEPT" or nil)
			end
			return
		end
		local slot = PYB.StuckSlot()
		if slot and not (PYB.IsShown() and state.loot and state.loot.slot == slot) then
			PYB.Offer(slot)
		end
	end)
	PYB.On("BAG_UPDATE_DELAYED", function()
		PYB.OnBagsChanged()
	end)
	-- A vendor opening or closing turns Delete into Sell and back.
	for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do
		PYB.On(event, function()
			if PYB.IsShown() and not state.pending then
				Window.Render()
			end
		end)
	end
	if PYB.SetupWatch then
		PYB.SetupWatch()
	end
	for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE" }) do
		PYB.On(event, function()
			pcall(PYB.ScanProfession)
		end)
	end
	PYB.On("ADDON_ACTION_BLOCKED", function(_, addon, what)
		if addon == ADDON and state.pending then
			Fail((L["the game blocked the delete (%s). Nothing was deleted."]):format(tostring(what)))
		end
	end)
	PYB.On("ADDON_ACTION_FORBIDDEN", function(_, addon, what)
		if addon == ADDON and state.pending then
			Fail((L["the game blocked the delete (%s). Nothing was deleted."]):format(tostring(what)))
		end
	end)
end
