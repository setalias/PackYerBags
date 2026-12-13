-- Marks: the player's "always keep" and "always sell" marks, kept account-wide. Adds to ns.Assess, so callers
-- use Assess.Marks, Assess.ToggleMark and so on.

local _, ns = ...

local Assess = ns.Assess

-- -------------------------------------------------------------------- "always keep" marks

-- Items the player marked to always keep, account-wide:
-- db.keep[itemID] = { was = "DISCARD", why = "QUEST_COMPLETED", name = "...", at = time }
-- "was" is what BagsNasty said before the mark.
function Assess.Marks()
	local db = ns.db
	if not db then
		return {}
	end
	if type(db.keep) ~= "table" then
		db.keep = {}
	end
	return db.keep
end

-- True when the player marked the item to always keep.
function Assess.Marked(itemID)
	return itemID ~= nil and Assess.Marks()[itemID] ~= nil
end

-- Items the player marked to always sell, account-wide, the same shape as db.keep:
-- db.sell[itemID] = { was = "KEEP", why = "...", name = "...", at = time }
function Assess.SellMarks()
	local db = ns.db
	if not db then
		return {}
	end
	if type(db.sell) ~= "table" then
		db.sell = {}
	end
	return db.sell
end

-- True when the player marked the item to always sell.
function Assess.SellMarked(itemID)
	return itemID ~= nil and Assess.SellMarks()[itemID] ~= nil
end

-- The verdict with the player's mark on top: Keep (always keep) or Sell (always sell), saying
-- what BagsNasty would have said. Always keep wins if an item is somehow on both lists.
-- The engine's own result is left untouched (it is cached).
function Assess.ApplyMark(result, itemID)
	if not result or result.marked or result.sellMarked then
		return result
	end
	local keep = Assess.Marked(itemID)
	if not keep and not Assess.SellMarked(itemID) then
		return result
	end
	local out = {}
	for k, v in pairs(result) do
		out[k] = v
	end
	local was = { action = result.action, decidedBy = result.decidedBy or (result.reasons and result.reasons[1]) }
	if keep then
		out.marked = was
		out.action = "KEEP"
		out.decidedBy = "USER_PROTECTED"
	else
		out.sellMarked = was
		out.action = "VENDOR"
		out.decidedBy = "USER_SELL"
	end
	out.auction = nil
	out.confidence = "High"
	return out
end

-- Puts an item on a list (marks) with what BagsNasty says now, or takes it off. Returns true
-- when the item is now on the list.
local function Toggle(marks, other, itemID, result, name)
	if marks[itemID] then
		marks[itemID] = nil
		return false
	end
	other[itemID] = nil -- one list at a time: keep and sell can't both hold
	local was = result and (result.marked or result.sellMarked or result)
	marks[itemID] = {
		was = was and was.action or nil,
		why = was and (was.decidedBy or (was.reasons and was.reasons[1])) or nil,
		name = name,
		at = type(time) == "function" and time() or nil,
	}
	return true
end

-- Marks or unmarks an item to always keep. `result` is what BagsNasty says now (recorded as
-- "was"). Takes it off Always sell. Returns true when the item is now marked.
function Assess.ToggleMark(itemID, result, name)
	return Toggle(Assess.Marks(), Assess.SellMarks(), itemID, result, name)
end

-- Marks or unmarks an item to always sell, as ToggleMark. Takes it off Always keep.
function Assess.ToggleSellMark(itemID, result, name)
	return Toggle(Assess.SellMarks(), Assess.Marks(), itemID, result, name)
end
