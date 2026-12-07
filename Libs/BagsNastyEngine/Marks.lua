-- Marks: the player's "always keep" marks, kept account-wide. Adds to ns.Assess, so callers
-- use Assess.Marks, Assess.ToggleMark and so on.

local _, ns = ...

local Assess = ns.Assess

-- -------------------------------------------------------------------- "always keep" marks

-- Items the player marked to always keep, account-wide:
-- db.keep[itemID] = { was = "DISCARD", why = "QUEST_COMPLETED", name = "...", at = time }
-- "was" is what BagsNasty said before the mark, so a report shows where it was wrong.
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

-- The verdict with the player's mark on top: Keep, saying what BagsNasty would have said.
-- The engine's own result is left untouched (it is cached).
function Assess.ApplyMark(result, itemID)
	if not result or result.marked or not Assess.Marked(itemID) then
		return result
	end
	local out = {}
	for k, v in pairs(result) do
		out[k] = v
	end
	out.marked = { action = result.action, decidedBy = result.decidedBy or (result.reasons and result.reasons[1]) }
	out.action = "KEEP"
	out.decidedBy = "USER_PROTECTED"
	out.auction = nil
	out.confidence = "High"
	return out
end

-- Marks or unmarks an item. `result` is what BagsNasty says now (recorded as "was").
-- Returns true when the item is now marked.
function Assess.ToggleMark(itemID, result, name)
	local marks = Assess.Marks()
	if marks[itemID] then
		marks[itemID] = nil
		return false
	end
	local was = result and (result.marked or result)
	marks[itemID] = {
		was = was and was.action or nil,
		why = was and (was.decidedBy or (was.reasons and was.reasons[1])) or nil,
		name = name,
		at = type(time) == "function" and time() or nil,
	}
	return true
end
