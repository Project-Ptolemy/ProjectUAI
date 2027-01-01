-- A bounded searchable selection list with stable identities and explicit pages.
-- Replacing items validates the complete snapshot before changing selection.
return function(env)
	local C = env.require("core")
	local M = {}
	local function normalize(items)
		assert(type(items) == "table" and #items <= 500, "ItemList expects at most 500 items")
		local result, seen = {}, {}
		for index, item in ipairs(items) do
			assert(type(item) == "table" and type(item.Id) == "string" and #item.Id > 0 and #item.Id <= 128, "List items need bounded Ids")
			assert(not seen[item.Id], "Duplicate list item Id")
			assert(type(item.Text) == "string" and #item.Text > 0 and #item.Text <= 256, "List items need bounded Text")
			assert(item.Description == nil or type(item.Description) == "string" and #item.Description <= 1024, "List Description is too long")
			assert(item.Disabled == nil or type(item.Disabled) == "boolean", "List Disabled must be boolean")
			seen[item.Id] = true
			result[index] = { Id = item.Id, Text = item.Text, Description = item.Description or "", Disabled = item.Disabled == true }
		end
		for key in pairs(items) do assert(type(key) == "number" and key >= 1 and key <= #items and key == math.floor(key), "List items must be an array") end
		assert(#result == #items, "List items must be a dense array")
		return result
	end
	function M.ItemList(section, options)
		local items = normalize(options.Items or {})
		local controls = env.require("controls")
		local self = controls.base(section, "ItemList", options, "stack")
		local pageSize = math.floor(C.number(options.PageSize, 6, 1, 20))
		local query, page, pages, matches, rows, rowsScope = "", 1, 1, {}, {}, nil
		local function find(id)
			for _, item in ipairs(items) do if item.Id == id then return item end end
		end
		self._normalize = function(value)
			assert(type(value) == "string" and (value == "" or find(value)), "Unknown list selection")
			return value
		end
		self._value = self._normalize(options.Default or "")
		local search, placeSearch
		if options.Searchable ~= false then search, placeSearch = controls.searchField(self, "ListSearch", "Search items") end
		local host = C.node(self, "Frame", self._slot, { Name = "ListRows", BackgroundTransparency = 1 })
		local pager = env.require("pager").mount(self, "No matching items", function(value) self:SetPage(value) end)
		self._slotHeight = function(width)
			local target = self._window.Target
			local top = search and placeSearch(width) or 0
			host.Position = UDim2.fromOffset(0, top)
			local height = 0
			for _, row in ipairs(rows) do
				local titleHeight = C.measure(row.title.Text, row.title.TextSize, math.max(1, width - 16), row.title.Font)
				local detailHeight = row.detail.Text ~= "" and C.measure(row.detail.Text, row.detail.TextSize, math.max(1, width - 16), row.detail.Font) or 0
				local rowHeight = math.max(target, titleHeight + detailHeight + (detailHeight > 0 and 2 or 0) + 10)
				row.node.Position, row.node.Size = UDim2.fromOffset(0, height), UDim2.fromOffset(width, rowHeight)
				row.title.Position, row.title.Size = UDim2.fromOffset(8, math.floor((rowHeight - titleHeight - (detailHeight > 0 and detailHeight + 2 or 0)) / 2)), UDim2.fromOffset(math.max(1, width - 16), titleHeight)
				row.detail.Position, row.detail.Size = UDim2.fromOffset(8, row.title.Position.Y.Offset + titleHeight + 2), UDim2.fromOffset(math.max(1, width - 16), detailHeight)
				height = height + rowHeight + 1
			end
			host.Size = UDim2.fromOffset(width, math.max(0, height - 1))
			return pager.place(top + height + 4, width) or top + math.max(0, height - 1)
		end
		self._render = function()
			matches = {}
			for _, item in ipairs(items) do
				if query == "" or C.lower(item.Text .. " " .. item.Description):find(C.lower(query), 1, true) then matches[#matches + 1] = item end
			end
			pages = math.max(1, math.ceil(#matches / pageSize)); page = math.min(page, pages)
			if rowsScope then rowsScope:Destroy() end
			rowsScope, rows = C.scope(self._scope), {}
			local owner = { _window = self._window, _scope = rowsScope }
			for index = (page - 1) * pageSize + 1, math.min(page * pageSize, #matches) do
				local item = matches[index]
				local enabled = not self.Disabled and not item.Disabled
				local row = C.node(owner, "TextButton", host, { Name = "Item_" .. item.Id, Active = enabled, Selectable = enabled },
					{ BackgroundColor3 = self._value == item.Id and "Selected" or "Canvas" })
				rowsScope:Add(row); C.corner(row)
				local label = C.text(owner, row, item.Text, "Body", enabled and "Text" or "Disabled", { TextYAlignment = Enum.TextYAlignment.Top })
				local detail = C.text(owner, row, item.Description, "Caption", "Muted", { TextYAlignment = Enum.TextYAlignment.Top })
				C.selection(owner, row, function() return self._value == item.Id end, function() return not self.Disabled and not item.Disabled end, "Canvas")
				rows[#rows + 1] = { node = row, title = label, detail = detail }
				rowsScope:Connect(row.Activated, function() if self:_Interactive() and not item.Disabled then self:Set(item.Id) end end)
			end
			pager.show(page, pages, #matches)
			self._layout()
		end
		function self:SetItems(nextItems, silent)
			assert(self.Alive, "Control is destroyed")
			local snapshot = normalize(nextItems)
			items, page = snapshot, 1
			if self._default and self._default ~= "" and not find(self._default) then self._default = "" end
			if self._value ~= "" and not find(self._value) then self:Set("", silent ~= false) else self._render() end
			return self
		end
		function self:GetItems() return C.copy(items) end
		function self:SetQuery(value)
			assert(self.Alive, "Control is destroyed")
			assert(type(value) == "string" and #value <= 256, "List query must be text under 256 bytes")
			query, page = value, 1
			if search and search.Text ~= query then search.Text = query end
			self._render(); return self
		end
		function self:SetPage(value)
			assert(self.Alive, "Control is destroyed")
			assert(C.finite(value) and value >= 1 and value <= pages and value == math.floor(value), "List page is outside its range")
			page = value; self._render(); return self
		end
		function self:GetPage() return page, pages, #matches end
		if search then self._scope:Connect(search:GetPropertyChangedSignal("Text"), function()
			if search.Text ~= query then self:SetQuery(C.truncate(search.Text, 256)) end
		end) end
		self._render()
		return self
	end
	return M
end
