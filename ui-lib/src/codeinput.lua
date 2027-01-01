-- An editor for code. It reuses the multiline input's draft, commit and validation
-- lifecycle and adds line numbers, colors, two-way scrolling and a syntax check.
-- Only the lines in view have labels, so a long script costs what its window shows.
return function(env)
	local C = env.require("core")
	local M = {}
	local KEYWORDS = {}
	for word in ("and break do else elseif end false for function if in local nil not or repeat return then true until while continue"):gmatch("%a+") do KEYWORDS[word] = true end
	local COLORS = { keyword = "Accent", string = "Success", number = "Warning", comment = "Muted" }
	-- One line from a starting state: nil, or the kind and closing bracket of a long
	-- string or comment that is still open. Returns its pieces and the state after it.
	local function scan(line, state)
		local pieces, at = {}, 1
		local function add(kind, last)
			if last >= at then pieces[#pieces + 1] = { kind, line:sub(at, last) }; at = last + 1 end
		end
		local function long(kind, close, from)
			local _, last = line:find(close, from, true)
			add(kind, last or #line)
			return not last and { kind, close } or nil
		end
		if state then
			state = long(state[1], state[2], 1)
			if state then return pieces, state end
		end
		while at <= #line do
			local char = line:sub(at, at)
			local _, last = line:find("^[%a_][%w_]*", at)
			if last then add(KEYWORDS[line:sub(at, last)] and "keyword" or "plain", last)
			elseif line:find("^%-%-", at) then
				local _, open, level = line:find("^%-%-%[(=*)%[", at)
				if not open then add("comment", #line) else
					state = long("comment", "]" .. level .. "]", open + 1)
					if state then return pieces, state end
				end
			elseif line:find("^%[=*%[", at) then
				local _, open, level = line:find("^%[(=*)%[", at)
				state = long("string", "]" .. level .. "]", open + 1)
				if state then return pieces, state end
			elseif char == '"' or char == "'" or char == "`" then
				local finish = at + 1
				while finish <= #line and line:sub(finish, finish) ~= char do finish = finish + (line:sub(finish, finish) == "\\" and 2 or 1) end
				add("string", math.min(finish, #line))
			elseif line:find("^%.?%d", at) then
				_, last = line:find("^0[xXbB][%x_]+", at)
				if not last then
					_, last = line:find("^[%d_]*%.?[%d_]*", at)
					local _, exponent = line:find("^[eE][%+%-]?%d+", last + 1)
					last = exponent or last
				end
				add("number", last)
			else
				_, last = line:find("^[^%w_%-%[\"'`%.]+", at)
				add("plain", last or at)
			end
		end
		return pieces, nil
	end
	local escapes = { ["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;", ['"'] = "&quot;", ["'"] = "&apos;" }
	local function paint(pieces, theme)
		local result = {}
		for index, piece in ipairs(pieces) do
			local text, color = piece[2]:gsub("[<>&\"']", escapes), COLORS[piece[1]]
			if color then
				local value = theme[color]
				text = string.format('<font color="#%02x%02x%02x">%s</font>', math.floor(value.R * 255 + 0.5), math.floor(value.G * 255 + 0.5), math.floor(value.B * 255 + 0.5), text)
			end
			result[index] = text
		end
		return table.concat(result)
	end
	local function characters(text) return select(2, text:gsub("[^\128-\191]", "")) end
	function M.CodeInput(section, options)
		local language, check = options.Language or "Luau", options.Check ~= false
		assert(language == "Luau" or language == "Text", "CodeInput Language must be Luau or Text")
		assert(options.Check == nil or type(options.Check) == "boolean", "CodeInput Check must be a boolean")
		local prepared = C.copy(options)
		prepared.MultiLine, prepared.Numeric, prepared.MaxLength = true, false, options.MaxLength or 65536
		if prepared.Default ~= nil then
			assert(type(prepared.Default) == "string", "CodeInput value must be a string")
			prepared.Default = prepared.Default:gsub("\r\n?", "\n")
		end
		local self = env.require("controls").Input(section, prepared, "stack")
		self.Kind, self._noteBelow = "CodeInput", false
		local window, field = self._window, self._inputs[1]
		local normalize = self._normalize
		self._normalize = function(value)
			if type(value) == "string" then value = value:gsub("\r\n?", "\n") end
			return normalize(value)
		end
		local well = C.node(self, "Frame", self._slot, { Name = "Editor", ClipsDescendants = true }, { BackgroundColor3 = "Input" })
		C.corner(well)
		-- The focus and error outline belongs to the whole editor, not to the long page in it.
		field:FindFirstChildOfClass("UIStroke").Parent = well
		local gutter = C.node(self, "Frame", well, { Name = "LineNumbers", BackgroundTransparency = 1, ClipsDescendants = true })
		local scroll = C.scroll(self, well, "CodeViewport")
		scroll.AutomaticCanvasSize, scroll.ScrollingDirection = Enum.AutomaticSize.None, Enum.ScrollingDirection.XY
		field.Parent, field.BackgroundTransparency = scroll, 1
		field.Font, field.TextWrapped, field.RichText = Enum.Font.Code, false, false

		local lines, pieces, cache, rows = { "" }, {}, {}, {}
		local text, checked, mark, longest, editing = nil, nil, nil, 0, false
		local lineHeight, charWidth, numbers = 14, 8, 30
		local PADX, PADY = 8, 7
		local function measure()
			local size = math.floor(14 * window.TextScale + 0.5)
			-- Fifty lines at once, so rounding cannot drift the labels off the text.
			local ok, bounds = pcall(function()
				return env.services.TextService:GetTextSize(("x\n"):rep(49) .. "x", size, Enum.Font.Code, Vector2.new(100000, 100000))
			end)
			lineHeight = ok and bounds.Y > 0 and bounds.Y / 50 or size
			charWidth = C.width(("x"):rep(50), size, Enum.Font.Code) / 50
		end
		local function read()
			if field.Text == text then return end
			text = field.Text
			lines, pieces, longest = {}, {}, 0
			local state, fresh = nil, {}
			for line in (text .. "\n"):gmatch("(.-)\n") do
				local index = #lines + 1
				lines[index] = line
				-- A tab is drawn wider than a letter.
				longest = math.max(longest, characters(line) + select(2, line:gsub("\t", "")) * 7)
				if language == "Luau" and #line <= 1000 then
					-- A line reads the same while its text and the state before it do.
					local key = (state and state[1] .. state[2] or "") .. "\n" .. line
					local entry = fresh[key] or cache[key]
					if not entry then
						local found, after = scan(line, state)
						entry = { found, after }
					end
					fresh[key], pieces[index], state = entry, entry[1], entry[2]
				end
			end
			cache = fresh
		end
		local function draw()
			if not self.Alive then return end
			local top, height = scroll.CanvasPosition.Y, scroll.Size.Y.Offset
			local first = math.max(1, math.floor((top - PADY) / lineHeight) + 1)
			local last = math.min(#lines, math.ceil((top + height - PADY) / lineHeight))
			local theme = window.Theme
			for index = first, last do
				local slot = index - first + 1
				local row = rows[slot]
				if not row then
					row = {}
					row.ink = function(now) return self.Disabled and now.Disabled or now.Text end
					row.tone = function(now) return mark and mark.line == row.line and now.Danger or now.Muted end
					row.number = C.text(self, gutter, "", "Small", row.tone, { Name = "Number_" .. slot, TextWrapped = false, Font = Enum.Font.Code, TextXAlignment = Enum.TextXAlignment.Right })
					row.label = C.text(self, scroll, "", "Body", row.ink, { Name = "Line_" .. slot, TextWrapped = false, Font = Enum.Font.Code, ZIndex = 2 })
					rows[slot] = row
				end
				local y = PADY + (index - 1) * lineHeight
				row.line, row.number.Text = index, tostring(index)
				row.number.TextColor3 = row.tone(theme)
				row.number.Position, row.number.Size = UDim2.fromOffset(0, math.floor(y - top + 0.5)), UDim2.new(1, -6, 0, math.ceil(lineHeight))
				row.label.RichText = pieces[index] ~= nil and not self.Disabled
				row.label.Text = row.label.RichText and paint(pieces[index], theme) or lines[index]
				row.label.TextColor3, row.label.TextSize = row.ink(theme), field.TextSize
				row.label.Position = UDim2.fromOffset(PADX, math.floor(y + 0.5))
				row.label.Size = UDim2.fromOffset(math.ceil((longest + 1) * charWidth), math.ceil(lineHeight))
				row.number.Visible, row.label.Visible = true, true
			end
			for slot = math.max(0, last - first + 1) + 1, #rows do rows[slot].number.Visible, rows[slot].label.Visible = false, false end
			-- The colored lines cover the field's own text. It shows only while editing,
			-- because Roblox draws the caret in the text's color and transparency.
			field.TextTransparency = (editing or text == "") and 0 or 1
		end
		local function arrange()
			read()
			local width, height = well.Size.X.Offset, well.Size.Y.Offset
			numbers = math.ceil(math.max(2, #tostring(#lines)) * charWidth * 0.8) + 14
			gutter.Size = UDim2.fromOffset(numbers, height)
			scroll.Position, scroll.Size = UDim2.fromOffset(numbers, 0), UDim2.fromOffset(math.max(1, width - numbers), height)
			local across = math.ceil(longest * charWidth) + PADX * 2 + 4
			local down = math.ceil(#lines * lineHeight) + PADY * 2
			scroll.CanvasSize = UDim2.fromOffset(across > width - numbers and across or 0, down)
			field.Position, field.Size = UDim2.fromOffset(0, 0), UDim2.fromOffset(math.max(across, width - numbers), math.max(down, height))
			draw()
		end
		local function reveal(line, column)
			local x, y = scroll.CanvasPosition.X, scroll.CanvasPosition.Y
			local width, height = scroll.Size.X.Offset, scroll.Size.Y.Offset
			local top = PADY + (line - 1) * lineHeight
			if top < y + PADY then y = top - PADY elseif top + lineHeight > y + height - PADY then y = top + lineHeight + PADY - height end
			if column then
				local left = PADX + column * charWidth
				if left < x + PADX then x = left - PADX * 4 elseif left > x + width - PADX * 2 then x = left + PADX * 4 - width end
			end
			scroll.CanvasPosition = Vector2.new(math.max(0, x), math.max(0, y))
		end
		local layout, slotHeight, render, show = self._afterLayout, self._slotHeight, self._render, self._showValidation
		self._slotHeight = function(width)
			slotHeight(width)
			measure()
			return math.ceil(C.number(options.Lines, 8, 3, 24) * lineHeight) + PADY * 2 + self._errorHeight
		end
		self._afterLayout = function(width, height)
			layout(width, height)
			well.Size = UDim2.fromOffset(width, height - self._errorHeight)
			arrange()
		end
		-- A marked line is a warning beside the code. It never blocks the value.
		function self:_showValidation(message) show(self, message or mark and mark.message) end
		local function compile()
			if checked == text then return end
			checked, mark = text, nil
			local build = env.globals.loadstring or loadstring
			if not check or language ~= "Luau" or type(build) ~= "function" or not text:find("%S") then return end
			-- Compiling runs nothing. A host that refuses to compile simply has no check.
			local ok, made, why = pcall(build, text, "=code")
			if not ok or made ~= nil or type(why) ~= "string" then return end
			local line, message = why:match("^.-:(%d+):%s*(.*)$")
			if not line then line, message = why:match("^(%d+):%s*(.*)$") end
			line = tonumber(line)
			if line then mark = { line = C.clamp(line, 1, #lines), message = C.truncate("Line " .. line .. ": " .. message, 512) } end
		end
		self._render = function(preserve)
			render(preserve)
			read()
			if not preserve then compile() end
			if mark then show(self, mark.message) else draw() end
		end
		self._scope:Connect(field:GetPropertyChangedSignal("Text"), function()
			if field.Text == text then return end
			local marked = mark and field.Text ~= checked
			if marked then mark = nil end
			arrange()
			if marked then self:_showValidation(nil) end
		end)
		self._scope:Connect(scroll:GetPropertyChangedSignal("CanvasPosition"), draw)
		self._scope:Connect(field.Focused, function() editing = true; draw() end)
		self._scope:Connect(field.FocusLost, function() editing = false; if self.Alive then draw() end end)
		self._scope:Connect(field:GetPropertyChangedSignal("CursorPosition"), function()
			if not editing or field.CursorPosition < 1 then return end
			local before = field.Text:sub(1, field.CursorPosition - 1)
			local _, breaks = before:gsub("\n", "")
			reveal(breaks + 1, characters(before:match("[^\n]*$")))
		end)
		C.reflow(self, function() if self.Alive then draw() end end)
		function self:GetLineCount() return #lines end
		function self:GoToLine(line)
			assert(self.Alive, "Control is destroyed")
			assert(C.finite(line), "GoToLine expects a line number")
			reveal(C.clamp(math.floor(line), 1, #lines), 0)
			return self
		end
		-- For errors found later, such as while running the code.
		function self:MarkLine(line, message)
			assert(self.Alive, "Control is destroyed")
			assert(line == nil or C.finite(line), "MarkLine expects a line number or nil")
			assert(message == nil or type(message) == "string", "MarkLine message must be text")
			line = line and C.clamp(math.floor(line), 1, #lines)
			checked, mark = text, line and { line = line, message = C.truncate("Line " .. line .. (message and ": " .. message or " needs attention"), 512) } or nil
			self:_showValidation(nil)
			if line then reveal(line, 0) end
			return self
		end
		function self:GetMarkedLine() return mark and mark.line, mark and mark.message end
		function self:Copy()
			assert(self.Alive, "Control is destroyed")
			return env.require("textview").copy(field.Text)
		end
		self._render()
		return self
	end
	return M
end
