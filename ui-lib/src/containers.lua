return function(env)
	local C = env.require("core")
	local motion = env.require("motion")
	local M, Tab, Section = {}, {}, {}
	Tab.__index, Section.__index = Tab, Section
	function M.tab(window, options)
		assert(window.Alive, "Window is destroyed")
		options = type(options) == "string" and { Title = options } or options or {}
		local title = tostring(options.Title or "Tab")
		local id = tostring(options.Id or title)
		for _, tab in ipairs(window.Tabs) do assert(tab.Id ~= id, "Duplicate tab Id: " .. id) end
		local group = options.Group or ""
		assert(type(group) == "string" and #group <= 32, "Tab Group must be text of at most 32 characters")
		local tab = setmetatable(C.owner(window), Tab)
		tab.Group, tab._rows = group, {}
		if group ~= "" and not window._navGroups[group] then
			window._navGroups[group] = C.text(window, window._nav, group, "Small", "Muted", {
				Name = "Group_" .. group, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd, Visible = false,
			})
			local inset = C.pad(window._navGroups[group], 8, 0)
			inset.PaddingTop = UDim.new(0, 6)
		end
		tab.Id, tab.Title, tab.Alive, tab.Visible, tab.Sections = id, title, true, true, {}
		tab._scope:Add(function() tab.Alive = false end)
		tab.Frame = C.scroll(tab, window._content, "Tab_" .. id)
		tab._scope:Connect(tab.Frame.Destroying, function() tab:Destroy() end)
		tab.Frame.Visible = false
		local padding = C.pad(tab.Frame, 16, 12)
		C.reflow(tab, function()
			padding.PaddingLeft, padding.PaddingRight = UDim.new(0, window._contentPad), UDim.new(0, window._contentPad)
			padding.PaddingTop, padding.PaddingBottom = UDim.new(0, math.max(8, window._contentPad - 4)), UDim.new(0, window._bottomPad)
		end)
		local layout = C.list(tab.Frame, false, 18)
		C.reflow(tab, function()
			layout.Padding = UDim.new(0, (window._metrics or C.tokens.Size).SectionGap or 18)
			tab:_Arrange()
		end)
		local heading = env.require("tab_header").mount(tab)
		if window.Signature then env.require("signature").mount(tab) end
		tab._button = C.node(tab, "TextButton", window._nav, { Name = "Tab_" .. id, LayoutOrder = #window.Tabs + 1 })
		C.corner(tab._button)
		local selected, hovered = false, false
		local function edgeOpacity() return (selected or (window._activeTab == tab and window.Contrast == "High")) and 0 or 1 end
		local function textColor(theme) return (window._activeTab == tab or hovered) and theme.Text or theme.Muted end
		local function background(theme) return window._activeTab == tab and theme.Selected or theme.Sidebar end
		local edge = C.stroke(tab, tab._button, "Accent")
		C.bind(tab, edge, { Transparency = edgeOpacity })
		-- Legacy Icon options are ignored. Navigation is always readable text.
		local label = C.text(tab, tab._button, title, "Body", textColor, { Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 1, 0), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		tab._heading, tab._label = heading, label
		tab._badgeTone = "Muted"
		tab._badge = C.text(tab, tab._button, "", "Caption", function(theme) return theme[tab._badgeTone] end, {
			Name = "TabBadge", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 0), Visible = false,
			TextXAlignment = Enum.TextXAlignment.Right, TextWrapped = false,
		})
		local function weight() return env.require("typography").font(window.Typography, window._activeTab == tab and "Bar" or "Body") end
		C.bind(tab, label, { Font = weight })
		C.bind(tab, tab._button, { BackgroundColor3 = background })
		tab._refresh = function()
			motion.to(tab, tab._button, { BackgroundColor3 = background(window.Theme) })
			motion.to(tab, label, { TextColor3 = textColor(window.Theme) })
			label.Font = weight()
			motion.to(tab, edge, { Transparency = edgeOpacity() })
		end
		tab._scope:Connect(tab._button.MouseEnter, function() hovered = true; tab._refresh() end)
		tab._scope:Connect(tab._button.MouseLeave, function() hovered = false; tab._refresh() end)
		tab._scope:Connect(tab._button.SelectionGained, function() selected = true; tab._refresh() end)
		tab._scope:Connect(tab._button.SelectionLost, function() selected = false; tab._refresh() end)
		tab._scope:Connect(tab._button.Activated, function() window:SelectTab(tab) end)
		window.Tabs[#window.Tabs + 1] = tab
		window:_OrderTabs()
		window:_Layout()
		if not window._activeTab then window:SelectTab(tab) end
		return tab
	end
	function Tab:Select() self._window:SelectTab(self); return self end
	function Tab:SetTitle(title)
		assert(self.Alive, "Tab is destroyed")
		self.Title = tostring(title)
		self._heading.Text, self._label.Text = self.Title, self.Title
		self._window:_Layout()
		return self
	end
	-- A short count or status word after the tab's name, such as "3" or "New".
	function Tab:SetBadge(value, kind)
		assert(self.Alive, "Tab is destroyed")
		assert(value == nil or type(value) == "string" or C.finite(value), "Tab badge must be text, a number, or nil")
		local tone = ({ Info = "Accent", Success = "Success", Warning = "Warning", Danger = "Danger" })[kind]
		assert(kind == nil or tone, "Tab badge Kind must be Info, Success, Warning, or Danger")
		local text = C.truncate(value == nil and "" or C.display(value), 12)
		if self._badge.Text == text and self._badgeTone == (tone or "Muted") then return self end
		self._badge.Text, self._badgeTone = text, tone or "Muted"
		self._badge.TextColor3 = self._window.Theme[self._badgeTone]
		self._window:_Layout()
		return self
	end
	function Tab:_HasColumns()
		for _, section in ipairs(self.Sections) do if section.Column and section.Visible then return true end end
		return false
	end
	function Tab:_PageWidth() return math.max(1, self._window._contentWidth - self._window._contentPad * 2) end
	function Tab:_Wide() return self:_PageWidth() >= C.tokens.Size.ColumnsPage * self._window.TextScale end
	function Tab:_ColumnWidth() return math.floor((self:_PageWidth() - C.tokens.Size.ColumnGap) / 2) end
	-- Neighbouring Left and Right sections share a row on a wide page. A narrow
	-- page puts the same sections back in declared order.
	function Tab:_Arrange()
		local used, row, wide = 0, nil, self:_Wide()
		local gap = (self._window._metrics or C.tokens.Size).SectionGap or 18
		for index, section in ipairs(self.Sections) do
			if wide and section.Column then
				if not row then
					used = used + 1
					row = self._rows[used]
					if not row then
						row = { Frame = C.node(self, "Frame", self.Frame, { Name = "Columns", BackgroundTransparency = 1,
							Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }) }
						C.list(row.Frame, true, C.tokens.Size.ColumnGap)
						for order, side in ipairs({ "Left", "Right" }) do
							row[side] = C.node(self, "Frame", row.Frame, { Name = side, BackgroundTransparency = 1, LayoutOrder = order, AutomaticSize = Enum.AutomaticSize.Y })
							row[side .. "List"] = C.list(row[side], false, gap)
						end
						self._rows[used] = row
					end
					row.Frame.LayoutOrder = index
					for _, side in ipairs({ "Left", "Right" }) do
						row[side].Size = UDim2.fromOffset(self:_ColumnWidth(), 0)
						row[side .. "List"].Padding = UDim.new(0, gap)
					end
				end
				section._row = row
				if section.Frame.Parent ~= row[section.Column] then section.Frame.Parent = row[section.Column] end
			else
				row, section._row = nil, nil
				if section.Frame.Parent ~= self.Frame then section.Frame.Parent = self.Frame end
			end
			section.Frame.LayoutOrder = index
		end
		self:_ShowRows()
	end
	-- An empty row would still take a gap.
	function Tab:_ShowRows()
		for _, row in ipairs(self._rows) do
			local shown = false
			for _, section in ipairs(self.Sections) do
				if section._row == row and section.Frame.Visible then shown = true; break end
			end
			row.Frame.Visible = shown
		end
	end
	function Tab:SetVisible(visible)
		assert(self.Alive, "Tab is destroyed")
		self.Visible, self._button.Visible = visible == true, visible == true
		self.Frame.Visible = self.Visible and self._window._activeTab == self
		if not self.Visible and self._window._activeTab == self then
			self._window._activeTab = nil
			self._window:_CloseOverlay()
			for _, tab in ipairs(self._window.Tabs) do if tab.Visible then tab:Select(); break end end
		end
		-- The first tab shown after all of them were hidden opens.
		if self.Visible and not self._window._activeTab then self:Select() end
		self._refresh()
		self._window:_Layout()
		return self
	end
	function Tab:Destroy()
		if not self.Alive then return end
		self:SetVisible(false)
		self.Alive = false
		for index = #self.Sections, 1, -1 do self.Sections[index]:Destroy() end
		for index, tab in ipairs(self._window.Tabs) do if tab == self then table.remove(self._window.Tabs, index); break end end
		self._scope:Destroy()
		self.Frame:Destroy(); self._button:Destroy()
		if self._window.Alive then self._window:_OrderTabs() end
	end
	function Tab:Section(options)
		assert(self.Alive, "Tab is destroyed")
		options = type(options) == "string" and { Title = options } or options or {}
		local window = self._window
		assert(options.Column == nil or options.Column == "Left" or options.Column == "Right", "Section Column must be Left or Right")
		local depends = env.require("dependencies")
		local rules, mode = depends.parse(window, options)
		-- Checked before anything mounts, so a mistake leaves no empty section behind.
		local spec, confirm = options.Action, nil
		if spec ~= nil then
			assert(type(spec) == "table" and type(spec.Text) == "string" and #spec.Text > 0 and #spec.Text <= 40, "Section Action needs Text of 1-40 characters")
			assert(type(spec.Callback) == "function", "Section Action needs a Callback")
			assert(spec.Style == nil or spec.Style == "Danger", "Section Action Style must be Danger")
			confirm = env.require("controls").confirmation(spec.Confirm, function() return spec.Text end, spec.Style)
		end
		local section = setmetatable(C.owner(window, self._scope), Section)
		section.Column = options.Column
		section._tab, section.Title, section.Description = self, tostring(options.Title or ""), tostring(options.Description or "")
		section.Alive, section.Visible, section.Collapsed, section.Controls = true, true, options.Collapsed == true, {}
		section._ownVisible = true
		section._scope:Add(function() section.Alive = false end)
		section.Frame = C.node(section, "Frame", self.Frame, {
			Name = "Section_" .. section.Title, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = #self.Sections + 1,
		})
		section._scope:Connect(section.Frame.Destroying, function() section:Destroy() end)
		C.list(section.Frame, false, 6)
		section._header = C.node(section, "TextButton", section.Frame, {
			Name = "SectionHeader", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 0,
			Selectable = options.Collapsible == true,
		})
		section._heading = C.text(section, section._header, section.Title, "Heading", "Text", { Size = UDim2.new(1, -24, 0, 22) })
		section._description = C.text(section, section._header, section.Description, "Caption", "Muted", { Position = UDim2.fromOffset(0, 24), TextYAlignment = Enum.TextYAlignment.Top })
		if options.Collapsible then
			section._collapseLabel = C.text(section, section._header, section.Collapsed and "Show" or "Hide", "Caption", "Muted", {
				Position = UDim2.new(1, -64, 0, 0), Size = UDim2.fromOffset(64, window.Target), TextXAlignment = Enum.TextXAlignment.Right, TextWrapped = false })
			section._scope:Connect(section._header.Activated, function() section:SetCollapsed(not section.Collapsed) end)
		end
		if options.Action ~= nil then section:_MountAction(options.Action, confirm) end
		-- Rows sit directly on the page; spacing and headings do the grouping.
		section._body = C.node(section, "Frame", section.Frame, {
			Name = "Rows", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1, Visible = not section.Collapsed,
		})
		C.list(section._body, false, 0)
		C.reflow(section, function()
			local width = section:_Width()
			local fold = options.Collapsible and 72 or 0
			local actionWidth = section._action and section._action.measure() or 0
			local reserve = fold + (actionWidth > 0 and actionWidth + 8 or 0)
			local headingHeight = C.measure(section.Title, math.floor(C.tokens.Type.Heading * window.TextScale + 0.5), width - reserve, section._heading.Font)
			local descriptionHeight = section.Description ~= "" and C.measure(section.Description, 12 * window.TextScale, width - reserve, section._description.Font) or 0
			section._header.Visible = section.Title ~= "" or section.Description ~= "" or section._action ~= nil
			-- A foldable heading is as tall as its target, and "Hide" centers on it.
			if options.Collapsible then headingHeight = math.max(headingHeight, window.Target) end
			if section._action then
				-- The target reaches past the heading, which keeps columns side by side level.
				local target = math.max(window.Target, headingHeight)
				section._action.button.Position, section._action.button.Size = UDim2.new(1, -fold, 0, math.floor((headingHeight - target) / 2)), UDim2.fromOffset(actionWidth, target)
			end
			section._header.Size = UDim2.new(1, 0, 0, headingHeight + (descriptionHeight > 0 and descriptionHeight + 3 or 0))
			section._heading.Size = UDim2.new(1, -reserve, 0, headingHeight)
			section._description.Position = UDim2.fromOffset(0, headingHeight + 3)
			section._description.Size = UDim2.new(1, -reserve, 0, descriptionHeight)
			if section._collapseLabel then section._collapseLabel.Size = UDim2.fromOffset(64, headingHeight) end
			section._description.Visible = descriptionHeight > 0
		end)
		self.Sections[#self.Sections + 1] = section
		if rules then depends.attach(section, rules, mode) end
		-- The first column of a page may widen its window.
		if section.Column and window._autoWidth then window:_Layout() else self:_Arrange() end
		window:_Filter()
		return section
	end
	-- One quiet text action at the end of the heading, such as "Reset" or "Refresh".
	function Section:_MountAction(spec, confirm)
		local window, busy, hovered = self._window, false, false
		local button = C.node(self, "TextButton", self._header, { Name = "SectionAction", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0) })
		C.corner(button)
		local function color(theme)
			if busy then return theme.Disabled end
			return spec.Style == "Danger" and theme.Danger or hovered and theme.Text or theme.Secondary
		end
		local label = C.text(self, button, spec.Text, "Caption", color, { Name = "SectionActionLabel", Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Right, TextWrapped = false })
		local ring = C.stroke(self, button, "Accent"); ring.Transparency = 1
		local function refresh() label.TextColor3 = color(window.Theme) end
		self._scope:Connect(button.MouseEnter, function() hovered = true; refresh() end)
		self._scope:Connect(button.MouseLeave, function() hovered = false; refresh() end)
		self._scope:Connect(button.SelectionGained, function() ring.Transparency = 0 end)
		self._scope:Connect(button.SelectionLost, function() ring.Transparency = 1 end)
		local function run()
			if busy or not self.Alive then return end
			busy = true; refresh()
			self._scope:Spawn(function()
				C.call(window, spec.Callback)
				busy = false
				if self.Alive then refresh() end
			end)
		end
		self._scope:Connect(button.Activated, function()
			if busy or self._unmet then return end
			if confirm then confirm(window, run) else run() end
		end)
		self._action = { button = button, measure = function() return math.max(window.Touch and window.Target or 0, C.width(spec.Text, 12 * window.TextScale, label.Font) + 4) end }
	end
	function Section:_Width() return self.Column and self._tab:_Wide() and self._tab:_ColumnWidth() or self._tab:_PageWidth() end
	function Section:_ApplyDependency()
		if self._dependsMode == "Disable" then
			for _, control in ipairs(self.Controls) do control:_ApplyDisabled() end
		else self:_ApplyVisible() end
	end
	function Section:_ApplyVisible()
		self.Visible = self._ownVisible and not (self._unmet and self._dependsMode == "Hide")
		if not self.Visible then for _, control in ipairs(self.Controls) do control:_CancelInteraction() end end
		if self.Column and self._window._autoWidth then self._window:_Layout() end
		self._window:_Filter()
	end
	function Section:SetCollapsed(collapsed)
		assert(self.Alive, "Section is destroyed")
		self.Collapsed = collapsed == true
		if self._collapseLabel then self._collapseLabel.Text = self.Collapsed and "Show" or "Hide" end
		self._window:_Filter()
		self._window:_Refresh()
		return self
	end
	function Section:SetVisible(visible)
		assert(self.Alive, "Section is destroyed")
		self._ownVisible = visible == true
		self:_ApplyVisible()
		return self
	end
	function Section:SetTitle(title)
		assert(self.Alive, "Section is destroyed")
		self.Title = tostring(title)
		self._heading.Text = self.Title
		self._window:_Layout(); self._window:_Filter()
		return self
	end
	function Section:SetDescription(description)
		assert(self.Alive, "Section is destroyed")
		self.Description = tostring(description)
		self._description.Text = self.Description
		self._window:_Layout()
		return self
	end
	function Section:Destroy()
		if not self.Alive then return end
		self.Alive = false
		for index = #self.Controls, 1, -1 do self.Controls[index]:Destroy() end
		for index, section in ipairs(self._tab.Sections) do if section == self then table.remove(self._tab.Sections, index); break end end
		self._scope:Destroy()
		self.Frame:Destroy()
		if self._tab.Alive then self._tab:_Arrange() end
		if self._window.Alive then self._window:_Filter() end
	end
	for _, kind in ipairs({ "Button", "Toggle", "Checkbox", "Slider", "Input", "Dropdown", "Segmented", "Keybind", "ColorPicker", "Label", "Paragraph", "Divider", "Badge", "Progress",
		"NumberInput", "TextView", "ItemList", "ActionGroup", "Callout", "KeyValue", "RangeSlider", "Table", "Chart", "Log", "PlayerDropdown", "Stats",
		"SortList", "VectorInput", "CodeInput", "Tree" }) do
		Section[kind] = function(section, options)
			return env.require("controls").create(section, kind, options)
		end
	end
	function Section:ProfileManager(options) return env.require("profilemanager").ProfileManager(self, options) end
	C.elevate(Tab); C.elevate(Section)
	return M
end
