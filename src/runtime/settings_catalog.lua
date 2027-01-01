-- Search public setting names only. Current values, drafts and credentials never
-- enter this catalog, including when a query names a private field.
return function(env)
	local util = env.require("runtime/util")
	local M = {}
	local groups = {
		{ "general", "General", "appearance text notifications conversation", {
			{ "ui.theme", "Theme", "standard pitch black white dark monochrome Lunar New Year St Patrick's Day Easter Spring Summer Autumn Fall Diwali Winter Halloween Christmas New Year Valentine's Day Earth Day Pride Peace palette colors" },
			{ "ui.seasonalThemes", "Automatic seasonal themes",
				"Halloween October 30 November 2 Christmas December 20 26 New Year December 31 January 2 "
					.. "Valentine's Day February 14 Earth Day April 22 Pride June 1 30 Peace September 21 St Patrick's Day March 17 Easter Lunar New Year Diwali local date schedule holiday" },
			{ "ui.seasonalEffects", "Seasonal effects", "snow falling hearts leaves confetti fireworks ghosts animation motion theme" },
			{ "ui.squareWindow", "Square window", "phone tablet mobile 1:1 ratio small compact size" },
			{ "ui.language", "Language", "translation locale english portuguese spanish indonesian chinese vietnamese thai french german russian turkish polish japanese korean filipino idioma bahasa langue sprache" },
			{ "ui.fontScale", "Text scale", "size accessibility zoom" },
			{ "ui.showReasoning", "Show reasoning", "thinking" },
			{ "ui.showToolCode", "Show the code a tool was given", "scripts" },
			{ "ui.showUsage", "Show token counts", "usage cost" },
			{ "ui.showActivity", "Show the activity card", "progress" },
			{ "ui.suggestReplies", "Suggest replies", "answers options quick chips" },
			{ "ui.notifications", "Notify while minimized", "notifications alerts" },
		} },
		{ "privacy", "Privacy", "credentials password vault storage logging", {
			{ "logs.mirror", "Mirror the log to the console", "diagnostics" },
		} },
		{ "usage", "Usage", "cost tokens requests accounting budget", {} },
		{ "claude_code", "Project UAI", "appearance code editor theme", {
			{ "ui.codeFont", "Code font", "monospace" },
			{ "ui.interfaceFont", "Interface font", "typeface accessibility" },
			{ "ui.transcriptWidth", "Transcript width", "reading narrow wide" },
		} },
		{ "cowork", "Cowork", "bridge desktop browser connection relay", {} },
		{ "import_export", "Import & export", "backup restore configuration", {} },
		{ "agent", "Behaviour", "agent model requests response limits", {
			{ "agent.persona", "Persona", "personality femboy catboy gremlin tsundere goth drill sergeant evil genius brainrot voice style Ponytail" },
			{ "agent.maxTurns", "Step limit", "tool rounds" },
			{ "agent.unlimitedTurns", "Unlimited tool calls", "step limit deadline" },
			{ "agent.goalContinue", "Keep going on micro-goals", "objective tasks plan continue automatic" },
			{ "agent.toolConcurrency", "Parallel tools", "concurrency" },
			{ "agent.toolProfile", "Tool profile", "discovery search" },
			{ "agent.evidence", "Tool evidence", "durable results" },
			{ "agent.toolTimeout", "Tool timeout", "deadline seconds" },
			{ "agent.resultCap", "Tool result cap", "bytes limit" },
			{ "agent.requestTimeout", "Request timeout", "deadline wait seconds" },
			{ "agent.requestUnlimited", "Maximum request wait", "timeout deadline" },
			{ "agent.requestsPerMinute", "Requests per minute", "rate limit rpm inference queue" },
			{ "agent.retries", "Retries", "attempts recovery" },
			{ "agent.stream", "Ask for streams", "streaming reasoning" },
			{ "agent.fallback", "Provider fallback", "recovery" },
			{ "agent.subagentBudget", "Subagent budget", "delegation seconds" },
			{ "agent.subagentUnlimited", "Unlimited subagents", "delegation limits" },
			{ "agent.subagentConcurrency", "Parallel subagents", "delegation concurrency" },
			{ "agent.subagentTurns", "Subagent steps", "delegation rounds" },
			{ "agent.subagentDepth", "Delegation depth", "subagent levels" },
			{ "agent.contextTokens", "Context budget", "memory tokens" },
			{ "agent.contextFraction", "Compact at", "memory fraction" },
			{ "agent.compaction", "Summarise old turns", "memory compaction" },
			{ "agent.maxTokens", "Reply ceiling", "output tokens length" },
			{ "agent.effort", "Effort", "reasoning thinking" },
			{ "agent.temperature", "Temperature", "sampling creativity" },
			{ "agent.replyLanguage", "Reply language", "translation" },
			{ "agent.customInstructions", "Custom instructions", "system prompt" },
		} },
		{ "permissions", "Permissions", "tools allow deny approval", {
			{ "permissions.remember", "Offer to remember", "permissions approvals" },
		} },
		{ "desktop_general", "Window", "desktop general sidebar layout", {
			{ "ui.panel", "Open on", "default panel startup" },
			{ "ui.sidebarCollapsed", "Start with the sidebar collapsed", "navigation collapse" },
			{ "ui.sidebarExpanded", "Keep the panel list open", "navigation expand sidebar" },
		} },
		{ "developer", "Developer", "identity diagnostics executor report problem bug support bundle error help", {
			{ "identity.claudeUa", "Send the Claude Code identity", "user agent headers" },
			{ "identity.version", "Identity version", "user agent" },
		} },
		{ "skills", "Skills", "knowledge memory", {
			{ "memory.enabled", "Use memory", "enabled remember facts" },
		} },
		{ "connectors", "Connectors", "integration tools external", {} },
		{ "obsidian", "Obsidian", "vault notes markdown links", {} },
		{ "infinite_yield", "Infinite Yield", "commands IY", {} },
		{ "plugins", "Plugins", "extensions install", {} },
	}

	-- `translate` also finds a setting by the name the interface shows for it.
	function M.search(query, limit, translate)
		query = type(query) == "string" and util.lower(query:sub(1, 160)):match("^%s*(.-)%s*$") or ""
		limit = math.max(1, math.min(50, math.floor(tonumber(limit) or 30)))
		local found = {}
		if query == "" then return found, 0 end
		local function add(group, path, label, keywords)
			local haystack = util.lower(label .. " " .. (translate and translate(label) .. " " .. translate(group[2]) .. " " or "") .. (path or "") .. " " .. group[2] .. " " .. group[3] .. " " .. keywords)
			for word in query:gmatch("%S+") do if not haystack:find(word, 1, true) then return end end
			found[#found + 1] = { category = group[1], categoryLabel = group[2], path = path, label = label,
				score = util.lower(label) == query and 0 or (util.lower(label):find(query, 1, true) and 1 or 2) }
		end
		for _, group in ipairs(groups) do
			add(group, nil, group[2], group[3])
			for _, item in ipairs(group[4]) do add(group, item[1], item[2], item[3]) end
		end
		table.sort(found, function(a, b)
			if a.score ~= b.score then return a.score < b.score end
			if a.label ~= b.label then return a.label < b.label end
			return (a.path or a.category) < (b.path or b.category)
		end)
		local total = #found
		while #found > limit do table.remove(found) end
		for _, item in ipairs(found) do item.score = nil end
		return found, total
	end

	return M
end
