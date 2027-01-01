-- Undo and redo for saved settings. It records what players and callbacks change;
-- silent changes, such as a script showing its own state, are not steps.
return function(env)
	local C = env.require("core")
	local M = {}
	local LIMIT = 50
	local function tracked(control) return control.Id and control._normalize and control.Persist ~= false end
	function M.new(window)
		local history = { known = {}, before = {}, past = {}, future = {}, applying = false }
		window._history = history
		function history.add(control) if tracked(control) then history.known[control.Id] = C.copy(control._value) end end
		function history.changed(control)
			if not tracked(control) then return end
			local id = control.Id
			history.before[id], history.known[id] = history.known[id], C.copy(control._value)
		end
		function history.emitted(control)
			if not tracked(control) or history.applying then return end
			local id = control.Id
			local old, now = history.before[id], history.known[id]
			if C.equal(old, now) then return end
			history.before[id] = now
			history.future = {}
			local step, at = history.past[#history.past], os.clock()
			-- One drag, or one action that moves several controls, is one step.
			if not (step and (history.frame == step or step.id == id and at - step.at < 0.6)) then
				step = { id = id, old = {}, new = {} }
				history.past[#history.past + 1] = step
				if #history.past > LIMIT then table.remove(history.past, 1) end
				history.frame = step
				task.defer(function() if history.frame == step then history.frame = nil end end)
			end
			-- A nil value is kept apart from an Id that is not part of the step.
			if step.old[id] == nil then step.old[id] = { old } end
			step.new[id], step.at = { now }, at
		end
		return history
	end
	local function move(window, from, to, side)
		assert(window.Alive, "Window is destroyed")
		local history = assert(window._history, "Undo needs History = true in CreateWindow")
		while #history[from] > 0 do
			local step = table.remove(history[from])
			local values, clear, ids = {}, {}, {}
			for id, box in pairs(step[side]) do
				local control = window.Controls[id]
				-- Skips a control that is gone or an option that no longer exists.
				if control and control.Alive and pcall(control._normalize, C.copy(box[1])) and not C.equal(control._value, box[1]) then
					if box[1] == nil then clear[#clear + 1] = id else values[id] = box[1] end
					ids[#ids + 1] = id
				end
			end
			if #ids > 0 then
				table.sort(ids)
				step.id, history.frame = nil, nil
				table.insert(history[to], step)
				history.applying = true
				local ok, done, why = pcall(window.SetValues, window, values, { Silent = false, Clear = clear })
				history.applying = false
				if not ok then error(done, 0) end
				if not done then return false, why end
				return true, ids
			end
		end
		return false, side == "old" and "Nothing to undo" or "Nothing to redo"
	end
	function M.undo(window) return move(window, "past", "future", "old") end
	function M.redo(window) return move(window, "future", "past", "new") end
	-- The keyboard shortcut also shows what it changed.
	function M.key(window, redo)
		local done, ids = (redo and M.redo or M.undo)(window)
		if not done or not window.Alive then return end
		for _, id in ipairs(ids) do
			local control = window.Controls[id]
			if control and control.Visible and control._section.Visible then window:_RevealControl(control, true); return end
		end
	end
	return M
end
