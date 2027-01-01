-- Nested items that open in place. Only the rows in view exist, and a branch can
-- fetch its children when it first opens, so thousands of items stay cheap.
return function(env)
	local C = env.require("core")
	local M = {}
	local LIMIT, DEPTH = 5000, 64
	function M.Tree(section, options)
		assert(options.Load == nil or type(options.Load) == "function", "Tree Load must be a function")
		assert(options.Expanded == nil or type(options.Expanded) == "table", "Tree Expanded must be an array of Ids")
		local controls = env.require("controls")
		local nodes, roots = {}, {}
		-- Reads a whole list before anything changes. `known` holds the Ids in use.
		local function parse(items, parent, known, count)
			local added = {}
			local function read(list, owner, depth)
				assert(type(list) == "table", "Tree items must be an array")
				assert(depth <= DEPTH, "Tree items are nested too deeply")
				for key in pairs(list) do assert(type(key) == "number" and key >= 1 and key <= #list and key == math.floor(key), "Tree items must be an array") end
				local result = {}
				for index, item in ipairs(list) do
					if type(item) == "string" then item = { Id = item, Text = item } end
					assert(type(item) == "table" and type(item.Id) == "string" and #item.Id > 0 and #item.Id <= 256, "Tree items need bounded Ids")
					assert(not added[item.Id] and not known[item.Id], "Duplicate Tree Id: " .. item.Id)
					assert(item.Text == nil or type(item.Text) == "string" and #item.Text <= 256, "Tree items need bounded Text")
					assert(item.Detail == nil or type(item.Detail) == "string" and #item.Detail <= 256, "Tree Detail must be bounded text")
					assert(item.Children == nil or type(item.Children) == "boolean" or type(item.Children) == "table", "Tree Children must be an array, or true to load them")
					assert(item.Children ~= true or options.Load, "Tree Children = true needs a Load function")
					local node = { Id = item.Id, Text = item.Text or item.Id, Detail = item.Detail or "", parent = owner, depth = depth, lazy = item.Children == true }
					added[item.Id] = node
					count = count + 1
					assert(count <= LIMIT, "Tree holds at most " .. LIMIT .. " items")
					if type(item.Children) == "table" then node.children = read(item.Children, node, depth + 1) end
					result[index] = node
				end
				return result
			end
			return read(items, parent, parent and parent.depth + 1 or 0), added
		end
		roots, nodes = parse(options.Items or {}, nil, {}, 0)
		local self = controls.base(section, "Tree", options, "stack")
		local window, open, rows, flat, query = self._window, {}, {}, {}, ""
		self.Persist = options.Persist == true
		self._normalize = function(value)
			assert(type(value) == "string" and (value == "" or nodes[value]), "Unknown Tree Id: " .. tostring(value))
			return value
		end
		self._value = self._normalize(options.Default or "")
		local search, placeSearch
		if options.Searchable == true then search, placeSearch = controls.searchField(self, "TreeSearch", "Search items") end
		local scroll = C.scroll(self, self._slot, "TreeViewport")
		scroll.AutomaticCanvasSize, scroll.BackgroundTransparency = Enum.AutomaticSize.None, 0
		C.bind(self, scroll, { BackgroundColor3 = "Input" }); C.corner(scroll)
		C.bind(self, C.stroke(self, scroll, "Edge"), { Transparency = function() return window.Contrast == "High" and 0 or 1 end })
		local empty = C.text(self, scroll, "", "Caption", "Muted", { Name = "EmptyTree", Position = UDim2.fromOffset(8, 6) })
		local width = 1
		local function branch(node) return node.lazy or node.children ~= nil and #node.children > 0 end
		-- The rows that would show if the view were tall enough.
		local function flatten()
			flat = {}
			local matches
			if query ~= "" then
				matches = {}
				local wanted = C.lower(query)
				for _, node in pairs(nodes) do
					if C.lower(node.Text .. " " .. node.Detail):find(wanted, 1, true) then
						-- A match brings the path that leads to it.
						while node and not matches[node] do matches[node] = true; node = node.parent end
					end
				end
			end
			local function add(list)
				for _, node in ipairs(list) do
					if not matches or matches[node] then
						flat[#flat + 1] = node
						if node.children and (matches or open[node.Id]) then add(node.children) end
						if not matches and open[node.Id] and (node.loading or node.failed) then
							flat[#flat + 1] = { note = node.loading and "Loading…" or node.failed, depth = node.depth + 1 }
						end
					end
				end
			end
			add(roots)
		end
		local function row(slot)
			local item = {}
			item.node = controls.input(self, "TextButton", scroll, { Name = "Row_" .. slot })
			C.corner(item.node)
			local function enabled() return not self.Disabled and item.data ~= nil and item.data.Id ~= nil end
			item.refresh = C.selection(self, item.node, function() return enabled() and item.data.Id == self._value end, enabled)
			item.ink = function(theme) return self.Disabled and theme.Disabled or item.data and item.data.note and theme.Muted or theme.Text end
			item.label = C.text(self, item.node, "", "Body", item.ink, { Name = "Text", TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			item.detail = C.text(self, item.node, "", "Caption", "Muted", { Name = "Detail", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 0),
				TextXAlignment = Enum.TextXAlignment.Right, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			item.fold = C.node(self, "TextButton", item.node, { Name = "Fold", BackgroundTransparency = 1, Selectable = false })
			item.arrow = C.icon(self, item.fold, "chevron", "Muted", 8)
			item.arrow.AnchorPoint, item.arrow.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			self._scope:Connect(item.fold.Activated, function() if enabled() and self:_Interactive() then self:_Flip(item.data.Id) end end)
			self._scope:Connect(item.node.Activated, function()
				if not enabled() or not self:_Interactive() then return end
				-- A second press on a chosen branch opens or closes it.
				if self._value == item.data.Id then self:_Flip(item.data.Id) else self:Set(item.data.Id) end
			end)
			self._scope:Connect(item.node.InputBegan, function(input)
				if not enabled() or not self:_Interactive() or env.services.UserInputService:GetFocusedTextBox() then return end
				local key = input.KeyCode
				if key == Enum.KeyCode.Right or key == Enum.KeyCode.DPadRight then self:Expand(item.data.Id)
				elseif key == Enum.KeyCode.Left or key == Enum.KeyCode.DPadLeft then self:Collapse(item.data.Id) end
			end)
			rows[slot] = item
			return item
		end
		local function draw()
			if not self.Alive then return end
			local line, scale = window.Target + 1, window.TextScale
			local top, height = scroll.CanvasPosition.Y, scroll.Size.Y.Offset
			local first = math.max(1, math.floor((top - 4) / line) + 1)
			local last = math.min(#flat, math.ceil((top + height - 4) / line))
			for index = first, last do
				local slot, data = index - first + 1, flat[index]
				local item = rows[slot] or row(slot)
				item.data = data
				-- Deep branches stop moving right, so their text keeps some room.
				local left = 4 + math.min(data.depth, 10) * 14
				local fold = window.Touch and 36 or 22
				local usable = data.Id ~= nil and not self.Disabled
				item.node.Visible, item.node.Active, item.node.Selectable = true, usable, usable
				item.node.Position, item.node.Size = UDim2.fromOffset(4, 4 + (index - 1) * line), UDim2.fromOffset(math.max(1, width - 8 - scroll.ScrollBarThickness), window.Target)
				item.fold.Visible = data.Id ~= nil and query == "" and branch(data)
				item.fold.Position, item.fold.Size = UDim2.fromOffset(left - 4, 0), UDim2.fromOffset(fold, window.Target)
				item.arrow.Rotation = data.Id and open[data.Id] and 0 or -90
				item.label.Text, item.detail.Text = data.note or data.Text, data.Detail or ""
				item.label.TextColor3 = item.ink(window.Theme)
				local space = math.max(1, width - 8 - left - fold - 12)
				local detail = item.detail.Text ~= "" and math.min(math.floor(space * 0.5), C.width(item.detail.Text, 12 * scale, item.detail.Font) + 2) or 0
				item.detail.Size = UDim2.new(0, detail, 1, 0)
				item.label.Position, item.label.Size = UDim2.fromOffset(left + fold - 4, 0), UDim2.fromOffset(math.max(1, space - detail - (detail > 0 and 8 or 0)), window.Target)
				item.refresh()
			end
			for slot = math.max(0, last - first + 1) + 1, #rows do rows[slot].node.Visible, rows[slot].data = false, nil end
			empty.Visible = #flat == 0
			empty.Text = query ~= "" and "No matching items" or tostring(options.EmptyText or "Nothing here")
			empty.Size = UDim2.new(1, -16, 0, math.ceil(18 * scale))
		end
		local function arrange()
			flatten()
			scroll.CanvasSize = UDim2.fromOffset(0, #flat > 0 and #flat * (window.Target + 1) + 7 or 0)
			local most = math.max(0, scroll.CanvasSize.Y.Offset - scroll.Size.Y.Offset)
			if scroll.CanvasPosition.Y > most then scroll.CanvasPosition = Vector2.new(0, most) end
			draw()
		end
		self._slotHeight = function(available)
			local top = search and placeSearch(available) or 0
			scroll.Position = UDim2.fromOffset(0, top)
			return top + math.floor(C.number(options.Lines, 7, 3, 16)) * (window.Target + 1) + 7
		end
		self._afterLayout = function(available, height)
			width = available
			scroll.Size = UDim2.fromOffset(available, height - scroll.Position.Y.Offset)
			arrange()
		end
		self._render = draw
		self._scope:Connect(scroll:GetPropertyChangedSignal("CanvasPosition"), draw)
		local function need(id) assert(self.Alive, "Control is destroyed"); return assert(nodes[id], "Unknown Tree Id: " .. tostring(id)) end
		-- Forgets a branch with everything under it.
		local function forget(list)
			for _, node in ipairs(list or {}) do forget(node.children); nodes[node.Id], open[node.Id] = nil, nil end
		end
		local function settle(silent)
			if self._default and self._default ~= "" and not nodes[self._default] then self._default = "" end
			if self._value ~= "" and not nodes[self._value] then self:Set("", silent ~= false) end
		end
		local function attach(node, items)
			local known = {}
			for id, other in pairs(nodes) do known[id] = other end
			-- The children being replaced may come back with the same Ids.
			local function release(list) for _, child in ipairs(list or {}) do known[child.Id] = nil; release(child.children) end end
			release(node.children)
			local kept = 0
			for _ in pairs(known) do kept = kept + 1 end
			local children, added = parse(items, node, known, kept)
			local opened = C.copy(open)
			forget(node.children)
			for id, child in pairs(added) do nodes[id] = child; if opened[id] and child.children then open[id] = true end end
			node.children, node.lazy, node.loading, node.failed = children, false, false, nil
		end
		local function load(node)
			node.loading, node.failed = true, nil
			local ticket = {}
			node.ticket = ticket
			self._scope:Spawn(function()
				local ok, items = pcall(options.Load, node.Id)
				-- The branch may have been replaced or closed for good meanwhile.
				if not self.Alive or nodes[node.Id] ~= node or node.ticket ~= ticket then return end
				if ok then ok, items = pcall(attach, node, items or {}) end
				if not ok then
					node.loading, node.failed = false, "Could not load. Close and open to try again."
					warn("UI LIB Tree: " .. tostring(items))
				end
				settle()
				arrange()
			end)
		end
		function self:_Flip(id) if open[id] then self:Collapse(id) else self:Expand(id) end end
		function self:Expand(id)
			local node = need(id)
			if open[id] or not branch(node) then return self end
			open[id] = true
			if node.lazy and not node.loading then load(node) end
			if self.Alive then arrange() end
			return self
		end
		function self:Collapse(id)
			need(id)
			if open[id] then open[id] = nil; arrange() end
			return self
		end
		-- Opens what is already there; a branch that loads on demand stays closed.
		function self:ExpandAll()
			assert(self.Alive, "Control is destroyed")
			for id, node in pairs(nodes) do if node.children and #node.children > 0 then open[id] = true end end
			arrange()
			return self
		end
		function self:CollapseAll()
			assert(self.Alive, "Control is destroyed")
			open = {}; arrange()
			return self
		end
		function self:GetExpanded()
			local result = {}
			for id in pairs(open) do result[#result + 1] = id end
			table.sort(result)
			return result
		end
		function self:SetItems(items, silent)
			assert(self.Alive, "Control is destroyed")
			local list, added = parse(items, nil, {}, 0)
			roots, nodes = list, added
			-- Branches stay open when they are still there with their children.
			for id in pairs(open) do if not nodes[id] or not nodes[id].children then open[id] = nil end end
			settle(silent); arrange()
			return self
		end
		function self:SetChildren(id, items, silent)
			local node = need(id)
			attach(node, items)
			node.ticket = nil
			settle(silent); arrange()
			return self
		end
		-- Asks Load again, now if the branch is open and otherwise when it next opens.
		function self:Reload(id)
			local node = need(id)
			assert(options.Load, "Tree Reload needs a Load function")
			node.lazy = true
			if open[id] then load(node); arrange() else forget(node.children); node.children = nil; settle(); arrange() end
			return self
		end
		function self:GetItem(id)
			local node = nodes[id]
			return node and { Id = node.Id, Text = node.Text, Detail = node.Detail, Parent = node.parent and node.parent.Id or nil } or nil
		end
		-- The Ids from the top of the tree down to this item.
		function self:GetPath(id)
			local result, node = {}, need(id)
			while node do table.insert(result, 1, node.Id); node = node.parent end
			return result
		end
		function self:RevealItem(id)
			local node = need(id)
			local parent = node.parent
			while parent do open[parent.Id] = true; parent = parent.parent end
			if query ~= "" then self:SetQuery("") end
			arrange()
			for index, other in ipairs(flat) do
				if other == node then
					local line, view = window.Target + 1, scroll.Size.Y.Offset
					local top, y = (index - 1) * line, scroll.CanvasPosition.Y
					if top < y or top + line + 7 > y + view then
						scroll.CanvasPosition = Vector2.new(0, C.clamp(top - math.floor((view - line) / 2), 0, math.max(0, scroll.CanvasSize.Y.Offset - view)))
					end
					break
				end
			end
			return self
		end
		function self:SetQuery(text)
			assert(self.Alive, "Control is destroyed")
			assert(type(text) == "string" and #text <= 256, "Tree query must be text under 256 bytes")
			query = text
			if search and search.Text ~= text then search.Text = text end
			scroll.CanvasPosition = Vector2.new(0, 0)
			arrange()
			return self
		end
		if search then self._scope:Connect(search:GetPropertyChangedSignal("Text"), function()
			if search.Text ~= query then self:SetQuery(C.truncate(search.Text, 256)) end
		end) end
		self._layout()
		for _, id in ipairs(options.Expanded or {}) do self:Expand(id) end
		return self
	end
	return M
end
