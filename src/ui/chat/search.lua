-- Search saved transcript events; opening a result navigates by its stable id.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local clock = env.require("runtime/clock")
	local overlay = env.require("ui/overlay")
	local util = env.require("runtime/util")
	local results = env.require("ui/results")
	local outline = env.require("runtime/conversation_outline")
	local ROLES = { { "All", "all" }, { "Messages", "user" }, { "Replies", "assistant:text" }, { "Errors", "error" } }
	local ICONS = { user = "message", ["assistant:text"] = "bot", error = "info" }
	local PROMPT = "Enter words to search the saved transcript."
	local M = {}
	function M.open(session)
		if not session or session.removed then return nil end
		local modal = overlay.modal({ title = "Find in conversation", description = env.require("runtime/search").hint,
			width = theme.size.modalWide, scroll = true })
		if not modal then return nil end
		local query, before, role = "", nil, "all"
		local render, more, refresh, keys
		local hits, stale = {}, false
		local function open(hit)
			local app = env.require("ui/app")
			modal.close(); app.openSession(session.id)
			if app.chatPanel and app.chatPanel.view then app.chatPanel.view.jumpTo(hit.id) end
		end
		local field = P.field(modal.content, { name = "TranscriptSearch", placeholder = "Search this conversation", layoutOrder = 1,
			onChange = function(value) query, before, stale = value, nil, true; if render then render() end end,
			onSubmit = function() if stale then refresh() end; keys.take() end })
		keys = results.keys(modal, field, function(index) open(hits[index]) end)
		local filters = P.row(modal.content, { name = "TranscriptSearchRoles", auto = "Y", wrap = true,
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 2 })
		local buttons = {}
		for index, entry in ipairs(ROLES) do
			local id = entry[2]
			buttons[id] = P.button(filters, { text = entry[1], variant = id == role and "secondary" or "ghost", size = "sm",
				layoutOrder = index, onClick = function()
					if role == id then return end
					buttons[role].setVariant("ghost"); buttons[id].setVariant("secondary")
					role, before = id, nil; render()
				end })
		end
		local status = P.text(modal.content, { name = "TranscriptSearchStatus", text = PROMPT,
			role = "caption", wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 3 })
		local rows = P.column(modal.content, { name = "TranscriptSearchResults", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.hair, layoutOrder = 4 })
		function refresh()
			if modal.closed then return end
			stale = false
			for _, child in ipairs(rows:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			if util.trim(query) == "" then
				hits, status.Text = {}, PROMPT
				keys.set({}); more.instance.Visible = false
				return
			end
			local page = session.searchTranscript(query, { before = before, role = role })
			local within = "all messages"
			for _, entry in ipairs(ROLES) do if entry[2] == role and role ~= "all" then within = entry[1]:lower() end end
			status.Text = util.pluralise(#page.items, "result") .. " in " .. within
				.. (page.clipped and ". Long messages search their first 16 KiB." or "")
				.. (page.complete and ". Saved history searched." or ". Continue to search older history.")
			hits = page.items
			local shown = {}
			for index, hit in ipairs(hits) do
				shown[index] = results.row(rows, { name = "SearchResult_" .. tostring(hit.id), raw = true, icon = ICONS[hit.kind] or "message",
					iconColor = hit.kind == "error" and theme.color.danger or nil,
					label = hit.label, snippet = hit.snippet, fact = outline.when(hit.at), layoutOrder = index, onClick = function() open(hit) end })
			end
			keys.set(shown)
			more.instance.Visible = page.nextBefore ~= nil
			more.nextBefore = page.nextBefore
		end
		local update, cancel = clock.debounce(refresh, 0.15)
		render = update
		-- Below the results it continues, and only while there is more to search: a bar
		-- of its own would take the room of two results on a short screen.
		more = P.button(modal.content, { name = "OlderSearchResults", text = "Search older", variant = "secondary", size = "sm", layoutOrder = 5,
			onClick = function()
				before = more.nextBefore; refresh()
				modal.scroll.instance.CanvasPosition = Vector2.new(0, 0)
			end })
		more.instance.Visible = false
		modal.scrim.Destroying:Connect(cancel)
		field.focus()
		return modal
	end
	return M
end
