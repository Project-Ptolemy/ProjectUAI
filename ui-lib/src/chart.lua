-- A small live chart of one measure. The heading names the series and its newest
-- value, so the plot itself needs no legend; pointing at it reads any sample.
return function(env)
	local C = env.require("core")
	local M = {}
	function M.Chart(section, options)
		local style = options.Style or "Line"
		assert(style == "Line" or style == "Bars", "Chart Style must be Line or Bars")
		assert(options.Min == nil or C.finite(options.Min), "Chart Min must be finite")
		assert(options.Max == nil or C.finite(options.Max), "Chart Max must be finite")
		assert(options.Min == nil or options.Max == nil or options.Max > options.Min, "Chart Max must exceed Min")
		local capacity = math.floor(C.number(options.Capacity, 60, 2, 120))
		local self = env.require("controls").base(section, "Chart", options, "stack")
		local window, suffix = self._window, tostring(options.Suffix or "")
		self.Persist, self._labelReserve, self.Capacity = false, 116, capacity
		local function parse(values)
			assert(type(values) == "table", "Chart expects an array of numbers")
			for key in pairs(values) do assert(type(key) == "number" and key >= 1 and key <= #values and key == math.floor(key), "Chart values must be an array") end
			local result = {}
			for index = math.max(1, #values - capacity + 1), #values do
				assert(C.finite(values[index]), "Chart values must be finite numbers")
				result[#result + 1] = values[index]
			end
			return result
		end
		self._value = parse(options.Values or options.Default or {})
		local value = C.text(self, self.Frame, "", "Body", "Muted", { Name = "Readout", TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd })
		local plot = C.node(self, "TextButton", self._slot, { Name = "Plot", BackgroundTransparency = 1, Selectable = false, ClipsDescendants = true })
		local floor = C.node(self, "Frame", self._slot, { Name = "Baseline" }, { BackgroundColor3 = "Subtle" })
		local low = C.text(self, self._slot, "", "Small", "Muted", { Name = "Low", TextWrapped = false })
		local high = C.text(self, self._slot, "", "Small", "Muted", { Name = "High", TextWrapped = false, TextXAlignment = Enum.TextXAlignment.Right })
		-- Roblox does not clip rotated frames, so a sloping line would show past the
		-- edge of a scrolled page. A canvas group draws them on its own surface.
		local surface = style == "Line" and C.node(self, "CanvasGroup", plot, { Name = "Lines", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }) or plot
		local cursor = C.node(self, "Frame", surface, { Name = "Cursor", Visible = false }, { BackgroundColor3 = "Border" })
		-- The surface ring keeps the newest point apart from the line under it.
		local dot = C.node(self, "Frame", surface, { Name = "Point", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(8, 8), ZIndex = 3, Visible = false },
			{ BackgroundColor3 = "Accent" })
		C.corner(dot, 4)
		C.stroke(self, dot, "Canvas").Thickness = 2
		local marks, pointed, width, height, queued = {}, nil, 1, 1, false
		local function format(number)
			if options.Format then
				local ok, text = pcall(options.Format, number)
				if ok and type(text) == "string" then return C.truncate(text, 64) end
			end
			return C.display(tonumber(string.format("%.4g", number))) .. suffix
		end
		assert(options.Format == nil or type(options.Format) == "function", "Chart Format must be a function")
		local function mark(index)
			if not marks[index] then
				marks[index] = C.node(self, "Frame", surface, { Name = "Mark_" .. index, AnchorPoint = style == "Line" and Vector2.new(0.5, 0.5) or Vector2.new(0, 0), ZIndex = 2 },
					{ BackgroundColor3 = function(theme) return self.Disabled and theme.Muted or theme.Accent end })
				if style == "Line" then C.corner(marks[index], 1) end
			end
			return marks[index]
		end
		local function draw()
			queued = false
			if not self.Alive then return end
			local points = self._value
			local least, most = math.huge, -math.huge
			for _, point in ipairs(points) do least, most = math.min(least, point), math.max(most, point) end
			low.Text = #points > 0 and "Low " .. format(least) or ""
			high.Text = #points > 0 and "High " .. format(most) or ""
			-- Bars measure from zero, so their lengths stay comparable.
			if style == "Bars" then least, most = math.min(0, least), math.max(0, most) end
			local bottom, top = options.Min or least, options.Max or most
			if #points == 0 then bottom, top = 0, 1 end
			if top <= bottom then bottom, top = bottom - (options.Min and 0 or 1), top + 1 end
			if top <= bottom then top = bottom + 1 end
			local inset = style == "Line" and 5 or 0
			local function y(point) return inset + (1 - C.clamp((point - bottom) / (top - bottom), 0, 1)) * (height - inset * 2) end
			local used, spot = 0, pointed and C.clamp(pointed, 1, #points) or #points
			local step
			if style == "Line" then
				-- A chart still filling keeps its scale and grows from the left.
				step = (width - inset * 2) / (capacity - 1)
				for index = 1, #points - 1 do
					local x1, y1, x2, y2 = inset + (index - 1) * step, y(points[index]), inset + index * step, y(points[index + 1])
					local line = mark(index)
					line.Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2)
					line.Size = UDim2.fromOffset(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) + 1, 2)
					line.Rotation = math.deg(math.atan2(y2 - y1, x2 - x1))
					line.Visible, used = true, index
				end
			else
				step = width / capacity
				local zero, thick = y(C.clamp(0, bottom, top)), math.max(1, step - 2)
				for index, point in ipairs(points) do
					local bar, edge = mark(index), y(point)
					bar.Position = UDim2.fromOffset((index - 1) * step, math.min(edge, zero))
					bar.Size = UDim2.fromOffset(thick, math.max(1, math.abs(zero - edge)))
					bar.BackgroundTransparency = pointed and index ~= spot and 0.5 or 0
					bar.Visible, used = true, index
				end
			end
			for index = used + 1, #marks do marks[index].Visible = false end
			self._step, self._inset0 = step, inset
			if #points == 0 then
				value.Text, dot.Visible, cursor.Visible = tostring(options.EmptyText or "No data yet"), false, false
				return
			end
			value.Text = format(points[spot])
			value.TextColor3 = window.Theme[pointed and "Text" or "Muted"]
			dot.Visible = style == "Line"
			dot.Position = UDim2.fromOffset(inset + (spot - 1) * step, y(points[spot]))
			cursor.Visible = pointed ~= nil and style == "Line"
			cursor.Position, cursor.Size = UDim2.fromOffset(math.floor(inset + (spot - 1) * step), 0), UDim2.new(0, 1, 1, 0)
		end
		-- Several samples in one frame draw once.
		local function redraw()
			if queued then return end
			queued = true
			task.defer(function() C.reclaim(); draw() end)
		end
		self._slotHeight = function()
			height = math.floor(window.Target * C.number(options.Lines, 2, 1, 8))
			return height + 1 + math.ceil(18 * window.TextScale)
		end
		self._slotGap = 4
		self._afterLayout = function(available)
			width = available
			plot.Size = UDim2.fromOffset(width, height)
			floor.Position, floor.Size = UDim2.fromOffset(0, height), UDim2.fromOffset(width, 1)
			local caption = math.ceil(16 * window.TextScale)
			low.Position, low.Size = UDim2.fromOffset(0, height + 3), UDim2.new(0.5, -4, 0, caption)
			high.Position, high.Size = UDim2.new(0.5, 4, 0, height + 3), UDim2.new(0.5, -4, 0, caption)
			env.require("controls").readoutLine(self, value, math.floor(112 * math.max(1, window.TextScale)))
			draw()
		end
		self._render = draw
		function self:Set(values)
			assert(self.Alive, "Control is destroyed")
			self._value = parse(values)
			redraw()
			return self
		end
		function self:Push(number)
			assert(self.Alive, "Control is destroyed")
			assert(C.finite(number), "Chart values must be finite numbers")
			self._value[#self._value + 1] = number
			if #self._value > capacity then
				table.remove(self._value, 1)
				-- The sample under the pointer moves on with the data.
				if pointed then pointed = math.max(1, pointed - 1) end
			end
			redraw()
			return self
		end
		function self:Clear() return self:Set({}) end
		local function point(input)
			if #self._value == 0 or not self._step then return end
			local x = input.Position.X - plot.AbsolutePosition.X
			local index = style == "Line" and math.floor((x - self._inset0) / self._step + 0.5) + 1 or math.floor(x / self._step) + 1
			index = C.clamp(index, 1, #self._value)
			if index ~= pointed then pointed = index; draw() end
		end
		local function leave() if pointed then pointed = nil; draw() end end
		self._cancel = leave
		self._scope:Connect(plot.InputChanged, function(input)
			if input.UserInputType == Enum.UserInputType.MouseMovement and self:_Interactive() then point(input) end
		end)
		self._scope:Connect(plot.MouseLeave, leave)
		C.pointer(self, plot, function(input)
			if input.UserInputType ~= Enum.UserInputType.Touch then return false end
			point(input)
			local gesture = window._gesture
			local release = gesture.release
			gesture.release = function() release(); leave() end
		end, point, nil, { TouchAxis = "X", CanStart = function() return self:_Interactive() end })
		self._layout()
		return self
	end
	return M
end
