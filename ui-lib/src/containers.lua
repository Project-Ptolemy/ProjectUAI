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
		local tab = setmetatable(C.owner(window), Tab)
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
		C.reflow(tab, function() layout.Padding = UDim.new(0, (window._metrics or C.tokens.Size).SectionGap or 18) end)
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
		for index, candidate in ipairs(window.Tabs) do candidate._button.LayoutOrder = index end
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
	function Tab:SetVisible(visible)
		assert(self.Alive, "Tab is destroyed")
		self.Visible, self._button.Visible = visible == true, visible == true
		self.Frame.Visible = self.Visible and self._window._activeTab == self
		if not self.Visible and self._window._activeTab == self then
			self._window._activeTab = nil
			self._window:_CloseOverlay()
			for _, tab in ipairs(self._window.Tabs) do if tab.Visible then tab:Select(); break end end
		end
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
	end
	function Tab:Section(options)
		assert(self.Alive, "Tab is destroyed")
		options = type(options) == "string" and { Title = options } or options or {}
		local window = self._window
		local section = setmetatable(C.owner(window, self._scope), Section)
		section._tab, section.Title, section.Description = self, tostring(options.Title or ""), tostring(options.Description or "")
		section.Alive, section.Visible, section.Collapsed, section.Controls = true, true, options.Collapsed == true, {}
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
		-- Rows sit directly on the page; spacing and headings do the grouping.
		section._body = C.node(section, "Frame", section.Frame, {
			Name = "Rows", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1, Visible = not section.Collapsed,
		})
		C.list(section._body, false, 0)
		C.reflow(section, function()
			local width = math.max(1, window._contentWidth - window._contentPad * 2)
			local reserve = options.Collapsible and 72 or 0
			local headingHeight = C.measure(section.Title, math.floor(C.tokens.Type.Heading * window.TextScale + 0.5), width - reserve, section._heading.Font)
			local descriptionHeight = section.Description ~= "" and C.measure(section.Description, 12 * window.TextScale, width - reserve, section._description.Font) or 0
			section._header.Visible = section.Title ~= "" or section.Description ~= ""
			-- A foldable heading is as tall as its target, and "Hide" centers on it.
			if options.Collapsible then headingHeight = math.max(headingHeight, window.Target) end
			section._header.Size = UDim2.new(1, 0, 0, headingHeight + (descriptionHeight > 0 and descriptionHeight + 3 or 0))
			section._heading.Size = UDim2.new(1, -reserve, 0, headingHeight)
			section._description.Position = UDim2.fromOffset(0, headingHeight + 3)
			section._description.Size = UDim2.new(1, -reserve, 0, descriptionHeight)
			if section._collapseLabel then section._collapseLabel.Size = UDim2.fromOffset(64, headingHeight) end
			section._description.Visible = descriptionHeight > 0
		end)
		self.Sections[#self.Sections + 1] = section
		window:_Filter()
		return section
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
		self.Visible = visible == true
		self._window:_Filter()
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
		if self._window.Alive then self._window:_Filter() end
	end
	for _, kind in ipairs({ "Button", "Toggle", "Checkbox", "Slider", "Input", "Dropdown", "Segmented", "Keybind", "ColorPicker", "Label", "Paragraph", "Divider", "Badge", "Progress",
		"NumberInput", "TextView", "ItemList", "ActionGroup", "Callout", "KeyValue" }) do
		Section[kind] = function(section, options)
			return env.require("controls").create(section, kind, options)
		end
	end
	C.elevate(Tab); C.elevate(Section)
	return M
end
