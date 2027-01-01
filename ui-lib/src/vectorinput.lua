-- A position or offset: one number field per axis, edited as a single value.
return function(env)
	local C = env.require("core")
	local M = {}
	local AXES = { "X", "Y", "Z" }
	function M.VectorInput(section, options)
		local controls = env.require("controls")
		local default = options.Default == nil and Vector3.new(0, 0, 0) or options.Default
		local kind = typeof(default)
		assert(kind == "Vector3" or kind == "Vector2", "VectorInput Default must be a Vector3 or Vector2")
		local count, step = kind == "Vector3" and 3 or 2, options.Step
		assert(step == nil or C.finite(step) and step > 0, "VectorInput Step must be positive")
		for _, name in ipairs({ "Min", "Max" }) do assert(options[name] == nil or C.finite(options[name]), "VectorInput " .. name .. " must be a finite number") end
		local low, high = options.Min or -math.huge, options.Max or math.huge
		assert(high >= low, "VectorInput Max must not be below Min")
		local self = controls.base(section, "VectorInput", options, "inline", count * 84)
		local window, fields = self._window, {}
		-- Three numbers beside a label need more room than one.
		self._stackWidth = count * 140
		local function parts(value)
			if typeof(value) == kind then return count == 3 and { value.X, value.Y, value.Z } or { value.X, value.Y } end
			assert(typeof(value) == "table" and #value == count, "VectorInput expects a " .. kind .. " or " .. count .. " numbers")
			return { value[1], value[2], value[3] }
		end
		self._normalize = function(value)
			local list = parts(value)
			for index = 1, count do
				local number = list[index]
				assert(C.finite(number), "VectorInput expects finite numbers")
				if step then number = tonumber(string.format("%.10g", math.floor(number / step + 0.5) * step)) end
				list[index] = C.clamp(number, low, high)
			end
			return count == 3 and Vector3.new(list[1], list[2], list[3]) or Vector2.new(list[1], list[2])
		end
		self._encode = function() return parts(self._value) end
		self._value = self._normalize(default)
		-- Long decimals are shown short but never rounded by looking at them: only an
		-- axis whose text was edited is written back.
		local function shown(number) return C.display(tonumber(string.format("%.3f", number))) end
		for index = 1, count do
			local axis = AXES[index]
			local field = controls.input(self, "TextBox", self._slot, { Name = "Axis" .. axis, ClearTextOnFocus = false, Font = C.Font,
				TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, ClipsDescendants = true })
			C.bind(self, field, { BackgroundColor3 = "Input", TextSize = function() return math.floor(14 * window.TextScale + 0.5) end,
				TextColor3 = function(theme) return self.Disabled and theme.Disabled or theme.Text end })
			C.corner(field); C.fieldBorder(self, field)
			local pad = C.pad(field, 8, 0)
			local name = C.text(self, self._slot, axis, "Caption", "Muted", { Name = "AxisName", TextWrapped = false, ZIndex = 2 })
			fields[index] = { field = field, pad = pad, name = name }
			self._scope:Connect(field.FocusLost, function(entered)
				if field.Text == fields[index].text or not self:_Interactive() then self._render(); return end
				local list, numbers = parts(self._value), {}
				for token in field.Text:gmatch("[^%s,;]+") do numbers[#numbers + 1] = tonumber(token) or 0 / 0 end
				-- "12, 5, -3" pasted into any field fills them all.
				if #numbers == count then list = numbers
				elseif #numbers == 1 then list[index] = numbers[1]
				else self._render(); return end
				local ok, value = pcall(self._normalize, list)
				if not ok then self._render(); return end
				self:Set(value)
				if self.Alive then
					C.call(window, options.OnCommit, self:Get())
					if entered and self.Alive then C.call(window, options.OnSubmit, self:Get()) end
				end
			end)
		end
		self._afterLayout = function()
			local width, gap = self._slot.Size.X.Offset, 4
			local inset = math.ceil(8 + 14 * window.TextScale)
			local function edge(column) return math.floor(column * (width + gap) / count + 0.5) end
			for index, item in ipairs(fields) do
				item.field.Position = UDim2.fromOffset(edge(index - 1), 0)
				item.field.Size = UDim2.fromOffset(edge(index) - gap - edge(index - 1), window.Target)
				item.pad.PaddingLeft = UDim.new(0, inset)
				item.name.Position, item.name.Size = UDim2.fromOffset(edge(index - 1) + 8, 0), UDim2.fromOffset(inset - 8, window.Target)
			end
		end
		self._render = function()
			for index, number in ipairs(parts(self._value)) do
				fields[index].text = shown(number)
				fields[index].field.Text = fields[index].text
			end
		end
		function self:Focus() if self:_Interactive() then fields[1].field:CaptureFocus() end; return self end
		self._render(); self._layout()
		return self
	end
	return M
end
