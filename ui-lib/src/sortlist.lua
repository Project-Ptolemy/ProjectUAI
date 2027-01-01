-- A short list in an order that matters, such as which target comes first. Rows
-- drag with a mouse, or by their grip on touch, so a swipe still scrolls the page.
return function(env)
	local C = env.require("core")
	local M = {}
	local function normalize(items)
		assert(type(items) == "table" and #items <= 20, "SortList expects at most 20 items")
		for key in pairs(items) do assert(type(key) == "number" and key >= 1 and key <= #items and key == math.floor(key), "SortList items must be an array") end
		local result, seen = {}, {}
		for index, item in ipairs(items) do
			if type(item) == "string" then item = { Id = item, Text = item } end
			assert(type(item) == "table" and type(item.Id) == "string" and #item.Id > 0 and #item.Id <= 128, "SortList items need bounded Ids")
			assert(not seen[item.Id], "Duplicate SortList Id")
			assert(item.Text == nil or type(item.Text) == "string" and #item.Text > 0 and #item.Text <= 256, "SortList items need bounded Text")
			seen[item.Id] = true
			result[index] = { Id = item.Id, Text = item.Text or item.Id }
		end
		return result
	end
	function M.SortList(section, options)
		local items = normalize(options.Items or {})
		local controls, motion = env.require("controls"), env.require("motion")
		local self = controls.base(section, "SortList", options, "stack")
		local window, rows, held = self._window, {}, nil
		-- Names that are not mentioned keep their order after the ones that are.
		local function arrange(order, strict)
			assert(type(order) == "table", "SortList order must be an array of Ids")
			local known, seen, result = {}, {}, {}
			for _, item in ipairs(items) do known[item.Id] = true end
			for _, id in ipairs(order) do
				if known[id] and not seen[id] then seen[id] = true; result[#result + 1] = id
				else assert(not strict, "Unknown or repeated SortList Id: " .. tostring(id)) end
			end
			for _, item in ipairs(items) do if not seen[item.Id] then result[#result + 1] = item.Id end end
			return result
		end
		self._normalize = function(value) return arrange(value, true) end
		-- A saved order outlives the items it was made from.
		self._decode = function(value) return arrange(value, false) end
		self._value = self._normalize(options.Default or {})
		local function pitch() return window.Target + 2 end
		local function indexOf(id) for index, current in ipairs(self._value) do if current == id then return index end end end
		self._slotHeight = function() return math.max(window.Target, #items * pitch() - 2) end
		local function place(order, glide)
			for index, id in ipairs(order) do
				local row = rows[id]
				if row then
					row.number.Text = tostring(index)
					if not (held and held.id == id) then
						local goal = { Position = UDim2.fromOffset(0, (index - 1) * pitch()) }
						if glide then motion.to(row, row.node, goal) else motion.stop(window, row.node); row.node.Position = goal.Position end
					end
				end
			end
		end
		self._afterLayout = function(width)
			local number = math.ceil(24 * window.TextScale)
			for _, row in pairs(rows) do
				row.node.Size = UDim2.fromOffset(width, window.Target)
				row.number.Size = UDim2.new(0, number, 1, 0)
				row.label.Position, row.label.Size = UDim2.fromOffset(number + 10, 0), UDim2.new(1, -number - 14 - window.Target, 1, 0)
				row.grip.Position, row.grip.Size = UDim2.new(1, -window.Target, 0, 0), UDim2.fromOffset(window.Target, window.Target)
			end
			place(held and held.order or self._value)
		end
		local wasDisabled = false
		self._render = function()
			if self.Disabled ~= wasDisabled then
				wasDisabled = self.Disabled
				for _, row in pairs(rows) do window:_Repaint(row) end
			end
			for id, row in pairs(rows) do row.refresh(); row.node.ZIndex = held and held.id == id and 5 or 1 end
			place(self._value, true)
		end
		-- Hiding or disabling the list ends a drag as well.
		self._cancel = function() for _, row in pairs(rows) do C.cancelGesture(window, row) end end
		local function commit() if self:_Interactive() then C.call(window, options.OnCommit, self:Get()) end end
		local function moved(order)
			if C.equal(order, self._value) then self._render(); return end
			self:Set(order)
			commit()
		end
		local function shift(id, offset)
			local from = indexOf(id)
			local to = from and C.clamp(from + offset, 1, #self._value)
			if not from or to == from then return end
			local order = C.copy(self._value)
			table.insert(order, to, table.remove(order, from))
			moved(order)
		end
		local empty = C.text(self, self._slot, tostring(options.EmptyText or "Nothing to sort"), "Caption", "Muted", { Name = "EmptyList", Size = UDim2.fromScale(1, 1) })
		local function drag(row, id, target, touch)
			C.pointer(row, target, function(input)
				if not self:_Interactive() or (input.UserInputType == Enum.UserInputType.Touch) ~= touch then return false end
				held = { id = id, order = C.copy(self._value), offset = input.Position.Y - row.node.AbsolutePosition.Y }
				-- A cancelled drag, such as the window closing, puts the row back.
				if window._gesture then
					local release, mine = window._gesture.release, held
					window._gesture.release = function()
						release()
						if held == mine then held = nil; if self.Alive then self._render() end end
					end
				end
				motion.stop(window, row.node)
				self._render()
			end, function(input)
				if not held or not self:_Interactive() then return end
				local top = C.clamp(input.Position.Y - held.offset - self._slot.AbsolutePosition.Y, 0, (#held.order - 1) * pitch())
				row.node.Position = UDim2.fromOffset(0, top)
				local to = C.clamp(math.floor(top / pitch() + 0.5) + 1, 1, #held.order)
				if held.order[to] ~= id then
					for index, current in ipairs(held.order) do if current == id then table.remove(held.order, index); break end end
					table.insert(held.order, to, id)
					place(held.order, true)
				end
			end, function()
				local order = held and held.order
				held = nil
				if order and self:_Interactive() then moved(order) end
			end, { LockScroll = true, CanStart = function() return self:_Interactive() end })
		end
		local function build()
			C.cancelGesture(window, self)
			for id, row in pairs(rows) do C.cancelGesture(window, row); row._scope:Destroy(); row.node:Destroy(); rows[id] = nil end
			self._inputs = {}
			for _, item in ipairs(items) do
				local id, row = item.Id, C.owner(window, self._scope)
				row.node = controls.input(self, "TextButton", self._slot, { Name = "Item_" .. id })
				C.corner(row.node)
				row.refresh = C.selection(row, row.node, function() return held ~= nil and held.id == id end, function() return not self.Disabled end)
				row.number = C.text(row, row.node, "", "Caption", "Muted", { Name = "Order", Position = UDim2.fromOffset(4, 0), TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = false })
				row.label = C.text(row, row.node, item.Text, "Body", function(theme) return self.Disabled and theme.Disabled or theme.Text end,
					{ Name = "Text", TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
				row.grip = C.node(row, "TextButton", row.node, { Name = "Grip", BackgroundTransparency = 1, Selectable = false })
				local lines = C.icon(row, row.grip, "grip", function(theme) return self.Disabled and theme.Disabled or theme.Muted end, 14)
				lines.AnchorPoint, lines.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
				drag(row, id, row.grip, true)
				drag(row, id, row.grip, false)
				drag(row, id, row.node, false)
				row._scope:Connect(row.node.InputBegan, function(input)
					if not self:_Interactive() or env.services.UserInputService:GetFocusedTextBox() then return end
					local key = input.KeyCode
					if key == Enum.KeyCode.Left or key == Enum.KeyCode.DPadLeft then shift(id, -1)
					elseif key == Enum.KeyCode.Right or key == Enum.KeyCode.DPadRight then shift(id, 1)
					elseif key == Enum.KeyCode.Home then shift(id, -#items)
					elseif key == Enum.KeyCode.End then shift(id, #items) end
				end)
				rows[id] = row
			end
			empty.Visible = #items == 0
			self._layout()
		end
		function self:SetItems(nextItems, silent)
			assert(self.Alive, "Control is destroyed")
			items = normalize(nextItems)
			build()
			if self._default then self._default = arrange(self._default, false) end
			return self:Set(arrange(self._value, false), silent ~= false)
		end
		function self:GetItems() return C.copy(items) end
		function self:Move(id, position, silent)
			assert(self.Alive, "Control is destroyed")
			local from = indexOf(id)
			assert(from, "Unknown SortList Id: " .. tostring(id))
			assert(C.finite(position) and position == math.floor(position) and position >= 1 and position <= #items, "SortList position is outside the list")
			local order = C.copy(self._value)
			table.insert(order, position, table.remove(order, from))
			return self:Set(order, silent)
		end
		build()
		return self
	end
	return M
end
