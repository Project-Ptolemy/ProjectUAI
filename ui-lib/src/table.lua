-- Rows and columns with sorting, search and pages. Row frames are reused, so a
-- table that changes often only writes the text that changed.
return function(env)
	local C = env.require("core")
	local M = {}
	local function dense(list, limit, label)
		assert(type(list) == "table" and #list <= limit, label .. " expects at most " .. limit .. " entries")
		for key in pairs(list) do assert(type(key) == "number" and key >= 1 and key <= #list and key == math.floor(key), label .. " must be an array") end
	end
	local function parseColumns(columns)
		dense(columns, 8, "Table Columns")
		assert(#columns > 0, "Table needs at least one column")
		local result, seen = {}, {}
		for index, column in ipairs(columns) do
			if type(column) == "string" then column = { Id = column, Text = column } end
			assert(type(column) == "table" and type(column.Id) == "string" and #column.Id > 0 and #column.Id <= 64, "Table columns need an Id of 1-64 characters")
			assert(not seen[column.Id], "Duplicate table column: " .. column.Id)
			assert(column.Align == nil or column.Align == "Left" or column.Align == "Right", "Table column Align must be Left or Right")
			assert(column.Width == nil or C.finite(column.Width) and column.Width > 0, "Table column Width must be a positive share")
			assert(column.Format == nil or type(column.Format) == "function", "Table column Format must be a function")
			seen[column.Id] = true
			result[index] = { Id = column.Id, Text = C.truncate(tostring(column.Text or column.Id), 64), Align = column.Align, Width = column.Width or 1,
				Sortable = column.Sortable ~= false, Optional = column.Optional == true, Format = column.Format }
		end
		return result, seen
	end
	local function cell(value, column)
		assert(value == nil or type(value) == "string" or type(value) == "boolean" or C.finite(value), "Table values must be text, finite numbers or booleans")
		if type(value) == "string" then value = C.truncate(value, 512) end
		if value == nil then return nil, "" end
		if column.Format then
			local ok, text = pcall(column.Format, value)
			if ok and type(text) == "string" then return value, C.truncate(text, 512) end
		end
		return value, C.display(value)
	end
	function M.Table(section, options)
		local controls = env.require("controls")
		local columns, known = parseColumns(options.Columns or {})
		local function parseRows(rows)
			dense(rows, 500, "Table Rows")
			local result, seen = {}, {}
			for index, row in ipairs(rows) do
				assert(type(row) == "table" and type(row.Id) == "string" and #row.Id > 0 and #row.Id <= 128, "Table rows need an Id of 1-128 characters")
				assert(not seen[row.Id], "Duplicate table row Id: " .. row.Id)
				seen[row.Id] = true
				local item = { Id = row.Id, values = {}, texts = {}, index = index }
				for key in pairs(row) do assert(key == "Id" or known[key], "Unknown table column: " .. tostring(key)) end
				for _, column in ipairs(columns) do
					-- "Id" names the row, so a column with that name shows the row's Id.
					item.values[column.Id], item.texts[column.Id] = cell(row[column.Id], column)
				end
				result[index] = item
			end
			return result
		end
		local actions = options.Actions
		if actions ~= nil then
			dense(actions, 8, "Table Actions")
			for _, action in ipairs(actions) do
				assert(type(action) == "table" and type(action.Text) == "string" and #action.Text > 0 and #action.Text <= 80, "Table Actions need Text of 1-80 characters")
				assert(type(action.Callback) == "function", "Table Actions need a Callback")
				assert(action.Style == nil or action.Style == "Danger", "Table action Style must be Danger")
				assert(action.Visible == nil or type(action.Visible) == "function", "Table action Visible must be a function")
			end
			if #actions == 0 then actions = nil end
		end
		local rows = parseRows(options.Rows or {})
		local self = controls.base(section, "Table", options, "stack")
		local window = self._window
		self.Persist = options.Persist == true
		local selectable = options.Selectable ~= false
		local pageSize = math.floor(C.number(options.PageSize, 8, 1, 20))
		local query, page, pages, matches = "", 1, 1, {}
		local sort, descending
		local function find(id) for _, item in ipairs(rows) do if item.Id == id then return item end end end
		local function column(id) for _, item in ipairs(columns) do if item.Id == id then return item end end end
		self._normalize = function(value)
			assert(type(value) == "string" and (value == "" or find(value)), "Unknown table row")
			return value
		end
		self._value = self._normalize(options.Default or "")
		if options.Sort ~= nil then
			assert(type(options.Sort) == "table" and column(options.Sort.Column), "Table Sort needs a known Column")
			sort, descending = options.Sort.Column, options.Sort.Descending == true
		end
		local search, placeSearch
		if options.Searchable == true then search, placeSearch = controls.searchField(self, "TableSearch", tostring(options.Placeholder or "Search rows")) end
		local head = C.node(self, "Frame", self._slot, { Name = "TableHead", BackgroundTransparency = 1 })
		local rule = C.node(self, "Frame", self._slot, { Name = "TableRule" }, { BackgroundColor3 = "Subtle" })
		local body = C.node(self, "Frame", self._slot, { Name = "TableRows", BackgroundTransparency = 1 })
		for _, item in ipairs(columns) do
			local entry = item
			local button = controls.input(self, "TextButton", head, { Name = "Column_" .. entry.Id, BackgroundTransparency = 1, Selectable = entry.Sortable })
			C.corner(button)
			local hovered = false
			local function tone(theme)
				if self.Disabled then return theme.Disabled end
				return (sort == entry.Id or hovered and entry.Sortable) and theme.Text or theme.Muted
			end
			entry.caption = C.text(self, button, entry.Text, "Caption", tone, { Name = "Caption", TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			-- The same drawn chevron as a closed field: down for falling values, up for rising.
			entry.mark = C.icon(self, button, "chevron", tone, 8)
			entry.mark.AnchorPoint = Vector2.new(0, 0.5)
			entry.button = button
			entry.repaint = function()
				entry.caption.TextColor3 = tone(window.Theme)
				for _, line in ipairs(entry.mark:GetChildren()) do if line:IsA("Frame") then line.BackgroundColor3 = tone(window.Theme) end end
				entry.mark.Visible, entry.mark.Rotation = sort == entry.Id, descending and 0 or 180
			end
			local ring = C.stroke(self, button, "Accent"); ring.Transparency = 1
			self._scope:Connect(button.SelectionGained, function() ring.Transparency = 0 end)
			self._scope:Connect(button.SelectionLost, function() ring.Transparency = 1 end)
			self._scope:Connect(button.MouseEnter, function() hovered = true; entry.repaint() end)
			self._scope:Connect(button.MouseLeave, function() hovered = false; entry.repaint() end)
			self._scope:Connect(button.Activated, function()
				if not entry.Sortable or not self:_Interactive() then return end
				self:SetSort(entry.Id, sort == entry.Id and not descending)
			end)
		end
		local function record(item)
			local copy = {}
			for id, value in pairs(item.values) do copy[id] = value end
			copy.Id = item.Id
			return copy
		end
		local function openActions(item, anchor)
			if not item or not self:_Interactive() then return end
			local entries, row = {}, record(item)
			for _, entry in ipairs(actions) do
				local action = entry
				local ok, visible = true, true
				if action.Visible then ok, visible = pcall(action.Visible, item.Id, row) end
				if ok and visible then
					entries[#entries + 1] = { Text = action.Text, Style = action.Style, Callback = function()
						-- The row can leave while its menu is open.
						local now = self.Alive and find(item.Id)
						if now then action.Callback(item.Id, record(now)) end
					end }
				end
			end
			if #entries == 0 then entries[1] = { Text = "Nothing to do here" } end
			env.require("overlays").menu(window, { Title = item.texts[columns[1].Id] ~= "" and item.texts[columns[1].Id] or self.Text, Anchor = anchor, Control = self, Items = entries })
		end
		local pool = {}
		local function mountRow(index)
			local slot = { cells = {} }
			slot.node = controls.input(self, "TextButton", body, { Name = "Row_" .. index, Selectable = selectable })
			C.corner(slot.node)
			slot.refresh = C.selection(self, slot.node, function() return slot.item ~= nil and self._value == slot.item.Id end,
				function() return selectable and not self.Disabled end, "Canvas")
			for _, item in ipairs(columns) do
				slot.cells[item.Id] = C.text(self, slot.node, "", "Body", function(theme) return self.Disabled and theme.Disabled or theme.Text end,
					{ Name = "Cell_" .. item.Id, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			end
			self._scope:Connect(slot.node.Activated, function()
				if selectable and slot.item and self:_Interactive() then self:Set(slot.item.Id) end
			end)
			if actions then
				slot.more = controls.input(self, "TextButton", slot.node, { Name = "RowActions", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0) })
				C.corner(slot.more)
				C.selection(self, slot.more, function() return false end, function() return not self.Disabled end, "Canvas")
				-- It only has a fill under the pointer, so it sits on a selected row too.
				self._scope:Connect(slot.more.MouseEnter, function() slot.more.BackgroundTransparency = self.Disabled and 1 or 0 end)
				self._scope:Connect(slot.more.MouseLeave, function() slot.more.BackgroundTransparency = 1 end)
				local dots = C.icon(self, slot.more, "more", function(theme) return self.Disabled and theme.Disabled or theme.Muted end, 16)
				dots.AnchorPoint, dots.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
				self._scope:Connect(slot.more.Activated, function() openActions(slot.item, slot.more) end)
			end
			pool[index] = slot
			return slot
		end
		local pager = env.require("pager").mount(self, tostring(options.EmptyText or "No rows"), function(value) self:SetPage(value) end)
		local function numeric(id)
			local seen = false
			for _, item in ipairs(rows) do
				local value = item.values[id]
				if value ~= nil then
					if type(value) ~= "number" then return false end
					seen = true
				end
			end
			return seen
		end
		local function align() for _, item in ipairs(columns) do item.right = (item.Align or numeric(item.Id) and "Right") == "Right" end end
		align()
		local function shown() return math.max(0, math.min(pageSize, #matches - (page - 1) * pageSize)) end
		self._slotHeight = function(width)
			local target, scale = window.Target, window.TextScale
			local top = search and placeSearch(width) or 0
			-- Optional columns step aside, last one first, before the rest get too thin.
			local visible, total = {}, 0
			for _, item in ipairs(columns) do visible[item.Id] = true; total = total + item.Width end
			-- The row's menu button has its own space at the end.
			local room = actions and math.max(1, width - target) or width
			local function thinnest()
				local least = math.huge
				for _, item in ipairs(columns) do if visible[item.Id] then least = math.min(least, item.Width / total * (room - 8)) end end
				return least
			end
			for index = #columns, 1, -1 do
				if thinnest() >= 76 * scale then break end
				if columns[index].Optional then visible[columns[index].Id] = false; total = total - columns[index].Width end
			end
			if total <= 0 then visible[columns[1].Id], total = true, columns[1].Width end
			local headHeight = window.Touch and target or math.ceil(24 * scale)
			head.Position, head.Size = UDim2.fromOffset(0, top), UDim2.fromOffset(width, headHeight)
			rule.Position, rule.Size = UDim2.fromOffset(0, top + headHeight), UDim2.fromOffset(width, 1)
			local left = 0
			for _, item in ipairs(columns) do
				local span = math.floor(item.Width / total * room)
				item.button.Visible = visible[item.Id]
				if visible[item.Id] then
					item.button.Position, item.button.Size = UDim2.fromOffset(left, 0), UDim2.fromOffset(span, headHeight)
					local inner = math.max(1, span - 16)
					local text = math.min(inner - (sort == item.Id and 12 or 0), C.width(item.Text, 12 * scale, item.caption.Font) + 2)
					item.caption.Size = UDim2.fromOffset(math.max(1, text), headHeight)
					local start = item.right and span - 8 - text or 8
					item.caption.Position = UDim2.fromOffset(start, 0)
					item.caption.TextXAlignment = item.right and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
					item.mark.Position = UDim2.new(0, item.right and start - 12 or start + text + 4, 0.5, 0)
				end
				for _, slot in ipairs(pool) do
					local label = slot.cells[item.Id]
					label.Visible = visible[item.Id]
					label.Position, label.Size = UDim2.fromOffset(left + 8, 0), UDim2.new(0, math.max(1, span - 16), 1, 0)
					label.TextXAlignment = item.right and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
				end
				if visible[item.Id] then left = left + span end
			end
			top = top + headHeight + 3
			for index, slot in ipairs(pool) do
				slot.node.Position, slot.node.Size = UDim2.fromOffset(0, (index - 1) * (target + 1)), UDim2.fromOffset(width, target)
				if slot.more then slot.more.Size = UDim2.fromOffset(target, target) end
			end
			-- Later pages keep the height of a full one, so Next stays under the pointer.
			local count = pages > 1 and pageSize or shown()
			body.Position, body.Size = UDim2.fromOffset(0, top), UDim2.fromOffset(width, count * (target + 1))
			top = top + count * (target + 1)
			return pager.place(top + 3, width) or math.max(top - 1, 1)
		end
		local function paintRows()
			for index = 1, math.max(#pool, shown()) do
				local item = index <= shown() and matches[(page - 1) * pageSize + index] or nil
				local slot = pool[index] or mountRow(index)
				slot.item = item
				slot.node.Visible = item ~= nil
				slot.node.Active, slot.node.Selectable = item ~= nil and selectable and not self.Disabled, item ~= nil and selectable and not self.Disabled
				if item then for id, label in pairs(slot.cells) do if label.Text ~= item.texts[id] then label.Text = item.texts[id] end end end
				slot.refresh()
			end
		end
		local function arrange()
			matches = {}
			local wanted = C.lower(query)
			for _, item in ipairs(rows) do
				local found = wanted == ""
				if not found then
					for _, entry in ipairs(columns) do
						if C.lower(item.texts[entry.Id]):find(wanted, 1, true) then found = true; break end
					end
				end
				if found then matches[#matches + 1] = item end
			end
			if sort then
				local keys = {}
				for _, item in ipairs(matches) do
					local value = item.values[sort]
					if type(value) == "string" then value = C.lower(value) elseif type(value) == "boolean" then value = value and 1 or 0 end
					keys[item] = value
				end
				table.sort(matches, function(a, b)
					local x, y = keys[a], keys[b]
					-- Rows without a value stay last in both directions.
					if x == nil or y == nil then
						if x == y then return a.index < b.index end
						return y == nil
					end
					if type(x) ~= type(y) then return type(x) == "number" end
					if x == y then return a.index < b.index end
					if descending then return x > y end
					return x < y
				end)
			end
			pages = math.max(1, math.ceil(#matches / pageSize)); page = math.min(page, pages)
		end
		self._render = function()
			paintRows()
			for _, item in ipairs(columns) do item.repaint() end
			pager.show(page, pages, #matches)
			self._layout()
		end
		local function update() arrange(); self._render() end
		function self:SetRows(nextRows, silent)
			assert(self.Alive, "Control is destroyed")
			rows = parseRows(nextRows)
			align(); arrange()
			if self._default and self._default ~= "" and not find(self._default) then self._default = "" end
			if self._value ~= "" and not find(self._value) then self:Set("", silent ~= false) else self._render() end
			return self
		end
		function self:GetRows()
			local result = {}
			for index, item in ipairs(rows) do
				result[index] = record(item)
			end
			return result
		end
		function self:SetCell(rowId, columnId, value)
			assert(self.Alive, "Control is destroyed")
			local item, entry = find(rowId), column(columnId)
			assert(item, "Unknown table row: " .. tostring(rowId))
			assert(entry and columnId ~= "Id", "Unknown table column: " .. tostring(columnId))
			local actual, text = cell(value, entry)
			if item.values[columnId] == actual and item.texts[columnId] == text then return self end
			item.values[columnId], item.texts[columnId] = actual, text
			-- Only a change that can move rows needs them placed again.
			if sort == columnId or query ~= "" then update()
			else
				for _, slot in ipairs(pool) do if slot.item == item then slot.cells[columnId].Text = text end end
			end
			return self
		end
		function self:SetSort(columnId, falling)
			assert(self.Alive, "Control is destroyed")
			assert(columnId == nil or column(columnId), "Unknown table column: " .. tostring(columnId))
			sort, descending, page = columnId, columnId ~= nil and falling == true, 1
			update(); return self
		end
		function self:GetSort() return sort, sort ~= nil and descending or nil end
		function self:SetQuery(value)
			assert(self.Alive, "Control is destroyed")
			assert(type(value) == "string" and #value <= 256, "Table query must be text under 256 bytes")
			query, page = value, 1
			if search and search.Text ~= query then search.Text = query end
			update(); return self
		end
		function self:SetPage(value)
			assert(self.Alive, "Control is destroyed")
			assert(C.finite(value) and value >= 1 and value <= pages and value == math.floor(value), "Table page is outside its range")
			page = value; self._render(); return self
		end
		function self:GetPage() return page, pages, #matches end
		if search then self._scope:Connect(search:GetPropertyChangedSignal("Text"), function()
			if search.Text ~= query then self:SetQuery(C.truncate(search.Text, 256)) end
		end) end
		update()
		return self
	end
	return M
end
