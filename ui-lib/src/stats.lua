-- A few headline numbers side by side. Tiles share the width evenly and wrap
-- together, so a narrow page shows two by two rather than squeezing four.
return function(env)
	local C = env.require("core")
	local M = {}
	local tones = { Success = "Success", Warning = "Warning", Danger = "Danger", Info = "Accent" }
	local function caption(value, limit, label)
		assert(type(value) == "string" or type(value) == "boolean" or C.finite(value), label .. " must be text, a number or a boolean")
		return C.truncate(C.display(value), limit)
	end
	local function tone(kind)
		assert(kind == nil or tones[kind], "Stats Kind must be Info, Success, Warning, or Danger")
		return tones[kind]
	end
	function M.Stats(section, options)
		local items, known = options.Items or {}, {}
		assert(type(items) == "table" and #items >= 1 and #items <= 8, "Stats expects 1-8 items")
		local parsed = {}
		for index, item in ipairs(items) do
			assert(type(item) == "table" and type(item.Id) == "string" and #item.Id > 0 and #item.Id <= 64, "Stats items need an Id of 1-64 characters")
			assert(not known[item.Id], "Duplicate Stats Id: " .. item.Id)
			parsed[index] = { Id = item.Id, Text = C.truncate(tostring(item.Text or item.Id), 64), Value = caption(item.Value == nil and "–" or item.Value, 64, "Stats Value"),
				Detail = caption(item.Detail or "", 64, "Stats Detail"), Kind = item.Kind, tone = tone(item.Kind) }
			known[item.Id] = parsed[index]
		end
		options = C.copy(options)
		options.Text = options.Text or ""
		local self = env.require("controls").base(section, "Stats", options, "stack")
		self.Persist = false
		if self.Text == "" then self._slotGap = 0 end
		local window = self._window
		for _, entry in ipairs(parsed) do
			local item = entry
			item.node = C.node(self, "Frame", self._slot, { Name = "Stat_" .. item.Id }, { BackgroundColor3 = "Input" })
			C.corner(item.node)
			local function line(name, text, role, color, props)
				props.Name, props.TextWrapped, props.TextTruncate = name, false, Enum.TextTruncate.AtEnd
				return C.text(self, item.node, text, role, color, props)
			end
			item.title = line("StatTitle", item.Text, "Caption", "Muted", {})
			item.value = line("StatValue", item.Value, "Title", function(theme) return self.Disabled and theme.Disabled or theme.Text end, {})
			item.detail = line("StatDetail", item.Detail, "Caption", function(theme) return item.tone and not self.Disabled and theme[item.tone] or theme.Muted end, {})
		end
		self._slotHeight = function(width)
			local scale, gap = window.TextScale, 6
			local columns = math.max(1, math.min(#parsed, math.floor((width + gap) / (104 * scale + gap))))
			-- Full rows only: five tiles in a row of four would leave one alone.
			while columns > 1 and #parsed % columns ~= 0 and #parsed % columns < columns / 2 do columns = columns - 1 end
			-- Edges are rounded, not widths, so the last tile ends exactly at the margin.
			local function edge(column) return math.floor(column * (width + gap) / columns + 0.5) end
			local small, large = math.ceil(16 * scale), math.ceil(23 * scale)
			local detailed = false
			for _, item in ipairs(parsed) do if item.Detail ~= "" then detailed = true end end
			local height = 8 + small + 1 + large + (detailed and small + 1 or 0) + 8
			for index, item in ipairs(parsed) do
				local column = (index - 1) % columns
				item.node.Position = UDim2.fromOffset(edge(column), math.floor((index - 1) / columns) * (height + gap))
				item.node.Size = UDim2.fromOffset(edge(column + 1) - gap - edge(column), height)
				item.title.Position, item.title.Size = UDim2.fromOffset(10, 8), UDim2.new(1, -20, 0, small)
				item.value.Position, item.value.Size = UDim2.fromOffset(10, 9 + small), UDim2.new(1, -20, 0, large)
				item.detail.Position, item.detail.Size = UDim2.fromOffset(10, 10 + small + large), UDim2.new(1, -20, 0, small)
				item.detail.Visible = item.Detail ~= ""
			end
			return math.ceil(#parsed / columns) * (height + gap) - gap
		end
		-- Changes one tile. Detail and Kind stay as they are unless given.
		function self:SetStat(id, value, detail, kind)
			assert(self.Alive, "Control is destroyed")
			local item = assert(known[id], "Unknown Stats Id: " .. tostring(id))
			local text = caption(value, 64, "Stats Value")
			local note = detail == nil and item.Detail or caption(detail, 64, "Stats Detail")
			if kind ~= nil then item.tone, item.Kind = tone(kind), kind end
			local appeared = (note ~= "") ~= (item.Detail ~= "")
			item.Value, item.Detail = text, note
			if item.value.Text ~= text then item.value.Text = text end
			if item.detail.Text ~= note then item.detail.Text = note end
			item.detail.TextColor3 = item.tone and not self.Disabled and window.Theme[item.tone] or window.Theme.Muted
			if appeared then self._layout() end
			return self
		end
		function self:Get()
			local result = {}
			for index, item in ipairs(parsed) do result[index] = { Id = item.Id, Text = item.Text, Value = item.Value, Detail = item.Detail, Kind = item.Kind } end
			return result
		end
		function self:Set() error("Change one tile with SetStat(id, value)", 2) end
		function self:Reset() return self end
		self._layout()
		return self
	end
	return M
end
