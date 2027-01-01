-- Two bounds on one track. The thumb nearest the press moves; the other one holds
-- its place and the two never cross.
return function(env)
	local C = env.require("core")
	local M = {}
	function M.RangeSlider(section, options)
		local controls = env.require("controls")
		local minimum, maximum, step = options.Min or 0, options.Max or 100, options.Step or 1
		local gap = options.MinGap or 0
		assert(C.finite(minimum) and C.finite(maximum) and maximum > minimum, "RangeSlider Max must exceed Min")
		assert(C.finite(step) and step > 0, "RangeSlider Step must be positive")
		assert(C.finite(gap) and gap >= 0 and gap <= maximum - minimum, "RangeSlider MinGap must fit between Min and Max")
		local self = controls.base(section, "RangeSlider", options, "stack")
		local window = self._window
		self._labelReserve, self.Min, self.Max, self.Step = 136, minimum, maximum, step
		self._noteBelow, self._slotGap = true, 1
		self._slotHeight = function() return window.Touch and window.Target or 20 end
		self._slotPull = function() return window.Touch and math.floor((window.Target - 24) / 2) or 0 end
		local function snap(value)
			value = C.clamp(value, minimum, maximum)
			if value == maximum then return maximum end
			return tonumber(string.format("%.10g", C.clamp(minimum + math.floor((value - minimum) / step + 0.5) * step, minimum, maximum)))
		end
		self._normalize = function(value)
			assert(typeof(value) == "table", "RangeSlider expects { low, high }")
			local low, high = value.Low or value[1], value.High or value[2]
			assert(C.finite(low) and C.finite(high), "RangeSlider expects two finite numbers")
			assert(low <= high, "RangeSlider low must not exceed high")
			low, high = snap(low), snap(high)
			assert(high - low >= gap - 1e-9, "RangeSlider bounds must be at least " .. C.display(gap) .. " apart")
			return { Low = low, High = high }
		end
		self._value = self._normalize(options.Default or { minimum, maximum })
		self._encode = function() return { self._value.Low, self._value.High } end
		function self:Get() return self._value.Low, self._value.High end
		function self:SetRange(low, high, silent) return self:Set({ low, high }, silent) end
		local value = C.text(self, self.Frame, "", "Body", "Muted", { Name = "Readout", TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd })
		self._afterLayout = function() controls.readoutLine(self, value, math.floor(132 * math.max(1, window.TextScale))) end
		local hit = controls.input(self, "TextButton", self._slot, { Name = "RangeSlider", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
		C.corner(hit)
		local track = C.node(self, "Frame", hit, { Name = "Track", Position = UDim2.new(0, 0, 0.5, -1), Size = UDim2.new(1, 0, 0, 3) }, { BackgroundColor3 = "Track" })
		C.corner(track, 2)
		local function tone(theme) return self.Disabled and theme.Muted or theme.Accent end
		local fill = C.node(self, "Frame", track, { Name = "Fill" }, { BackgroundColor3 = tone })
		C.corner(fill, 2)
		-- The thumb that arrow keys move keeps a ring while the control has focus.
		local active, focused, thumbs = "High", false, {}
		for _, side in ipairs({ "Low", "High" }) do
			local thumb = C.node(self, "Frame", track, { Name = side .. "Thumb", AnchorPoint = Vector2.new(0.5, 0.5) },
				{ BackgroundColor3 = function(theme) return self.Disabled and theme.Muted or theme.Knob end })
			C.corner(thumb, 10)
			local edge = C.stroke(self, thumb, "Border")
			C.bind(self, edge, {
				Color = function(theme) return focused and active == side and theme.Accent or theme.Border end,
				Transparency = function() return (window._themeName == "Light" or (focused and active == side)) and 0 or 1 end,
				Thickness = function() return focused and active == side and 2 or 1 end,
			})
			thumbs[side] = thumb
		end
		C.reflow(self, function()
			local size = window.Touch and 18 or 12
			for _, thumb in pairs(thumbs) do thumb.Size = UDim2.fromOffset(size, size) end
		end)
		local function share(amount) return (amount - minimum) / (maximum - minimum) end
		self._render = function()
			local low, high = share(self._value.Low), share(self._value.High)
			fill.Position, fill.Size = UDim2.fromScale(low, 0), UDim2.fromScale(high - low, 1)
			thumbs.Low.Position, thumbs.High.Position = UDim2.fromScale(low, 0.5), UDim2.fromScale(high, 0.5)
			value.Text = C.display(self._value.Low) .. " – " .. C.display(self._value.High) .. tostring(options.Suffix or "")
		end
		local function move(side, amount)
			local low, high = self._value.Low, self._value.High
			-- A step that would break the gap stays where it is.
			if side == "Low" then low = math.min(snap(amount), high) else high = math.max(snap(amount), low) end
			if high - low < gap - 1e-9 then
				if side == "Low" then low = snap(high - gap) else high = snap(low + gap) end
				if high - low < gap - 1e-9 then return end
			end
			self:Set({ low, high })
		end
		local function at(input)
			return minimum + C.clamp((input.Position.X - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1) * (maximum - minimum)
		end
		local function commit() if self:_Interactive() then C.call(window, options.OnCommit, self:Get()) end end
		C.pointer(self, hit, function(input)
			if not self:_Interactive() then return false end
			local amount, low, high = at(input), self._value.Low, self._value.High
			if low == high then active = amount < low and "Low" or "High"
			else active = math.abs(amount - low) < math.abs(amount - high) and "Low" or "High" end
			move(active, amount)
			return self:_Interactive()
		end, function(input) if self:_Interactive() then move(active, at(input)) end end, commit,
			{ TouchAxis = "X", CanStart = function() return self:_Interactive() end })
		local function focus(on) focused = on; window:_Repaint(self) end
		self._scope:Connect(hit.SelectionGained, function() focus(true) end)
		self._scope:Connect(hit.SelectionLost, function() focus(false) end)
		self._scope:Connect(hit.InputBegan, function(input)
			if not self:_Interactive() or env.services.UserInputService:GetFocusedTextBox() then return end
			local key, current = input.KeyCode, self._value[active]
			if key == Enum.KeyCode.Return or key == Enum.KeyCode.ButtonA then
				active = active == "Low" and "High" or "Low"
				window:_Repaint(self)
				return
			elseif key == Enum.KeyCode.Left or key == Enum.KeyCode.DPadLeft then move(active, minimum + (math.ceil((current - minimum) / step - 1e-9) - 1) * step)
			elseif key == Enum.KeyCode.Right or key == Enum.KeyCode.DPadRight then move(active, current + step)
			elseif key == Enum.KeyCode.Home then move(active, minimum)
			elseif key == Enum.KeyCode.End then move(active, maximum)
			else return end
			commit()
		end)
		self._render(); self._layout()
		return self
	end
	return M
end
