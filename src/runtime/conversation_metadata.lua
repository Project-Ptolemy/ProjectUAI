-- Small conversation-owned preferences. The enclosing history owns persistence.
return function(env)
	local M = {}
	local function count(value)
		return type(value) == "number" and value == value and math.max(0, math.min(999, math.floor(value))) or 0
	end
	function M.restore(value)
		value = type(value) == "table" and value.version == 1 and value or {}
		return { version = 1, pinned = value.pinned == true, unread = count(value.unread), failures = count(value.failures) }
	end
	function M.snapshot(value) return M.restore(value) end
	function M.read(value)
		local changed = value.unread > 0 or value.failures > 0
		value.unread, value.failures = 0, 0
		return changed
	end
	function M.observe(value, event, visible)
		if visible then return M.read(value) end
		if event.kind == "assistant:text" and type(event.text) == "string" and event.text ~= "" then value.unread = count(value.unread + 1); return true end
		if event.kind == "error" then value.failures = count(value.failures + 1); return true end
		return false
	end
	-- What has happened since the conversation was last open.
	-- `brief` names only the most pressing count, for a row with no width to spare.
	function M.waiting(value, brief)
		if brief and value.failures > 0 then return tostring(value.failures) .. " failed" end
		local parts = {}
		if value.unread > 0 then parts[#parts + 1] = tostring(value.unread) .. " new" end
		if value.failures > 0 then parts[#parts + 1] = tostring(value.failures) .. " failed" end
		return table.concat(parts, " / ")
	end
	function M.label(value)
		local waiting = M.waiting(value)
		if not value.pinned then return waiting end
		return waiting == "" and "Pinned" or "Pinned / " .. waiting
	end
	return M
end
