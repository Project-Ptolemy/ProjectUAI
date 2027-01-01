-- The keys that do something right now, listed above the game. Keys that are on
-- stand out, and the list follows rebinding, rules and the window's state.
return function(env)
	local C = env.require("core")
	local M, List = {}, {}
	List.__index = List
	local LIMIT = 12
	local places = { Left = { 0, 0.5 }, Right = { 1, 0.5 }, TopLeft = { 0, 0 }, TopRight = { 1, 0 }, BottomLeft = { 0, 1 } }
	function M.new(window, options)
		assert(window.Alive, "Window is destroyed")
		options = options or {}
		assert(type(options) == "table", "KeybindList expects a table")
		assert(options.Place == nil or places[options.Place], "KeybindList Place must be Left, Right, TopLeft, TopRight, or BottomLeft")
		assert(options.Visible == nil or type(options.Visible) == "boolean", "KeybindList Visible must be a boolean")
		if window._keyList then window._keyList:Destroy() end
		local self = setmetatable(C.owner(window), List)
		self.Alive, self.Visible, self.Place, self._rows = true, options.Visible ~= false, options.Place or "Left", {}
		self.Frame = C.node(self, "Frame", window._viewport, { Name = "KeybindList", Active = false, ZIndex = 0, ClipsDescendants = true, Visible = false }, { BackgroundColor3 = "Chrome" })
		C.corner(self.Frame, 7, self)
		self._title = C.text(self, self.Frame, C.truncate(tostring(options.Title or "Keybinds"), 48), "Caption", "Muted", { Name = "ListTitle", TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		self._scope:Add(function()
			self.Alive, self.Visible = false, false
			if window._keyList == self then window._keyList = nil end
		end)
		self._scope:Connect(self.Frame.Destroying, function() self:Destroy() end)
		window._keyList = self
		self._scope:Add(window:OnVisibilityChanged(function() self:_Soon() end))
		for _, name in ipairs({ "Position", "Size" }) do
			self._scope:Connect(window.Frame:GetPropertyChangedSignal(name), function() self:_Soon() end)
		end
		C.reflow(self, function() self:_Update() end)
		return self
	end
	-- Many changes in one frame, such as a loaded profile, redraw it once.
	function List:_Soon()
		if self._queued or not self.Alive then return end
		self._queued = true
		self._scope:Delay(0, function() self._queued = false; self:_Update() end)
	end
	function List:_Collect()
		local found, window, blocked = {}, self._window, env.require("dependencies").blocked
		for _, tab in ipairs(window.Tabs) do
			for _, section in ipairs(tab.Sections) do
				for _, control in ipairs(section.Controls) do
					if control.Kind == "Keybind" and control._value and control.Listed and control.Visible and not control.Disabled and not blocked(control)
						and (window.Visible or control.ActiveWhenHidden) and #found < LIMIT then
						local switch = control.Toggles and window.Controls[control.Toggles]
						found[#found + 1] = { text = control.Text, key = control._value.Name, on = control.Active or switch and switch._value == true or false }
					end
				end
			end
		end
		return found
	end
	function List:_Update()
		if not self.Alive then return end
		local window, rect, scale = self._window, self._window._rect, self._window.TextScale
		local found = self:_Collect()
		-- A phone without a keyboard has no keys to press.
		local shown = self.Visible and #found > 0 and env.services.UserInputService.KeyboardEnabled ~= false
		self.Frame.Visible = shown
		if not shown then return end
		for index = #self._rows + 1, #found do
			local row = { on = false }
			row.name = C.text(self, self.Frame, "", "Body", function(theme) return row.on and theme.Text or theme.Muted end, { Name = "KeyAction_" .. index, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			row.key = C.text(self, self.Frame, "", "Body", function(theme) return row.on and theme.Accent or theme.Muted end, { Name = "KeyName_" .. index, TextWrapped = false, TextXAlignment = Enum.TextXAlignment.Right })
			self._rows[index] = row
		end
		local size, line, limit = 14 * scale, math.ceil(20 * scale), math.max(120, math.min(240 * scale, rect.width * 0.4))
		local keys, names = 0, C.width(self._title.Text, 12 * scale, self._title.Font)
		for index, item in ipairs(found) do
			keys = math.max(keys, C.width(item.key, size, self._rows[index].key.Font) + 2)
			names = math.max(names, C.width(item.text, size, self._rows[index].name.Font) + 2)
		end
		local width = math.min(limit, names + keys + 16 + 24)
		local nameWidth = math.max(1, width - 24 - 16 - keys)
		local y = 8
		self._title.Position, self._title.Size = UDim2.fromOffset(12, y), UDim2.fromOffset(width - 24, math.ceil(16 * scale))
		y = y + math.ceil(16 * scale) + 3
		for index, row in ipairs(self._rows) do
			local item = found[index]
			row.name.Visible, row.key.Visible = item ~= nil, item ~= nil
			if item then
				row.on, row.name.Text, row.key.Text = item.on, item.text, item.key
				row.name.TextColor3, row.key.TextColor3 = item.on and window.Theme.Text or window.Theme.Muted, item.on and window.Theme.Accent or window.Theme.Muted
				row.name.Position, row.name.Size = UDim2.fromOffset(12, y), UDim2.fromOffset(nameWidth, line)
				row.key.Position, row.key.Size = UDim2.fromOffset(width - 12 - keys, y), UDim2.fromOffset(keys, line)
				y = y + line
			end
		end
		local place = places[self.Place]
		self.Frame.AnchorPoint = Vector2.new(place[1], place[2])
		self.Frame.Position = UDim2.fromOffset(rect.x + rect.width * place[1], rect.y + rect.height * place[2] + (place[2] == 0 and 4 or place[2] == 1 and -4 or 0))
		self.Frame.Size = UDim2.fromOffset(width, y + 7)
		-- Half a list behind the window reads as a mistake, so it steps aside.
		local back, front = self.Frame, window.Frame
		local a, b, c, d = back.AbsolutePosition, back.AbsoluteSize, front.AbsolutePosition, front.AbsoluteSize
		if window.Visible and a.X < c.X + d.X and c.X < a.X + b.X and a.Y < c.Y + d.Y and c.Y < a.Y + b.Y then self.Frame.Visible = false end
	end
	function List:SetPlace(value)
		assert(self.Alive, "KeybindList is destroyed")
		assert(places[value], "KeybindList Place must be Left, Right, TopLeft, TopRight, or BottomLeft")
		self.Place = value; self:_Update()
		return self
	end
	function List:SetVisible(value)
		assert(self.Alive, "KeybindList is destroyed")
		assert(type(value) == "boolean", "KeybindList visibility must be a boolean")
		self.Visible = value; self:_Update()
		return self
	end
	function List:Destroy()
		if not self.Alive then return end
		self._scope:Destroy()
		self.Frame:Destroy()
	end
	C.elevate(List)
	return M
end
