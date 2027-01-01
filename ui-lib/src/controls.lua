return function(env)
	local C = env.require("core")
	local motion, contrast = env.require("motion"), env.require("contrast")
	local M, Control = {}, {}
	Control.__index = Control

	function Control:Get() return C.copy(self._value) end
	function Control:Set(value, silent)
		assert(self.Alive, "Control is destroyed")
		if self._normalize then value = self._normalize(value) end
		local changed = not C.equal(value, self._value)
		self._value = C.copy(value)
		if self._render then self._render() end
		if changed then self._window:_ValueChanged(self) end
		if changed and not silent then self:_Emit() end
		return self
	end
	function Control:Reset(silent)
		if self._reset then return self:_reset(silent) end
		return self:Set(self._default, silent)
	end
	function Control:GetDefault() return C.copy(self._default) end
	function Control:IsDefault() return C.equal(self._value, self._default) end
	function Control:_Emit()
		if self._window._history then self._window._history.emitted(self) end
		C.call(self._window, self._callback, self:Get())
		if not self.Alive then return end
		local listeners = {}
		for callback in pairs(self._listeners) do listeners[#listeners + 1] = callback end
		for _, callback in ipairs(listeners) do
			if self._listeners[callback] then
				C.call(self._window, callback, self:Get())
			end
			if not self.Alive then break end
		end
	end
	function Control:OnChanged(callback)
		assert(self.Alive, "Control is destroyed")
		assert(type(callback) == "function", "OnChanged expects a function")
		self._listeners[callback] = true
		return function() self._listeners[callback] = nil end
	end
	function Control:_Interactive()
		return self.Alive and self._window.Alive and self._window.Visible and self.Visible and not self.Disabled
			and self._section.Visible and self.Frame.Visible and self._section._body.Visible and self._section._tab.Frame.Visible
	end
	function Control:_CancelInteraction()
		local window = self._window
		C.cancelGesture(window, self)
		C.releaseFocus(window, self.Frame)
		if self._cancel then self._cancel() end
		if window._overlay and window._overlay.Control == self then window:_CloseOverlay() end
	end
	function Control:SetDisabled(disabled)
		assert(self.Alive, "Control is destroyed")
		self._ownDisabled = disabled == true
		self:_ApplyDisabled()
		return self
	end
	-- What a script chose and what an unmet DependsOn rule adds stay separate, so
	-- meeting the rule again returns to the script's own choice.
	function Control:_ApplyDisabled()
		local section = self._section
		self.Disabled = self._ownDisabled or (self._unmet == true and self._dependsMode == "Disable")
			or (section._unmet == true and section._dependsMode == "Disable")
		if self.Disabled then self:_CancelInteraction() end
		for _, input in ipairs(self._inputs) do
			input.Active, input.Selectable = not self.Disabled, not self.Disabled
			if input:IsA("TextBox") then input.TextEditable = not self.Disabled end
		end
		if self._render then self._render() end
		self._window:_Repaint(self)
	end
	function Control:SetVisible(visible)
		assert(self.Alive, "Control is destroyed")
		self._ownVisible = visible == true
		self:_ApplyVisible()
		return self
	end
	function Control:_ApplyVisible()
		self.Visible = self._ownVisible and not (self._unmet and self._dependsMode == "Hide")
		if not self.Visible then self:_CancelInteraction() end
		self._window:_Filter()
	end
	-- A short tint that shows which row a jump landed on.
	function Control:_Highlight()
		if self._highlight then self._highlight:Destroy() end
		local scope = C.scope(self._scope)
		self._highlight = scope
		local tint = C.node({ _window = self._window, _scope = scope }, "Frame", self.Frame, {
			Name = "Highlight", ZIndex = 0, Position = UDim2.fromOffset(-8, 0), Size = UDim2.new(1, 16, 1, 0),
		}, { BackgroundColor3 = "AccentSoft" })
		C.corner(tint)
		scope:Add(tint)
		scope:Delay(0.9, function() motion.to({ _window = self._window, _scope = scope }, tint, { BackgroundTransparency = 1 }, 0.5) end)
		scope:Delay(1.5, function()
			if self._highlight == scope then self._highlight = nil end
			scope:Destroy()
		end)
	end
	function Control:SetText(text)
		assert(self.Alive, "Control is destroyed")
		self.Text = tostring(text)
		self._label.Text = self.Kind == "Divider" and C.upper(self.Text) or self.Text
		self._layout()
		self._window:_Filter()
		return self
	end
	function Control:SetDescription(text)
		assert(self.Alive, "Control is destroyed")
		self.Description = tostring(text)
		self._description.Text = self.Description
		self._layout()
		self._window:_Filter()
		return self
	end
	function Control:Destroy()
		if not self.Alive then return end
		self:_CancelInteraction()
		self.Alive = false
		if self.Id then self._window.Controls[self.Id] = nil end
		for index, control in ipairs(self._section.Controls) do if control == self then table.remove(self._section.Controls, index); break end end
		self._scope:Destroy()
		self._listeners = {}
		self.Frame:Destroy()
		if self._window.Alive then self._window:_Filter() end
	end
	function M.base(section, kind, options, mode, slotWidth)
		assert(section.Alive and section._window.Alive, "Section is destroyed")
		options = options or {}
		local window = section._window
		if options.Id then
			assert(type(options.Id) == "string" and #options.Id > 0, "Control Id must be a nonempty string")
			assert(not window.Controls[options.Id], "Duplicate control Id: " .. options.Id)
		end
		assert(options.Callback == nil or type(options.Callback) == "function", "Callback must be a function")
		local self = setmetatable(C.owner(window, section._scope), Control)
		self.Kind, self.Id, self.Text, self.Description = kind, options.Id, tostring(options.Text or kind), tostring(options.Description or "")
		self.Alive, self.Visible, self.Disabled = true, options.Visible ~= false, options.Disabled == true
		self._ownVisible, self._ownDisabled = self.Visible, self.Disabled
		self.Persist = options.Persist ~= false
		self._section, self._callback, self._listeners, self._inputs = section, options.Callback, {}, {}
		self._scope:Add(function() self.Alive = false; self._listeners = {} end)
		self._mode, self._slotWidth = mode or "inline", slotWidth or 120
		self.Frame = C.node(self, "Frame", section._body, {
			Name = options.Id and ("Control_" .. options.Id) or kind, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 38), LayoutOrder = #section.Controls + 1, Visible = self.Visible,
		})
		self._scope:Connect(self.Frame.Destroying, function() self:Destroy() end)
		self._label = C.text(self, self.Frame, self.Text, "Body", "Text", { Name = "Label" })
		C.bind(self, self._label, { TextColor3 = function(theme) return self.Disabled and theme.Muted or theme.Text end })
		self._description = C.text(self, self.Frame, self.Description, "Caption", "Muted", { Name = "Description", TextYAlignment = Enum.TextYAlignment.Top })
		self._slot = C.node(self, "Frame", self.Frame, { Name = "Value", BackgroundTransparency = 1 })
		self._layout = function()
			if not self.Alive then return end
			local metrics = window._metrics or env.require("density").resolve(window.Density, window.Touch, window.TextScale)
			local rowX, rowY = metrics.RowX + (self._inset or 0), metrics.RowY + (self._inset and 4 or 0)
			local width = math.max(1, section:_Width() - rowX * 2)
			local scale = window.TextScale
			local stacked = self._mode == "stack" or (self._mode == "inline" and self._slotWidth > 64 and width < (self._stackWidth or self._slotWidth <= 120 and 220 or 280) * scale)
			self._stacked = stacked
			local content = self._mode == "content"
			local slot = stacked and width or math.floor(math.min(self._slotWidth * math.max(1, scale), width * 0.48))
			local labelWidth = (stacked or content) and width or math.max(1, width - slot - 12)
			-- A wide stacked row keeps its search field on the title's line.
			local aside = stacked and self._titleAside and self._titleAside(width) or 0
			local titleWidth = self._labelReserve and math.max(1, labelWidth - self._labelReserve * math.max(1, scale)) or labelWidth
			if aside > 0 then titleWidth = math.max(1, labelWidth - aside - 12) end
			local titleHeight = self.Text ~= "" and C.measure(self.Text, 14 * scale, titleWidth, self._label.Font) or 0
			local descriptionHeight = self.Description ~= "" and C.measure(self.Description, 12 * scale, labelWidth, self._description.Font) or 0
			local slotHeight = content and 0 or self._slotHeight and self._slotHeight(slot) or window.Target
			-- Inline rows share one line: the label centers on its control and the
			-- note hangs below. Stacked rows read label, control, note; long
			-- content keeps its note above, next to the label.
			local below = stacked and self._noteBelow and descriptionHeight > 0
			local textTop, slotTop, noteTop, height = rowY, rowY, 0, 0
			if stacked then
				-- A touch target is taller than what it draws; close that gap.
				local pull = self._slotPull and self._slotPull() or 0
				local line = aside > 0 and math.max(titleHeight, window.Target) or titleHeight
				textTop = rowY + math.floor((line - titleHeight) / 2)
				noteTop = rowY + line + 2
				slotTop = rowY + line + (descriptionHeight > 0 and not below and descriptionHeight + 2 or 0) + (self._slotGap or 5) - math.floor(pull / 2)
				if below then noteTop = slotTop + slotHeight + 2 - pull end
				height = math.max(slotTop + slotHeight - (below and pull or 0), below and noteTop + descriptionHeight or 0)
			else
				if not content then
					local line = math.min(slotHeight, window.Target)
					-- An odd remainder would leave the label half a pixel off its control.
					if titleHeight < line and (line - titleHeight) % 2 == 1 then titleHeight = titleHeight + 1 end
					textTop = rowY + math.max(0, math.floor((line - titleHeight) / 2))
					slotTop = rowY + math.max(0, math.floor((titleHeight - line) / 2))
				end
				noteTop = textTop + titleHeight + 2
				height = math.max(slotTop + slotHeight, textTop + titleHeight, descriptionHeight > 0 and noteTop + descriptionHeight or 0)
			end
			self.Frame.Size = UDim2.new(1, 0, 0, math.ceil(height + rowY + (self._inset and 6 or 0)))
			self._label.Position = UDim2.fromOffset(rowX, textTop)
			self._label.Size = UDim2.fromOffset(titleWidth, titleHeight)
			self._description.Position = UDim2.fromOffset(rowX, noteTop)
			self._description.Size = UDim2.fromOffset(labelWidth, descriptionHeight)
			self._description.Visible = descriptionHeight > 0
			self._slot.Visible = not content
			self._slot.Position = stacked and UDim2.fromOffset(rowX, slotTop) or UDim2.new(1, -rowX - slot, 0, slotTop)
			self._slot.Size = UDim2.fromOffset(slot, slotHeight)
			if self._placeAside then self._placeAside(rowY - slotTop) end
			if self._afterLayout then self._afterLayout(width, slotHeight) end
		end
		C.reflow(self, self._layout)
		section.Controls[#section.Controls + 1] = self
		if self.Id then window.Controls[self.Id] = self end
		return self
	end
	function M.input(control, class, parent, properties)
		local node = C.node(control, class, parent or control._slot, properties)
		control._inputs[#control._inputs + 1] = node
		return node
	end
	-- The search field of a list or table. `place(width)` sizes it and returns the
	-- height it takes above the rows: none while it fits beside the title.
	function M.searchField(self, name, placeholder)
		local window = self._window
		local search = M.input(self, "TextBox", self._slot, { Name = name, Text = "", PlaceholderText = placeholder,
			ClearTextOnFocus = false, Font = C.Font, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left })
		C.bind(self, search, { BackgroundColor3 = "Input", TextColor3 = "Text", PlaceholderColor3 = "Muted",
			TextSize = function() return math.floor(14 * window.TextScale + 0.5) end })
		C.corner(search); C.pad(search, 8, 0); C.fieldBorder(self, search)
		local left, beside = 0, false
		self._titleAside = function(width)
			if self.Text == "" or width < 360 * window.TextScale then return 0 end
			return math.floor(math.min(220 * window.TextScale, width * 0.45))
		end
		self._placeAside = function(top) search.Position = UDim2.fromOffset(left, beside and top or 0) end
		return search, function(width)
			local aside = self._titleAside(width)
			beside = aside > 0
			left = beside and width - aside or 0
			search.Size = UDim2.fromOffset(beside and aside or width, window.Target)
			return beside and 0 or window.Target + 4
		end
	end
	function M.action(control, text, style)
		local button = M.input(control, "TextButton", control._slot, { Name = "Action", Size = UDim2.fromScale(1, 1) })
		C.corner(button)
		local feedback = C.feedback(control, button, style, function() return not control.Disabled and not control.Loading end)
		local label = C.text(control, button, text, "Body", "Text", { Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0), TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		if style == "Primary" then
			C.bind(control, label, { Font = function() return env.require("typography").font(control._window.Typography, "Bar") end })
		end
		local function color(theme)
			return C.actionColor(style, theme, not control.Disabled and not control.Loading)
		end
		C.bind(control, label, { TextColor3 = color })
		local function refresh() feedback(); motion.to(control, label, { TextColor3 = color(control._window.Theme) }) end
		return button, label, refresh
	end
	-- `Confirm` on a button or action: true, the question's details as text, or a
	-- record with Title, Content, ConfirmText and CancelText.
	function M.confirmation(spec, title, style)
		if spec == nil or spec == false then return nil end
		assert(spec == true or type(spec) == "string" or type(spec) == "table", "Confirm must be true, text, or a table")
		local ask = type(spec) == "table" and spec or { Content = spec ~= true and spec or nil }
		return function(window, run)
			window:Confirm({ Title = ask.Title or title() .. "?", Content = ask.Content, ConfirmText = ask.ConfirmText or "Continue",
				CancelText = ask.CancelText, Danger = style == "Danger", Callback = run })
		end
	end
	function M.Button(section, options)
		local self
		local confirm = M.confirmation(options.Confirm, function() return self.Text end, options.Style)
		self = M.base(section, "Button", options, "inline", 112)
		self.Loading = false
		self.ActionText, self.LoadingText = tostring(options.ActionText or "Run"), tostring(options.LoadingText or "Working…")
		local button, label, refresh = M.action(self, options.ActionText or "Run", options.Style)
		self._render = function()
			label.Text = self.Loading and self.LoadingText or self.ActionText
			refresh()
		end
		function self:SetLoading(loading) assert(self.Alive, "Control is destroyed"); self.Loading = loading == true; self._render(); return self end
		function self:SetActionText(text, loadingText)
			assert(self.Alive, "Control is destroyed")
			self.ActionText = tostring(text)
			if loadingText ~= nil then self.LoadingText = tostring(loadingText) end
			self._render()
			return self
		end
		function self:Press()
			if not self:_Interactive() or self.Loading then return false end
			self:SetLoading(true)
			self._scope:Spawn(function()
				C.call(self._window, options.Callback)
				if self.Alive then self:SetLoading(false) end
			end)
			return true
		end
		self._scope:Connect(button.Activated, function()
			if confirm and self:_Interactive() and not self.Loading then confirm(self._window, function() if self.Alive then self:Press() end end)
			else self:Press() end
		end)
		return self
	end
	-- Centers a right-aligned value on the first line of its label.
	function M.readoutLine(self, value, width)
		local scale = self._window.TextScale
		local line = math.min(self._label.Size.Y.Offset, math.ceil(21 * scale))
		value.Position = UDim2.new(1, -width, 0, self._label.Position.Y.Offset)
		value.Size = UDim2.fromOffset(width, line)
	end
	local function booleanControl(section, options, checkbox)
		local self = M.base(section, checkbox and "Checkbox" or "Toggle", options, "inline", 44)
		self._normalize = function(value) assert(type(value) == "boolean", "Expected a boolean"); return value end
		local default = options.Default
		if default == nil then default = false end
		self._value = self._normalize(default)
		local window = self._window
		local hit = M.input(self, "TextButton", self._slot, { Name = "Toggle", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
		C.corner(hit)
		-- A near-white accent would swallow a white knob, so it inverts there.
		local function knobColor(theme)
			if self.Disabled then return theme.Muted end
			return self._value and contrast.ratio(theme.Knob, theme.Accent) < 1.8 and theme.OnAccent or theme.Knob
		end
		local function filled(theme) return self._value and not self.Disabled and theme.Accent or theme.Track end
		local track = C.node(self, "Frame", hit, { Name = "Track", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5) }, { BackgroundColor3 = filled })
		local thumb
		if checkbox then
			C.corner(track, 5)
			thumb = C.icon(self, track, "check", "OnAccent", 13)
			thumb.Name, thumb.AnchorPoint, thumb.Position = "Check", Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		else
			C.corner(track, 12)
			thumb = C.node(self, "Frame", track, { Name = "Thumb", AnchorPoint = Vector2.new(0, 0.5) }, {
				BackgroundColor3 = knobColor,
			})
			C.corner(thumb, 10)
		end
		-- Small switches on desktop, larger ones under a thumb. The whole slot
		-- stays the target in both.
		local function thumbPosition()
			return UDim2.new(0, self._value and track.Size.X.Offset - thumb.Size.X.Offset - 2 or 2, 0.5, 0)
		end
		self._slotHeight = function() return window.Touch and window.Target or math.max(22, window.Target - 6) end
		local touchSize
		local function resize()
			if touchSize == window.Touch then return end
			touchSize = window.Touch
			if checkbox then
				local side = touchSize and 22 or 17
				track.Size = UDim2.fromOffset(side, side)
			else
				track.Size = touchSize and UDim2.fromOffset(40, 22) or UDim2.fromOffset(32, 18)
				thumb.Size = touchSize and UDim2.fromOffset(18, 18) or UDim2.fromOffset(14, 14)
				motion.to(self, thumb, { Position = thumbPosition() }, 0)
			end
		end
		self._afterLayout = resize
		resize()
		local initialized = false
		self._render = function()
			local duration = initialized and C.tokens.Motion.Toggle or 0
			if checkbox then thumb.Visible = self._value
			else
				motion.to(self, thumb, { Position = thumbPosition(), BackgroundColor3 = knobColor(window.Theme) }, duration)
			end
			motion.to(self, track, { BackgroundColor3 = filled(window.Theme) }, duration)
			initialized = true
		end
		local focus = C.stroke(self, hit, "Accent")
		focus.Transparency = 1
		self._scope:Connect(hit.SelectionGained, function() focus.Transparency = 0 end)
		self._scope:Connect(hit.SelectionLost, function() focus.Transparency = 1 end)
		self._scope:Connect(hit.Activated, function() if self:_Interactive() then self:Set(not self._value) end end)
		self._render(); self._layout()
		return self
	end
	function M.Toggle(section, options) return booleanControl(section, options, false) end
	function M.Checkbox(section, options) return booleanControl(section, options, true) end
	function M.Slider(section, options)
		local minimum, maximum = options.Min or 0, options.Max or 100
		local step = options.Step or 1
		assert(C.finite(minimum) and C.finite(maximum) and maximum > minimum, "Slider Max must exceed Min")
		assert(C.finite(step) and step > 0, "Slider Step must be positive")
		local self = M.base(section, "Slider", options, "stack")
		self._labelReserve, self.Min, self.Max, self.Step = 96, minimum, maximum, step
		self._noteBelow, self._slotGap = true, 1
		self._slotHeight = function() return self._window.Touch and self._window.Target or 20 end
		self._slotPull = function() return self._window.Touch and math.floor((self._window.Target - 24) / 2) or 0 end
		self._normalize = function(value)
			assert(C.finite(value), "Slider value must be a finite number")
			value = C.clamp(value, minimum, maximum)
			if value == maximum then return maximum end
			local result = C.clamp(minimum + math.floor((value - minimum) / step + 0.5) * step, minimum, maximum)
			return tonumber(string.format("%.10g", result))
		end
		self._value = self._normalize(options.Default == nil and minimum or options.Default)
		-- The readout is also a field: click it to type an exact value.
		local editing = false
		local value = M.input(self, "TextBox", self.Frame, {
			Name = "Readout", BackgroundTransparency = 1, Text = "", ClearTextOnFocus = false, TextSize = 14,
			Font = C.Font, TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd,
		})
		C.bind(self, value, {
			TextColor3 = function(theme) return editing and theme.Text or theme.Muted end, BackgroundColor3 = "Input",
			TextSize = function() return math.floor(14 * self._window.TextScale + 0.5) end,
		})
		C.corner(value); C.pad(value, 0, 0)
		self._afterLayout = function()
			local width = math.floor(92 * math.max(1, self._window.TextScale))
			M.readoutLine(self, value, width)
		end
		local hit = M.input(self, "TextButton", self._slot, { Name = "Slider", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
		local track = C.node(self, "Frame", hit, { Name = "Track", Position = UDim2.new(0, 0, 0.5, -1), Size = UDim2.new(1, 0, 0, 3) }, { BackgroundColor3 = "Track" })
		C.corner(track, 2)
		local fill = C.node(self, "Frame", track, { Name = "Fill", Size = UDim2.fromScale(0, 1) }, { BackgroundColor3 = function(theme) return self.Disabled and theme.Muted or theme.Accent end })
		C.corner(fill, 2)
		local knob = C.node(self, "Frame", track, { Name = "Thumb", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(12, 12), Position = UDim2.fromScale(0, 0.5) },
			{ BackgroundColor3 = function(theme) return self.Disabled and theme.Muted or theme.Knob end })
		C.corner(knob, 10)
		local knobEdge = C.stroke(self, knob, "Border")
		C.bind(self, knobEdge, { Transparency = function() return self._window._themeName == "Light" and 0 or 1 end })
		C.reflow(self, function()
			local side = self._window.Touch and 18 or 12
			knob.Size = UDim2.fromOffset(side, side)
		end)
		local focus = C.stroke(self, hit, "Accent"); focus.Transparency = 1; C.corner(hit)
		self._scope:Connect(hit.SelectionGained, function() focus.Transparency = 0 end)
		self._scope:Connect(hit.SelectionLost, function() focus.Transparency = 1 end)
		self._render = function()
			local share = (self._value - minimum) / (maximum - minimum)
			fill.Size, knob.Position = UDim2.fromScale(share, 1), UDim2.fromScale(share, 0.5)
			if not editing then value.Text = C.display(self._value) .. tostring(options.Suffix or "") end
			fill.BackgroundColor3 = self.Disabled and self._window.Theme.Muted or self._window.Theme.Accent
		end
		local function update(input)
			if not self:_Interactive() then return end
			local share = C.clamp((input.Position.X - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
			self:Set(minimum + share * (maximum - minimum))
		end
		self._scope:Connect(value.Focused, function()
			if not self:_Interactive() then return end
			editing = true
			value.Text, value.BackgroundTransparency = C.display(self._value), 0
			value.TextColor3 = self._window.Theme.Text
		end)
		self._scope:Connect(value.FocusLost, function()
			if not editing then return end
			editing = false
			value.BackgroundTransparency, value.TextColor3 = 1, self._window.Theme.Muted
			local typed = tonumber(value.Text)
			local accepted = self:_Interactive() and C.finite(typed)
			if accepted then self:Set(typed) end
			if not self.Alive then return end
			self._render()
			if accepted then C.call(self._window, options.OnCommit, self:Get()) end
		end)
		C.pointer(self, hit, function(input)
			if not self:_Interactive() then return false end
			update(input)
			return self:_Interactive()
		end, update, function()
			if self:_Interactive() then C.call(self._window, options.OnCommit, self:Get()) end
		end, { TouchAxis = "X", CanStart = function() return self:_Interactive() end })
		self._scope:Connect(hit.InputBegan, function(input)
			if not self:_Interactive() or env.services.UserInputService:GetFocusedTextBox() then return end
			local key, nextValue = input.KeyCode, nil
			if key == Enum.KeyCode.Left or key == Enum.KeyCode.Down or key == Enum.KeyCode.DPadLeft then
				-- A maximum between two steps goes down to the step below it, not past it.
				nextValue = minimum + (math.ceil((self._value - minimum) / step - 1e-9) - 1) * step
			end
			if key == Enum.KeyCode.Right or key == Enum.KeyCode.Up or key == Enum.KeyCode.DPadRight then nextValue = self._value + step end
			if key == Enum.KeyCode.Home then nextValue = minimum end
			if key == Enum.KeyCode.End then nextValue = maximum end
			if nextValue ~= nil then self:Set(nextValue); if self.Alive then C.call(self._window, options.OnCommit, self:Get()) end end
		end)
		self._render(); self._layout()
		return self
	end
	function M.Input(section, options, mode, slotWidth)
		local validate = env.require("validation").input(options)
		if options.Numeric then
			assert(options.Min == nil or C.finite(options.Min), "Input Min must be finite")
			assert(options.Max == nil or C.finite(options.Max), "Input Max must be finite")
			assert(options.Min == nil or options.Max == nil or options.Min <= options.Max, "Input Max must not be below Min")
		end
		local self = M.base(section, "Input", options, mode or options.MultiLine and "stack" or "inline", slotWidth or 220)
		-- Text needs more room than a number, so its field drops below sooner.
		if not mode then self._stackWidth = 400 end
		self._noteBelow = true
		local maxLength = math.floor(C.number(options.MaxLength, 4096, 1, 65536))
		local normalize = function(value)
			if options.Numeric then
				assert(C.finite(value), "Enter a valid number")
				return C.clamp(value, options.Min or -math.huge, options.Max or math.huge)
			end
			assert(type(value) == "string", "Input value must be a string")
			return C.truncate(value, maxLength)
		end
		self._validateValue, self._normalizeDefault = validate, normalize
		self._normalize = function(value)
			value = normalize(value)
			local valid, message = validate(value)
			assert(valid, message)
			return value
		end
		self._value = normalize(options.Default == nil and (options.Numeric and 0 or "") or options.Default)
		local field = M.input(self, "TextBox", self._slot, {
			Name = "Input", Text = tostring(self._value), PlaceholderText = tostring(options.Placeholder or ""),
			Size = UDim2.fromScale(1, 1), ClearTextOnFocus = false, Font = C.Font, TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left, MultiLine = options.MultiLine == true,
			TextWrapped = options.MultiLine == true, TextYAlignment = options.MultiLine and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
		})
		C.bind(self, field, { BackgroundColor3 = "Input", TextColor3 = "Text", PlaceholderColor3 = "Muted", TextSize = function() return math.floor(14 * self._window.TextScale + 0.5) end })
		C.corner(field); C.pad(field, 8, options.MultiLine and 7 or 0)
		local border, refreshBorder = C.fieldBorder(self, field, function() return self._error ~= nil end)
		local errorLabel = C.text(self, self._slot, "", "Caption", "Danger", { Name = "Validation", Visible = false })
		local painting = false
		self._error = nil
		self._slotHeight = function(width)
			self._errorHeight = self._error and math.max(22, C.measure(self._error, 12 * self._window.TextScale, width, errorLabel.Font)) + 4 or 0
			return self._window.Target * (options.MultiLine and C.number(options.Lines, 3, 2, 8) or 1) + self._errorHeight
		end
		self._afterLayout = function(_, height)
			local errorHeight = self._errorHeight or 0
			field.Size = UDim2.new(1, 0, 0, height - errorHeight)
			errorLabel.Position = UDim2.new(0, 0, 1, -errorHeight + 4)
			errorLabel.Size = UDim2.new(1, 0, 0, math.max(0, errorHeight - 4))
		end
		self._render = function(preserveDraft)
			if not preserveDraft then painting = true; field.Text = tostring(self._value); painting = false end
			self._error, errorLabel.Visible = nil, false
			refreshBorder()
			self._layout()
		end
		function self:_showValidation(message)
			self._error = message
			errorLabel.Text, errorLabel.Visible = message or "", message ~= nil
			refreshBorder()
			self._layout()
		end
		function self:_readDraft()
			local raw = options.Numeric and tonumber(field.Text) or field.Text
			local ok, value = pcall(normalize, raw)
			if not ok then return false, options.Numeric and "Enter a valid number." or "Enter a valid value." end
			local valid, message = validate(value)
			if not valid then return false, message end
			return true, value
		end
		local function commit(live)
			if painting or not self:_Interactive() then return false end
			local ok, value = self:_readDraft()
			if not ok then
				self:_showValidation(value)
				return false
			end
			if live then
				-- Keep the user's draft/caret (for example, "1." or "-0") while
				-- publishing valid state. A normal Set still paints immediately.
				local changed = not C.equal(value, self._value)
				self._value = value
				self._render(true)
				if changed then self._window:_ValueChanged(self); if self.Alive then self:_Emit() end end
			else self:Set(value) end
			if self.Alive then C.call(self._window, options.OnCommit, self:Get()) end
			return true
		end
		-- A phone's Return closes the keyboard and leaves the text on one line, even in
		-- a multiline field. The line is added where the caret was, and the keyboard
		-- opens again. A physical keyboard types new lines itself.
		local uis = env.services.UserInputService
		local caret, movedAt, returnedAt, reopenedAt, length = -1, -math.huge, -math.huge, -math.huge, #field.Text
		local function addLine()
			local text = field.Text
			if not self._window.Touch or not self:_Interactive() or #text >= maxLength or os.clock() - reopenedAt < 0.15 then return false end
			local at = caret > 0 and math.min(caret, #text + 1) or #text + 1
			local joined = text:sub(1, at - 1) .. "\n" .. text:sub(at)
			field.Text = joined
			self._scope:Delay(0.1, function()
				if not self:_Interactive() or uis:GetFocusedTextBox() or field.Text ~= joined then return end
				reopenedAt = os.clock()
				field:CaptureFocus()
				field.CursorPosition, caret = at + 1, at + 1
				-- The keyboard puts the caret at the end once it is open.
				self._scope:Delay(0.05, function()
					if self.Alive and field.Text == joined then field.CursorPosition = at + 1 end
				end)
			end)
			return true
		end
		if options.MultiLine == true then
			self._scope:Connect(field:GetPropertyChangedSignal("CursorPosition"), function()
				if field.CursorPosition > 0 then caret, movedAt = field.CursorPosition, os.clock() end
			end)
			pcall(function()
				self._scope:Connect(field.ReturnPressedFromOnScreenKeyboard, function() returnedAt = os.clock() end)
			end)
		end
		self._scope:Connect(field.FocusLost, function(enterPressed)
			local returned = options.MultiLine == true and not options.Numeric and (enterPressed or os.clock() - returnedAt < 0.3)
			returnedAt = -math.huge
			local continues = returned and addLine()
			local committed = commit()
			refreshBorder()
			if enterPressed and committed and not continues and self.Alive then C.call(self._window, options.OnSubmit, self:Get()) end
		end)
		self._scope:Connect(field:GetPropertyChangedSignal("Text"), function()
			if painting then return end
			local text = C.truncate(field.Text, maxLength)
			if text ~= field.Text then painting = true; field.Text = text; painting = false end
			-- Some keyboards change the text without reporting the caret.
			if caret > 0 and os.clock() - movedAt > 0.03 then caret = math.max(1, math.min(#text + 1, caret + #text - length)) end
			length = #text
			if options.Live then commit(true) end
		end)
		function self:Focus() if self:_Interactive() then field:CaptureFocus() end; return self end
		function self:GetDraft() assert(self.Alive, "Control is destroyed"); return field.Text end
		function self:GetError() return self._error end
		function self:Validate()
			assert(self.Alive, "Control is destroyed")
			local ok, value = self:_readDraft()
			if ok then self:_showValidation(nil); return true end
			self:_showValidation(value)
			return false, value
		end
		function self:Commit(silent)
			assert(self.Alive, "Control is destroyed")
			local ok, value = self:_readDraft()
			if ok then self:_showValidation(nil) else self:_showValidation(value) end
			if not ok then return false, value end
			self:Set(value, silent)
			if self.Alive and not silent then C.call(self._window, options.OnCommit, self:Get()) end
			return true, value
		end
		function self:_reset(silent)
			assert(self.Alive, "Control is destroyed")
			local changed = not C.equal(self._value, self._default)
			self._value = C.copy(self._default)
			self._render()
			if changed then self._window:_ValueChanged(self) end
			if changed and not silent then self:_Emit() end
			return self
		end
		self._layout()
		return self
	end
	function M.Label(section, options)
		return M.base(section, "Label", options, "content")
	end
	function M.Paragraph(section, options)
		local copy = C.copy(options)
		copy.Description = options.Content or options.Description or ""
		return M.base(section, "Paragraph", copy, "content")
	end
	function M.Divider(section, options)
		local self = M.base(section, "Divider", options, "content")
		self._label.Text = C.upper(self.Text)
		return self
	end
	function M.Badge(section, options)
		assert(options.Kind == nil or ({ Success = true, Warning = true, Danger = true, Secondary = true })[options.Kind], "Unknown badge Kind")
		local self = M.base(section, "Badge", options, "inline", 120)
		self._normalize = function(value) assert(type(value) == "string", "Badge value must be a string"); return value end
		self._value = self._normalize(options.Default or options.Value or "Ready")
		local tone = options.Kind or "Secondary"
		self.StatusKind = tone
		-- A status is its word in its tone, lined up with the other readouts.
		local label = C.text(self, self._slot, self._value, "Body", tone, { Name = "Tag", Size = UDim2.fromScale(1, 1), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		C.bind(self, label, { Font = function() return env.require("typography").font(self._window.Typography, "Bar") end })
		self._slotHeight = function() return math.ceil(24 * self._window.TextScale) end
		self._afterLayout = function()
			label.TextXAlignment = self._stacked and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right
		end
		C.bind(self, label, { TextColor3 = function(theme) return theme[tone] end })
		function self:SetKind(kind)
			assert(self.Alive, "Control is destroyed")
			assert(({ Success = true, Warning = true, Danger = true, Secondary = true })[kind], "Unknown badge Kind")
			tone, self.StatusKind = kind, kind
			self._window:_Repaint(self)
			return self
		end
		self._render = function() label.Text = self._value; self._layout() end
		self._layout()
		return self
	end
	function M.Progress(section, options)
		local self = M.base(section, "Progress", options, "stack")
		local minimum, maximum = options.Min or 0, options.Max or 100
		assert(C.finite(minimum) and C.finite(maximum) and maximum > minimum, "Progress Max must exceed Min")
		self._normalize = function(value) assert(C.finite(value), "Progress expects a finite number"); return C.clamp(value, minimum, maximum) end
		self._value = self._normalize(options.Default or options.Value or minimum)
		self._noteBelow, self._slotGap = true, 4
		self._slotHeight = function() return 6 end
		local track = C.node(self, "Frame", self._slot, { Size = UDim2.new(1, 0, 0, 3), Position = UDim2.fromOffset(0, 1) }, { BackgroundColor3 = "Track" })
		C.corner(track, 2)
		local fill = C.node(self, "Frame", track, { Size = UDim2.fromScale(0, 1) }, { BackgroundColor3 = "Accent" })
		C.corner(fill, 2)
		local value = C.text(self, self.Frame, "", "Body", "Muted", { Name = "Readout", TextWrapped = false, TextXAlignment = Enum.TextXAlignment.Right })
		self._labelReserve = 96
		self._afterLayout = function()
			local width = math.floor(80 * math.max(1, self._window.TextScale))
			M.readoutLine(self, value, width)
		end
		self._render = function()
			local fraction = (self._value - minimum) / (maximum - minimum)
			fill.Size = UDim2.fromScale(fraction, 1)
			value.Text = tostring(math.floor(fraction * 100 + 0.5)) .. "%"
		end
		self._render(); self._layout()
		return self
	end
	function M.create(section, kind, options)
		options = type(options) == "string" and { Text = options } or options or {}
		local factory = M[kind]
		if kind == "Dropdown" or kind == "Segmented" or kind == "Keybind" then factory = env.require("choice")[kind]
		elseif kind == "ColorPicker" then factory = env.require("color")[kind] end
		local extensions = { NumberInput = "numberinput", TextView = "textview", ItemList = "itemlist",
			ActionGroup = "actiongroup", Callout = "callout", KeyValue = "keyvalue",
			RangeSlider = "rangeslider", Table = "table", Chart = "chart", Log = "log", PlayerDropdown = "players", Stats = "stats",
			SortList = "sortlist", VectorInput = "vectorinput", CodeInput = "codeinput", Tree = "tree" }
		if extensions[kind] then factory = env.require(extensions[kind])[kind] end
		assert(factory, "Unknown control " .. tostring(kind))
		local depends, window = env.require("dependencies"), section._window
		-- Rules are read before anything mounts, so a mistyped Id leaves no row behind.
		local rules, mode = depends.parse(window, options)
		local before = #section.Controls
		local ok, control = pcall(factory, section, options)
		if not ok then
			for index = #section.Controls, before + 1, -1 do section.Controls[index]:Destroy() end
			error(control, 2)
		end
		control._default = C.copy(control._value)
		if window._history then window._history.add(control) end
		control:_ApplyDisabled()
		if rules then depends.attach(control, rules, mode) end
		if control.Id then depends.update(window, control.Id) end
		window:_Filter()
		-- Per-control methods (SetOptions, Press, Focus, Open, ...) live on the
		-- instance; Control's shared methods are elevated once below.
		return C.elevate(control)
	end
	C.elevate(Control)
	return M
end
