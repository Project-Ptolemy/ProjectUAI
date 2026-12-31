-- Loaded conversation browsing with independent title/content and state filters.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local sessions = env.require("agent/session")
	local metadata = env.require("runtime/conversation_metadata")
	local overlay = env.require("ui/overlay")
	local results = env.require("ui/results")
	local outline = env.require("runtime/conversation_outline")
	local clock = env.require("runtime/clock")
	local util = env.require("runtime/util")
	local M = {}
	function M.open(app)
		local modal = overlay.modal({ title = "Conversations", description = 'Search titles and recent messages. Use "phrases" or -exclude.',
			width = theme.size.modalWide, scroll = true })
		if not modal then return nil end
		local query, filter = "", "all"
		local render, refresh, keys
		local stale = false
		local function open(session)
			if modal.closed then return end
			if sessions.get(session.id) ~= session then
				render(); overlay.toast("This conversation is no longer available.", "warn"); return
			end
			modal.close(); app.openSession(session.id)
		end
		local shown = {}
		local field = P.field(modal.content, { name = "ConversationSearch", placeholder = "Find a conversation", layoutOrder = 1,
			onChange = function(value) query, stale = util.trim(value), true; if render then render() end end,
			-- Enter can arrive before the search has settled; it means the text on screen.
			onSubmit = function() if stale and refresh then refresh() end; keys.take() end })
		keys = results.keys(modal, field, function(index) open(shown[index]) end)
		local filters = P.row(modal.content, { name = "ConversationFilters", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.xs, layoutOrder = 2 })
		local selectFilter, filterMenu
		selectFilter = P.button(filters, { name = "ConversationFilter", text = "All conversations", variant = "secondary", size = "sm",
			trailing = "chevron",
			onClick = function()
				if modal.closed then return end
				if filterMenu and not filterMenu.closed then filterMenu.close(); return end
				local options = {
					{ label = "All conversations", value = "all" }, { label = "Pinned", value = "pinned" },
					{ label = "Unread or failed", value = "unread" }, { label = "Running", value = "running" }, { label = "Has draft", value = "draft" },
				}
				for _, option in ipairs(options) do option.selected = option.value == filter end
				filterMenu = overlay.menu({ target = selectFilter.instance, options = options, onSelect = function(value, option)
					if modal.closed then return end
					filter = value; selectFilter.setText(option and option.label or value); render()
				end })
			end })
		local status = P.text(modal.content, { name = "ConversationCount", text = "", role = "caption", color = theme.color.textTertiary, wrap = true,
			auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 3 })
		local rows = P.column(modal.content, { name = "ConversationResults", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.hair, layoutOrder = 4 })
		function refresh()
			if modal.closed then return end
			stale = false
			for _, child in ipairs(rows:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			local entries = query ~= "" and sessions.search(query) or {}
			if query == "" then for _, session in ipairs(sessions.list()) do entries[#entries + 1] = { session = session } end end
			local drawn, count = {}, 0
			shown = {}
			for _, entry in ipairs(entries) do
				local session = entry.session
				local meta = session.metadata
				local wanted = filter == "all" or filter == "pinned" and meta.pinned or filter == "unread" and (meta.unread > 0 or meta.failures > 0)
					or filter == "running" and session.busy or filter == "draft" and session.draft ~= nil
				if wanted then
					count = count + 1
					local detail = { sessions.folderLabel(session) }
					for _, fact in ipairs({ metadata.label(meta), session.busy and "Running" or "", session.draft and "Draft" or "" }) do
						if fact ~= "" then detail[#detail + 1] = fact end
					end
					shown[count] = session
					drawn[count] = results.row(rows, { name = "Conversation_" .. session.id, raw = true, icon = meta.pinned and "pin" or "message",
						iconColor = meta.failures > 0 and theme.color.warn or meta.unread > 0 and theme.color.accent or nil,
						label = session.title, detail = table.concat(detail, "  ·  "), snippet = entry.snippet,
						fact = outline.when(session.updatedAt), layoutOrder = count, onClick = function() open(session) end })
				end
			end
			keys.set(drawn)
			status.Text = util.pluralise(count, "conversation") .. (query ~= "" and ". Search covers recent saved text." or "")
		end
		local update, cancel = clock.debounce(refresh, 0.15)
		render = update
		local unsubscribe = sessions.listChanged:connect(update)
		modal.scrim.Destroying:Connect(function()
			cancel(); unsubscribe()
			if filterMenu and not filterMenu.closed then filterMenu.close() end
		end)
		P.button(modal.footer, { text = "Close", variant = "ghost", size = "sm", onClick = modal.close })
		refresh(); field.focus()
		return modal
	end
	return M
end
