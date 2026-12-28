-- Infinite Yield commands, native configuration, and plugin authoring.
-- The dispatcher runs commands; the event editor and live settings need their
-- own adapter because they are not exposed as commands in upstream IY.
--
-- The plugin tools sit on top of runtime/iy_store: the store's catalogue is
-- searched in conversation, and an install downloads the .iy, saves it into
-- the executor workspace and registers it with the running IY. There is no
-- store interface to browse -- asking for a plugin and having it appear is the
-- whole design.
--
-- `iy_cmd` is risk "write" even though plenty of IY commands only read, because
-- the argument is a raw command string the permission engine cannot look
-- inside: gating it as the worst thing it can do is the only honest label. The
-- install tools carry the same label for the same reason -- a plugin is code.
return function(env)
	local util = env.require("runtime/util")
	local H = env.require("tools/helpers")
	local iy = env.require("runtime/iy")
	local store = env.require("runtime/iy_store")
	local control = env.require("runtime/iy_control")
	local plugins = env.require("runtime/iy_plugins")
	local native = env.require("runtime/iy_native")
	local builder = env.require("runtime/iy_builder")

	local LIST_CAP = 80
	local function size(bytes) return bytes < 1024 and bytes .. " bytes" or math.ceil(bytes / 1024) .. " KB" end

	return {
		{
			name = "iy_status",
			risk = "read",
			description = "Report Infinite Yield: the Settings mode, whether it is loaded, how it was "
				.. "obtained (already running, or loaded by this client), the command count and prefix. "
				.. "This inspection does not load IY; command tools ensure availability themselves.",
			parameters = { type = "object", properties = util.emptyObject(), required = {} },
			run = function()
				return H.keyValues(iy.status())
			end,
		},
		{
			name = "iy_cmd",
			risk = "write",
			timeout = 120,
			description = "Run an Infinite Yield command by its command string, exactly as typed into "
				.. "IY's own bar: 'speed 100', 'noclip', 'tp PlayerName', 'esp players'. Supports IY's "
				.. "repeat prefixes ('5^speed 100', 'inf^0.5^esp'). Reports whether the command finished, failed or is "
				.. "still running, with the notices IY showed. Unknown commands are refused with similar names. When the "
				.. "setting is on but IY is not loaded, this call loads it.",
			parameters = {
				type = "object",
				properties = {
					command = { type = "string", minLength = 1, maxLength = 4000, description = "The command string, without IY's ';' prefix." },
					wait = { type = "number", minimum = 0, maximum = 30, description = "Seconds to watch for an outcome; default 1.5." },
				},
				required = { "command" },
			},
			run = function(args, ctx)
				local command, commandErr = control.command(args.command)
				if not command then return H.fail(commandErr) end
				local ready, why = iy.ensure()
				if not ready then return H.fail(why) end
				command, commandErr = control.command(args.command)
				if not command then return H.fail(commandErr) end
				if ctx and ctx.aborted and ctx.aborted() then return H.fail("cancelled before dispatching the command") end

				local result, problem, report = native.run(command, ctx, tonumber(args.wait))
				report = result or report
				local lines = {}
				if not result then lines[1] = problem
				elseif report.status == "finished" then lines[1] = "Finished: " .. command .. "."
				elseif report.status == "running" then lines[1] = "Still running: " .. command .. "."
				elseif report.status == "repeating" then lines[1] = "Repeating: " .. command .. ". Stop it with breakloops."
				-- IY gave no sign, so nothing more than the dispatch is known.
				else lines[1] = "Accepted by IY: " .. command .. ". Completion could not be observed." end
				if report and report.reply then lines[#lines + 1] = "Reply: " .. util.ellipsis(report.reply, 600) end
				for _, notice in ipairs(report and report.notices or {}) do lines[#lines + 1] = "IY notice: " .. notice end
				if not result then return H.fail(table.concat(lines, "\n")) end
				return { text = table.concat(lines, "\n"), data = { status = report.status, reply = report.reply, notices = report.notices } }
			end,
		},
		{
			name = "iy_cmds",
			examples = { { title = "Discover command syntax", arguments = { filter = "walkspeed", limit = 10 },
				note = "Inspect aliases and argument signatures before invoking an Infinite Yield command." } },
			risk = "read",
			timeout = 120,
			description = "List Infinite Yield commands, optionally filtered by a keyword or limited to "
				.. "one plugin's commands. Shows names, aliases, plugin origin, and argument signatures "
				.. "and descriptions when IY exposes them. Use it before iy_cmd to check syntax.",
			parameters = {
				type = "object",
				properties = {
					filter = { type = "string", description = "Case-insensitive substring to match against command names and aliases." },
					plugin = { type = "string", description = "Only commands from this plugin, e.g. 'emotemanager.iy'." },
					limit = { type = "integer", minimum = 1, maximum = 300, description = "Maximum lines. Default 80; the result budget can reduce the page." },
					offset = { type = "integer", minimum = 1, description = "Continue at nextOffset with the same filters; restart after commands change." },
				},
				required = {},
			},
			run = function(args)
				local ok, err = iy.ensure()
				if not ok then return H.fail(err) end

				local cmds = iy.cmdsTable()
				if type(cmds) ~= "table" then return H.fail("IY is loaded but its command table is not reachable") end

				local needle = util.trim(tostring(args.filter or "")):lower()
				local pluginNeedle = util.trim(tostring(args.plugin or "")):lower()
				local descriptions = {}
				for _, entry in ipairs(iy.descriptions() or {}) do
					if type(entry) == "table" and type(entry.NAME) == "string" and type(entry.DESC) == "string" then
						-- A slash inside [argument hints] does not introduce an alias.
						local names = entry.NAME:gsub("%b[]", "")
						for part in names:gmatch("[^/]+") do
							local token = util.trim(part):match("^(%S+)")
							if token and not descriptions[token:lower()] then
								descriptions[token:lower()] = { signature = entry.NAME, desc = entry.DESC }
							end
						end
					end
				end

				local lines, matched = {}, 0
				for _, cmd in ipairs(cmds) do
					if type(cmd) == "table" and type(cmd.NAME) == "string" then
						local name = cmd.NAME
						local nameLower = name:lower()
						local aliasHit = false
						if needle ~= "" and type(cmd.ALIAS) == "table" then
							for _, alias in ipairs(cmd.ALIAS) do
								if type(alias) == "string" and alias:lower():find(needle, 1, true) then
									aliasHit = true
									break
								end
							end
						end
						local nameMatch = needle == "" or nameLower:find(needle, 1, true) or aliasHit
						local pluginMatch = true
						if pluginNeedle ~= "" then
							local origin = type(cmd.PLUGIN) == "string" and cmd.PLUGIN:lower() or ""
							pluginMatch = origin ~= "" and origin:find(pluginNeedle, 1, true) ~= nil
						end
						if nameMatch and pluginMatch then
							matched = matched + 1
							do
								local label = name
								if type(cmd.ALIAS) == "table" and #cmd.ALIAS > 0 then
									local aliases = {}
									for _, alias in ipairs(cmd.ALIAS) do if type(alias) == "string" then aliases[#aliases + 1] = alias end end
									label = label .. " (alias: " .. util.ellipsis(table.concat(aliases, ", "), 300) .. ")"
								end
								if type(cmd.PLUGIN) == "string" and cmd.PLUGIN ~= "" then
									label = label .. " [" .. cmd.PLUGIN .. "]"
								end
								local description = descriptions[nameLower]
								if not description and type(cmd.ALIAS) == "table" then
									for _, alias in ipairs(cmd.ALIAS) do
										if type(alias) == "string" and descriptions[alias:lower()] then
											description = descriptions[alias:lower()]
											break
										end
									end
								end
								if description then
									label = label .. " | " .. util.ellipsis(description.signature, 400) .. " - " .. util.ellipsis(description.desc:gsub("%s+", " "), 120)
								end
								lines[#lines + 1] = label
							end
						end
					end
				end

				if matched == 0 then
					return "No commands matched."
				end
				local head = string.format("%d of %d command%s matched",
					matched, #cmds, #cmds == 1 and "" or "s")
				return H.page(lines, args, head, nil, LIST_CAP, 300)
			end,
		},
		{
			name = "iy_value",
			risk = "read",
			timeout = 120,
			description = "Look inside the running Infinite Yield. Give path to read one of its live globals or a field "
				.. "within it ('prefix', 'WayPoints', 'binds.1.COMMAND', 'customAlias'), or filter to list the names of its "
				.. "globals and functions. Use iy_script to call or change them.",
			parameters = { type = "object", properties = {
				path = { type = "string", minLength = 1, maxLength = 300, description = "Global name, with dots for fields." },
				filter = { type = "string", maxLength = 100, description = "List globals whose name contains this; empty lists all." },
				limit = { type = "integer", minimum = 1, maximum = 300, description = "Names per page; default 80." },
				offset = { type = "integer", minimum = 1, description = "Continue at nextOffset with the same filter." },
			}, required = {} },
			run = function(args)
				local ok, err = iy.ensure()
				if not ok then return H.fail(err) end
				if args.path then
					local text, why = native.read(args.path)
					if not text then return H.fail(why) end
					return args.path .. " = " .. util.truncate(text, 12000)
				end
				local names = native.globals(args.filter)
				if #names == 0 then return "No Infinite Yield global matches." end
				return H.page(names, args, #names .. " globals in Infinite Yield's environment:", function(entry)
					return entry.name .. " (" .. entry.kind .. ")"
				end, 80, 300)
			end,
		},
		{
			name = "iy_script",
			examples = { { title = "Call IY's own functions", arguments = { source = "local names = getPlayer('nearest', speaker)\nreturn names[1], getRoot(speaker.Character).Position" },
				note = "IY's globals are plain names here; speaker is the local player." } },
			risk = "danger",
			needs = { "exec" },
			timeout = 120,
			description = "Run Luau inside the running Infinite Yield. Its globals are plain names: execCmd, getPlayer, getRoot, "
				.. "notify, addcmd, removecmd, overridecmd, findCmd, cmds, prefix, WayPoints and the rest, plus speaker for the local "
				.. "player. Assigning a global changes IY's own. Returns printed lines and returned values. Prefer iy_cmd for ordinary "
				.. "commands and iy_plugin_build for commands worth keeping.",
			parameters = { type = "object", properties = {
				source = { type = "string", minLength = 1, maxLength = 64000, description = "Luau source, or one expression." },
			}, required = { "source" } },
			run = function(args, ctx)
				local ok, err = iy.ensure()
				if not ok then return H.fail(err) end
				if ctx and ctx.aborted and ctx.aborted() then return H.fail("cancelled before running the script") end
				local result, why, output = native.eval(args.source)
				local lines = {}
				for _, text in ipairs(result and result.output or output or {}) do lines[#lines + 1] = text end
				if not result then
					lines[#lines + 1] = why
					return H.fail(util.truncate(table.concat(lines, "\n"), 12000))
				end
				for index, value in ipairs(result.values) do lines[#lines + 1] = "=> " .. (#result.values > 1 and index .. ": " or "") .. value end
				return #lines > 0 and util.truncate(table.concat(lines, "\n"), 12000) or "Ran; nothing printed or returned."
			end,
		},
		{
			name = "iy_players",
			risk = "read",
			timeout = 120,
			description = "Resolve an IY selector to concrete names in the live server (read-only). Keywords: "
				.. "all, others, me, random, #<n>, %<team>, allies, enemies, team, nonteam, friends, nonfriends, guests, "
				.. "bacons, age<n>, nearest, farthest, group<id>, alive, dead, rad<n>, cursor, npcs. "
				.. "Supports + include/- exclude, comma-separated lists, and @name for username-only prefix matching. "
				.. "Uses the running IY's selector behavior; resolve targets before iy_cmd.",
			parameters = { type = "object", properties = {
				selector = { type = "string", minLength = 1, maxLength = 1000, description = "IY selector, e.g. all, others, rad50, PlayerName." },
				limit = { type = "integer", minimum = 1, maximum = 200, description = "Maximum names shown; default 50." },
			}, required = { "selector" } },
			run = function(args, ctx)
				if type(args.selector) ~= "string" or util.trim(args.selector) == "" then return H.fail("selector must not be empty") end
				local ok, err = iy.ensure()
				if not ok then return H.fail(err) end
				if ctx and ctx.aborted and ctx.aborted() then return H.fail("cancelled before resolving players") end
				local selector = util.trim(args.selector)
				local names, reason = iy.resolvePlayers(selector)
				if not names then return H.fail(reason) end
				local text = string.format("Selector '%s' matched no players right now.", selector)
				if #names > 0 then
					text = string.format("Selector '%s' matched %d player(s):\n", selector, #names) .. H.list(names, H.limit(args.limit, 50, 200))
				end
				return { text = text, data = { names = names, count = #names } }
			end,
		},
		{
			name = "iy_control",
			risk = "write",
			timeout = 120,
			description = "Inspect and configure Infinite Yield's saved events, keybinds, aliases, waypoints and settings. "
				.. "Inspect first for current 1-based binding indexes, event fields and defaults. Supports OnExecute, OnSpawn, OnDied, "
				.. "OnDamage, OnKilled, OnJoin, OnLeave and OnChatted. Event commands can use $1/$2 arguments; native IY ignores "
				.. "commands containing 'plugin'. Edits refresh IY's editor and request its normal save. Waypoints default to the current place. "
				.. "Use iy_cmd to execute commands, iy_plugin_write for plugins/custom events. stop_loops sends breakloops.",
			parameters = {
				type = "object",
				properties = {
					action = { type = "string", enum = { "inspect", "configure", "event_add", "event_update", "event_remove", "event_clear", "event_fire", "keybind_add", "keybind_remove", "alias_add", "alias_remove", "alias_clear", "waypoint_add", "waypoint_remove", "waypoint_clear", "stop_loops" } },
					section = { type = "string", enum = { "all", "events", "keybinds", "settings", "aliases", "waypoints" }, description = "What to inspect. Default all." },
					event = { type = "string", description = "Native event name; required for event actions, optional inspect filter." },
					index = { type = "integer", minimum = 1, description = "Current 1-based binding index from inspect, for update/remove." },
					command = { type = "string", minLength = 1, maxLength = 4000, description = "IY command for events/keybinds; alias_add uses its first token as the target command name." },
					alias = { type = "string", minLength = 1, maxLength = 50, description = "Single alias name for alias_add/alias_remove." },
					name = { type = "string", minLength = 1, maxLength = 100, description = "Waypoint name for waypoint_add/waypoint_remove." },
					position = { type = "object", properties = { x = { type = "number" }, y = { type = "number" }, z = { type = "number" } }, required = { "x", "y", "z" }, description = "waypoint_add coordinates; omit for your current root position. Coordinates are floored." },
					all_places = { type = "boolean", description = "waypoint_clear only: also clear saved waypoints in other places. Default false." },
					persist = { type = "boolean", description = "Request IY's normal save; default true. false is session-only, except command-backed settings require saving." },
					delay = { type = "number", minimum = 0, maximum = 3600, description = "Event command delay in seconds, default 0." },
					conditions = { type = "object", properties = {
						player = { type = "string", description = "me, all, or an IY player selector. Victim for OnKilled." },
						killer = { type = "string", description = "OnKilled killer selector, default all." },
						health_below = { type = "number", minimum = 0, description = "OnDamage: health <= this threshold; 0 matches any health." },
						message = { type = "string", maxLength = 500, description = "OnChatted: case-insensitive Lua pattern; empty matches any message." },
					} },
					arguments = { type = "array", items = { type = "string" }, maxItems = 2, description = "event_fire only: actual player names and message/health in the event's field order. Health may be a numeric string." },
					key = { type = "string", description = "keybind_add: a Roblox KeyCode name such as F, or LeftClick/RightClick." },
					toggle = { type = "string", maxLength = 4000, description = "Optional command for alternating presses, e.g. unfly after fly." },
					on_release = { type = "boolean", description = "Run on key release; cannot be combined with toggle." },
					settings = { type = "object", properties = {
						mode = { type = "string", enum = { "off", "hidden", "visible" }, description = "UAI integration mode. Change this alone to enable IY before configuring it." },
						prefix = { type = "string", minLength = 1, maxLength = 8 },
						keep_open = { type = "boolean" },
						keep_on_teleport = { type = "boolean" },
						chat_logs = { type = "boolean" },
						join_logs = { type = "boolean" },
						esp_transparency = { type = "number", minimum = 0, maximum = 1 },
						gui_scale = { type = "number", minimum = 0.4, maximum = 2, description = "Dispatch IY's guiscale command; applies asynchronously and saves through IY." },
						logs_webhook = { type = "string", maxLength = 500, description = "Chat log webhook HTTP(S) URL, or empty to disable. IY's command applies asynchronously and saves." },
					} },
					offset = { type = "integer", minimum = 1, description = "Inspect continuation offset." },
					limit = { type = "integer", minimum = 1, maximum = 50, description = "Inspect page size; default 25." },
				},
				required = { "action" },
			},
			run = function(args, ctx)
				local result, err = control.run(args, ctx)
				if not result then return H.fail(err) end
				return { text = "IY " .. args.action .. ". " .. (result.warning or result.persistence or "See structured results and continuation offsets."), data = result }
			end,
		},
		{
			name = "iy_plugin_read",
			risk = "read",
			description = "Read an authored .iy plugin from the executor workspace, or omit plugin to get a multi-command "
				.. "template. Follow nextOffset for long sources. Use this before updating a plugin with iy_plugin_write.",
			parameters = { type = "object", properties = {
				plugin = { type = "string", description = "Plain plugin filename, with or without .iy. Omit for the template." },
				offset = { type = "integer", minimum = 1 },
				limit = { type = "integer", minimum = 4, maximum = 20000, description = "Maximum source bytes; limited by the tool result budget." },
			}, required = {} },
			run = function(args)
				if not args.plugin then return H.readSlice("IY plugin template", plugins.template, args) end
				local source, err, name = plugins.read(args.plugin)
				if not source then return H.fail(err) end
				return H.readSlice(name, source, args)
			end,
		},
		{
			name = "iy_plugin_build",
			examples = { { title = "Build a toggle", arguments = { name = "Night vision", commands = { { name = "nightvision", aliases = { "nv" },
				kind = "toggle", description = "Brightens the map", code = "local l = game:GetService('Lighting')\nstate.old = l.Brightness\nl.Brightness = 5",
				off = "game:GetService('Lighting').Brightness = state.old" } } }, note = "Registers nightvision, nv and unnightvision." } },
			risk = "danger",
			needs = { "fs", "exec" },
			timeout = 120,
			description = "Make or change an Infinite Yield plugin from a description of its commands. The builder supplies argument parsing, "
				.. "player lookup, error notices, a matching un<command> for every toggle, repeat and event, and cleanup on reload or removal. "
				.. "Command code sees its arguments by name, plus args, speaker, state (shared by all commands), track(item) (disconnects, destroys "
				.. "or calls item when the command stops), root(player), tell(title, text) and IY's own globals. Returning a string shows it. "
				.. "update=true changes an existing built plugin: listed commands replace those of the same name, remove drops commands, and "
				.. "other parts stay. Prefer this to iy_plugin_write for new plugins.",
			parameters = { type = "object", properties = {
				name = { type = "string", minLength = 1, maxLength = 60, description = "Plugin title. Required for a new plugin." },
				file = { type = "string", minLength = 1, maxLength = 83, description = "Plain filename; default comes from name. Names the plugin to change with update." },
				description = { type = "string", maxLength = 300 },
				setup = { type = "string", maxLength = 64000, description = "Luau run once on load. Share values through state, not locals; track() connections." },
				commands = { type = "array", minItems = 1, maxItems = 40, items = { type = "object", properties = {
					name = { type = "string", minLength = 1, maxLength = 40, description = "One word, without a prefix." },
					aliases = { type = "array", items = { type = "string" }, maxItems = 10 },
					description = { type = "string", maxLength = 200 },
					kind = { type = "string", enum = builder.kinds, description = "once (default), toggle (code on, off to undo), repeat (code every interval) or event (code on each signal)." },
					arguments = { type = "array", maxItems = 8, items = { type = "object", properties = {
						name = { type = "string", description = "Luau variable name." },
						type = { type = "string", enum = builder.types, description = "word (default), text (rest of the line, last only), number, boolean, player (one Player, default me) or players (a list from an IY selector)." },
						default = { type = "string", description = "Used when omitted." },
						optional = { type = "boolean", description = "Allow nil." },
						min = { type = "number" }, max = { type = "number" },
					}, required = { "name" } } },
					code = { type = "string", minLength = 1, maxLength = 64000, description = "Luau body. For event, the signal's values are in the event table: event[1]." },
					off = { type = "string", maxLength = 64000, description = "Luau body run when a toggle, repeat or event stops." },
					interval = { type = "number", minimum = 0, maximum = 3600, description = "repeat: seconds between runs, default 0.1." },
					signal = { type = "string", maxLength = 2000, description = "event: expression for the RBXScriptSignal." },
				}, required = { "name", "code" } } },
				remove = { type = "array", items = { type = "string" }, maxItems = 40, description = "update only: commands to drop." },
				update = { type = "boolean", description = "Change an existing built plugin. Default false." },
				overwrite = { type = "boolean", description = "Replace an existing file entirely. Default false." },
				load = { type = "boolean", description = "Load after saving; default true. false only checks and saves." },
				preview = { type = "boolean", description = "Return the generated source without saving or running it." },
				offset = { type = "integer", minimum = 1, description = "preview only: continue at nextOffset." },
			}, required = {} },
			run = function(args, ctx)
				local result, err = builder.build(args, { update = args.update, overwrite = args.overwrite, load = args.load, preview = args.preview }, ctx)
				if not result then return H.fail(err) end
				if args.preview then return H.readSlice(result.plugin .. " (not saved)", result.source, { offset = args.offset }) end
				local text = "Saved " .. result.plugin
				if result.loaded then
					text = text .. " and loaded it. Commands: " .. table.concat(result.commands, ", ") .. "."
					if result.renamed then
						text = text .. " Infinite Yield already had " .. table.concat(result.renamed, ", ") .. ", so the new one has a number added."
					end
				else text = text .. "; it is not loaded." end
				return { text = text, data = { plugin = result.plugin, loaded = result.loaded, commands = result.commands, renamed = result.renamed, bytes = result.bytes } }
			end,
		},
		{
			name = "iy_plugin_write",
			risk = "danger",
			needs = { "fs", "exec" },
			timeout = 120,
			description = "Create or update a custom Infinite Yield .iy plugin from complete source. Use iy_plugin_build unless the plugin needs its own structure. Get the template with iy_plugin_read. "
				.. "Source may declare shared locals/globals above local Plugin, and must return a table with PluginName, "
				.. "PluginDescription and Commands. Each command has ListName, Description, Aliases and Function(args, speaker). "
				.. "Prefer a saved path for long source. Checks syntax before saving. By default executes setup once, validates the returned table and loads/reloads it "
				.. "through IY, returning actual registered command names. load=false only saves syntax-checked source. "
				.. "Set overwrite=true to replace an existing file. Reloading replaces commands; plugin-owned event connections "
				.. "or loops need cleanup in the plugin's own setup/unload command.",
			parameters = { type = "object", properties = {
				plugin = { type = "string", minLength = 1, maxLength = 83, description = "Plain filename, e.g. myplugin.iy. Paths and IY_FE.iy are refused." },
				source = { type = "string", minLength = 1, maxLength = 256000, description = "Complete Luau plugin source, including return Plugin; multiple commands and top-level globals are supported." },
				path = { type = "string", minLength = 1, description = "Workspace or pastes/ source path; provide source or path, not both. Maximum 256000 source bytes." },
				overwrite = { type = "boolean", description = "Explicitly replace an existing file; default false." },
				load = { type = "boolean", description = "Load/reload after saving. Default true; false never executes the source." },
			}, required = { "plugin" } },
			run = function(args, ctx)
				if args.path then
					if args.source ~= nil then return H.fail("provide source or path, not both") end
					if ctx and ctx.aborted and ctx.aborted() then return H.fail("cancelled before reading plugin source") end
					local source, why = env.require("runtime/fsx").readUser(args.path)
					if not source then return H.fail(why) end
					args = util.copy(args); args.source = source
				end
				local result, err = plugins.write(args, ctx)
				if not result then return H.fail(err) end
				return { text = "Saved " .. result.plugin .. "; " .. result.validation .. ".", data = result }
			end,
		},
		{
			name = "iy_plugin_search",
			risk = "read",
			needs = { "http" },
			timeout = 60,
			description = "Search the Infinite Yield community plugin store (iyplugins.pages.dev, several hundred plugins) by name, "
				.. "filename, author or what the description says. Omit query to browse. Lists each match with its author, date, size, id "
				.. "and the start of its description. Use iy_plugin_info for usage and source, then iy_plugin_install.",
			parameters = {
				type = "object",
				properties = {
					query = { type = "string", maxLength = 200, description = "What to look for, e.g. 'dex', 'esp', 'fling npc'. Every word must match." },
					author = { type = "string", maxLength = 100, description = "Only plugins by this author." },
					sort = { type = "string", enum = { "relevance", "newest", "oldest", "name", "size" }, description = "Default relevance, or newest without a query." },
					limit = { type = "integer", minimum = 1, maximum = 30, description = "Maximum results. Default 10." },
					offset = { type = "integer", minimum = 1, description = "Continue at nextOffset with the same search." },
				},
				required = {},
			},
			run = function(args)
				local query = util.trim(tostring(args.query or ""))
				local results, err = store.search(query, nil, { author = args.author, sort = args.sort or (query == "" and "newest" or nil) })
				if not results then return H.fail(err) end
				if #results == 0 then return "Nothing on the store matches." end
				return H.page(results, args, util.pluralise(#results, "plugin") .. " matched:", function(entry)
					local facts = { "id: " .. entry.id }
					if entry.date ~= "" then facts[#facts + 1] = entry.date:sub(1, 10) end
					if entry.file and entry.file.size then facts[#facts + 1] = size(entry.file.size) end
					if not entry.file then facts[#facts + 1] = "no .iy file" end
					if #entry.scripts > 0 then facts[#facts + 1] = "fetches a remote script" end
					local about = util.ellipsis(entry.description:gsub("%s+", " "), 160)
					return entry.name .. (entry.author ~= "" and " by " .. entry.author or "") .. " (" .. table.concat(facts, ", ") .. ")"
						.. (about ~= "" and " - " .. about or "")
				end, 10, 30)
			end,
		},
		{
			name = "iy_plugin_info",
			risk = "read",
			needs = { "http" },
			timeout = 60,
			description = "Read one community plugin before installing it: the author's description and usage text, files, date, links, "
				.. "any remote scripts it names, and other uploads with the same name. source=true returns its code instead, without saving "
				.. "or running it. Everything here was written by the plugin's author.",
			parameters = { type = "object", properties = {
				plugin = { type = "string", minLength = 1, maxLength = 200, description = "Store id, name or filename." },
				source = { type = "boolean", description = "Return the plugin's code. Default false." },
				file = { type = "string", maxLength = 200, description = "source only: which .iy file, when there are several." },
				offset = { type = "integer", minimum = 1, description = "source only: continue at nextOffset." },
				limit = { type = "integer", minimum = 4, maximum = 20000, description = "source only: maximum bytes." },
			}, required = { "plugin" } },
			run = function(args)
				local entry, why, others = store.find(args.plugin)
				if not entry then return H.fail(why) end
				if args.source then
					local source, problem, file = store.source(entry, args.file)
					if not source then return H.fail(problem) end
					return H.readSlice(file.name .. " (store id " .. entry.id .. ")", source, args)
				end
				local lines = { entry.name .. (entry.author ~= "" and " by " .. entry.author or "") .. (entry.username ~= "" and " (@" .. entry.username .. ")" or ""),
					"Id: " .. entry.id, "Published: " .. (entry.date ~= "" and entry.date:sub(1, 10) or "unknown") }
				for _, file in ipairs(entry.plugins) do lines[#lines + 1] = "File: " .. file.name .. (file.size and " (" .. size(file.size) .. ")" or "") end
				if #entry.media > 0 then lines[#lines + 1] = "Pictures and videos: " .. #entry.media end
				if entry.post ~= "" then lines[#lines + 1] = "Post: " .. entry.post end
				for _, url in ipairs(entry.scripts) do lines[#lines + 1] = "Remote script: " .. url end
				for _, url in ipairs(entry.links) do lines[#lines + 1] = "Link: " .. url end
				for index = 1, math.min(5, #others) do
					lines[#lines + 1] = "Another upload with this name: id " .. others[index].id .. ", " .. others[index].date:sub(1, 10)
						.. (others[index].author ~= "" and ", by " .. others[index].author or "")
				end
				if entry.description ~= "" then lines[#lines + 1] = "Description by the author:\n" .. util.truncate(entry.description, 4000) end
				-- The description usually holds the usage text already.
				for _, usage in ipairs(entry.usage) do
					if not entry.description:find(usage, 1, true) then lines[#lines + 1] = "Usage: " .. util.truncate(usage, 1500) end
				end
				return { text = table.concat(lines, "\n"), data = { id = entry.id, name = entry.name, files = entry.plugins, scripts = entry.scripts, others = #others } }
			end,
		},
		{
			name = "iy_plugin_install",
			risk = "write",
			timeout = 120,
			description = "Install a plugin from the Infinite Yield store: downloads its .iy file, saves it to the workspace and loads "
				.. "it into the running Infinite Yield. Returns the commands it registered. A saved copy that is not loaded is loaded "
				.. "as it is. When several uploads share a name the newest is used; give an id to choose another.",
			parameters = {
				type = "object",
				properties = {
					plugin = { type = "string", minLength = 1, maxLength = 200, description = "Store id, name or filename." },
					file = { type = "string", maxLength = 200, description = "Which .iy file, when the plugin has several." },
					overwrite = { type = "boolean", description = "Replace an installed copy with the store's. Default false." },
					load = { type = "boolean", description = "Load after saving. Default true; false only saves." },
				},
				required = { "plugin" },
			},
			run = function(args, ctx)
				local ok, result, data = store.install(args.plugin, ctx, { file = args.file, overwrite = args.overwrite, load = args.load })
				if not ok then return H.fail(result) end
				if data and #data.scripts > 0 then result = result .. ". It names a remote script: " .. table.concat(data.scripts, ", ") end
				return { text = result .. ".", data = data }
			end,
		},
		{
			name = "iy_plugin_uninstall",
			risk = "write",
			description = "Remove a plugin: unregisters its commands from Infinite Yield and deletes "
				.. "its .iy file. Accepts the name with or without the .iy ending.",
			parameters = {
				type = "object",
				properties = {
					plugin = { type = "string", description = "The plugin's name or filename." },
				},
				required = { "plugin" },
			},
			run = function(args)
				local ok, result = store.uninstall(args.plugin)
				if not ok then return H.fail(result) end
				return "Removed " .. result
			end,
		},
	}
end
