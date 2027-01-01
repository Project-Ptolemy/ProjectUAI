-- Jump to any control in the window by name, whichever tab it is on.
return function(env)
	local C = env.require("core")
	local Overlays = env.require("overlays")
	local M = {}
	local LIMIT = 30
	local function collect(window)
		local entries = {}
		for _, command in ipairs(window._commands or {}) do
			if not command.Disabled then entries[#entries + 1] = { text = command.Text, path = command.Group, command = command, extra = command.Description } end
		end
		for _, tab in ipairs(window:_NavTabs()) do
			entries[#entries + 1] = { text = tab.Title, path = "Tab", tab = tab, extra = "" }
			for _, section in ipairs(tab.Sections) do
				if section.Visible then
					for _, control in ipairs(section.Controls) do
						if control.Visible and control.Text ~= "" and control.Kind ~= "Divider" then
							entries[#entries + 1] = { text = control.Text, control = control, extra = control.Description,
								path = section.Title ~= "" and section.Title ~= tab.Title and tab.Title .. " / " .. section.Title or tab.Title }
						end
					end
				end
			end
		end
		for index, entry in ipairs(entries) do
			entry.index, entry.name, entry.rest = index, C.lower(entry.text), C.lower(entry.path .. " " .. entry.extra)
		end
		return entries
	end
	-- Lower is better: the start of a name, the start of a word, inside a name, then
	-- the section or description around it.
	local function rank(entry, query)
		local at = entry.name:find(query, 1, true)
		if at == 1 then return 1 end
		if entry.name:find(" " .. query, 1, true) then return 2 end
		if at then return 3 end
		return entry.rest:find(query, 1, true) and 4 or nil
	end
	-- An action the finder can run by name, beside the controls it can show.
	function M.command(window, options)
		assert(window.Alive, "Window is destroyed")
		assert(type(options) == "table" and type(options.Text) == "string" and #options.Text > 0 and #options.Text <= 256, "Command needs bounded Text")
		assert(type(options.Callback) == "function", "Command needs a Callback")
		window._commands = window._commands or {}
		assert(#window._commands < 200, "A window holds at most 200 commands")
		local command = { Text = options.Text, Description = tostring(options.Description or ""), Group = tostring(options.Group or "Command"), Disabled = options.Disabled == true, Alive = true }
		local confirm = env.require("controls").confirmation(options.Confirm, function() return command.Text end, options.Style)
		function command:Run()
			if not self.Alive or self.Disabled or not window.Alive then return false end
			local function run() if self.Alive and window.Alive then window._scope:Spawn(function() C.call(window, options.Callback) end) end end
			if confirm then confirm(window, run) else run() end
			return true
		end
		function command:SetDisabled(disabled) self.Disabled = disabled == true; return self end
		function command:SetText(text)
			assert(type(text) == "string" and #text > 0 and #text <= 256, "Command needs bounded Text")
			self.Text = text
			return self
		end
		function command:Destroy()
			self.Alive = false
			for index, other in ipairs(window._commands) do if other == self then table.remove(window._commands, index); break end end
		end
		window._commands[#window._commands + 1] = command
		return C.elevate(command)
	end
	function M.open(window)
		assert(window.Alive, "Window is destroyed")
		if not window.Visible then window:Show() end
		local entries, rows, results, chosen = collect(window), {}, {}, 1
		local panel = Overlays.panel(window, { Title = "Find", Width = 440, SheetWidth = 440, BodyHeight = window.Target + 8 + 8 * (window.Target + 2) })
		local search = C.node(panel, "TextBox", panel.Body, {
			Name = "FinderInput", Text = "", PlaceholderText = "Search every tab", ClearTextOnFocus = false, Font = C.Font, TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 0,
		}, { BackgroundColor3 = "Input", TextColor3 = "Text", PlaceholderColor3 = "Muted", TextSize = function() return math.floor(14 * window.TextScale + 0.5) end })
		C.corner(search); C.pad(search, 8, 0); C.fieldBorder(panel, search)
		local empty = C.text(panel, panel.Body, "Nothing has that name", "Body", "Muted", { Name = "EmptyFinder", LayoutOrder = LIMIT + 1, Visible = false })
		local function pick(entry)
			if not entry then return end
			panel:Close()
			if not window.Alive then return end
			if entry.command then entry.command:Run()
			elseif entry.control then if entry.control.Alive then window:_RevealControl(entry.control, true) end
			elseif entry.tab.Alive then window:SelectTab(entry.tab) end
		end
		local function paint()
			for index, row in ipairs(rows) do
				row.node.Visible = results[index] ~= nil
				row.refresh()
			end
		end
		local function row(index)
			local item = {}
			item.node = C.node(panel, "TextButton", panel.Body, { Name = "Result_" .. index, LayoutOrder = index })
			C.corner(item.node)
			item.refresh = C.selection(panel, item.node, function() return index == chosen end, nil, "Surface")
			item.name = C.text(panel, item.node, "", "Body", "Text", { Name = "ResultName", Position = UDim2.fromOffset(8, 0), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			item.path = C.text(panel, item.node, "", "Caption", "Muted", { Name = "ResultPath", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 0),
				TextXAlignment = Enum.TextXAlignment.Right, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			panel._scope:Connect(item.node.Activated, function() pick(results[index]) end)
			rows[index] = item
			return item
		end
		local function sizes(width)
			local inner = width - panel.Pad * 2
			search.Size = UDim2.new(1, search.Parent == panel.Frame and -panel.Pad * 2 or 0, 0, window.Target)
			empty.Size = UDim2.new(1, 0, 0, window.Target)
			for index, item in ipairs(rows) do
				item.node.Size = UDim2.new(1, 0, 0, window.Target)
				if results[index] then
					local path = math.min(math.floor(inner * 0.45), C.width(item.path.Text, 12 * window.TextScale, item.path.Font) + 2)
					item.path.Size, item.name.Size = UDim2.new(0, path, 1, 0), UDim2.new(1, -path - 28, 1, 0)
				end
			end
		end
		local function refresh()
			local query = C.lower(search.Text):match("^%s*(.-)%s*$")
			results, chosen = {}, 1
			for _, entry in ipairs(entries) do
				entry.rank = query == "" and 1 or rank(entry, query)
				if entry.rank then results[#results + 1] = entry end
			end
			if query ~= "" then
				table.sort(results, function(a, b) if a.rank == b.rank then return a.index < b.index end; return a.rank < b.rank end)
			end
			for index = #results, LIMIT + 1, -1 do results[index] = nil end
			for index, entry in ipairs(results) do
				local item = rows[index] or row(index)
				item.name.Text, item.path.Text = entry.text, entry.path
			end
			empty.Visible = #results == 0
			paint(); sizes(panel.Width)
			panel.Body.CanvasPosition = Vector2.new(0, 0)
		end
		panel.OnLayout = function(width)
			local height = panel.Body.Size.Y.Offset
			local pinned = height >= window.Target * 2 + 28
			search.Parent = pinned and panel.Frame or panel.Body
			search.Position = pinned and UDim2.fromOffset(panel.Pad, panel.HeaderHeight) or UDim2.fromOffset(0, 0)
			if pinned then
				panel.Body.Position = UDim2.fromOffset(0, panel.HeaderHeight + window.Target + 4)
				panel.Body.Size = UDim2.fromOffset(width, height - window.Target - 4)
			end
			sizes(width)
		end
		local function step(offset)
			if #results == 0 then return end
			chosen = (chosen - 1 + offset) % #results + 1
			paint()
			local line = window.Target + 2
			local top, view = (chosen - 1) * line, panel.Body.Size.Y.Offset - 12
			local y = panel.Body.CanvasPosition.Y
			if top < y then y = top elseif top + line > y + view then y = top + line - view end
			panel.Body.CanvasPosition = Vector2.new(0, math.max(0, y))
		end
		-- Arrow keys reach a focused field as processed input, so they are read here.
		panel._scope:Connect(env.services.UserInputService.InputBegan, function(input)
			if input.KeyCode == Enum.KeyCode.Down then step(1) elseif input.KeyCode == Enum.KeyCode.Up then step(-1) end
		end)
		panel._scope:Connect(search:GetPropertyChangedSignal("Text"), function()
			if #search.Text > 128 then search.Text = C.truncate(search.Text, 128); return end
			refresh()
		end)
		panel._scope:Connect(search.FocusLost, function(enter) if enter and not panel.Closed then pick(results[chosen]) end end)
		window:_Layout()
		refresh()
		panel:Focus(rows[1] and rows[1].node or search)
		pcall(function() search:CaptureFocus() end)
		return panel
	end
	return M
end
