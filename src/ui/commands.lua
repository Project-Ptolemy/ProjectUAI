-- One searchable destination picker for application actions, settings and conversations.
return function(env)
	local catalog = env.require("runtime/command_catalog")
	local sessions = env.require("agent/session")
	local panes = env.require("ui/settingspanes")
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local results = env.require("ui/results")
	local M = {}
	local current
	local KINDS = { setting = "Settings", conversation = "Conversation", panel = "Page" }
	-- Words people look for that are not in a pane's own name. Searched, never shown.
	local hints = {
		general = "appearance font code theme text size interface scale sidebar notifications",
		privacy = "password credential vault encryption storage remember API keys",
		usage = "tokens cost statistics requests activity",
		claude_code = "identity user agent headers version",
		cowork = "bridge connection address token runtime browser",
		import_export = "copy configuration import export private transfer review",
		agent = "reasoning effort temperature context compaction budgets timeout requests per minute rpm rate cap",
		permissions = "allow ask read only rules tool access",
		desktop_general = "updates desktop auto start discover",
		developer = "MCP debugging diagnostics report problem bug support",
		skills = "instructions inventory skill files",
		connectors = "Obsidian vault notes integrations MCP",
		obsidian = "local Markdown vault notes browse search backlinks edit bridge",
		infinite_yield = "IY commands engine plugins",
		plugins = "customize extensions",
	}
	function M.open(app, query)
		if current and not current.closed then current.close() end
		local extra = {}
		for _, pane in ipairs(panes.PANES) do
			extra[#extra + 1] = { id = pane.id, label = pane.label .. " settings",
				keywords = hints[pane.id], icon = pane.icon, kind = "setting" }
		end
		for index, session in ipairs(sessions.list()) do
			if index > 64 then break end
			extra[#extra + 1] = { id = session.id, label = session.title,
				detail = sessions.folderLabel(session), keywords = "conversation", icon = "message", kind = "conversation" }
		end
		local modal = overlay.modal({ title = "Find a command", width = theme.size.dialog,
			description = env.require("ui/responsive").keyboard and "Up and Down select, Enter opens." or nil, scroll = true })
		if not modal then return nil end
		current = modal
		local list = P.column(modal.content, { name = "CommandResults", auto = "Y", gap = theme.space.hair,
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 3 })
		local count = P.text(modal.content, { name = "CommandCount", text = "", role = "caption", visible = false,
			color = theme.color.textSecondary, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		local matches, keys = {}, nil
		local function choose(index)
			local entry = matches[index]
			if modal.closed or not entry then return end
			modal.close()
			if entry.kind == "panel" then app.show(entry.id)
			elseif entry.kind == "setting" then app.showSettingsDialog(entry.id)
			elseif entry.kind == "conversation" then app.openSession(entry.id)
			elseif entry.id == "new" then app.newConversation()
			elseif entry.id == "search" then app.showSearch()
			elseif entry.id == "folders" then app.manageFolders()
			elseif entry.id == "export" then app.exportConversation()
			elseif entry.id == "focus" then app.focusComposer()
			elseif entry.id == "outline" then app.showOutline()
			elseif entry.id == "shortcuts" then app.showShortcuts()
			elseif entry.id == "microGoals" then app.showGoals()
			elseif entry.id == "uiMods" then app.showUiMods()
			elseif entry.id == "host" then env.require("ui/host_notice").open()
			elseif entry.id == "report" then env.require("ui/report").open()
			elseif entry.id == "tutorial" then env.require("ui/tutorial").open() end
			if entry.id == "scriptGoal" then env.require("ui/code/workflow").open() end
		end
		local function render(value)
			if modal.closed then return end
			for _, child in ipairs(list:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			local total
			matches, total = catalog.find(value, extra, 40)
			-- The whole catalog needs no count; a search says how much it left.
			count.Visible = total > 0 and value:match("%S") ~= nil
			count.Text = tostring(total) .. (total == 1 and " result" or " results")
				.. (total > #matches and " · refine to see more" or "")
			local rows = {}
			for index, entry in ipairs(matches) do
				rows[index] = results.row(list, { name = "Command_" .. entry.kind .. "_" .. entry.id, raw = entry.kind == "conversation", icon = entry.icon,
					label = entry.label, detail = entry.detail, fact = KINDS[entry.kind], layoutOrder = index,
					onClick = function() choose(index) end })
			end
			if #matches == 0 then P.text(list, { name = "CommandEmpty", text = "No matches. Try a setting, page or conversation title.",
				role = "small", color = theme.color.textSecondary, auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0) }) end
			if keys then keys.set(rows) end
			modal.scroll.instance.CanvasPosition = Vector2.new(0, 0)
		end
		local field = P.field(modal.content, { name = "CommandSearch", placeholder = "Search commands, settings and conversations",
			text = query or "", layoutOrder = 1, onChange = render, onSubmit = function() keys.take() end })
		keys = results.keys(modal, field, choose)
		modal.scrim.Destroying:Connect(function() if current == modal then current = nil end end)
		P.button(modal.footer, { text = "Close", variant = "ghost", size = "sm", onClick = modal.close })
		render(query or "")
		task.defer(function() if not modal.closed then field.focus() end end)
		return modal
	end
	return M
end
