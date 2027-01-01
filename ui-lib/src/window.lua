return function(env)
	local C = env.require("core")
	local T = env.require("theme")
	local motion = env.require("motion")
	local Window = {}
	Window.__index = Window
	local function parentScreen(screen, requested)
		if requested then
			assert(typeof(requested) == "Instance", "Parent must be a Roblox instance")
			screen.Parent = requested
			return
		end
		if type(gethui) == "function" then
			local ok, parent = pcall(gethui)
			if ok and parent and pcall(function() screen.Parent = parent end) then return end
		end
		if pcall(function() screen.Parent = env.services.CoreGui end) then return end
		local player = env.services.Players.LocalPlayer
		assert(player, "UI LIB requires a local player or an explicit Parent")
		screen.Parent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 10)
		assert(screen.Parent, "UI LIB could not find PlayerGui")
	end
	function Window:Give(resource) return self._scope:Add(resource) end
	function Window:OnDestroy(callback) return self:Give(callback) end
	function Window:Get(id) return self.Controls[id] end
	function Window:GetActiveTab() return self._activeTab end
	function Window:GetSearch() return self._query end
	function Window:SetSearch(query)
		assert(self.Alive, "Window is destroyed")
		assert(type(query) == "string", "Search must be a string")
		-- Filtering works with or without the optional search field.
		self._query = C.truncate(query, 256)
		if self._search then self._search.Text = self._query end
		self:_Filter()
		return self
	end
	function Window:Reveal(id, options)
		assert(self.Alive, "Window is destroyed")
		local control = self.Controls[id]
		assert(control and control.Alive, "Unknown control Id: " .. tostring(id))
		assert(options == nil or type(options) == "table", "Reveal options must be a table")
		return self:_RevealControl(control, options and options.Highlight == true)
	end
	function Window:_RevealControl(control, highlight)
		local section, tab = control._section, control._section._tab
		self:Show()
		tab:SetVisible(true); section:SetVisible(true); section:SetCollapsed(false); control:SetVisible(true)
		self:SetSearch(""); self:SelectTab(tab)
		local function reveal()
			if not self.Alive or not control.Alive or self._activeTab ~= tab then return end
			local top = control.Frame.AbsolutePosition.Y - tab.Frame.AbsolutePosition.Y
			local height, bottom = tab.Frame.AbsoluteSize.Y, top + control.Frame.AbsoluteSize.Y
			local y = tab.Frame.CanvasPosition.Y
			if top < 8 or control.Frame.AbsoluteSize.Y > height - 16 then y = y + top - 8
			elseif bottom > height - 8 then y = y + bottom - height + 8 end
			tab.Frame.CanvasPosition = Vector2.new(tab.Frame.CanvasPosition.X, math.max(0, y))
		end
		reveal()
		-- AutomaticSize/list layout may settle after this public call returns.
		self._scope:Delay(0, reveal)
		if highlight then control:_Highlight() end
		return control
	end
	function Window:OpenFinder() return env.require("finder").open(self) end
	function Window:Command(options) return env.require("finder").command(self, options) end
	function Window:Undo() return env.require("history").undo(self) end
	function Window:Redo() return env.require("history").redo(self) end
	function Window:GetHistory()
		if not self._history then return 0, 0 end
		return #self._history.past, #self._history.future
	end
	-- Callbacks for view state. Each returns a function that stops it.
	local function listen(window, name, callback)
		assert(window.Alive, "Window is destroyed")
		assert(type(callback) == "function", name .. " expects a function")
		local key = {}
		window._signals[name] = window._signals[name] or {}
		window._signals[name][key] = callback
		return function() window._signals[name][key] = nil end
	end
	function Window:OnVisibilityChanged(callback) return listen(self, "OnVisibilityChanged", callback) end
	function Window:OnTabChanged(callback) return listen(self, "OnTabChanged", callback) end
	function Window:_Signal(name, ...)
		local callbacks = {}
		for key, callback in pairs(self._signals[name] or {}) do callbacks[key] = callback end
		for key, callback in pairs(callbacks) do
			if not self.Alive then return end
			if self._signals[name][key] then C.call(self, callback, ...) end
		end
	end
	function Window:GetState()
		if not self.Alive then return "Destroyed" end
		return self.Visible and "Open" or self._launcher.Visible and "Minimized" or "Hidden"
	end
	-- Every stored value passes here once it changed, silently or not. Without a
	-- control, the appearance changed.
	function Window:_KeysChanged() if self._keyList then self._keyList:_Soon() end end
	function Window:_ValueChanged(control)
		if control and self._history then self._history.changed(control) end
		if control and control.Id then env.require("dependencies").update(self, control.Id) end
		self:_KeysChanged()
		if self._autosave and (not control or (control.Id and control._normalize and control.Persist ~= false)) then self._autosave.schedule() end
	end
	function Window:Tab(options) return env.require("containers").tab(self, options) end
	-- Plain text is the title: window:Notify("Saved") says so instead of showing nothing.
	local function described(options, name)
		if type(options) == "string" then return { Title = options } end
		assert(options == nil or type(options) == "table", name .. " takes text or a table such as { Title = \"Saved\" }")
		return options
	end
	function Window:Notify(options) return env.require("overlays").notify(self, described(options, "Notify")) end
	function Window:Dialog(options) return env.require("overlays").dialog(self, described(options, "Dialog")) end
	function Window:Prompt(options) return env.require("overlays").prompt(self, described(options, "Prompt")) end
	function Window:KeybindList(options) return env.require("keylist").new(self, options) end
	function Window:Hud(options) return env.require("hud").new(self, options) end
	function Window:Confirm(options)
		options = described(options, "Confirm") or {}
		return self:Dialog({
			Title = options.Title or "Confirm action", Content = options.Content,
			Buttons = {
				{ Text = options.CancelText or "Cancel" },
				{ Text = options.ConfirmText or "Confirm", Style = options.Danger and "Danger" or "Primary", Callback = options.Callback },
			},
		})
	end
	-- Waits for the answer: true for the confirming action, false for anything else.
	function Window:Ask(options)
		assert(self.Alive, "Window is destroyed")
		options = C.copy(described(options, "Ask") or {})
		local answer, finished = false, false
		local function finish() finished = true end
		local release = self._scope:Add(finish)
		env.require("overlays").dialog(self, {
			Title = options.Title or "Confirm action", Content = options.Content,
			Dismissible = options.Dismissible, OnClose = finish,
			Buttons = {
				{ Text = options.CancelText or "Cancel" },
				{ Text = options.ConfirmText or "Confirm", Style = options.Danger and "Danger" or "Primary", OnChoose = function() answer = true end },
			},
		})
		while not finished do task.wait() end
		release(false)
		C.reclaim()
		return answer
	end
	function Window:_CloseOverlay()
		if self._overlay then self._overlay:Close() end
	end
	function Window:_Refresh(animated)
		if not self.Alive then return end
		if not animated then motion.stopAll(self, true) end
		for binding in pairs(self._paint) do
			if binding.node.Parent then
				local goals = {}
				for key, value in pairs(binding.properties) do
					local resolved
					if type(value) == "function" then resolved = value(self.Theme) else resolved = self.Theme[value] end
					if animated and (key:find("Color", 1, true) or key:find("Transparency", 1, true)) then goals[key] = resolved
					else binding.node[key] = resolved end
				end
				if next(goals) then motion.to(binding.owner, binding.node, goals) end
			end
		end
	end
	-- One component's own colors, for changes that touch nothing else.
	function Window:_Repaint(owner)
		self:_KeysChanged()
		for binding in pairs(owner._bindings or {}) do
			if binding.node.Parent then
				motion.stop(self, binding.node, true)
				for key, value in pairs(binding.properties) do
					if type(value) == "function" then binding.node[key] = value(self.Theme) else binding.node[key] = self.Theme[value] end
				end
			end
		end
	end
	function Window:SetReducedMotion(value)
		assert(self.Alive, "Window is destroyed")
		assert(type(value) == "boolean", "ReducedMotion must be a boolean")
		self._motionOverride, self.ReducedMotion = value, value
		motion.stopAll(self, true)
		return self
	end
	function Window:SetTheme(name, accent)
		self.Theme = T.resolve(name, accent)
		self._themeName, self._accent = name or "Dark", accent
		-- The action carries the mode it offers: sun in Dark, moon in Light.
		if self._themeIcon then self._themeIcon(self._themeName == "Light") end
		self:_Refresh()
		return self
	end
	function Window:GetTheme() return self._themeName, self._accent end
	function Window:ToggleTheme()
		return self:SetTheme(self._themeName == "Dark" and "Light" or "Dark", self._accent)
	end
	function Window:SetTextScale(value)
		assert(self.Alive, "Window is destroyed")
		assert(C.finite(value), "TextScale must be a finite number")
		self.TextScale = C.clamp(value, 0.85, 1.5)
		self:_Refresh()
		self:_Layout()
		return self
	end
	function Window:SetSize(width, height)
		assert(self.Alive, "Window is destroyed")
		assert(C.finite(width) and C.finite(height), "Window size must contain finite numbers")
		self._requestedWidth, self._requestedHeight = C.clamp(width, 280, 1600), C.clamp(height, 240, 1200)
		self._autoWidth, self._autoHeight = false, false
		self:_Layout()
		return self
	end
	function Window:GetSize()
		return math.floor(self._width), math.floor(self._height)
	end
	function Window:ResetSize()
		assert(self.Alive, "Window is destroyed")
		self._requestedWidth, self._requestedHeight = self._initialWidth, self._initialHeight
		self._autoWidth, self._autoHeight = self._initialAutoWidth, self._initialAutoHeight
		self._position, self._launcherPosition = nil, nil
		self:_Layout()
		return self
	end
	function Window:SetTitle(title, subtitle)
		assert(self.Alive, "Window is destroyed")
		self.Title = tostring(title)
		self._title.Text, self._launcherTitle.Text = self.Title, self.Title
		if subtitle ~= nil then self._subtitle.Text = tostring(subtitle) end
		self:_Layout()
		return self
	end
	function Window:_ReleaseKeys()
		for binding in pairs(self._keys) do if binding.release then binding.release() end end
	end
	function Window:_CancelCapture()
		if self._captureControl then self._captureControl:_CancelInteraction() end
		self._capture, self._captureControl = nil, nil
	end
	function Window:Show()
		if not self.Alive or self.Visible then return self end
		local from = self._launcher.Visible and { Position = self._launcher.Position, Size = self._launcher.Size }
		motion.stopAll(self, true)
		self.Visible = true
		self.Frame.Visible, self._launcher.Visible = true, false
		-- A title bar dragged while minimized is the window, so it opens there.
		if self._launcherPosition then
			self._position = Vector2.new(self._launcherPosition.X + self._launcher.Size.X.Offset - self._width, self._launcherPosition.Y)
			self._launcherPosition = nil
		end
		self._launcherDot.Visible = false
		self:_Layout()
		if from then motion.roll(self, self.Frame, from) else motion.reveal(self, self.Frame) end
		self:_Signal("OnVisibilityChanged", true)
		return self
	end
	function Window:Hide()
		if not self.Alive then return self end
		local shown = self.Visible
		self:_Conceal()
		if shown then self:_Signal("OnVisibilityChanged", false) end
		return self
	end
	function Window:_Conceal()
		C.releaseFocus(self)
		self:_CloseOverlay()
		self:_CancelCapture()
		self:_ReleaseKeys()
		C.cancelGesture(self)
		for release in pairs(self._presses) do release() end
		motion.stopAll(self, true)
		self.Visible = false
		self.Frame.Visible, self._launcher.Visible = false, false
		pcall(function()
			local selected = env.services.GuiService.SelectedObject
			if selected and selected:IsDescendantOf(self.ScreenGui) then env.services.GuiService.SelectedObject = nil end
		end)
	end
	-- A notification that arrives while the window is minimized leaves a dot on
	-- its title bar, the only part of it still on screen.
	function Window:_PulseLauncher()
		if not self._launcher.Visible then return end
		self._launcherDot.Visible = true
	end
	function Window:Minimize()
		if not self.Alive or not self.Visible then return self end
		-- The window rolls up into its own title bar. Its right edge stays put,
		-- so the button that opens it again is where the last one was pressed.
		local from = { Position = self.Frame.Position, Size = self.Frame.Size }
		self:_Conceal()
		if self.Alive then
			self._launcher.Visible = true
			self:_Layout()
			motion.roll(self, self._launcher, from)
			self:_Signal("OnVisibilityChanged", false)
		end
		return self
	end
	function Window:Toggle()
		if self.Visible then return self:Minimize() end
		return self:Show()
	end
	function Window:Destroy()
		if not self.Alive then return end
		C.releaseFocus(self)
		self:_CloseOverlay()
		self:_CancelCapture()
		self:_ReleaseKeys()
		-- A change made just before closing is still written.
		if self._autosave then self._autosave.flush() end
		if not self.Alive then return end
		motion.stopAll(self, true)
		self.Alive, self.Visible = false, false
		C.cancelGesture(self)
		self._capture = nil
		if env.windows[self.Id] == self then env.windows[self.Id] = nil end
		self._scope:Destroy()
		self.ScreenGui:Destroy()
		self.Controls, self.Tabs, self._toasts = {}, {}, {}
	end
	function Window:SelectTab(target)
		local tab = target
		if type(target) == "string" then
			tab = nil
			for _, candidate in ipairs(self.Tabs) do
				if candidate.Id == target then tab = candidate; break end
			end
		end
		assert(tab and tab._window == self and tab.Alive, "Unknown tab")
		if not tab.Visible then return self end
		if self._activeTab == tab then self:_RevealTab(); return self end
		local previous = self._activeTab
		if previous then C.releaseFocus(self, previous.Frame) end
		self:_CloseOverlay()
		self:_CancelCapture()
		self:_ReleaseKeys()
		C.cancelGesture(self)
		self._activeTab = tab
		for _, candidate in ipairs(self.Tabs) do candidate.Frame.Visible = candidate == tab and candidate.Visible end
		if previous then previous._refresh() end
		tab._refresh()
		self:_Filter()
		self:_RevealTab()
		if previous then motion.reveal(self, self._content, self.Theme.Canvas, 14) end
		self:_Signal("OnTabChanged", tab)
		return self
	end
	-- Tabs keep their declared order, gathered under the first tab of their group.
	function Window:_OrderTabs()
		local groups, count = {}, 0
		for index, tab in ipairs(self.Tabs) do
			if not groups[tab.Group] then count = count + 1; groups[tab.Group] = count end
			tab._button.LayoutOrder = groups[tab.Group] * 1000 + index
		end
		for name, entry in pairs(self._navGroups) do
			if groups[name] then entry.LayoutOrder = groups[name] * 1000 end
		end
	end
	function Window:_NavTabs()
		local list = {}
		for _, tab in ipairs(self.Tabs) do if tab.Alive and tab.Visible then list[#list + 1] = tab end end
		table.sort(list, function(a, b) return a._button.LayoutOrder < b._button.LayoutOrder end)
		return list
	end
	function Window:_RevealTab()
		local tab, nav = self._activeTab, self._nav
		if not self.Alive or not self._compact or not nav or not nav.Visible or not self._navPad or not tab or not tab.Alive or not tab.Visible then return end
		local width = nav.Size.X.Scale * self._width + nav.Size.X.Offset
		if width < 1 then return end
		-- All tab widths and their order belong to the library. Resolve their
		-- canvas extents without depending on a later native list-layout pass.
		local leftPad, rightPad, gap = self._navPad.PaddingLeft.Offset, self._navPad.PaddingRight.Offset, self._navLayout.Padding.Offset
		local offset, count, left, right = leftPad, 0
		for _, candidate in ipairs(self:_NavTabs()) do
			if count > 0 then offset = offset + gap end
			local finish = offset + candidate._button.Size.X.Offset
			if candidate == tab then left, right = offset, finish end
			offset, count = finish, count + 1
		end
		if not left then return end
		local x = nav.CanvasPosition.X
		if right - left > width - leftPad - rightPad then x = left - leftPad
		elseif left < x then x = left - leftPad
		elseif right > x + width then x = right + rightPad - width end
		x = C.clamp(x, 0, math.max(0, offset + rightPad - width))
		if x ~= nav.CanvasPosition.X then nav.CanvasPosition = Vector2.new(x, nav.CanvasPosition.Y) end
	end
	function Window:_Filter()
		self:_KeysChanged()
		local query = C.lower(self._query)
		local count = 0
		for _, tab in ipairs(self.Tabs) do
			local tabCount, sectionCount = 0, 0
			for _, section in ipairs(tab.Sections) do
				local matches = 0
				for _, control in ipairs(section.Controls) do
					local visible = control.Visible and (query == ""
						or C.lower(control.Text .. " " .. control.Description .. " " .. section.Title):find(query, 1, true) ~= nil)
					control.Frame.Visible = visible
					if visible then matches = matches + 1 end
				end
				section.Frame.Visible = section.Visible and (matches > 0 or query == "")
				section._body.Visible = not section.Collapsed or query ~= ""
				if section.Visible then
					tabCount = tabCount + matches
					if section.Frame.Visible then sectionCount = sectionCount + 1 end
				end
			end
			tab:_ShowRows()
			if tab == self._activeTab then count = tabCount end
			if tab._signature then tab._signature.Visible = query == "" and sectionCount > 0 end
			if tab._summary then
				tab._introMatches = query == "" or tabCount > 0
				tab._intro.Visible = self.TabHeader ~= "Hidden" and tab._introMatches
				tab._summary.Text = query ~= "" and string.format("%d matching control%s", tabCount, tabCount == 1 and "" or "s")
					or string.format("%d control%s  /  %d section%s", tabCount, tabCount == 1 and "" or "s", sectionCount, sectionCount == 1 and "" or "s")
			end
		end
		self._empty.Visible = query ~= "" and count == 0
		self:_QueueFit()
	end
	-- Without a chosen Height a window is as tall as its fullest tab, up to the
	-- default. Folding, searching and switching tabs never move its edges.
	function Window:_NaturalHeight()
		local metrics, tallest = self._metrics, 0
		for _, tab in ipairs(self.Tabs) do
			if tab.Alive and tab.Visible then
				local height, blocks = 0, 0
				if self.TabHeader ~= "Hidden" then height, blocks = tab._intro.Size.Y.Offset, 1 end
				local wide, columns = tab:_Wide(), nil
				local function close()
					if columns then height, columns = height + math.max(columns.Left, columns.Right), nil end
				end
				for _, section in ipairs(tab.Sections) do
					if section.Visible then
						local own = (section.Title ~= "" or section.Description ~= "") and section._header.Size.Y.Offset + 6 or 0
						for _, control in ipairs(section.Controls) do
							if control.Visible then own = own + control.Frame.Size.Y.Offset end
						end
						if wide and section.Column then
							if not columns then columns, blocks = { Left = 0, Right = 0 }, blocks + 1 end
							local side = section.Column
							columns[side] = columns[side] + (columns[side] > 0 and metrics.SectionGap or 0) + own
						else
							close()
							height, blocks = height + own, blocks + 1
						end
					end
				end
				close()
				if tab._signature and blocks > 0 then height, blocks = height + tab._signature.Size.Y.Offset, blocks + 1 end
				tallest = math.max(tallest, height + math.max(0, blocks - 1) * metrics.SectionGap)
			end
		end
		local natural = tallest + math.max(8, self._contentPad - 4) + self._bottomPad + self._chromeHeight
		if self._solo or self._compact then return natural end
		-- A long list of tabs deserves the room as much as a long page does.
		local shown, rail = self:_NavTabs(), 16
		for _, tab in ipairs(shown) do rail = rail + tab._button.Size.Y.Offset + 2 end
		for _, heading in pairs(self._navGroups) do if heading.Visible then rail = rail + heading.Size.Y.Offset + 2 end end
		return math.max(natural, self._header.Size.Y.Offset + rail)
	end
	function Window:_Fit()
		self._fitQueued = false
		if not self.Alive or not self._autoHeight or #self.Tabs == 0 then return end
		local key = table.concat({ self._contentWidth, self.TextScale, self.Density, self.TabHeader, tostring(self.Touch), tostring(self._solo) }, "|")
		local low = self._solo and 160 or self.Touch and 280 or 260
		local natural = math.max(low, math.ceil(self:_NaturalHeight()))
		-- Content that comes and goes may grow the window but never shrinks it.
		if key == self._fitKey then natural = math.max(natural, self._fitHeight) end
		local previous = self._fitHeight
		self._fitKey, self._fitHeight = key, natural
		if previous ~= natural then self:_Layout() end
	end
	function Window:_QueueFit()
		if self._fitQueued or not self.Alive or not self._autoHeight then return end
		self._fitQueued = true
		task.defer(function()
			if not self.Alive then return end
			C.reclaim()
			self:_Fit()
		end)
	end
	function Window:_RevealFocused()
		local focused = env.services.UserInputService:GetFocusedTextBox()
		if not focused or not focused:IsDescendantOf(self.ScreenGui) then return end
		local ancestor = focused.Parent
		while ancestor and ancestor ~= self.ScreenGui do
			if ancestor:IsA("ScrollingFrame") then
				local top = focused.AbsolutePosition.Y - ancestor.AbsolutePosition.Y
				local bottom = top + focused.AbsoluteSize.Y
				local height = ancestor.AbsoluteSize.Y
				local y = ancestor.CanvasPosition.Y
				if focused.AbsoluteSize.Y > height - 16 then
					-- A multiline field may be taller than the keyboard-safe view.
					-- Reveal its editing line rather than alternately jumping to
					-- opposite ends of an impossible-to-fit field.
					local lineTop = 0
					if focused.MultiLine and focused.CursorPosition > 0 then
						local before = focused.Text:sub(1, focused.CursorPosition - 1)
						lineTop = math.max(0, C.measure(before, focused.TextSize, focused.AbsoluteSize.X - 24, focused.Font) - focused.TextSize) + 10
					end
					local lineBottom = top + lineTop + focused.TextSize + 8
					if top + lineTop < 8 then y = y + top + lineTop - 8
					elseif lineBottom > height - 8 then y = y + lineBottom - height + 8 end
				elseif top < 8 then y = y + top - 8
				elseif bottom > height - 8 then y = y + bottom - height + 8 end
				ancestor.CanvasPosition = Vector2.new(ancestor.CanvasPosition.X, math.max(0, y))
			end
			ancestor = ancestor.Parent
		end
	end
	function Window:_Layout(resizing)
		if not self.Alive then return end
		-- Layout always states the settled geometry, so an unfinished roll ends here.
		motion.stop(self, self.Frame); motion.stop(self, self._launcher)
		local uis = env.services.UserInputService
		self.Touch = uis.TouchEnabled == true
		self._metrics = env.require("density").resolve(self.Density, self.Touch, self.TextScale)
		self.Target = self._metrics.Target
		local size, origin = self._viewport.AbsoluteSize, self._viewport.AbsolutePosition
		if size.X < 1 or size.Y < 1 then
			local camera = env.services.Workspace.CurrentCamera
			size = camera and camera.ViewportSize or Vector2.new(800, 600)
		end
		local availableHeight, keyboardVisible = size.Y, false
		pcall(function()
			if uis.OnScreenKeyboardVisible then
				keyboardVisible = true
				local keyboard = uis.OnScreenKeyboardSize
				local top = uis.OnScreenKeyboardPosition.Y
				availableHeight = top > 0 and math.min(size.Y, top - origin.Y) or size.Y - keyboard.Y
			end
		end)
		availableHeight = math.max(1, availableHeight)
		local margin = math.min(self.Touch and 8 or 16, size.X / 10, availableHeight / 10)
		local preferredWidth, preferredHeight = self._requestedWidth, self._requestedHeight
		-- An automatic phone window leaves the game visible around it. Fit to
		-- the full safe viewport before the keyboard clamp, so transient keyboard
		-- space never replaces a chosen size or the automatic sizing preference.
		if self.Touch and self._autoWidth then preferredWidth = math.min(preferredWidth, math.max(280, math.floor(size.X * 0.9))) end
		if self.Touch and self._autoHeight then preferredHeight = math.min(preferredHeight, math.max(240, math.floor(size.Y * 0.76))) end
		-- One tab needs no navigation, so a small tool is a small window.
		local shown, columns = 0, false
		for _, tab in ipairs(self.Tabs) do
			if tab.Alive and tab.Visible then shown, columns = shown + 1, columns or tab:_HasColumns() end
		end
		self._solo = shown <= 1
		if columns and self._autoWidth then
			-- Two columns need the room that navigation would otherwise take from them.
			preferredWidth = (self._solo and T.Size.Width or T.Size.ColumnsWidth) * math.max(1, self.TextScale)
			if self.Touch then preferredWidth = math.min(preferredWidth, math.floor(size.X * 0.9)) end
		elseif self._solo and self._autoWidth and #self.Tabs > 0 then preferredWidth = math.min(preferredWidth, T.Size.SoloWidth * math.max(1, self.TextScale)) end
		if self._autoHeight and self._fitHeight then preferredHeight = math.min(preferredHeight, self._fitHeight) end
		local width = math.max(1, math.min(preferredWidth, size.X - margin * 2))
		local height = math.max(1, math.min(preferredHeight, availableHeight - margin * 2))
		local x = self._position and self._position.X or (size.X - width) / 2
		local y = self._position and self._position.Y or (availableHeight - height) / 2
		x = C.clamp(x, margin, math.max(margin, size.X - width - margin))
		y = C.clamp(y, margin, math.max(margin, availableHeight - height - margin))
		self._rect = { x = margin, y = margin, width = math.max(1, size.X - margin * 2), height = math.max(1, availableHeight - margin * 2) }
		local changedSpace = self._layoutSpace and (self._layoutSpace.width ~= size.X or self._layoutSpace.height ~= size.Y
			or self._layoutSpace.x ~= origin.X or self._layoutSpace.y ~= origin.Y or self._layoutSpace.availableHeight ~= availableHeight
			or self._layoutSpace.touch ~= self.Touch)
		if changedSpace or (self.Touch and not resizing and (self._width ~= width or self._height ~= height)) then C.cancelGesture(self) end
		self._layoutSpace = { width = size.X, height = size.Y, x = origin.X, y = origin.Y, availableHeight = availableHeight, touch = self.Touch }
		self._width, self._height = width, height
		local short = not self._solo and height < (self.Touch and 280 or 260)
		self._compact = width < (self._solo and 400 or T.Size.Compact) or short
		self._contentPad = self.Touch and self._compact and self._metrics.MobilePad or self._metrics.Pad
		-- The touch grip's strip already gives a page room to end.
		self._bottomPad = self.Touch and 4 or self._contentPad
		local header = math.max(math.ceil(T.Size.Header * math.min(1.2, self.TextScale)), self.Target + (self.Touch and 4 or 8))
		local nav = self._compact and not self._solo and math.max(T.Size.Tabs, self.Target + (self.Touch and 4 or 8)) or 0
		local sidebar = (self._compact or self._solo) and 0 or math.floor(T.Size.Sidebar * math.min(1.28, math.max(1, self.TextScale)))
		local searchFocused = self._search and uis:GetFocusedTextBox() == self._search
		local searchVisible = self._search and (searchFocused or ((height >= 300 or self._autoHeight) and not (self.Touch and keyboardVisible)))
		if self._compact and height < 240 then nav = 0 end
		if height < header + self.Target then header = 0 end
		self.Frame.Size = UDim2.fromOffset(math.floor(width), math.floor(height))
		self.Frame.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
		self._header.Size = UDim2.new(1, 0, 0, header)
		self._header.Visible = header > 0
		-- One quiet bar: title, then the subtitle in whatever room is left.
		local actionSpan = (self.Target + 2) * (2 + (self._themeButton and 1 or 0) + (self._finderButton and 1 or 0)) - 2
		local actionInset = math.floor((header - self.Target) / 2)
		-- Title, tab labels and page content share one left edge.
		local titleInset = self._contentPad
		local navInset = math.max(4, self._contentPad - 8)
		local titleRoom = math.max(1, math.floor(width - titleInset - actionSpan - actionInset - 8))
		local titleWidth = math.min(titleRoom, C.width(self.Title, 14 * self.TextScale, self._title.Font) + 2)
		-- Desktop search lives in the title bar, so pages start with content.
		local searchWidth = math.floor(T.Size.HeaderSearch * math.max(1, self.TextScale))
		local searchInBar = self._search and not self.Touch and header > 0 and titleRoom - titleWidth - 10 >= searchWidth
		local search = searchVisible and not searchInBar and self.Target + 10 or 0
		self._title.Position, self._title.Size = UDim2.fromOffset(titleInset, 0), UDim2.fromOffset(titleWidth, header)
		-- The separator continues the sidebar's edge, so the description starts on
		-- the page's own column. A longer title, or no sidebar, moves it along.
		local divide = titleInset + titleWidth + 10
		local aligned = sidebar > 0 and divide <= sidebar
		if aligned then divide = sidebar end
		local subtitleStart = divide + (aligned and self._contentPad or 11)
		local subtitleRoom = titleInset + titleRoom - subtitleStart - (searchInBar and searchWidth + 10 or 0)
		self._subtitle.Visible = self._subtitle.Text ~= "" and subtitleRoom >= 80 * self.TextScale
		self._subtitle.Position = UDim2.fromOffset(subtitleStart, 0)
		local dividerHeight = math.min(header, 2 * math.floor(7 * self.TextScale + 0.5))
		self._divider.Visible = self._subtitle.Visible
		self._divider.Position = UDim2.fromOffset(divide, math.floor((header - dividerHeight) / 2))
		self._divider.Size = UDim2.fromOffset(1, dividerHeight)
		self._subtitle.Size = UDim2.fromOffset(math.max(1, subtitleRoom), header)
		self._headerActions.Position = UDim2.new(1, -actionSpan - actionInset, 0, actionInset)
		self._headerActions.Size = UDim2.fromOffset(actionSpan, self.Target)
		self._minimize.Size, self._close.Size = UDim2.fromOffset(self.Target, self.Target), UDim2.fromOffset(self.Target, self.Target)
		if self._themeButton then self._themeButton.Size = UDim2.fromOffset(self.Target, self.Target) end
		if self._finderButton then self._finderButton.Size = UDim2.fromOffset(self.Target, self.Target) end
		local bodyHeight = math.max(0, math.floor(height) - header - nav)
		local radius = self.CornerRadius or T.Size.Radius
		self._rail.Position, self._rail.Size = UDim2.fromOffset(0, header), UDim2.fromOffset(sidebar, bodyHeight)
		self._rail.Visible = sidebar > 0
		self._railSurface.Position, self._railSurface.Size = UDim2.fromOffset(0, -radius), UDim2.new(1, radius, 1, radius)
		self._nav.BackgroundTransparency = self._compact and 0 or 1
		self._nav.Position = UDim2.fromOffset(0, header)
		self._nav.Visible = sidebar > 0 or nav > 0
		self._nav.Size = self._compact and UDim2.new(1, 0, 0, nav)
			or UDim2.fromOffset(sidebar, bodyHeight)
		self._navLayout.FillDirection = self._compact and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
		self._nav.ScrollingDirection = self._compact and Enum.ScrollingDirection.X or Enum.ScrollingDirection.Y
		self._nav.AutomaticCanvasSize = self._compact and Enum.AutomaticSize.X or Enum.AutomaticSize.Y
		self._nav.ScrollBarThickness = self._compact and 0 or T.Size.Scrollbar
		self._nav.CanvasPosition = self._compact and Vector2.new(self._nav.CanvasPosition.X, 0) or Vector2.new(0, self._nav.CanvasPosition.Y)
		self._navPad.PaddingLeft, self._navPad.PaddingRight = UDim.new(0, navInset), UDim.new(0, navInset)
		self._navPad.PaddingTop = UDim.new(0, self._compact and math.floor((nav - self.Target) / 2) or 8)
		local grouped = {}
		for _, tab in ipairs(self.Tabs) do
			local badge = tab._badge.Text ~= "" and C.width(tab._badge.Text, 12 * self.TextScale, tab._badge.Font) + 2 or 0
			local reserve = badge > 0 and badge + 8 or 0
			local tabWidth = self._compact and C.clamp(C.width(tab.Title, 14 * self.TextScale, tab._label.Font) + 18, 60, 220) + reserve or sidebar - navInset * 2
			tab._button.Size = UDim2.fromOffset(tabWidth, self.Target)
			tab._label.Size = UDim2.new(1, -16 - reserve, 1, 0)
			tab._badge.Visible, tab._badge.Size = badge > 0, UDim2.new(0, badge, 1, 0)
			if tab.Alive and tab.Visible then grouped[tab.Group] = true end
		end
		-- Group headings belong to the sidebar; the phone strip only keeps the order.
		for name, heading in pairs(self._navGroups) do
			heading.Visible = not self._compact and grouped[name] == true
			heading.Size = UDim2.new(1, 0, 0, math.ceil(26 * self.TextScale))
		end
		self:_RevealTab()
		local top = header + nav
		self._contentWidth = math.max(1, math.floor(width) - sidebar)
		local shared = sidebar > 0 and radius or 0
		-- A touch grip gets its own strip, so it never covers a page's controls.
		local grip = self.Touch and 22 or 2
		self._chromeHeight = top + search + grip
		self._workspace.Position, self._workspace.Size = UDim2.fromOffset(sidebar, top), UDim2.fromOffset(self._contentWidth, bodyHeight)
		self._workspaceSurface.Position, self._workspaceSurface.Size = UDim2.fromOffset(-shared, -radius), UDim2.new(1, shared, 1, radius)
		self._content.Position = UDim2.fromOffset(sidebar, top + search)
		self._content.Size = UDim2.fromOffset(self._contentWidth, math.max(0, bodyHeight - search - grip))
		if self._search then
			self._search.Visible = (searchInBar or searchVisible) == true
			if searchInBar then
				local fieldHeight = self.Target - 4
				self._search.Position = UDim2.fromOffset(math.floor(width) - actionSpan - actionInset - 8 - searchWidth, math.floor((header - fieldHeight) / 2))
				self._search.Size = UDim2.fromOffset(searchWidth, fieldHeight)
			else
				self._search.Position = UDim2.fromOffset(sidebar + self._contentPad, top + 10)
				self._search.Size = UDim2.fromOffset(math.max(1, self._contentWidth - self._contentPad * 2), self.Target)
			end
		end
		self._resize.Visible = height >= 160
		self._resize.Size = UDim2.fromOffset(self.Touch and self.Target or 24, self.Touch and self.Target or 24)
		self._resizeTile.Visible = self.Touch
		self._resizeGlyph.Size = UDim2.fromOffset(self.Touch and 16 or 11, self.Touch and 16 or 11)
		if self._resizeLines then self._resizeLines[1].Visible = self.Touch end
		self._resizeGlyph.Position = UDim2.new(1, self.Touch and -9 or -4, 1, self.Touch and -5 or -4)
		-- Minimized, the window is only its title bar: name and restore. It
		-- hangs from the window's top right corner until it is dragged.
		local bar = header > 0 and header or self.Target + 4
		local barInset = math.floor((bar - self.Target) / 2)
		local barTitle = C.width(self.Title, 14 * self.TextScale, self._launcherTitle.Font) + 2
		local launcherWidth = C.clamp(titleInset + barTitle + 24 + self.Target + barInset, 160 * math.max(1, self.TextScale), 320)
		launcherWidth = math.min(math.floor(launcherWidth), size.X - margin * 2)
		local launcherHeight = bar
		local placeX = self._launcherPosition and self._launcherPosition.X or x + width - launcherWidth
		local placeY = self._launcherPosition and self._launcherPosition.Y or y
		placeX = C.clamp(placeX, margin, math.max(margin, size.X - launcherWidth - margin))
		placeY = C.clamp(placeY, margin, math.max(margin, availableHeight - launcherHeight - margin))
		self._launcher.Position = UDim2.fromOffset(math.floor(placeX), math.floor(placeY))
		self._launcher.Size = UDim2.fromOffset(math.floor(launcherWidth), math.floor(launcherHeight))
		barTitle = math.max(1, math.min(barTitle, launcherWidth - titleInset - 24 - self.Target - barInset))
		self._launcherTitle.Position, self._launcherTitle.Size = UDim2.fromOffset(titleInset, 0), UDim2.fromOffset(barTitle, bar)
		self._launcherDot.Position = UDim2.fromOffset(titleInset + barTitle + 8, math.floor((bar - 6) / 2))
		self._launcherHint.Position = UDim2.new(1, -barInset - math.floor(self.Target / 2), 0, math.floor(bar / 2))
		self._toastHost.Position = UDim2.new(1, -margin, 1, -margin - (size.Y - availableHeight))
		self._toastHost.Size = UDim2.fromOffset(math.min(360, size.X - margin * 2), math.max(1, availableHeight - margin * 2))
		for callback in pairs(self._reflow) do callback() end
		self:_QueueFit()
	end
	function Window:_Move(frame, position)
		local rect = self._rect
		local width, height = frame.Size.X.Offset, frame.Size.Y.Offset
		frame.Position = UDim2.fromOffset(math.floor(C.clamp(position.X, rect.x, math.max(rect.x, rect.x + rect.width - width))),
			math.floor(C.clamp(position.Y, rect.y, math.max(rect.y, rect.y + rect.height - height))))
	end
	function Window.new(options)
		options = options or {}
		local id = options.Id or options.Title or "project-uai"
		assert(type(id) == "string" and #id > 0 and #id <= 100, "Window Id must contain 1-100 characters")
		local appearance = T.normalizeAppearance({ Theme = options.Theme, Accent = options.Accent, Colors = options.Colors,
			Palette = options.Palette, Contrast = options.Contrast, Density = options.Density, Shape = options.Shape,
			Typography = options.Typography, TabHeader = options.TabHeader, CornerRadius = options.CornerRadius,
			TextScale = options.TextScale, ReducedMotion = options.ReducedMotion, SeasonalTheme = options.SeasonalTheme })
		local theme = T.resolve(appearance.Theme, appearance.Accent, appearance.Colors, appearance.Palette, appearance.Contrast)
		if options.Parent ~= nil then assert(typeof(options.Parent) == "Instance", "Parent must be a Roblox instance") end
		if options.ToggleKey ~= nil and options.ToggleKey ~= false then
			assert(typeof(options.ToggleKey) == "EnumItem" and tostring(options.ToggleKey):find("Enum.KeyCode.", 1, true) == 1, "ToggleKey must be an Enum.KeyCode or false")
		end
		assert(options.ReducedMotion == nil or type(options.ReducedMotion) == "boolean", "ReducedMotion must be a boolean")
		assert(options.ThemeToggle == nil or type(options.ThemeToggle) == "boolean", "ThemeToggle must be a boolean")
		assert(options.Signature == nil or type(options.Signature) == "boolean", "Signature must be a boolean")
		assert(options.Finder == nil or type(options.Finder) == "boolean", "Finder must be a boolean")
		assert(options.History == nil or type(options.History) == "boolean", "History must be a boolean")
		assert(options.GameName == nil or type(options.GameName) == "string", "GameName must be a string")
		local toggleKey = options.ToggleKey
		if toggleKey == nil then toggleKey = Enum.KeyCode.RightShift end
		if env.windows[id] then env.windows[id]:Destroy() end
		local self = setmetatable({
			Id = id, Title = tostring(options.Title or "Project UAI"), Alive = true, Visible = true, Signature = options.Signature ~= false,
			Theme = theme, TextScale = appearance.TextScale, CornerRadius = appearance.CornerRadius,
			Palette = appearance.Palette, Contrast = appearance.Contrast, Density = appearance.Density, Shape = appearance.Shape,
			Typography = appearance.Typography, TabHeader = appearance.TabHeader,
			_themeName = appearance.Theme, _accent = appearance.Accent, _colors = appearance.Colors,
			_scope = C.scope(), _paint = {}, _paintNodes = {}, _reflow = {}, _keys = {}, _motions = {}, _presses = {}, _dependents = {}, _signals = {}, _navGroups = {}, _query = "", Controls = {}, Tabs = {}, _toasts = {},
			ReducedMotion = options.ReducedMotion == true, _motionOverride = options.ReducedMotion,
			_requestedWidth = C.number(options.Width, T.Size.Width, 280, 1600),
			_requestedHeight = C.number(options.Height, T.Size.Height, 240, 1200),
			_autoWidth = options.Width == nil, _autoHeight = options.Height == nil,
			ToggleKey = toggleKey,
		}, Window)
		self._initialWidth, self._initialHeight = self._requestedWidth, self._requestedHeight
		self._initialAutoWidth, self._initialAutoHeight = self._autoWidth, self._autoHeight
		self._window = self
		self.ScreenGui = Instance.new("ScreenGui")
		self.ScreenGui.Name = "ProjectUAI_UI_" .. id
		self.ScreenGui.ResetOnSpawn = false
		self.ScreenGui.IgnoreGuiInset = false
		self.ScreenGui.DisplayOrder = C.number(options.DisplayOrder, 80, 0, 10000)
		self.ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		pcall(function() self.ScreenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets end)
		local ok, why = pcall(parentScreen, self.ScreenGui, options.Parent)
		if not ok then self.ScreenGui:Destroy(); error(why, 0) end
		self._viewport = C.node(self, "Frame", self.ScreenGui, { Name = "SafeViewport", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
		self.Frame = C.node(self, "Frame", self._viewport, { Name = "Window", Active = true, ClipsDescendants = true }, { BackgroundColor3 = "Chrome" })
		C.corner(self.Frame, T.Size.Radius, self)
		C.stroke(self, self.Frame, "Edge")
		self._header = C.node(self, "Frame", self.Frame, { Name = "Header", BackgroundTransparency = 1, Active = true })
		self._title = C.text(self, self._header, self.Title, "Bar", "Text", { TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		self._divider = C.node(self, "Frame", self._header, { Name = "TitleDivider", Visible = false }, { BackgroundColor3 = "Border" })
		self._subtitle = C.text(self, self._header, options.Subtitle or "", "Caption", "Muted", { TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		self._headerActions = C.node(self, "Frame", self._header, { BackgroundTransparency = 1 })
		C.list(self._headerActions, true, 2)
		-- Window controls sit directly on the header with no resting fill: the
		-- glyph is the control. Hover and gamepad selection brighten that glyph
		-- instead of painting a tile behind it, and Close warms to the danger
		-- tone rather than shouting in red until it is pointed at. The theme
		-- action builds both reference faces up front and swaps their
		-- visibility, so repeated mode changes rebuild nothing and leak nothing.
		local function headerButton(name, icon, callback, tone, alternate)
			local button = C.node(self, "TextButton", self._headerActions, { Name = name, BackgroundTransparency = 1 })
			C.corner(button)
			local hovered, selected = false, false
			local function glyphColor(theme)
				if selected then return theme.Text end
				if hovered then return (tone == "Danger") and theme.Danger or theme.Text end
				return theme.Muted
			end
			local glyph = C.node(self, "Frame", button, {
				Name = "Glyph", BackgroundTransparency = 1, Size = UDim2.fromOffset(14, 14),
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			})
			local faces = {}
			local function face(iconName)
				local frame = C.icon(self, glyph, iconName, glyphColor, 14)
				frame.AnchorPoint, frame.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
				faces[#faces + 1] = frame
				return frame
			end
			local primary = face(icon)
			local second = alternate and face(alternate) or nil
			local function showAlternate(value)
				if not second then return end
				second.Visible, primary.Visible = value == true, value ~= true
			end
			local focus = C.stroke(self, button, "Accent"); focus.Transparency = 1
			local function repaint()
				local color = glyphColor(self.Theme)
				for _, root in ipairs(faces) do
					for _, line in ipairs(root:GetChildren()) do
						if line:IsA("Frame") then motion.to(self, line, { BackgroundColor3 = color }) end
					end
				end
				motion.to(self, focus, { Transparency = selected and 0 or 1 })
			end
			self._scope:Connect(button.MouseEnter, function() hovered = true; repaint() end)
			self._scope:Connect(button.MouseLeave, function() hovered = false; repaint() end)
			self._scope:Connect(button.SelectionGained, function() selected = true; repaint() end)
			self._scope:Connect(button.SelectionLost, function() selected = false; repaint() end)
			self._scope:Connect(button.Activated, callback)
			return button, showAlternate
		end
		if options.History == true then env.require("history").new(self) end
		if options.Finder == true then
			self._finderButton = headerButton("Finder", "search", function() self:OpenFinder() end)
			self._finderButton.LayoutOrder = -1
		end
		if options.ThemeToggle == true then
			self._themeButton, self._themeIcon = headerButton("Theme", "sun", function() self:ToggleTheme() end, nil, "moon")
			self._themeIcon(self._themeName == "Light")
		end
		self._minimize = headerButton("Minimize", "minus", function() self:Minimize() end)
		self._close = headerButton("Close", "close", function() self:Destroy() end, "Danger")
		self._minimize.LayoutOrder, self._close.LayoutOrder = 1, 2
		self._rail, self._railSurface = C.pane(self, self.Frame, "NavigationRail", "Sidebar")
		self._nav = C.scroll(self, self.Frame, "Tabs")
		C.bind(self, self._nav, { BackgroundColor3 = "Sidebar" })
		self._navLayout = C.list(self._nav, false, 2)
		self._navPad = C.pad(self._nav, 8, 8)
		self._scope:Connect(self._navLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function() self:_RevealTab() end)
		self._scope:Connect(self._nav:GetPropertyChangedSignal("AbsoluteWindowSize"), function() self:_RevealTab() end)
		self._workspace, self._workspaceSurface = C.pane(self, self.Frame, "Workspace", "Canvas")
		self._content = C.node(self, "Frame", self.Frame, { Name = "Content", BackgroundTransparency = 1, ClipsDescendants = true })
		self._empty = C.text(self, self._content, "No matching controls", "Body", "Muted", { Name = "EmptySearch", Visible = false, Position = UDim2.fromOffset(16, 12), Size = UDim2.new(1, -32, 0, 24) })
		if options.Search == true then
			self._search = C.node(self, "TextBox", self.Frame, {
				Name = "Search", Text = "", PlaceholderText = "Search", ClearTextOnFocus = false,
				Font = C.Font, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
			}, { BackgroundColor3 = "Input", TextColor3 = "Text", PlaceholderColor3 = "Muted", TextSize = function() return math.floor(14 * self.TextScale + 0.5) end })
			C.corner(self._search); C.pad(self._search, 8, 0)
			C.fieldBorder(self, self._search)
			self._scope:Connect(self._search:GetPropertyChangedSignal("Text"), function()
				self._query = self._search.Text
				self:_Filter()
				if self._activeTab then self._activeTab.Frame.CanvasPosition = Vector2.new(0, 0) end
			end)
		end
		self._resize = C.node(self, "TextButton", self.Frame, {
			Name = "Resize", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1),
			Size = UDim2.fromOffset(24, 24), Selectable = false, ZIndex = 5,
		})
		local resizeHovered, resizeActive = false, false
		local function resizeColor(theme) return (resizeHovered or resizeActive) and theme.Accent or theme.Muted end
		local function resizeFill(theme) return resizeActive and theme.Pressed or resizeHovered and theme.Hover or theme.Canvas end
		self._resizeTile = C.node(self, "Frame", self._resize, {
			Name = "ResizeTile", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -4, 1, -4), Size = UDim2.fromOffset(26, 26), ZIndex = 5,
		}, { BackgroundColor3 = resizeFill })
		C.corner(self._resizeTile, 6, self)
		local resizeEdge = C.stroke(self, self._resizeTile, "Edge")
		C.bind(self, resizeEdge, { Color = function(theme) return (resizeHovered or resizeActive) and theme.Accent or theme.Canvas end })
		self._resizeGlyph = C.node(self, "Frame", self._resize, {
			Name = "ResizeGlyph", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1), Size = UDim2.fromOffset(16, 16), ZIndex = 6,
		})
		local resizeLines = {}
		for index = 0, 2 do
			local line = C.node(self, "Frame", self._resizeGlyph, {
				Name = "ResizeLine" .. (index + 1), AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.35 + index * 0.17, 0.35 + index * 0.17),
				Size = UDim2.new(0.85 - index * 0.26, 0, 0, 1.5), Rotation = -45, ZIndex = 6,
			}, { BackgroundColor3 = resizeColor })
			C.corner(line, 1)
			resizeLines[#resizeLines + 1] = line
		end
		self._resizeLines = resizeLines
		self._resizeTile.BackgroundTransparency, resizeEdge.Transparency = 1, 1
		local function repaintResize()
			-- At rest only the glyph shows.
			local clear = (resizeHovered or resizeActive) and 0 or 1
			self._resizeTile.BackgroundTransparency, resizeEdge.Transparency = clear, clear
			motion.to(self, self._resizeTile, { BackgroundColor3 = resizeFill(self.Theme) })
			motion.to(self, resizeEdge, { Color = (resizeHovered or resizeActive) and self.Theme.Accent or self.Theme.Canvas })
			for _, line in ipairs(resizeLines) do motion.to(self, line, { BackgroundColor3 = resizeColor(self.Theme) }) end
		end
		local function releaseResize()
			if resizeActive then resizeActive = false; repaintResize() end
		end
		self._scope:Connect(self._resize.MouseEnter, function() resizeHovered = true; repaintResize() end)
		self._scope:Connect(self._resize.MouseLeave, function() resizeHovered = false; repaintResize() end)
		-- The minimized title bar. Its name sits as it does in the open
		-- window, so rolling up and down reads as one surface. It can be dragged anywhere in the safe
		-- viewport, and it restores on a click that was not a drag.
		self._launcher = C.node(self, "TextButton", self._viewport, { Name = "Restore", Visible = false, ClipsDescendants = true }, { BackgroundColor3 = "Chrome" })
		C.corner(self._launcher, T.Size.Radius, self)
		local launcherDragged = false
		self._launcherStroke = C.stroke(self, self._launcher)
		C.bind(self, self._launcherStroke, {
			Color = function(theme) return self._launcherHovered and theme.Border or theme.Edge end,
		})
		self._launcherTitle = C.text(self, self._launcher, self.Title, "Bar", "Text", { Name = "RestoreTitle", TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		self._launcherDot = C.node(self, "Frame", self._launcher, { Name = "RestoreDot", Visible = false, Size = UDim2.fromOffset(6, 6) }, { BackgroundColor3 = "Accent" })
		C.corner(self._launcherDot, 3)
		self._launcherHint = C.icon(self, self._launcher, "plus", function(theme) return self._launcherHovered and theme.Text or theme.Muted end, 14)
		self._launcherHint.AnchorPoint = Vector2.new(0.5, 0.5)
		local function hoverLauncher(value)
			self._launcherHovered = value
			for _, line in ipairs(self._launcherHint:GetChildren()) do
				if line:IsA("Frame") then motion.to(self, line, { BackgroundColor3 = value and self.Theme.Text or self.Theme.Muted }) end
			end
			motion.to(self, self._launcherStroke, { Color = value and self.Theme.Border or self.Theme.Edge })
		end
		self._scope:Connect(self._launcher.MouseEnter, function() hoverLauncher(true) end)
		self._scope:Connect(self._launcher.MouseLeave, function() hoverLauncher(false) end)
		-- A press that moved is a drag, not a restore. The flag is cleared when
		-- the next press begins, so a drag released off the pill cannot swallow
		-- the click after it.
		self._scope:Connect(self._launcher.Activated, function()
			if launcherDragged then launcherDragged = false; return end
			self:Show()
		end)
		self._toastHost = C.node(self, "Frame", self._viewport, { Name = "Notifications", AnchorPoint = Vector2.new(1, 1), BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = 200 })
		local toastLayout = C.list(self._toastHost, false, 8)
		toastLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
		self:_Layout()

		local dragStart, frameStart, sizeStart
		C.pointer(self, self._header, function(input)
			if C.isInside(self._headerActions, input.Position.X, input.Position.Y) then return false end
			motion.stop(self, self.Frame, true)
			dragStart, frameStart = input.Position, self.Frame.Position
		end, function(input)
			self._position = Vector2.new(frameStart.X.Offset + input.Position.X - dragStart.X, frameStart.Y.Offset + input.Position.Y - dragStart.Y)
			self:_Move(self.Frame, self._position)
		end)
		C.pointer(self, self._resize, function(input)
			motion.stop(self, self.Frame, true)
			dragStart, sizeStart = input.Position, self.Frame.AbsoluteSize
			self._position = Vector2.new(self.Frame.Position.X.Offset, self.Frame.Position.Y.Offset)
			resizeActive = true
			local gesture, release = self._gesture, self._gesture.release
			gesture.release = function() release(); releaseResize() end
			repaintResize()
		end, function(input)
			local rect = self._rect
			local maxWidth = math.min(1600, rect.x + rect.width - self._position.X)
			local maxHeight = math.min(1200, rect.y + rect.height - self._position.Y)
			self._requestedWidth = C.clamp(sizeStart.X + input.Position.X - dragStart.X, math.min(280, maxWidth), maxWidth)
			self._requestedHeight = C.clamp(sizeStart.Y + input.Position.Y - dragStart.Y, math.min(240, maxHeight), maxHeight)
			self._autoWidth, self._autoHeight = false, false
			-- This reflow is part of the owning resize gesture. Other reflows,
			-- rotation and keyboard changes still release touch ownership.
			self:_Layout(true)
		end)
		local launcherOrigin, launcherStart
		C.pointer(self, self._launcher, function(input)
			launcherDragged = false
			motion.stop(self, self._launcher, true)
			launcherOrigin, launcherStart = input.Position, self._launcher.Position
			return true
		end, function(input)
			if not launcherStart then return end
			local delta = input.Position - launcherOrigin
			if math.abs(delta.X) > 4 or math.abs(delta.Y) > 4 then launcherDragged = true end
			if not launcherDragged then return end
			self._launcherPosition = Vector2.new(launcherStart.X.Offset + delta.X, launcherStart.Y.Offset + delta.Y)
			self:_Move(self._launcher, self._launcherPosition)
		end, function()
			launcherOrigin, launcherStart = nil, nil
		end)
		local uis = env.services.UserInputService
		self._scope:Connect(uis.InputChanged, function(input)
			local gesture = self._gesture
			if not gesture then return end
			local touch = gesture.input.UserInputType == Enum.UserInputType.Touch
			if (touch and input == gesture.input) or (not touch and input.UserInputType == Enum.UserInputType.MouseMovement) then
				if gesture.owner._scope.alive and gesture.move then gesture.move(input) end
			end
		end)
		self._scope:Connect(uis.InputEnded, function(input)
			for release in pairs(self._presses) do release() end
			local gesture = self._gesture
			if gesture then
				local touch = gesture.input.UserInputType == Enum.UserInputType.Touch
				if (touch and input == gesture.input) or (not touch and input.UserInputType == Enum.UserInputType.MouseButton1) then
					if input.UserInputState ~= Enum.UserInputState.Cancel and gesture.owner._scope.alive and gesture.finish then gesture.finish(input) end
					if self._gesture == gesture then C.cancelGesture(self) end
				end
			end
			for binding in pairs(self._keys) do if binding.ended then binding.ended(input) end end
		end)
		self._scope:Connect(uis.InputBegan, function(input, processed)
			if self._capture then self._capture(input); return end
			if self._overlay and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
				if self._overlay.Dismissible then self:_CloseOverlay() end
				return
			end
			if processed or uis:GetFocusedTextBox() then return end
			if self.ToggleKey and input.KeyCode == self.ToggleKey then self:Toggle(); return end
			if self._overlay then return end
			local key = input.KeyCode
			if self.Visible and (self._finderButton and key == Enum.KeyCode.F or self._history and (key == Enum.KeyCode.Z or key == Enum.KeyCode.Y)) then
				local function down(name)
					local ok, held = pcall(function() return uis:IsKeyDown(Enum.KeyCode["Left" .. name]) or uis:IsKeyDown(Enum.KeyCode["Right" .. name]) end)
					return ok and held
				end
				if down("Control") then
					if key == Enum.KeyCode.F then self:OpenFinder()
					else env.require("history").key(self, key == Enum.KeyCode.Y or down("Shift")) end
					return
				end
			end
			for binding in pairs(self._keys) do if binding.began then binding.began(input) end end
		end)
		self._scope:Connect(uis.WindowFocusReleased, function()
			C.cancelGesture(self); self:_CancelCapture(); self:_ReleaseKeys()
			for release in pairs(self._presses) do release() end
			motion.stopAll(self, true)
		end)
		pcall(function()
			local function preference()
				if self._motionOverride == nil then
					self.ReducedMotion = env.services.GuiService.ReducedMotionEnabled == true
					motion.stopAll(self, true)
				end
			end
			preference()
			self._scope:Connect(env.services.GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"), preference)
		end)
		self._scope:Connect(self._viewport:GetPropertyChangedSignal("AbsoluteSize"), function() self:_Layout() end)
		self._scope:Connect(self._viewport:GetPropertyChangedSignal("AbsolutePosition"), function() self:_Layout() end)
		local cameraRelease
		local function cameraChanged()
			if cameraRelease then cameraRelease(); cameraRelease = nil end
			local camera = env.services.Workspace.CurrentCamera
			if camera then cameraRelease = self._scope:Add(camera:GetPropertyChangedSignal("ViewportSize"):Connect(function() self:_Layout() end)) end
			self:_Layout()
		end
		self._scope:Connect(env.services.Workspace:GetPropertyChangedSignal("CurrentCamera"), cameraChanged)
		cameraChanged()
		for _, property in ipairs({ "OnScreenKeyboardVisible", "OnScreenKeyboardSize", "OnScreenKeyboardPosition", "TouchEnabled" }) do
			pcall(function()
				self._scope:Connect(uis:GetPropertyChangedSignal(property), function()
					self:_Layout()
					self._scope:Delay(0.05, function() self:_RevealFocused() end)
				end)
			end)
		end
		self._scope:Connect(uis.TextBoxFocused, function()
			self:_Layout()
			self._scope:Delay(0.05, function() self:_RevealFocused() end)
		end)
		self._scope:Connect(uis.TextBoxFocusReleased, function() self:_Layout() end)
		self._scope:Connect(self.ScreenGui.Destroying, function() self:Destroy() end)
		self._scope:Connect(self.Frame.Destroying, function() self:Destroy() end)
		env.windows[id] = self
		if options.OnDestroy then self:OnDestroy(options.OnDestroy) end
		motion.reveal(self, self.Frame)
		return self
	end
	C.elevate(Window)
	return Window
end
