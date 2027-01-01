return function(env)
	local C = env.require("core")
	local Controls = env.require("controls")
	local Overlays = env.require("overlays")
	local M = {}
	local function array(value, limit)
		assert(type(value) == "table" and #value <= limit, "Expected an array with at most " .. limit .. " entries")
		local count = 0
		for key in pairs(value) do
			assert(type(key) == "number" and key % 1 == 0 and key >= 1 and key <= #value, "Expected consecutive array entries")
			count = count + 1
		end
		assert(count == #value, "Expected consecutive array entries")
	end
	local function parseOptions(values)
		array(values, 500)
		local out, seen = {}, {}
		for index, value in ipairs(values) do
			local item = type(value) == "table" and value or { Value = value, Label = tostring(value) }
			local actual = item.Value
			local kind = type(actual)
			assert(kind == "string" or kind == "boolean" or (kind == "number" and C.finite(actual)), "Option Value must be a string, boolean, or finite number")
			local key = kind .. ":" .. tostring(actual)
			assert(not seen[key], "Duplicate option value: " .. tostring(actual))
			seen[key] = true
			local image = item.Image
			if image ~= nil then
				assert(type(image) == "string" and #image > 0 and #image <= 2048, "Option Image must be a nonempty string of at most 2048 characters")
			end
			out[index] = { Value = actual, Label = tostring(item.Label or actual), Disabled = item.Disabled == true, Image = image }
		end
		return out
	end
	local function find(options, value)
		for _, option in ipairs(options) do if option.Value == value then return option end end
	end
	local function has(list, value)
		for _, item in ipairs(list or {}) do if item == value then return true end end
		return false
	end
	-- A round profile image for player-aware option rows and the closed field.
	-- The image sits over a readable initial, so a headshot still loading -- or
	-- one that never resolves -- keeps stating who the row is. The built-in
	-- rbxthumb:// headshot scheme and any uploaded image URL both work.
	local function initialFor(text)
		local first = tostring(text):match("^[%z\1-\127\194-\244][\128-\191]*")
		return first and C.upper(first) or "?"
	end
	local function avatar(owner, parent, diameter, order)
		local frame = C.node(owner, "Frame", parent, {
			Name = "Avatar", Size = UDim2.fromOffset(diameter, diameter), LayoutOrder = order,
		}, { BackgroundColor3 = "Raised" })
		C.corner(frame, diameter / 2)
		C.stroke(owner, frame, "Subtle")
		local initial = C.text(owner, frame, "?", "Small", "Secondary", {
			Name = "AvatarInitial", Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center,
			TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local photo = C.node(owner, "ImageLabel", frame, {
			Name = "AvatarImage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop,
		})
		C.corner(photo, diameter / 2)
		pcall(function()
			owner._scope:Connect(photo:GetPropertyChangedSignal("IsLoaded"), function()
				initial.Visible = photo.IsLoaded ~= true
			end)
		end)
		local function set(image, label)
			photo.Image = image or ""
			initial.Text = initialFor(label)
			initial.Visible = photo.IsLoaded ~= true
		end
		return frame, set
	end
	local function unknown(value)
		if type(value) == "table" then return "Pass an option's Value, not a table. Only Multi = true takes a list" end
		return "Unknown option: " .. tostring(value)
	end
	local function configure(self, options)
		self.Options = parseOptions(options.Options or {})
		self.Multi = options.Multi == true
		self._normalize = function(value)
			if self.Multi then
				array(value, 500)
				for _, selected in ipairs(value) do assert(find(self.Options, selected), unknown(selected)) end
				local out = {}
				for _, option in ipairs(self.Options) do if has(value, option.Value) then out[#out + 1] = option.Value end end
				return out
			end
			assert(value == nil or find(self.Options, value), unknown(value))
			return value
		end
		self._value = self._normalize(options.Default == nil and (self.Multi and {} or nil) or options.Default)
		self._encode = function()
			if self._value == nil then return { empty = true } end
			return { value = self:Get() }
		end
		self._decode = function(value)
			assert(type(value) == "table", "Invalid saved selection")
			assert((value.empty == true and value.value == nil) or (value.empty == nil and value.value ~= nil), "Invalid saved selection")
			if value.empty == true then return self._normalize(nil) end
			return self._normalize(value.value)
		end
		function self:GetOptions() return C.copy(self.Options) end
		function self:Clear(silent) return self:Set(self.Multi and {} or nil, silent) end
		function self:SetOptions(values, silent)
			assert(self.Alive, "Control is destroyed")
			local parsed = parseOptions(values)
			local nextValue
			if self.Multi then
				nextValue = {}
				for _, option in ipairs(parsed) do if has(self._value, option.Value) then nextValue[#nextValue + 1] = option.Value end end
			elseif find(parsed, self._value) then nextValue = self._value end
			self:_CancelInteraction()
			self.Options = parsed
			-- Reset must keep working once an option it returned to is gone.
			if self.Multi then
				local default = {}
				for _, option in ipairs(parsed) do if has(self._default, option.Value) then default[#default + 1] = option.Value end end
				self._default = default
			elseif self._default ~= nil and not find(parsed, self._default) then self._default = nil end
			self:Set(nextValue, silent)
			if self.Alive and self._rebuild then self._rebuild() end
			return self
		end
	end
	function M.Dropdown(section, options)
		local self = Controls.base(section, "Dropdown", options, "inline", 220)
		configure(self, options)
		local button, label, refresh = Controls.action(self, "", "Field")
		button.Name = "Dropdown"
		label.TextXAlignment = Enum.TextXAlignment.Left
		local hint = C.icon(self, button, "chevron", "Muted", 12)
		hint.Position, hint.AnchorPoint = UDim2.new(1, -8, 0.5, 0), Vector2.new(1, 0.5)
		-- The closed field shows the selected profile image at its start, so a
		-- player target reads as a face and a name rather than a name alone.
		local fieldAvatarSize = math.max(16, math.min(24, self._window.Target - 10))
		local fieldAvatar, setFieldAvatar = avatar(self, button, fieldAvatarSize, 0)
		fieldAvatar.AnchorPoint, fieldAvatar.Position = Vector2.new(0, 0.5), UDim2.new(0, 6, 0.5, 0)
		fieldAvatar.Visible = false
		local paintMenu
		self._render = function()
			local captions, image, caption = {}, nil, nil
			for _, option in ipairs(self.Options) do
				if (self.Multi and has(self._value, option.Value)) or (not self.Multi and self._value == option.Value) then
					captions[#captions + 1] = option.Label
					if not image and option.Image then image, caption = option.Image, option.Label end
				end
			end
			label.Text = #captions == 0 and (options.Placeholder or "Select an option") or (#captions > 2 and tostring(#captions) .. " selected" or table.concat(captions, ", "))
			if image then
				fieldAvatar.Visible = true
				setFieldAvatar(image, caption)
				label.Position, label.Size = UDim2.fromOffset(6 + fieldAvatarSize + 7, 0), UDim2.new(1, -(6 + fieldAvatarSize + 7) - 26, 1, 0)
			else
				fieldAvatar.Visible = false
				label.Position, label.Size = UDim2.fromOffset(8, 0), UDim2.new(1, -34, 1, 0)
			end
			refresh()
			if paintMenu then paintMenu() end
		end
		function self:Open()
			if not self:_Interactive() then return nil end
			local target = self._window.Target
			-- A short list is quicker to read than to search.
			local searchable = options.Searchable == true or (options.Searchable ~= false and #self.Options > 8)
			local bodyHeight = #self.Options > 0 and (#self.Options * (target + 2) - 2) or target
			if searchable then bodyHeight = bodyHeight + target + 2 end
			local panel = Overlays.panel(self._window, {
				Title = self.Text, Anchor = button, Control = self, Width = button.AbsoluteSize.X, SheetWidth = 340, Popover = true,
				BodyHeight = bodyHeight,
				Actions = self.Multi, OnClose = function() paintMenu = nil end,
			})
			local search = C.node(panel, "TextBox", panel.Body, {
				Name = "SearchOptions", Text = "", PlaceholderText = "Search options", Font = C.Font, TextSize = 14,
				ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, self._window.Target), LayoutOrder = 0,
			}, { BackgroundColor3 = "Input", TextColor3 = "Text", PlaceholderColor3 = "Muted", TextSize = function() return math.floor(14 * self._window.TextScale + 0.5) end })
			C.corner(search); C.pad(search, 8, 0); C.fieldBorder(panel, search)
			search.Visible = searchable
			local rows = {}
			for index, option in ipairs(self.Options) do
				local row = C.node(panel, "TextButton", panel.Body, { Name = "Option_" .. index, Size = UDim2.new(1, 0, 0, self._window.Target), LayoutOrder = index, Selectable = not option.Disabled })
				C.corner(row)
				local refreshRow = C.selection(panel, row, function()
					return self.Multi and has(self._value, option.Value) or (not self.Multi and self._value == option.Value)
				end, function() return not option.Disabled end, "Surface")
				local labelLeft = 8
				if option.Image then
					local rowAvatar = math.min(28, self._window.Target - 8)
					local avatarFrame, setAvatar = avatar(panel, row, rowAvatar, 0)
					avatarFrame.AnchorPoint, avatarFrame.Position = Vector2.new(0, 0.5), UDim2.new(0, 6, 0.5, 0)
					setAvatar(option.Image, option.Label)
					labelLeft = 6 + rowAvatar + 8
				end
				local rowLabel = C.text(panel, row, option.Label, "Body", option.Disabled and "Muted" or "Text", {
					Name = "OptionLabel", Position = UDim2.fromOffset(labelLeft, 0), Size = UDim2.new(1, -(labelLeft + 28), 1, 0),
					TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
				})
				local check = C.icon(panel, row, "check", "Accent", 12)
				check.Position, check.AnchorPoint = UDim2.new(1, -8, 0.5, 0), Vector2.new(1, 0.5)
				rows[#rows + 1] = { row = row, check = check, option = option, label = rowLabel, labelLeft = labelLeft, refresh = refreshRow }
				panel._scope:Connect(row.Activated, function()
					if option.Disabled or not self.Alive then return end
					if self.Multi then
						local nextValue = self:Get()
						if has(nextValue, option.Value) then
							for valueIndex, value in ipairs(nextValue) do if value == option.Value then table.remove(nextValue, valueIndex); break end end
						else nextValue[#nextValue + 1] = option.Value end
						self:Set(nextValue)
					else self:Set(option.Value); panel:Close() end
				end)
			end
			local empty = C.text(panel, panel.Body, "No matching options", "Body", "Muted", { Name = "EmptyOptions", Size = UDim2.new(1, 0, 0, target), LayoutOrder = #rows + 1, Visible = #rows == 0 })
			local function layoutRows()
				for _, item in ipairs(rows) do
					local reserve = 28
					item.label.Size = UDim2.new(1, -(item.labelLeft + reserve), 1, 0)
					item.label.TextWrapped = self._window.Touch
					local height = self._window.Target
					if self._window.Touch then
						height = math.max(height, math.min(height * 3, C.measure(item.option.Label, 14 * self._window.TextScale, panel.Width - panel.Pad * 2 - item.labelLeft - reserve, item.label.Font) + 16))
					end
					item.row.Size = UDim2.new(1, 0, 0, height)
				end
			end
			paintMenu = function()
				if panel.Closed then return end
				local count, query = 0, C.lower(search.Text)
				for _, item in ipairs(rows) do
					item.row.Visible = query == "" or C.lower(item.option.Label):find(query, 1, true) ~= nil
					if item.row.Visible then count = count + 1 end
					local selected = self.Multi and has(self._value, item.option.Value) or (not self.Multi and self._value == item.option.Value)
					item.check.Visible = selected
					item.refresh()
				end
				empty.Visible = count == 0
				layoutRows()
			end
			panel._scope:Connect(search:GetPropertyChangedSignal("Text"), function()
				paintMenu()
				panel.Body.CanvasPosition = Vector2.new(0, 0)
			end)
			local done
			if self.Multi then
				done = C.node(panel, "TextButton", panel.Actions, { Name = "Done", Size = UDim2.fromScale(1, 1) })
				C.corner(done); C.feedback(panel, done, "Primary")
				C.text(panel, done, "Done", "Bar", "OnPrimary", { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
				panel._scope:Connect(done.Activated, function() panel:Close() end)
			end
			panel.OnLayout = function(width)
				local pinned = self._window.Touch and search.Visible and panel.Body.Size.Y.Offset >= self._window.Target * 2 + 28
				search.Parent = pinned and panel.Frame or panel.Body
				search.Size = UDim2.new(1, pinned and -panel.Pad * 2 or 0, 0, self._window.Target)
				search.Position = pinned and UDim2.fromOffset(panel.Pad, panel.HeaderHeight + 8) or UDim2.fromOffset(0, 0)
				if pinned then
					local reserved = self._window.Target + 12
					panel.Body.Position = UDim2.fromOffset(0, panel.HeaderHeight + reserved)
					panel.Body.Size = UDim2.fromOffset(width, math.max(0, panel.Body.Size.Y.Offset - reserved))
				end
				if done then done.Size = UDim2.new(1, 0, 0, self._window.Target) end
				layoutRows()
			end
			self._window:_Layout()
			paintMenu()
			for _, item in ipairs(rows) do if not item.option.Disabled then panel:Focus(item.row); break end end
			return panel
		end
		self._scope:Connect(button.Activated, function() self:Open() end)
		self._render()
		return self
	end
	function M.Segmented(section, options)
		assert(not options.Multi, "Segmented is single-select")
		assert(type(options.Options) == "table" and #options.Options > 0 and #options.Options <= 8, "Segmented expects 1-8 options")
		local self = Controls.base(section, "Segmented", options, "stack")
		configure(self, options)
		if self._value == nil then
			for _, option in ipairs(self.Options) do if not option.Disabled then self._value = option.Value; break end end
		end
		local rows, childScope = {}, nil
		C.bind(self, self._slot, { BackgroundColor3 = "Input" })
		self._slot.BackgroundTransparency = 0
		C.corner(self._slot, nil, self)
		self._render = function()
			for _, item in ipairs(rows) do
				item.refresh()
			end
		end
		local function cellHeight() return self._window.Touch and self._window.Target or self._window.Target - 4 end
		self._noteBelow = true
		self._slotHeight = function()
			local width = math.max(1, section:_Width())
			local columns = math.max(1, math.min(#rows, math.floor(width / (100 * self._window.TextScale))))
			return math.ceil(#rows / columns) * (cellHeight() + 2) + 2
		end
		self._afterLayout = function(width)
			local columns = math.max(1, math.min(#rows, math.floor(width / (100 * self._window.TextScale))))
			local cellWidth, height = (width - 4 - (columns - 1) * 2) / columns, cellHeight()
			for index, item in ipairs(rows) do
				item.button.Size = UDim2.fromOffset(cellWidth, height)
				item.button.Position = UDim2.fromOffset(2 + ((index - 1) % columns) * (cellWidth + 2), 2 + math.floor((index - 1) / columns) * (height + 2))
			end
		end
		self._rebuild = function()
			if childScope then childScope._scope:Destroy() end
			for _, item in ipairs(rows) do item.button:Destroy() end
			rows, self._inputs = {}, {}
			childScope = C.owner(self._window, self._scope)
			for index, option in ipairs(self.Options) do
				local button = Controls.input(self, "TextButton", self._slot, { Name = "Segment_" .. index })
				C.corner(button)
				local refreshChoice = C.selection(childScope, button, function() return option.Value == self._value end, function() return not self.Disabled and not option.Disabled end)
				local function tone(theme) return (self.Disabled or option.Disabled) and theme.Disabled or option.Value == self._value and theme.Text or theme.Secondary end
				local caption = C.text(childScope, button, option.Label, "Body", tone, { Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 1, 0), TextXAlignment = Enum.TextXAlignment.Center })
				childScope._scope:Connect(button.Activated, function() if self:_Interactive() and not option.Disabled then self:Set(option.Value) end end)
				rows[#rows + 1] = { button = button, option = option, refresh = function() refreshChoice(); caption.TextColor3 = tone(self._window.Theme) end }
			end
			self._layout(); self._render(); self:_ApplyDisabled()
		end
		local setOptions = self.SetOptions
		function self:SetOptions(values, silent)
			assert(type(values) == "table" and #values > 0 and #values <= 8, "Segmented expects 1-8 options")
			return setOptions(self, values, silent)
		end
		self._rebuild()
		return self
	end
	function M.Keybind(section, options)
		local mode = options.Mode or "Press"
		assert(mode == "Press" or mode == "Hold" or mode == "Toggle", "Keybind Mode must be Press, Hold, or Toggle")
		local self = Controls.base(section, "Keybind", options, "inline", 112)
		self._callback = options.OnChanged
		assert(options.Toggles == nil or type(options.Toggles) == "string", "Keybind Toggles must be a toggle's Id")
		self.Mode, self.Active = mode, false
		self.Toggles, self.ActiveWhenHidden, self.Listed = options.Toggles, options.ActiveWhenHidden == true, options.Listed ~= false
		self._normalize = function(value)
			if value == nil or value == false or value == "None" then return nil end
			if type(value) == "string" then
				local ok, key = pcall(function() return Enum.KeyCode[value] end)
				assert(ok and key, "Unknown key: " .. value)
				value = key
			end
			assert(typeof(value) == "EnumItem" and tostring(value):find("Enum.KeyCode.", 1, true) == 1, "Keybind expects an Enum.KeyCode")
			if value == Enum.KeyCode.Unknown then return nil end
			assert(value ~= self._window.ToggleKey, "Key is reserved for showing the window; choose another key")
			return value
		end
		self._value = self._normalize(options.Default)
		self._encode = function() return self._value and self._value.Name or false end
		self._decode = self._normalize
		local button, label, refresh = Controls.action(self, "", "Field")
		button.Name = "Keybind"
		local capture, pressed
		self._render = function() label.Text = capture and "Press a key…" or (self._value and self._value.Name or "Not set"); refresh() end
		local function activate(active)
			self.Active = active
			self._window:_KeysChanged()
			C.call(self._window, options.Callback, active, self._value)
		end
		local function release()
			pressed = false
			if self.Active then activate(false) end
		end
		self._cancel = function()
			if self._window._capture == capture then self._window._capture = nil end
			if self._window._captureControl == self then self._window._captureControl = nil end
			capture = nil
			release()
			if self.Alive then self._render() end
		end
		local setter = self.Set
		function self:Set(value, silent)
			local normalized = self._normalize(value)
			self._cancel()
			return setter(self, normalized, silent)
		end
		self._restore = function(value)
			local active, previous = self.Active, self._value
			self.Active, pressed = false, false
			self._cancel()
			setter(self, value, true)
			if active then return function() C.call(self._window, options.Callback, false, previous) end end
		end
		local binding = { release = release }
		binding.began = function(input)
			if not self.Alive or self.Disabled or not self.Visible or not self._value or pressed then return end
			if not self._window.Visible and not options.ActiveWhenHidden then return end
			if input.KeyCode ~= self._value then return end
			pressed = true
			if options.Toggles then
				local switch = self._window.Controls[options.Toggles]
				if switch and type(switch._value) == "boolean" and not switch.Disabled and not env.require("dependencies").blocked(switch) then switch:Set(not switch._value) end
				if not self.Alive then return end
			end
			if mode == "Toggle" then activate(not self.Active)
			elseif mode == "Hold" then activate(true)
			else C.call(self._window, options.Callback, true, self._value) end
		end
		binding.ended = function(input)
			if input.KeyCode == self._value then
				pressed = false
				if mode == "Hold" and self.Active then activate(false) end
			end
		end
		self._window._keys[binding] = true
		self._scope:Add(function() self._cancel(); self._window._keys[binding] = nil end)
		self._scope:Connect(button.Activated, function()
			if not self:_Interactive() then return end
			if capture then self._cancel(); return end
			self._window:_CancelCapture()
			self._window:_ReleaseKeys()
			capture = function(input)
				local key = input.KeyCode
				if key == Enum.KeyCode.Escape or key == Enum.KeyCode.ButtonB then self._cancel(); return end
				if key == Enum.KeyCode.Unknown then return end
				local nextValue = key
				if key == Enum.KeyCode.Backspace or key == Enum.KeyCode.Delete then nextValue = nil end
				local ok, why = pcall(function() self:Set(nextValue) end)
				if not ok then self._window:Notify({ Title = "Choose another key", Content = tostring(why), Kind = "Warning" }) end
			end
			self._window._capture = capture
			self._window._captureControl = self
			self._render()
		end)
		self._render()
		return self
	end
	return M
end
