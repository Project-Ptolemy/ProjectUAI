-- Searchable application destinations, independent of presentation and execution.
return function(env)
	local search = env.require("runtime/search")
	local M = {}
	M.items = {
		{ id = "scriptGoal", icon = "spark", label = "Script-making goal", detail = "Define, inspect, plan, build, validate and review script progress", kind = "action" },
		{ id = "microGoals", icon = "target", label = "Micro-goals", detail = "Focus on small tasks, dependencies, progress and completion evidence", kind = "action" },
		{ id = "chat", icon = "message", label = "Open Chat", detail = "Conversations and the message composer", kind = "panel" },
		{ id = "code", icon = "code", label = "Open Code", detail = "Editor, files, explorer, remotes, history and scripts", kind = "panel" },
		{ id = "providers", icon = "plug", label = "Providers library", detail = "Add a provider, endpoint, API key or model", kind = "panel" },
		{ id = "tools", icon = "wrench", label = "Review tools", detail = "Search capabilities and tool permissions", kind = "panel" },
		{ id = "infinite", icon = "infinity", label = "Open Infinite Yield", detail = "Run commands, manage plugins, make a plugin, script its live functions", kind = "panel" },
		{ id = "agents", icon = "bot", label = "Monitor subagents", detail = "Background tasks, progress and reports", kind = "panel" },
		{ id = "cowork", icon = "monitor", label = "Open Cowork", detail = "Browser workspace and local bridge connection", kind = "panel" },
		{ id = "logs", icon = "document", label = "Open Logs", detail = "Requests, transport failures and diagnostics", kind = "panel" },
		{ id = "vault", icon = "book", label = "Open Master Vault", detail = "Search Markdown recipes, fixes, remote contracts and project knowledge", kind = "panel" },
		{ id = "mods", icon = "palette", label = "Open Mod workspace", detail = "Custom appearance, scripted extensions and mod panels", kind = "panel" },
		{ id = "uiMods", icon = "palette", label = "Manage UI mods", detail = "Create, preview, edit, apply, disable, import and export shareable mods", kind = "action" },
		{ id = "new", icon = "plus", label = "New conversation", detail = "Choose a title and folder", kind = "action" },
		{ id = "search", icon = "search", label = "Search conversations", detail = "Find retained messages and replies", kind = "action" },
		{ id = "outline", icon = "list", label = "Conversation outline", detail = "Jump to any prompt in the open conversation", kind = "action" },
		{ id = "folders", icon = "folder", label = "Manage conversation folders", detail = "Organize chats without changing their game context", kind = "action" },
		{ id = "export", icon = "download", label = "Export conversation", detail = "Copy or save retained dialogue as Markdown", kind = "action" },
		{ id = "focus", icon = "pencil", label = "Focus message", detail = "Return to your current composer draft", kind = "action" },
		{ id = "shortcuts", icon = "keyboard", label = "Keyboard shortcuts", detail = "Keys for commands, search, settings and focus", kind = "action" },
		{ id = "host", icon = "shield", label = "Check this host", detail = "Missing functions and what stops working without them", kind = "action" },
		{ id = "report", icon = "shield", label = "Report a problem", detail = "Copy a diagnostic report for our Discord: bug, error, crash, support, help", kind = "action" },
		{ id = "tutorial", icon = "graduation", label = "Open Tutorial", detail = "Getting started and choosing a provider", kind = "action" },
	}
	function M.find(query, extra, limit)
		local match, rows = search.compile(query), {}
		local function add(items)
			for _, entry in ipairs(items or {}) do
				local score = match(entry.label, entry.detail, entry.keywords, entry.id)
				if score then rows[#rows + 1] = { entry = entry, score = score, order = #rows + 1 } end
			end
		end
		add(M.items); add(extra)
		table.sort(rows, function(a, b)
			if a.score ~= b.score then return a.score > b.score end
			return a.order < b.order
		end)
		local cap = tonumber(limit) or 40
		if cap ~= cap or cap == math.huge or cap == -math.huge then cap = 40 end
		cap = math.max(1, math.min(100, math.floor(cap)))
		local result = {}
		for index = 1, math.min(cap, #rows) do result[index] = rows[index].entry end
		return result, #rows
	end
	return M
end
