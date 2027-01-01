return function(env)
	local C = env.require("core")
	local motion = env.require("motion")
	local M = {}
	function M.panel(window, options)
		assert(window.Alive, "Window is destroyed")
		options = options or {}
		window:_CloseOverlay()
		window:_CancelCapture()
		window:_ReleaseKeys()
		C.cancelGesture(window)
		local panel = C.owner(window)
		panel.Dismissible, panel.Closed, panel.Control = options.Dismissible ~= false, false, options.Control
		local previous = env.services.GuiService.SelectedObject
		panel.Root = C.node(panel, "Frame", window._viewport, {
			Name = "Overlay", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 100,
		})
		local scrim = C.node(panel, "TextButton", panel.Root, { Name = "Backdrop", Size = UDim2.fromScale(1, 1), BackgroundTransparency = options.Anchor and 1 or 0.4, Selectable = false, Modal = true }, { BackgroundColor3 = "Scrim" })
		panel.Frame = C.node(panel, "Frame", panel.Root, { Name = "Panel", Active = true, ClipsDescendants = true, ZIndex = 2 }, { BackgroundColor3 = "Surface" })
		C.corner(panel.Frame, C.tokens.Size.Radius, panel); C.stroke(panel, panel.Frame, "Edge")
		pcall(function()
			panel.Frame.SelectionGroup = true
			panel.Frame.SelectionBehaviorUp = Enum.SelectionBehavior.Stop
			panel.Frame.SelectionBehaviorDown = Enum.SelectionBehavior.Stop
			panel.Frame.SelectionBehaviorLeft = Enum.SelectionBehavior.Stop
			panel.Frame.SelectionBehaviorRight = Enum.SelectionBehavior.Stop
		end)
		local title = C.text(panel, panel.Frame, options.Title or "", "Title", "Text", { TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		local close = C.node(panel, "TextButton", panel.Frame, { Name = "Dismiss", AnchorPoint = Vector2.new(1, 0) })
		C.corner(close); C.selection(panel, close, function() return false end, nil, "Surface")
		local cross = C.icon(panel, close, "close", "Muted", 12)
		cross.AnchorPoint, cross.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		panel.Body = C.scroll(panel, panel.Frame, "Body")
		local padding, rows = C.pad(panel.Body, 16, 4), C.list(panel.Body, false, 10)
		panel.Actions = C.scroll(panel, panel.Frame, "Actions")
		panel.Actions.ScrollBarThickness = 0
		function panel:Close()
			if self.Closed then return end
			self.Closed = true
			C.releaseFocus(window, self.Root)
			if window._overlay == self then window._overlay = nil end
			C.cancelGesture(window, self)
			self._scope:Destroy()
			self.Root:Destroy()
			pcall(function()
				env.services.GuiService.SelectedObject = previous and previous.Parent and previous or nil
			end)
			C.call(window, options.OnClose)
		end
		function panel:Focus(node)
			if previous then pcall(function() env.services.GuiService.SelectedObject = node end) end
		end
		panel._scope:Connect(scrim.Activated, function() if panel.Dismissible then panel:Close() end end)
		panel._scope:Connect(close.Activated, function() panel:Close() end)
		panel._scope:Add(function() if window._overlay == panel then window._overlay = nil end end)
		window._overlay = panel
		-- A short menu opens beside its field on desktop. Everything else, and
		-- every menu on a phone, is a titled sheet with its own close action.
		C.reflow(panel, function()
			local rect, size = window._rect, C.tokens.Size
			local anchored = options.Anchor and not window._compact
			local popover = anchored and options.Popover == true and not window.Touch
			local pad = popover and 4 or size.Pad
			local hasActions = options.Actions and not popover
			panel.Pad, panel.Popover = pad, popover == true
			scrim.BackgroundTransparency = anchored and 1 or 0.4
			padding.PaddingLeft, padding.PaddingRight = UDim.new(0, pad), UDim.new(0, pad)
			padding.PaddingTop, padding.PaddingBottom = UDim.new(0, 4), UDim.new(0, (popover or hasActions) and 4 or size.Pad)
			rows.Padding = UDim.new(0, options.BodyHeight and 2 or 10)
			local header = popover and 0 or math.max(40, window.Target + 10)
			local requested = popover and math.max(options.Anchor.AbsoluteSize.X, 180) or options.SheetWidth or options.Width
			local width = math.min(C.number(requested, 400, 160, 1200), rect.width)
			local actionHeight = hasActions and window.Target or 0
			if hasActions and panel.LayoutActions then actionHeight = panel.LayoutActions(width) end
			local tail = hasActions and actionHeight + size.Pad + 4 or 0
			-- Sheets hug their content; a caller-supplied Height still wins.
			local content = options.BodyHeight or not options.Height and options.Measure and options.Measure(width - pad * 2)
			local natural = content and header + content + (hasActions and 8 or popover and 8 or 4 + size.Pad) + tail or options.Height
			local height = math.min(C.number(natural, 320, popover and 1 or 120, options.BodyHeight and (popover and 320 or 440) or 1200), rect.height)
			if window.Touch and actionHeight > window.Target then
				height = math.min(rect.height, math.max(height, header + tail + window.Target + 16))
			end
			local inlineActions = window.Touch and hasActions and height - header - tail < window.Target + 16
			local x, y = rect.x + (rect.width - width) / 2, rect.y + (rect.height - height) / 2
			if anchored then
				local anchor, origin = options.Anchor, window._viewport.AbsolutePosition
				x = C.clamp(anchor.AbsolutePosition.X - origin.X + anchor.AbsoluteSize.X - width, rect.x, rect.x + rect.width - width)
				y = anchor.AbsolutePosition.Y - origin.Y + anchor.AbsoluteSize.Y + 4
				if y + height > rect.y + rect.height then y = anchor.AbsolutePosition.Y - origin.Y - height - 4 end
				y = C.clamp(y, rect.y, rect.y + rect.height - height)
			end
			panel.Width, panel.Height, panel.HeaderHeight = width, height, header
			panel.Frame.Position, panel.Frame.Size = UDim2.fromOffset(math.floor(x), math.floor(y)), UDim2.fromOffset(width, height)
			title.Visible = not popover
			title.Position = UDim2.fromOffset(pad, 0)
			title.Size = UDim2.new(1, -(panel.Dismissible and window.Target + pad + 10 or pad * 2), 0, header)
			close.Visible = panel.Dismissible and not popover
			close.Position, close.Size = UDim2.new(1, -6, 0, math.floor((header - window.Target) / 2)), UDim2.fromOffset(window.Target, window.Target)
			panel.Body.Position = UDim2.fromOffset(0, header)
			panel.Body.Size = UDim2.fromOffset(width, math.max(0, height - header - (inlineActions and 0 or tail)))
			panel.InlineActions = inlineActions == true
			panel.Actions.Parent = inlineActions and panel.Body or panel.Frame
			panel.Actions.LayoutOrder = 10000
			panel.Actions.Position = inlineActions and UDim2.fromOffset(0, 0) or UDim2.new(0, pad, 1, -tail + 4)
			panel.Actions.Size = UDim2.new(1, inlineActions and 0 or -pad * 2, 0, actionHeight)
			panel.Actions.ScrollingEnabled = not inlineActions
			panel.Actions.Visible = hasActions == true
			if panel.OnLayout then panel.OnLayout(width, height) end
		end)
		if close.Visible then panel:Focus(close) end
		motion.reveal(panel, panel.Frame)
		return panel
	end
	-- `field` is an optional text field between the message and the actions.
	function M.dialog(window, options, field)
		options = options or {}
		local buttons = options.Buttons or { { Text = "Done", Style = "Primary" } }
		assert(type(buttons) == "table" and #buttons > 0 and #buttons <= 4, "Dialog expects 1-4 buttons")
		for _, spec in ipairs(buttons) do
			assert(type(spec) == "table" and (spec.Callback == nil or type(spec.Callback) == "function"), "Dialog buttons must be records with optional callbacks")
		end
		local bodyFont = env.require("typography")
		local failure
		local function measure(width)
			if field and (options.Content or "") == "" then return 0 end
			return C.measure(options.Content or "", 14 * window.TextScale, width, bodyFont.font(window.Typography, "Body"))
		end
		local function failureHeight(width) return failure and C.measure(failure, 12 * window.TextScale, width, bodyFont.font(window.Typography, "Caption")) or 0 end
		local function fieldHeight(width)
			if not field then return 0 end
			return window.Target + (measure(width) > 0 and 10 or 0) + (failure and failureHeight(width) + 10 or 0)
		end
		local panel = M.panel(window, { Title = options.Title or "Project UAI", Height = options.Height, Width = options.Width, Dismissible = options.Dismissible, Actions = true, OnClose = options.OnClose,
			Measure = function(width) return math.min(360, measure(width) + fieldHeight(width) + 8) end })
		local content = C.text(panel, panel.Body, options.Content or "", "Body", "Secondary", {
			Name = "Message", TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 0, 0), LayoutOrder = 0,
		})
		local input, problem
		if field then
			content.Visible = (options.Content or "") ~= ""
			input = C.node(panel, "TextBox", panel.Body, {
				Name = "PromptInput", Text = field.Text, PlaceholderText = field.Placeholder, ClearTextOnFocus = false,
				Font = C.Font, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1,
			}, { BackgroundColor3 = "Input", TextColor3 = "Text", PlaceholderColor3 = "Muted", TextSize = function() return math.floor(14 * window.TextScale + 0.5) end })
			C.corner(input); C.pad(input, 8, 0)
			local _, refreshBorder = C.fieldBorder(panel, input, function() return failure ~= nil end)
			problem = C.text(panel, panel.Body, "", "Caption", "Danger", { Name = "Validation", LayoutOrder = 2, Visible = false, TextYAlignment = Enum.TextYAlignment.Top })
			function panel:SetFailure(message)
				if failure == message then return end
				failure = message
				problem.Text, problem.Visible = message or "", message ~= nil
				refreshBorder()
				window:_Layout()
			end
			panel.Input = input
		end
		local actions = {}
		for index, spec in ipairs(buttons) do
			local button = C.node(panel, "TextButton", panel.Actions, { Name = "DialogAction_" .. index, LayoutOrder = index })
			C.corner(button); C.feedback(panel, button, spec.Style)
			C.text(panel, button, spec.Text or "Done", spec.Style == "Primary" and "Bar" or "Body", function(theme) return C.actionColor(spec.Style, theme, true) end, {
				Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0), TextXAlignment = Enum.TextXAlignment.Center,
			})
			panel._scope:Connect(button.Activated, function()
				-- A choice that reports false keeps the dialog open.
				if spec.OnChoose and spec.OnChoose(panel) == false then return end
				panel:Close()
				if window.Alive then window._scope:Spawn(function() C.call(window, spec.Callback) end) end
			end)
			actions[#actions + 1] = button
		end
		panel.LayoutActions = function(width)
			local columns = #actions
			if window.Touch then columns = math.max(1, math.min(#actions, math.floor((width - 32) / (112 * window.TextScale + 8)))) end
			local cellWidth = math.max(1, (width - panel.Pad * 2 - (columns - 1) * 8) / columns)
			local rowHeight = window.Target
			if window.Touch then
				for _, spec in ipairs(buttons) do
					rowHeight = math.max(rowHeight, math.min(window.Target * 2, C.measure(spec.Text or "Done", 14 * window.TextScale, cellWidth - 16, bodyFont.font(window.Typography, "Body")) + 16))
				end
			end
			for index, button in ipairs(actions) do
				button.Size = UDim2.fromOffset(cellWidth, rowHeight)
				button.Position = UDim2.fromOffset(((index - 1) % columns) * (cellWidth + 8), math.floor((index - 1) / columns) * (rowHeight + 8))
			end
			return math.ceil(#actions / columns) * (rowHeight + 8) - 8
		end
		panel.OnLayout = function(width)
			local inner = width - panel.Pad * 2
			content.Size = UDim2.new(1, 0, 0, measure(inner))
			if input then
				input.Size = UDim2.new(1, 0, 0, window.Target)
				problem.Size = UDim2.new(1, 0, 0, failureHeight(inner))
			end
		end
		window:_Layout()
		panel:Focus(input or actions[#actions])
		return panel
	end
	-- One question with a typed answer. An answer that fails its rules stays in
	-- the dialog with the reason under it.
	function M.prompt(window, options)
		options = options or {}
		assert(options.Callback == nil or type(options.Callback) == "function", "Prompt Callback must be a function")
		assert(options.OnCancel == nil or type(options.OnCancel) == "function", "Prompt OnCancel must be a function")
		local validate = env.require("validation").input(options)
		local limit = math.floor(C.number(options.MaxLength, 256, 1, 4096))
		local answered = false
		local function read(panel)
			local value = C.truncate(panel.Input.Text, limit)
			if options.Numeric and (value ~= "" or options.Required) then
				value = tonumber(value)
				if not C.finite(value) then return false, "Enter a valid number." end
				if (options.Min and value < options.Min) or (options.Max and value > options.Max) then
					if options.Min and options.Max then return false, "Enter a number from " .. C.display(options.Min) .. " to " .. C.display(options.Max) .. "." end
					return false, options.Min and "Enter at least " .. C.display(options.Min) .. "." or "Enter at most " .. C.display(options.Max) .. "."
				end
			elseif options.Numeric then value = nil end
			local valid, message = validate(value)
			if not valid then return false, message end
			return true, value
		end
		local function submit(panel)
			local ok, value = read(panel)
			if not ok then panel:SetFailure(value); return false end
			answered = true
			window._scope:Spawn(function() C.call(window, options.Callback, value) end)
			return true
		end
		local default = options.Default
		assert(default == nil or type(default) == "string" or C.finite(default), "Prompt Default must be text or a number")
		local panel = M.dialog(window, {
			Title = options.Title or "Enter a value", Content = options.Content, Width = options.Width, Dismissible = options.Dismissible,
			OnClose = function() if not answered then C.call(window, options.OnCancel) end end,
			Buttons = {
				{ Text = options.CancelText or "Cancel" },
				{ Text = options.ConfirmText or "Apply", Style = "Primary", OnChoose = submit },
			},
		}, { Text = default == nil and "" or C.truncate(C.display(default), limit), Placeholder = tostring(options.Placeholder or "") })
		local input = panel.Input
		panel._scope:Connect(input:GetPropertyChangedSignal("Text"), function()
			local text = C.truncate(input.Text, limit)
			if text ~= input.Text then input.Text = text; return end
			panel:SetFailure(nil)
		end)
		panel._scope:Connect(input.FocusLost, function(enter)
			if enter and not panel.Closed and submit(panel) then panel:Close() end
		end)
		pcall(function() input:CaptureFocus() end)
		return panel
	end
	-- A short list of actions beside the thing they act on.
	function M.menu(window, options)
		local target = window.Target
		local panel = M.panel(window, { Title = options.Title, Anchor = options.Anchor, Control = options.Control, Popover = true,
			SheetWidth = 300, BodyHeight = #options.Items * (target + 2) - 2, OnClose = options.OnClose })
		local first
		for index, item in ipairs(options.Items) do
			local row = C.node(panel, "TextButton", panel.Body, { Name = "MenuItem_" .. index, Size = UDim2.new(1, 0, 0, target), LayoutOrder = index })
			C.corner(row); C.selection(panel, row, function() return false end, nil, "Surface")
			C.text(panel, row, item.Text, "Body", function(theme) return C.actionColor(item.Style, theme, true) end, {
				Name = "MenuLabel", Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 1, 0), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			panel._scope:Connect(row.Activated, function()
				panel:Close()
				if window.Alive then window._scope:Spawn(function() C.call(window, item.Callback) end) end
			end)
			C.reflow(panel, function() row.Size = UDim2.new(1, 0, 0, window.Target) end)
			first = first or row
		end
		panel:Focus(first)
		return panel
	end
	local function fitToasts(window)
		local remaining = window._toastHost.Size.Y.Offset
		for index = #window._toasts, 1, -1 do
			local toast = window._toasts[index]
			local height = toast.Frame.Size.Y.Offset
			toast.Frame.LayoutOrder = index
			toast.Frame.Visible = height <= remaining
			if toast.Frame.Visible then remaining = remaining - height - 8 end
		end
	end
	function M.notify(window, options)
		if not window.Alive then return nil end
		options = type(options) == "string" and { Content = options } or options or {}
		assert(options.Action == nil or (type(options.Action) == "table" and (options.Action.Callback == nil or type(options.Action.Callback) == "function")), "Notification Action must be a record with an optional callback")
		local toast = C.owner(window)
		toast.Closed = false
		toast._scope:Add(function() toast.Closed = true end)
		toast.Frame = C.node(toast, "Frame", window._toastHost, { Name = "Notification", ClipsDescendants = true, Size = UDim2.new(1, 0, 0, 100), LayoutOrder = #window._toasts + 1 }, { BackgroundColor3 = "Surface" })
		C.corner(toast.Frame, 8, toast); C.stroke(toast, toast.Frame, "Edge")
		local tones = { Success = "Success", Warning = "Warning", Danger = "Danger", Info = "Accent" }
		local kind, progress = tones[options.Kind] or "Accent", nil
		local function tone(theme) return theme[kind] end
		local status = C.node(toast, "Frame", toast.Frame, { Name = "Status", Size = UDim2.fromOffset(6, 6) }, { BackgroundColor3 = tone })
		C.corner(status, 3)
		local title = C.text(toast, toast.Frame, C.truncate(tostring(options.Title or "Project UAI"), 240), "Heading", "Text", { Position = UDim2.fromOffset(28, 8), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		local body = C.text(toast, toast.Frame, C.truncate(tostring(options.Content or ""), 800), "Caption", "Secondary", { Name = "Message", TextYAlignment = Enum.TextYAlignment.Top, TextTruncate = Enum.TextTruncate.AtEnd })
		local track = C.node(toast, "Frame", toast.Frame, { Name = "Progress", Visible = false, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 28, 1, -10), Size = UDim2.new(1, -42, 0, 3) }, { BackgroundColor3 = "Track" })
		C.corner(track, 2)
		local fill = C.node(toast, "Frame", track, { Name = "Fill", Size = UDim2.fromScale(0, 1) }, { BackgroundColor3 = tone })
		C.corner(fill, 2)
		local close = C.node(toast, "TextButton", toast.Frame, { Name = "Dismiss", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 4) })
		C.corner(close); C.selection(toast, close, function() return false end, nil, "Surface")
		local cross = C.icon(toast, close, "close", "Muted", 10)
		cross.AnchorPoint, cross.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		function toast:Close()
			if self.Closed then return end
			self.Closed = true
			for index, item in ipairs(window._toasts) do if item == self then table.remove(window._toasts, index); break end end
			self._scope:Destroy()
			self.Frame:Destroy()
			if window.Alive then fitToasts(window) end
		end
		toast._scope:Connect(toast.Frame.Destroying, function() toast:Close() end)
		toast._scope:Connect(close.Activated, function() toast:Close() end)
		local action
		if options.Action then
			action = C.node(toast, "TextButton", toast.Frame, { Name = "NotificationAction" })
			C.corner(action); C.feedback(toast, action)
			C.text(toast, action, options.Action.Text or "Open", "Caption", "Text", { Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0), TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			toast._scope:Connect(action.Activated, function()
				toast:Close()
				if window.Alive then window._scope:Spawn(function() C.call(window, options.Action.Callback) end) end
			end)
		end
		window._toasts[#window._toasts + 1] = toast
		if window._PulseLauncher then window:_PulseLauncher() end
		local function layout()
			local width, available = window._toastHost.Size.X.Offset, window._toastHost.Size.Y.Offset
			local line = math.ceil(18 * window.TextScale)
			local top = 4 + math.max(4, math.floor((window.Target - line) / 2))
			local headerHeight = math.max(top + line + 2, 4 + window.Target)
			if not window.Touch then headerHeight = top + line + 2 end
			local actionHeight = action and window.Target + 10 or 0
			if headerHeight + actionHeight > available then actionHeight = 0 end
			local barHeight = progress and 9 or 0
			local bodyHeight = body.Text == "" and 0 or math.min(120, math.max(0, available - headerHeight - actionHeight - barHeight - 10), C.measure(body.Text, 12 * window.TextScale, width - 42, body.Font))
			status.Position = UDim2.fromOffset(13, top + math.floor((line - 6) / 2))
			title.Position, title.Size = UDim2.fromOffset(28, top), UDim2.new(1, -window.Target - 36, 0, line)
			body.Position, body.Size = UDim2.fromOffset(28, headerHeight), UDim2.new(1, -42, 0, bodyHeight)
			body.Visible = bodyHeight > 0
			close.Size = UDim2.fromOffset(window.Target, window.Target)
			if action then
				action.Visible = actionHeight > 0
				action.Position, action.Size = UDim2.new(0, 28, 1, -window.Target - 10 - barHeight), UDim2.new(1, -38, 0, window.Target)
			end
			toast.Frame.Size = UDim2.new(1, 0, 0, math.min(available, math.max(window.Target + 8, headerHeight + bodyHeight + actionHeight + barHeight + 10)))
			fitToasts(window)
		end
		while #window._toasts > 3 do window._toasts[1]:Close() end
		local cancel
		local function last(seconds)
			if cancel then cancel(); cancel = nil end
			if seconds > 0 then cancel = toast._scope:Delay(seconds, function() toast:Close() end) end
		end
		local function setProgress(value)
			assert(value == false or C.finite(value), "Notification Progress must be a number from 0 to 1, or false")
			progress = value ~= false and C.clamp(value, 0, 1) or nil
			track.Visible, fill.Size = progress ~= nil, UDim2.fromScale(progress or 0, 1)
		end
		-- Changes the notice in place; false once it is closed.
		function toast:Update(changes)
			if self.Closed then return false end
			assert(type(changes) == "table", "Update expects a table")
			if changes.Progress ~= nil then setProgress(changes.Progress) end
			if changes.Title ~= nil then title.Text = C.truncate(tostring(changes.Title), 240) end
			if changes.Content ~= nil then body.Text = C.truncate(tostring(changes.Content), 800) end
			if changes.Kind ~= nil then
				kind = assert(tones[changes.Kind], "Notification Kind must be Info, Success, Warning, or Danger")
				status.BackgroundColor3, fill.BackgroundColor3 = tone(window.Theme), tone(window.Theme)
			end
			if changes.Duration ~= nil then last(C.number(changes.Duration, 5, 0, 60)) end
			layout()
			return true
		end
		C.elevate(toast)
		if options.Progress ~= nil then setProgress(options.Progress) end
		C.reflow(toast, layout)
		-- Work in progress stays until the script says it is over.
		last(C.number(options.Duration, progress and 0 or 5, 0, 60))
		motion.reveal(toast, toast.Frame)
		return toast
	end
	return M
end
