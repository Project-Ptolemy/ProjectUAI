-- New lines that do not depend on the Return key.
--
-- On phones and tablets Roblox often takes Return as "done": the keyboard closes
-- and the text stays on one line, even in a multiline box. This keeps the caret,
-- so a new line can be added where the person was typing, and brings the keyboard
-- back. A physical keyboard types new lines itself in a multiline box.
return function(env)
	local clock = env.require("runtime/clock")
	local M = {}
	-- The keyboard has to finish closing before the field can take focus again.
	local REOPEN = 0.1
	-- Losing focus again this soon after reopening is the host, not a second Return.
	local BOUNCE = 0.15
	-- How long an on-screen Return explains the loss of focus after it.
	local RETURN = 0.3

	local function held(left, right)
		local ok, down = pcall(function() return env.uis:IsKeyDown(Enum.KeyCode[left]) or env.uis:IsKeyDown(Enum.KeyCode[right]) end)
		return ok and down == true
	end
	function M.shift() return held("LeftShift", "RightShift") end

	-- options.editable(): false keeps the text as it is.
	-- options.limit: the most bytes the field may hold.
	-- options.indent: a new line starts below the text of the line before it.
	-- options.onSend(): Ctrl+Enter, for a multiline field that sends.
	function M.attach(box, options)
		options = options or {}
		local handle = { alive = true }
		-- Where the caret and the other end of the selection were last. Roblox reports
		-- -1 for both as soon as the field loses focus.
		local caret, anchor, movedAt = -1, -1, -math.huge
		local text, focused = box.Text, false
		local returnedAt, reopenedAt = -math.huge, -math.huge
		local connections = {}
		local keys
		local function own(connection) connections[#connections + 1] = connection end
		local function now() return clock.ms() / 1000 end
		local function editable() return handle.alive and box.Parent ~= nil and (not options.editable or options.editable() ~= false) end

		own(box:GetPropertyChangedSignal("CursorPosition"):Connect(function()
			if box.CursorPosition > 0 then caret, movedAt = box.CursorPosition, now() end
		end))
		own(box:GetPropertyChangedSignal("SelectionStart"):Connect(function()
			if box.SelectionStart > 0 or box.CursorPosition > 0 then anchor = box.SelectionStart end
		end))
		own(box:GetPropertyChangedSignal("Text"):Connect(function()
			local current = box.Text
			if current == text then return end
			-- Some phone keyboards change the text without reporting the caret, which is
			-- reported together with the text otherwise. Text set by the client while
			-- nobody types starts over at the end.
			if not focused then caret, anchor = -1, -1
			elseif caret > 0 and now() - movedAt > 0.03 then caret, anchor = math.max(1, math.min(#current + 1, caret + #current - #text)), -1 end
			text = current
		end))

		local function place(position)
			caret, anchor = position, -1
			pcall(function() box.CursorPosition, box.SelectionStart = position, -1 end)
		end
		local function focus(position)
			reopenedAt = now()
			pcall(function() box:CaptureFocus() end)
			place(position)
			-- A phone puts the caret at the end once its keyboard is open.
			local expected = box.Text
			clock.delay(0.05, function()
				if handle.alive and box.Text == expected and box.CursorPosition ~= position then place(position) end
			end)
		end

		-- Adds a new line at the caret, replacing a selection, or at the end when the
		-- field was never focused. The field keeps or takes focus.
		function handle.add(at, from, later)
			if not editable() then return false end
			local source = box.Text
			local last = #source + 1
			at = at or caret
			at = at > 0 and math.min(at, last) or last
			from = from or anchor
			from = from > 0 and math.min(from, last) or at
			local first, after = math.min(at, from), math.max(at, from)
			local added = "\n"
			if options.indent then
				local start = first
				while start > 1 and source:byte(start - 1) ~= 10 do start = start - 1 end
				added = added .. (source:sub(start, first - 1):match("^[ \t]*") or "")
			end
			if options.limit and #source - (after - first) + #added > options.limit then return false end
			-- Known before the change signal, which can arrive now or later.
			text = source:sub(1, first - 1) .. added .. source:sub(after)
			box.Text = text
			local position = first + #added
			caret, anchor = position, -1
			if not later then focus(position); return true end
			local expected = box.Text
			clock.delay(REOPEN, function()
				if not editable() or focused or box.Text ~= expected then return end
				-- Another field may have been chosen in the meantime.
				local ok, other = pcall(function() return env.uis:GetFocusedTextBox() end)
				if not ok or other == nil then focus(position) end
			end)
			return true
		end
		function handle.caret() return caret, anchor end

		-- Ctrl+Enter. The host may add its own new line for the same key press, which
		-- is taken back before the text is sent.
		local function watchKeys()
			if keys or not options.onSend or not box.MultiLine then return end
			keys = env.uis.InputBegan:Connect(function(input)
				if input.KeyCode ~= Enum.KeyCode.Return and input.KeyCode ~= Enum.KeyCode.KeypadEnter then return end
				if not focused or not held("LeftControl", "RightControl") then return end
				local before, at = text, caret
				clock.delay(0.03, function()
					if not handle.alive then return end
					local after = box.Text
					if at > 0 and #after == #before + 1 and after == before:sub(1, at - 1) .. "\n" .. before:sub(at) then box.Text = before end
					options.onSend()
				end)
			end)
		end
		own(box.Focused:Connect(function() focused = true; watchKeys() end))
		pcall(function()
			own(box.ReturnPressedFromOnScreenKeyboard:Connect(function() returnedAt = now() end))
		end)
		own(box.FocusLost:Connect(function(enterPressed)
			focused = false
			if keys then keys:Disconnect(); keys = nil end
			local returned = enterPressed == true or now() - returnedAt < RETURN
			returnedAt = -math.huge
			if not returned or not box.MultiLine or now() - reopenedAt < BOUNCE then return end
			-- With a controller or a real keyboard, Return is how the field is left.
			local touch = false
			pcall(function() touch = env.uis.TouchEnabled == true and not env.guisvc:IsTenFootInterface() end)
			if touch then handle.add(nil, nil, true) end
		end))
		local function destroy()
			if not handle.alive then return end
			handle.alive = false
			if keys then keys:Disconnect(); keys = nil end
			for _, connection in ipairs(connections) do pcall(function() connection:Disconnect() end) end
		end
		handle.destroy = destroy
		box.Destroying:Connect(destroy)
		return handle
	end
	return M
end
