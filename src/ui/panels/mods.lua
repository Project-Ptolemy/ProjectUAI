-- Mod navigation and live readouts use the normal client presentation primitives.
-- Scripted extensions own their own full host changes through the mod runner.
return function(env)
	local mods = env.require("runtime/ui_mods")
	local runner = env.require("runtime/ui_mod_runner")
	local nativePanels = env.require("runtime/ui_mod_panels")
	local nativeView = env.require("ui/mod_panel")
	local clock = env.require("runtime/clock")
	local dispose = env.require("runtime/dispose")
	local sessions = env.require("agent/session")
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local page = env.require("ui/panels/page")
	local preview = env.require("ui/mod_preview")
	local overlay = env.require("ui/overlay")
	local M = {}
	function M.new(parent, app)
		local panel, alive, visible, dirty = {}, true, true, true
		local metricsDirty, painting, disabling = true, false, false
		local queueRefresh, cancelRefresh
		local currentView, selectedPanel, liveRecord, metrics, tabs = nil, app.modPanelSelection, nil, {}, {}
		local scroll = P.scroll(parent, { name = "UiModsWorkspace", size = UDim2.fromScale(1, 1),
			padding = page.padding() })
		local workspace = P.column(scroll.instance, { name = "UiModsWorkspaceBody", auto = "Y",
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.lg })
		local overview = P.column(workspace, { name = "UiModsOverview", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.md, layoutOrder = 1 })
		local stateRow = P.row(overview, { name = "UiModsWorkspaceState", auto = "Y", gap = theme.space.xs,
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		local dot = P.statusDot(stateRow, { layoutOrder = 1 })
		local status = P.text(stateRow, { name = "UiModsWorkspaceStatus", text = "Loading mods…", role = "caption",
			color = theme.color.textSecondary, wrap = true, auto = "Y", size = UDim2.new(1, -theme.size.dot - theme.space.xs, 0, 0), layoutOrder = 2 })
		local introduction = page.header(overview, { name = "UiModsWorkspaceIntro", titleName = "UiModsTitle",
			title = "Mod workspace", captionName = "UiModsWorkspaceDescription", caption = "", layoutOrder = 1 })
		local title, description = introduction.title, introduction.caption
		local idle = page.empty(overview, { name = "UiModsIdle", icon = "palette", title = "No mod is active",
			text = "A mod changes how UAI looks or adds pages of its own. Pick a ready-made one, or ask UAI to build one for you.", layoutOrder = 0 })
		local warning = P.text(overview, { name = "UiModsWorkspaceNotice", text = "", role = "small", visible = false,
			color = theme.toneColor("warn"), wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 3 })
		local actions = P.row(overview, { name = "UiModsWorkspaceActions", auto = "Y", wrap = true,
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 4 })
		local manage = P.button(actions, { name = "ManageUiMods", text = "Browse and manage mods", variant = "primary", size = "sm", layoutOrder = 1,
			onClick = function() if alive and visible then app.showUiMods() end end })
		local disable = P.button(actions, { name = "DisableWorkspaceMods", text = "Turn off", variant = "ghost", size = "sm", layoutOrder = 2,
			onClick = function(button)
				if not alive or not visible or disabling then return end
				local found, session = pcall(sessions.current)
				if not found or type(session) ~= "table" or type(session.disableUiMods) ~= "function" then
					overlay.toast("The conversation is unavailable. Open a conversation before disabling mods.", "warn", 5); return
				end
				disabling = true; button.setBusy(true)
				clock.spawn(function()
					local ok, result = pcall(session.disableUiMods)
					disabling = false
					if not alive then return end
					button.setBusy(false)
					if not visible then return end
					if not ok or type(result) ~= "table" then
						overlay.toast("Disabling UI mods stopped unexpectedly. Review the active mod before trying again.", "warn", 5); return
					end
					local needsAttention = result.ok ~= true or type(result.data) == "table" and result.data.persisted == false
					overlay.toast(type(result.text) == "string" and result.text or "The mod cleanup returned no status.", needsAttention and "warn" or "info", 5)
				end)
			end })
		disable.instance.Visible = false
		local panels = P.column(workspace, { name = "UiModsWorkspacePanels", auto = "Y", visible = false,
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 2 })
		local navigation = P.row(panels, { name = "UiModPanelTabs", auto = "Y", wrap = true,
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 2 })
		local content = P.column(panels, { name = "UiModsWorkspaceContent", auto = "Y",
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 3 })
		local function requestRefresh()
			if alive and visible and not painting and (dirty or metricsDirty) then queueRefresh() end
		end
		local function navigate(action)
			if not alive or not visible then return end
			if action == "micro_goals" then app.showGoals()
			elseif action == "commands" then app.showCommands()
			elseif action == "shortcuts" then app.showShortcuts()
			elseif action == "ui_mods" then app.showUiMods()
			elseif action == "new_chat" then app.newConversation()
			else app.show(action) end
		end
		-- A mod's prompt button sends its message as the user would, and only on their click.
		local function send(text)
			if not alive or not visible then return end
			local sent, why = sessions.current().send(text)
			if not sent then overlay.toast(tostring(why), "warn", 4); return end
			app.show("chat")
		end
		local function refreshMetrics()
			if not alive or not visible or not currentView or liveRecord and liveRecord.spec.kind == "script" then return end
			local session = sessions.current()
			local snapshot = session.modMetrics()
			if not alive or not visible or session.id ~= sessions.activeId then metricsDirty = true; return end
			metrics = type(snapshot) == "table" and snapshot or {}
			currentView.refresh()
		end
		local function showPanel(id)
			if not alive or not visible or not liveRecord or not tabs[id] then return end
			local position = scroll.instance.CanvasPosition
			selectedPanel = id
			if currentView then currentView.destroy() end
			if liveRecord.spec.kind == "script" then
				app.modPanelSelection = id
				currentView = nativeView.new(content, id)
			else currentView = preview.renderVisual(content, liveRecord.spec, { panelId = id,
				metric = function(selector) return metrics[selector] end, navigate = navigate, send = send }) end
			for key, button in pairs(tabs) do button.setVariant(key == id and "secondary" or "ghost") end
			scroll.instance.CanvasPosition = position
			metricsDirty = true; requestRefresh()
		end
		local function paint()
			local record, state = mods.getActive(), mods.state()
			if not alive or not visible then dirty = true; return end
			local position = scroll.instance.CanvasPosition
			if currentView then currentView.destroy(); currentView = nil end
			for _, holder in ipairs({ navigation, content }) do
				for _, child in ipairs(holder:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			end
			tabs, liveRecord = {}, record
			local run = runner.state()
			local safeMode = env.context.safeMode
			disable.instance.Visible = not safeMode and (record ~= nil or state.selectedId ~= nil or run.busy == true)
			panels.Visible = not safeMode and record ~= nil
			title.Text = record and record.spec.name or "Mod workspace"
			description.Text = record and (record.spec.description or "")
				or "No mod is active. A visual mod changes appearance or adds panels. A script mod adds its own controls and behavior."
			local stateText, tone = "", "neutral"
			if safeMode then
				title.Text = "Safe mode"
				description.Text = "Mods are disabled for this run. Reload normally to apply a saved mod."
			elseif not liveRecord then
				if run.status == "starting" then stateText, tone = "Starting mod", "info" end
			elseif liveRecord.spec.kind == "script" then
				local version = tostring(liveRecord.version)
				stateText, tone = "Active script mod · version " .. version, "good"
				if run.status == "starting" or run.status == "disabled" then
					local phase = run.status == "starting" and "Starting" or "Stopped"
					stateText, tone = phase .. " · script mod · version " .. version, "warn"
				end
				local scriptPanels = nativePanels.list(liveRecord.spec.id)
				local found
				for _, item in ipairs(scriptPanels) do if item.key == selectedPanel then found = true end end
				selectedPanel = found and selectedPanel or (scriptPanels[1] and scriptPanels[1].key)
				for index, item in ipairs(scriptPanels) do
					local key = item.key
					tabs[key] = P.button(navigation, { name = "UiModNativeTab_" .. item.id, text = item.title, size = "sm",
						variant = selectedPanel == key and "secondary" or "ghost", layoutOrder = index, onClick = function() showPanel(key) end })
				end
				if selectedPanel then showPanel(selectedPanel)
				else P.text(content, { name = "UiModScriptWorkspace", text = "This script mod has no workspace panels. Its source is available in Manage UI mods.",
					role = "small", color = theme.color.textSecondary, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0) }) end
			else
				stateText, tone = "Active visual mod · version " .. tostring(liveRecord.version), "good"
				local found
				for _, item in ipairs(liveRecord.spec.panels) do if item.id == selectedPanel then found = true end end
				selectedPanel = found and selectedPanel or (liveRecord.spec.panels[1] and liveRecord.spec.panels[1].id)
				for index, item in ipairs(liveRecord.spec.panels) do
					local id = item.id
					tabs[id] = P.button(navigation, { name = "UiModTab_" .. id, text = item.title, size = "sm",
						variant = selectedPanel == id and "secondary" or "ghost", layoutOrder = index, onClick = function() showPanel(id) end })
				end
				if selectedPanel then showPanel(selectedPanel)
				else P.text(content, { name = "UiModAppearanceOnly", text = "This mod applies appearance settings only.",
					role = "small", color = theme.color.textSecondary, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0) }) end
			end
			status.Text, dot.BackgroundColor3, stateRow.Visible = stateText, theme.toneColor(tone), stateText ~= ""
			-- The window header already names this page; only a mod or safe mode adds a title.
			title.Visible = title.Text ~= env.require("ui/language").text("Mod workspace")
			description.Visible = description.Text ~= ""
			-- With nothing running the page says so in the middle, over the one way forward.
			idle.Visible = not safeMode and record == nil and run.status ~= "starting"
			introduction.root.Visible = not idle.Visible
			actions:FindFirstChildOfClass("UIListLayout").HorizontalAlignment = idle.Visible
				and Enum.HorizontalAlignment.Center or Enum.HorizontalAlignment.Left
			warning.Text, warning.Visible = state.error or "", state.error ~= nil
			-- One page needs neither a heading nor a tab to choose it.
			local count = 0; for _ in pairs(tabs) do count = count + 1 end
			navigation.Visible = count > 1
			manage.setVariant(record and "secondary" or "primary")
			scroll.instance.CanvasPosition = position
		end
		-- Reads can emit a change signal while loading. One deferred refresh keeps
		-- those notifications and metric bursts from rebuilding this surface recursively.
		queueRefresh, cancelRefresh = clock.debounce(function()
			if not alive or not visible or painting then return end
			painting = true
			local ok = pcall(function()
				if dirty then dirty = false; paint() end
				if alive and visible and metricsDirty then metricsDirty = false; refreshMetrics() end
			end)
			painting = false
			if not ok then
				dirty, metricsDirty = false, false
				if alive and visible then
					warning.Text, warning.Visible = "The mod workspace could not refresh. Open Manage UI mods to review saved definitions.", true
				end
			end
			requestRefresh()
		end, 0)
		local function invalidate() if alive then dirty = true; requestRefresh() end end
		local function invalidateMetrics() if alive then metricsDirty = true; requestRefresh() end end
		local releaseMods, releaseRun = mods.changed:connect(invalidate), runner.changed:connect(invalidate)
		local releasePanels = nativePanels.changed:connect(function(_, kind) if kind == "structure" then invalidate() end end)
		local releaseSession = sessions.listChanged:connect(invalidateMetrics)
		local releaseEvent = sessions.anyEvent:connect(function(session, event)
			if session.id == sessions.activeId and event.kind == "goals:changed" then invalidateMetrics() end
		end)
		local releaseUsage = sessions.usageChanged:connect(invalidateMetrics)
		function panel.setVisible(value)
			if not alive then return end
			visible = value == true
			if currentView and currentView.setVisible then currentView.setVisible(visible) end
			if visible then metricsDirty = true; requestRefresh() end
		end
		function panel.select(key)
			if not alive or not nativePanels.snapshot(key) then return nil, "This native mod panel is unavailable" end
			selectedPanel, app.modPanelSelection = key, key; dirty = true; requestRefresh(); return true
		end
		local destroyedConnection
		local cleanup = dispose.add(function()
			if not alive then return end
			alive = false; cancelRefresh(); releaseMods(); releaseRun(); releasePanels(); releaseSession(); releaseEvent(); releaseUsage()
			if destroyedConnection then destroyedConnection:Disconnect() end
			if currentView then currentView.destroy() end
			scroll.instance:Destroy()
		end, "UI mods workspace")
		function panel.destroy() cleanup() end
		destroyedConnection = parent.Destroying:Connect(cleanup)
		requestRefresh()
		return panel
	end
	return M
end
