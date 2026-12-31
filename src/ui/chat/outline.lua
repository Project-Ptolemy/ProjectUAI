-- Every prompt in the conversation, newest first, as a list to jump from.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local overlay = env.require("ui/overlay")
	local results = env.require("ui/results")
	local outline = env.require("runtime/conversation_outline")
	local M = { pageSize = 30 }

	local STATUS = {
		open = { "No reply yet", "textTertiary" }, error = { "Failed", "danger" }, stopped = { "Stopped", "warn" },
	}
	local function facts(entry)
		local parts = {}
		if entry.tools > 0 then parts[#parts + 1] = util.pluralise(entry.tools, "tool call") end
		if entry.failures > 0 then parts[#parts + 1] = tostring(entry.failures) .. " failed" end
		parts[#parts + 1] = outline.when(entry.at)
		return table.concat(parts, "  \194\183  ")
	end

	-- `onJump` receives the prompt's stable transcript id after the dialog closes.
	function M.open(session, currentId, onJump)
		if not session or session.removed then return nil end
		local modal = overlay.modal({ title = "Conversation outline", width = theme.size.modalWide, scroll = true,
			description = "Every retained prompt, newest first. Choose one to read from there." })
		if not modal then return nil end
		local entries = outline.build(session.log)
		local query, limit, older = "", M.pageSize, nil
		local render, draw, keys
		local shown, stale = {}, false
		local field = P.field(modal.content, { name = "OutlineFilter", placeholder = "Filter prompts and replies", layoutOrder = 1,
			onChange = function(value) query, limit, stale = value, M.pageSize, true; if render then render() end end,
			onSubmit = function() if stale then draw() end; keys.take() end })
		keys = results.keys(modal, field, function(index) modal.close(); onJump(shown[index].id) end)
		local status = P.text(modal.content, { name = "OutlineStatus", text = "", role = "caption", wrap = true, auto = "Y",
			color = theme.color.textTertiary, size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		local list = P.column(modal.content, { name = "OutlineList", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.hair, layoutOrder = 3 })
		local function entryRow(entry, order)
			local selected = entry.id == currentId
			local row = P.rowButton(list, { name = "Prompt_" .. tostring(entry.id), vertical = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0), padding = { x = theme.space.md, y = theme.space.sm }, gap = theme.space.xxs,
				radius = theme.radius.md, selected = selected, layoutOrder = order,
				onClick = function() modal.close(); onJump(entry.id) end })
			shown[#shown + 1] = entry
			local head = P.row(row.row, { size = UDim2.new(1, 0, 0, theme.text.caption.height), gap = theme.space.sm, layoutOrder = 1 })
			P.text(head, { name = "PromptIndex", text = "#" .. tostring(entry.index) .. (selected and "  \194\183  Reading" or ""),
				role = "caption", auto = "X", color = selected and theme.color.text or theme.color.textTertiary, size = UDim2.new(0, 0, 1, 0), layoutOrder = 1 })
			P.text(head, { name = "PromptFacts", text = facts(entry), role = "caption", truncate = true, align = "Right",
				color = entry.failures > 0 and theme.color.warn or theme.color.textTertiary,
				size = UDim2.new(0, 0, 1, 0), flex = "Fill", layoutOrder = 2 })
			P.text(row.row, { name = "PromptBody", text = entry.text, raw = true, role = "label", wrap = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
			local state = STATUS[entry.status]
			P.text(row.row, { name = "PromptReply", text = state and state[1] or util.ellipsis((env.require("ui/markdown").plain(entry.reply):gsub("%s+", " ")), 160), raw = state == nil, role = "small",
				truncate = true, color = theme.color[state and state[2] or "textSecondary"],
				size = UDim2.new(1, 0, 0, theme.text.small.height), layoutOrder = 3 })
			return row
		end
		function draw()
			if modal.closed then return end
			stale, shown = false, {}
			for _, child in ipairs(list:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			local matches = outline.filter(entries, query)
			local count = math.min(limit, #matches)
			local rows, reading = {}, nil
			for offset = 0, count - 1 do
				local entry = matches[#matches - offset]
				rows[offset + 1] = entryRow(entry, offset + 1)
				if entry.id == currentId then reading = offset + 1 end
			end
			keys.set(rows, reading)
			status.Text = #matches == 0 and (#entries == 0 and "No prompts yet." or "No prompts match this filter.")
				or string.format("Showing %d of %s", count, util.pluralise(#matches, "prompt"))
			older.setEnabled(#matches > count)
		end
		P.button(modal.footer, { text = "Close", variant = "ghost", size = "sm", layoutOrder = 1, onClick = modal.close })
		older = P.button(modal.footer, { name = "OlderPrompts", text = "Show older", variant = "secondary", size = "sm", layoutOrder = 2,
			onClick = function() limit = limit + M.pageSize; draw() end })
		local later, cancel = clock.debounce(draw, 0.12)
		modal.scrim.Destroying:Connect(cancel)
		draw(); render = later
		if env.require("ui/responsive").keyboard then field.focus() end
		return modal
	end
	return M
end
