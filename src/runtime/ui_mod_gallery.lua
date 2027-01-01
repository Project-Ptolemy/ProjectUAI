-- Ready-made mods that come with the client. Each one is an ordinary portable definition:
-- adding it saves a copy the user owns, and nothing here runs or applies by itself.
return function(env)
	local util = env.require("runtime/util")
	local mods = env.require("runtime/ui_mods")
	local M = {}
	local GUIDE = { { label = "Project UAI UI mods guide", url = "docs/UI_MODS.md" } }
	local function heading(id, label) return { id = id, type = "heading", label = label } end
	local function metric(id, label, selector) return { id = id, type = "metric", label = label, selector = selector } end
	local function progress(id, label, selector) return { id = id, type = "progress", label = label, selector = selector } end
	local function action(id, label, target) return { id = id, type = "action", label = label, action = target } end
	local function prompt(id, label, body) return { id = id, type = "prompt", label = label, body = body } end
	local function visual(id, name, description, appearance, panels)
		return { version = 1, kind = "visual", id = id, name = name, description = description, author = "Project UAI",
			sources = GUIDE, appearance = appearance, panels = panels or {} }
	end
	local function script(id, name, description, source)
		return { version = 1, kind = "script", id = id, name = name, description = description, author = "Project UAI",
			sources = GUIDE, source = source }
	end
	local ENTRIES = {
		visual("focus-board", "Focus board", "Your micro-goals at a glance, with buttons that keep the agent on them.", { accent = "amber" }, {
			{ id = "focus", title = "Focus", description = "One objective, one task at a time.", widgets = {
				progress("goals", "Tasks done", "goals"), progress("context", "Conversation used", "context"),
				action("open", "Open micro-goals", "micro_goals"),
				prompt("next", "Work on the next task", "Continue with the micro-goals. Work through the ready tasks one by one and record what you observed for each."),
				prompt("stuck", "Explain what is blocking", "Read the micro-goals. Explain in plain words what is blocking progress and suggest the smallest next step. Do not change anything yet."),
			} },
		}),
		visual("game-desk", "Game desk", "Facts about the game you are in and one-tap ways to study it.", { accent = "aurora" }, {
			{ id = "game", title = "This game", description = "Live facts about where you are.", widgets = {
				metric("name", "Game", "game"), metric("players", "Players here", "players"), metric("notes", "Saved vault notes", "notes"),
				heading("study", "Study"),
				prompt("map", "Map this game", "Look around this game and describe its main systems: important folders, remotes, modules and the local player's interface. Keep it short and list exact paths."),
				prompt("remotes", "List the remotes", "List the RemoteEvents and RemoteFunctions in this game with their exact paths and what each one appears to do. Do not fire any of them."),
				prompt("save", "Save what we learned", "Save the useful facts from this conversation as a Master Vault note for this game. Use draft status and name where each fact came from."),
				action("vault", "Open Master Vault", "vault"),
			} },
		}),
		visual("script-bench", "Script bench", "Compact spacing, a wide transcript and quick checks for writing scripts.",
			{ accent = "indigo", density = "compact", transcriptWidth = "wide" }, {
			{ id = "bench", title = "Bench", widgets = {
				metric("model", "Model", "model"), metric("mode", "Permission mode", "permissions"), progress("context", "Conversation used", "context"),
				heading("checks", "Checks"),
				prompt("review", "Review my script", "Review the script we are working on. List real bugs first, with the line and the fix for each. Do not rewrite it yet."),
				prompt("error", "Explain the last error", "Read the latest errors in the logs and the console. Explain the most important one in plain words and how to fix it."),
				action("code", "Open Code", "code"), action("logs", "Open Logs", "logs"),
			} },
		}),
		visual("night-shift", "Night shift", "Black and white, compact and quiet.", { theme = "pitch", density = "compact", codeTheme = "dark" }),
		visual("large-print", "Large print", "Bigger text, roomy spacing and a plain typeface.",
			{ fontScale = 1.25, density = "comfortable", interfaceFont = "arimo", transcriptWidth = "wide" }),
		visual("orchid", "Orchid", "An example of a mod's own colour. Edit the accent to make it yours.", { accent = "#c792ea", interfaceFont = "nunito" }),
		script("scratchpad", "Scratchpad", "A notes page that is still there next time you open the client.", [[
return function(context)
	local panel = assert(context:CreatePanel({ id = "pad", title = "Scratchpad",
		description = "Saved on this device as you type." }))
	local section = assert(panel:Section({ id = "notes", title = "Notes" }))
	local notes = section:Input({ id = "text", text = "Notes", multiline = true,
		value = context:Load("text", ""), placeholder = "Anything you want to keep",
		callback = function(value) context:Save("text", value) end })
	section:Button({ id = "send", text = "Send to the agent", callback = function()
		local sent, why = context:SendPrompt(notes:Get())
		if not sent then context:Notify(why or "Write a note first", "warn") end
	end })
	section:Button({ id = "clear", text = "Clear notes", callback = function()
		notes:Set(""); context:Save("text", "")
	end })
end
]]),
		script("session-clock", "Session clock", "How long you have played, the players here and your connection.", [[
return function(context)
	local players = game:GetService("Players")
	local started = os.clock()
	local panel = assert(context:CreatePanel({ id = "clock", title = "Session clock" }))
	local section = assert(panel:Section({ id = "now", title = "Right now" }))
	local time = assert(section:Text({ id = "time", text = "Starting" }))
	local people = assert(section:Text({ id = "players", text = "Counting players" }))
	local ping = assert(section:Text({ id = "ping", text = "Measuring connection" }))
	local function tick()
		if not panel:IsAlive() then return end
		local seconds = math.floor(os.clock() - started)
		time:Set(string.format("Running for %d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60))
		people:Set("Players here: " .. tostring(#players:GetPlayers()))
		local ok, delay = pcall(function() return players.LocalPlayer:GetNetworkPing() end)
		ping:Set(ok and type(delay) == "number" and string.format("Connection: %d ms", math.floor(delay * 1000 + 0.5)) or "Connection: unavailable")
		context:Delay(1, tick)
	end
	tick()
end
]]),
	}
	function M.list()
		local out = {}
		for index, spec in ipairs(ENTRIES) do out[index] = util.deepCopy(spec) end
		return out
	end
	function M.get(id)
		for _, spec in ipairs(ENTRIES) do if spec.id == id then return util.deepCopy(spec) end end
		return nil
	end
	-- Saves a copy. A mod already saved under the same ID is the user's own, so it is
	-- returned as it stands instead of being replaced.
	function M.add(id, options)
		local spec = M.get(id); if not spec then return nil, "This mod is not in the gallery" end
		local saved = mods.read(id)
		if saved then return saved end
		return mods.save(spec, nil, options)
	end
	return M
end
