-- A small status readout above the game. It stays while its window is
-- minimized, takes no input, and repaints only when a value really changed.
return function(env)
	local C = env.require("core")
	local M, Hud = {}, {}
	Hud.__index = Hud
	local LIMIT = 6
	local tones = { Success = "Success", Warning = "Warning", Danger = "Danger", Info = "Accent" }
	-- Anchor and edge for each place. Notifications own the bottom right corner.
	local places = { Top = { 0.5, 0 }, TopLeft = { 0, 0 }, TopRight = { 1, 0 }, Bottom = { 0.5, 1 }, BottomLeft = { 0, 1 } }
	local function text(value, limit, label)
		assert(type(value) == "string" or type(value) == "boolean" or C.finite(value), label .. " must be a string, boolean, or finite number")
		return C.truncate(C.display(value), limit)
	end
	local function tone(kind)
		assert(kind == nil or tones[kind], "HUD Kind must be Success, Warning, Danger, or Info")
		return tones[kind] or "Text"
	end
	function M.new(window, options)
		assert(window.Alive, "Window is destroyed")
		options = options or {}
		assert(type(options) == "table", "Hud expects a table")
		local items = options.Items or {}
		assert(type(items) == "table" and #items <= LIMIT, "Hud accepts at most " .. LIMIT .. " items")
		assert(options.Visible == nil or type(options.Visible) == "boolean", "HUD Visible must be a boolean")
		assert(options.Place == nil or places[options.Place], "HUD Place must be Top, TopLeft, TopRight, Bottom, or BottomLeft")
		local seen, parsed = {}, {}
		for index, item in ipairs(items) do
			assert(type(item) == "table" and type(item.Key) == "string" and #item.Key > 0 and #item.Key <= 32, "HUD items need a Key of 1-32 characters")
			assert(not seen[item.Key], "Duplicate HUD Key: " .. item.Key)
			seen[item.Key] = true
			parsed[index] = { item.Key, text(item.Value == nil and "" or item.Value, 64, "HUD Value"), tone(item.Kind) }
		end
		local detail = text(options.Detail or "", 160, "HUD Detail")
		if window._hud then window._hud:Destroy() end
		local self = setmetatable(C.owner(window), Hud)
		self.Alive, self.Visible, self._items = true, options.Visible ~= false, {}
		self.Place = options.Place or "Top"
		self.Frame = C.node(self, "Frame", window._viewport, {
			Name = "Hud", Active = false, AnchorPoint = Vector2.new(0.5, 0), ZIndex = 0, ClipsDescendants = true,
		}, { BackgroundColor3 = "Chrome" })
		C.corner(self.Frame, 7, self)
		self._detail = C.text(self, self.Frame, detail, "Caption", "Muted", {
			Name = "HudDetail", TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
		})
		self._scope:Add(function()
			self.Alive, self.Visible = false, false
			if window._hud == self then window._hud = nil end
		end)
		self._scope:Connect(self.Frame.Destroying, function() self:Destroy() end)
		window._hud = self
		for _, item in ipairs(parsed) do self:_Add(item[1], item[2], item[3]) end
		C.reflow(self, function() self:_Place() end)
		return self
	end
	function Hud:_Add(key, value, color)
		local item = { key = key, tone = color }
		item.scope = { _window = self._window, _scope = C.scope(self._scope) }
		item.label = C.text(item.scope, self.Frame, key, "Body", "Muted", { Name = "HudKey", TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		item.value = C.text(item.scope, self.Frame, value, "Body", function(theme) return theme[item.tone] end, {
			Name = "HudValue", TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
		})
		C.bind(item.scope, item.value, { Font = function() return env.require("typography").font(self._window.Typography, "Bar") end })
		self._items[#self._items + 1] = item
		return item
	end
	-- Rows are measured here instead of left to a native list layout, so the
	-- pill hugs its text and wraps whole pairs on a narrow phone.
	function Hud:_Place()
		if not self.Alive then return end
		local window, rect = self._window, self._window._rect
		local scale = window.TextScale
		local size, line = 14 * scale, math.ceil(19 * scale)
		local limit = math.max(1, math.min(480 * math.max(1, scale), rect.width) - 28)
		local rows, row = {}, nil
		for _, item in ipairs(self._items) do
			local keyWidth = math.min(limit, C.width(item.key, size, item.label.Font) + 3)
			local valueWidth = math.min(math.max(0, limit - keyWidth - 5), C.width(item.value.Text, size, item.value.Font) + 3)
			local width = keyWidth + (valueWidth > 0 and 5 + valueWidth or 0)
			if not row or row.width + 16 + width > limit then row = { width = -16 }; rows[#rows + 1] = row end
			row[#row + 1] = { item, row.width + 16, keyWidth, valueWidth }
			row.width = row.width + 16 + width
		end
		local detailWidth = self._detail.Text ~= "" and math.min(limit, C.width(self._detail.Text, 12 * scale, self._detail.Font) + 3) or 0
		local inner = detailWidth
		for _, placed in ipairs(rows) do inner = math.max(inner, placed.width) end
		local y = 7
		for _, placed in ipairs(rows) do
			local left = 14 + math.floor((inner - placed.width) / 2)
			for _, cell in ipairs(placed) do
				cell[1].label.Position, cell[1].label.Size = UDim2.fromOffset(left + cell[2], y), UDim2.fromOffset(cell[3], line)
				cell[1].value.Position, cell[1].value.Size = UDim2.fromOffset(left + cell[2] + cell[3] + 5, y), UDim2.fromOffset(cell[4], line)
			end
			y = y + line
		end
		self._detail.Visible = detailWidth > 0
		if detailWidth > 0 then
			self._detail.Position, self._detail.Size = UDim2.fromOffset(14, y), UDim2.fromOffset(inner, math.ceil(16 * scale))
			y = y + math.ceil(16 * scale)
		end
		local place = places[self.Place]
		local inset = place[1] == 0 and rect.x or place[1] == 1 and -rect.x or 0
		self.Frame.AnchorPoint = Vector2.new(place[1], place[2])
		self.Frame.Position = UDim2.new(place[1], inset, 0, place[2] == 0 and rect.y + 4 or rect.y + rect.height - 4)
		self.Frame.Size = UDim2.fromOffset(inner + 28, y + 7)
		self.Frame.Visible = self.Visible and inner > 0
	end
	function Hud:Set(key, value, kind)
		assert(self.Alive, "HUD is destroyed")
		assert(type(key) == "string" and #key > 0 and #key <= 32, "HUD Key must contain 1-32 characters")
		local caption, color = text(value, 64, "HUD Value"), tone(kind)
		local item
		for _, candidate in ipairs(self._items) do if candidate.key == key then item = candidate; break end end
		if not item then
			assert(#self._items < LIMIT, "Hud accepts at most " .. LIMIT .. " items")
			self:_Add(key, caption, color)
			self:_Place()
			return self
		end
		if item.tone ~= color then
			item.tone = color
			item.value.TextColor3 = self._window.Theme[color]
		end
		if item.value.Text ~= caption then
			item.value.Text = caption
			self:_Place()
		end
		return self
	end
	function Hud:Remove(key)
		assert(self.Alive, "HUD is destroyed")
		for index, item in ipairs(self._items) do
			if item.key == key then
				table.remove(self._items, index)
				item.scope._scope:Destroy()
				item.label:Destroy(); item.value:Destroy()
				self:_Place()
				return true
			end
		end
		return false
	end
	function Hud:SetDetail(value)
		assert(self.Alive, "HUD is destroyed")
		local caption = text(value == nil and "" or value, 160, "HUD Detail")
		if self._detail.Text ~= caption then self._detail.Text = caption; self:_Place() end
		return self
	end
	function Hud:SetPlace(value)
		assert(self.Alive, "HUD is destroyed")
		assert(places[value], "HUD Place must be Top, TopLeft, TopRight, Bottom, or BottomLeft")
		if self.Place ~= value then self.Place = value; self:_Place() end
		return self
	end
	function Hud:SetVisible(value)
		assert(self.Alive, "HUD is destroyed")
		assert(type(value) == "boolean", "HUD visibility must be a boolean")
		if self.Visible ~= value then self.Visible = value; self:_Place() end
		return self
	end
	function Hud:Destroy()
		if not self.Alive then return end
		self._scope:Destroy()
		self.Frame:Destroy()
	end
	C.elevate(Hud)
	return M
end
