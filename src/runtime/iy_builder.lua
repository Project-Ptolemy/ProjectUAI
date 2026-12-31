-- Turns a short description of an Infinite Yield plugin into a working .iy file.
--
-- IY only registers commands. It has no typed arguments, no matching "un" command and
-- no cleanup: remove or reload a plugin and its loops keep running. A built plugin
-- brings all three, and carries its own description so it can be opened and edited
-- again. The file needs nothing from Project UAI once written.
return function(env)
	local util = env.require("runtime/util")
	local caps = env.require("runtime/caps")
	local plugins = env.require("runtime/iy_plugins")
	local M = {}
	M.kinds = { "once", "toggle", "repeat", "event" }
	M.types = { "text", "word", "number", "boolean", "player", "players" }
	local KINDS, TYPES = {}, {}
	for _, value in ipairs(M.kinds) do KINDS[value] = true end
	for _, value in ipairs(M.types) do TYPES[value] = true end
	-- Names a snippet is given, which an argument must not hide.
	local RESERVED = {}
	for word in ("args speaker state track notify root plugin event self and break continue do else elseif end false for function goto if in local nil not or repeat return then true until while"):gmatch("%a+") do RESERVED[word] = true end

	local MARK = "UAI-PLUGIN "

	-- Everything a built plugin shares, ahead of its own commands.
	local PRELUDE = [=[
local Players = game:GetService("Players")
local state, running, everything = {}, {}, {}
local plugin = { file = FILE }

-- Stops what was tracked, newest first: functions are called, connections closed,
-- instances destroyed and threads cancelled.
local function release(bag)
	for index = #bag, 1, -1 do
		local item = bag[index]
		bag[index] = nil
		if type(item) == "function" then pcall(item)
		elseif type(item) == "thread" then pcall(task.cancel, item)
		elseif not pcall(function() item:Disconnect() end) then pcall(function() item:Destroy() end) end
	end
end
local function tracker(bag)
	return function(item)
		if item ~= nil then bag[#bag + 1] = item end
		return item
	end
end
local track = tracker(everything)
local function root(player)
	local character = (player or Players.LocalPlayer).Character
	return character and (character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart)
end
local function tell(title, text)
	if type(notify) == "function" then notify(title, text) else print(title, text or "") end
end

-- IY gives a plugin no word when it is removed, so a working one looks for itself.
local watching
local function installed()
	if type(PluginsTable) ~= "table" then return true end
	for _, name in pairs(PluginsTable) do if name == FILE then return true end end
	return false
end
local function watch()
	if watching then return end
	watching = true
	task.spawn(function()
		local missed = 0
		while next(running) or #everything > 0 do
			task.wait(1)
			missed = installed() and 0 or missed + 1
			if missed > 1 then plugin.unload() end
		end
		watching = nil
	end)
end

-- One word per argument; the last text argument takes the rest of the line.
local function readArguments(specs, args, speaker)
	local out = {}
	for index, spec in ipairs(specs) do
		local raw = args[index]
		if spec.kind == "text" then
			raw = table.concat(args, " ", index)
			if raw == "" then raw = nil end
		end
		if raw == nil or raw == "" then raw = spec.default end
		if raw == nil and spec.kind == "player" then raw = "me" end
		if raw == nil and not spec.optional then return nil, "Missing " .. spec.name end
		if raw ~= nil then
			if spec.kind == "number" then
				local number = tonumber(raw)
				if not number then return nil, spec.name .. " must be a number" end
				out[index] = math.max(spec.min or number, math.min(spec.max or number, number))
			elseif spec.kind == "boolean" then
				local word = tostring(raw):lower()
				out[index] = word == "on" or word == "true" or word == "yes" or word == "1"
			elseif spec.kind == "player" or spec.kind == "players" then
				local found, wanted = {}, {}
				for _, name in ipairs(getPlayer(raw, speaker)) do wanted[name] = true end
				for _, player in ipairs(Players:GetPlayers()) do
					if wanted[player.Name] then found[#found + 1] = player end
				end
				if #found == 0 then return nil, "No player matches " .. tostring(raw) end
				out[index] = spec.kind == "player" and found[1] or found
			else out[index] = raw end
		end
	end
	return out
end

local function stop(name)
	local run = running[name]
	if not run then return false end
	running[name], run.alive = nil, false
	if run.off then
		local ok, why = pcall(run.off)
		if not ok then tell(name, "Could not switch off cleanly: " .. tostring(why)) end
	end
	release(run.bag)
	return true
end

-- IY drops errors, so each one is shown and the command is stopped.
local function guard(name, fn, ...)
	local result = { pcall(fn, ...) }
	if result[1] then return true, result[2] end
	stop(name)
	tell(name, "Error: " .. tostring(result[2]))
	return false
end

local function command(name, spec)
	return function(args, speaker)
		local values, problem = readArguments(spec.arguments, args, speaker)
		if not values then return problem end
		if spec.kind == "once" then
			local bag = {}
			local ok, reply = guard(name, spec.on, args, speaker, tracker(bag), unpack(values, 1, #spec.arguments))
			if not ok then release(bag) else for _, item in ipairs(bag) do track(item) end; watch() end
			return ok and reply or nil
		end
		stop(name)
		local run = { bag = {}, alive = true }
		running[name] = run
		watch()
		local keep = tracker(run.bag)
		if spec.off then
			run.off = function() spec.off(args, speaker, keep, unpack(values, 1, #spec.arguments)) end
		end
		local function step(...) return spec.on(args, speaker, keep, unpack(values, 1, #spec.arguments)) end
		if spec.kind == "toggle" then
			local ok, reply = guard(name, step)
			return ok and reply or nil
		elseif spec.kind == "repeat" then
			task.spawn(function()
				while run.alive do
					if not guard(name, step) then return end
					task.wait(spec.interval)
				end
			end)
		else
			local ok, signal = guard(name, spec.signal, args, speaker, keep, unpack(values, 1, #spec.arguments))
			if not ok then return end
			local connected, connection = pcall(function()
				return signal:Connect(function(...)
					if not run.alive then return end
					local event = { ... }
					local given = { unpack(values, 1, #spec.arguments) }
					given[#spec.arguments + 1] = event
					guard(name, function() return spec.on(args, speaker, keep, unpack(given, 1, #spec.arguments + 1)) end)
				end)
			end)
			if not connected then stop(name); return "The event could not be connected" end
			keep(connection)
		end
	end
end
local function off(name)
	return function() if not stop(name) then return name .. " is not running" end end
end
function plugin.unload()
	for name in pairs(running) do stop(name) end
	release(everything)
end
]=]

	-- Descriptions ------------------------------------------------------------

	local function word(value, label, maximum)
		value = util.trim(tostring(value or "")):lower()
		if not value:match("^[%w_%-]+$") or #value > (maximum or 40) then
			return nil, label .. " must be one word of letters, numbers, - or _"
		end
		return value
	end
	local function line(value, maximum)
		return util.ellipsis(util.trim((tostring(value or ""):gsub("%s+", " "))), maximum)
	end

	-- "target:player, speed:number=16, reason:text?" for people; models send the list.
	function M.parseArguments(text)
		local out = {}
		for piece in (tostring(text or "") .. ","):gmatch("(.-),") do
			piece = util.trim(piece)
			if piece ~= "" then
				local head, default = piece:match("^([^=]+)=(.*)$")
				head = util.trim(head or piece)
				local optional = head:sub(-1) == "?"
				if optional then head = head:sub(1, -2) end
				local name, kind = head:match("^([^:]+):(.+)$")
				out[#out + 1] = { name = util.trim(name or head), type = util.trim(kind or "word"):lower(),
					default = default and util.trim(default) or nil, optional = optional or nil }
			end
		end
		return out
	end
	function M.formatArguments(list)
		local out = {}
		for _, item in ipairs(list or {}) do
			out[#out + 1] = item.name .. (item.type ~= "word" and ":" .. item.type or "") .. (item.optional and "?" or "")
				.. (item.default ~= nil and "=" .. tostring(item.default) or "")
		end
		return table.concat(out, ", ")
	end

	local function compiles(code, label)
		if not caps.fn.loadstring then return true end
		-- Compiled alone first, so an unbalanced "end" cannot reach the next command.
		local ok, chunk, why = pcall(caps.fn.loadstring, code .. "\n", label)
		if ok and chunk then return true end
		return nil, label .. " has a syntax error: " .. tostring(ok and why or chunk)
	end

	local function fileFor(spec)
		return spec.file or (line(spec.name, 60):lower():gsub("[^%w_%-]+", ""))
	end

	-- Checks a description and fills in what was left out. Returns a clean copy.
	function M.normalize(spec)
		if type(spec) ~= "table" then return nil, "describe the plugin as an object" end
		local title = line(spec.name, 60)
		if title == "" then return nil, "the plugin needs a name" end
		local file, fileError = plugins.filename(fileFor(spec))
		if not file then return nil, fileError end
		local out = { version = 1, name = title, file = file, description = line(spec.description, 300), commands = {} }
		if out.description == "" then out.description = title .. " commands" end
		if type(spec.setup) == "string" and util.trim(spec.setup) ~= "" then
			local ok, why = compiles(spec.setup, "setup")
			if not ok then return nil, why end
			out.setup = spec.setup
		end
		if type(spec.commands) ~= "table" or #spec.commands == 0 then return nil, "add at least one command" end
		if #spec.commands > 40 then return nil, "a plugin may contain at most 40 commands" end
		local taken = {}
		local function take(name, owner)
			if taken[name] then return nil, "'" .. name .. "' is used by both " .. taken[name] .. " and " .. owner end
			taken[name] = owner
			return true
		end
		for index, source in ipairs(spec.commands) do
			if type(source) ~= "table" then return nil, "command " .. index .. " must be an object" end
			local name, why = word(source.name, "command " .. index .. "'s name")
			if not name then return nil, why end
			local item = { name = name, description = line(source.description, 200), kind = source.kind or "once",
				aliases = {}, arguments = {} }
			if not KINDS[item.kind] then return nil, name .. ": kind must be once, toggle, repeat or event" end
			local free
			free, why = take(name, name)
			if not free then return nil, why end
			if item.kind ~= "once" then
				free, why = take("un" .. name, name)
				if not free then return nil, why end
			end
			for _, value in ipairs(type(source.aliases) == "table" and source.aliases or {}) do
				local alias
				alias, why = word(value, name .. "'s alias")
				if not alias then return nil, why end
				free, why = take(alias, name)
				if not free then return nil, why end
				item.aliases[#item.aliases + 1] = alias
			end
			local list = type(source.arguments) == "string" and M.parseArguments(source.arguments) or source.arguments or {}
			if type(list) ~= "table" or #list > 8 then return nil, name .. ": use at most 8 arguments" end
			local names = {}
			for position, value in ipairs(list) do
				if type(value) ~= "table" then return nil, name .. ": argument " .. position .. " must be an object" end
				local id = util.trim(tostring(value.name or ""))
				if not id:match("^[%a_][%w_]*$") or RESERVED[id] or names[id] then
					return nil, name .. ": '" .. id .. "' cannot be an argument name"
				end
				names[id] = true
				local kind = value.type or "word"
				if not TYPES[kind] then return nil, name .. ": " .. id .. " must be " .. table.concat(M.types, ", ") end
				if kind == "text" and position ~= #list then return nil, name .. ": a text argument takes the rest of the line, so it must be last" end
				local default = value.default
				if default ~= nil then default = tostring(default) end
				if kind == "number" and default ~= nil and not tonumber(default) then return nil, name .. ": the default for " .. id .. " must be a number" end
				local low, high = tonumber(value.min), tonumber(value.max)
				if low and (low ~= low or math.abs(low) == math.huge) or high and (high ~= high or math.abs(high) == math.huge) then
					return nil, name .. ": the limits for " .. id .. " must be finite"
				end
				item.arguments[position] = { name = id, type = kind, default = default, optional = value.optional == true or nil,
					min = low, max = high }
			end
			if type(source.code) ~= "string" or util.trim(source.code) == "" then return nil, name .. " needs code to run" end
			local ok
			ok, why = compiles(source.code, name)
			if not ok then return nil, why end
			item.code = source.code
			if item.kind ~= "once" and type(source.off) == "string" and util.trim(source.off) ~= "" then
				ok, why = compiles(source.off, name .. " (off)")
				if not ok then return nil, why end
				item.off = source.off
			end
			if item.kind == "repeat" then
				item.interval = tonumber(source.interval) or 0.1
				if item.interval ~= item.interval or item.interval < 0 or item.interval > 3600 then
					return nil, name .. ": interval must be between 0 and 3600 seconds"
				end
			elseif item.kind == "event" then
				item.signal = util.trim(tostring(source.signal or ""))
				if item.signal == "" then return nil, name .. " needs a signal, such as game:GetService(\"RunService\").Heartbeat" end
				ok, why = compiles("return " .. item.signal, name .. " (signal)")
				if not ok then return nil, why end
			end
			out.commands[index] = item
		end
		return out
	end

	-- Source ------------------------------------------------------------------

	local function quote(value) return (string.format("%q", tostring(value)):gsub("\\\n", "\\n"):gsub("\r", "\\r")) end
	local function indent(code)
		-- Text that runs over several lines would gain the tabs too.
		return (code:find("[%[=]%[") or code:find("\\\r?\n")) and code or "\t\t" .. code:gsub("\n", "\n\t\t")
	end
	-- An event's own values arrive as `event`, after the command's arguments.
	local function body(item, code, event)
		local names = {}
		for _, argument in ipairs(item.arguments) do names[#names + 1] = argument.name end
		local head = "function(args, speaker, track" .. (#names > 0 and ", " .. table.concat(names, ", ") or "") .. (event and ", event" or "") .. ")"
		-- The block keeps an early return legal, and the newline ends a last comment.
		return head .. "\n\t\tdo\n" .. indent(code) .. "\n\t\tend\n\tend"
	end
	local function usage(item)
		local text = item.name
		for _, alias in ipairs(item.aliases) do text = text .. " / " .. alias end
		for _, argument in ipairs(item.arguments) do
			text = text .. " [" .. argument.name .. (argument.default ~= nil and "=" .. argument.default or "") .. "]"
		end
		return text
	end
	local function hint(item)
		if item.description ~= "" then return item.description end
		return "Runs " .. item.name
	end

	-- `spec` must come from normalize. `encoded` is its text when a file already has one.
	function M.source(spec, encoded)
		encoded = encoded or util.encode(spec)
		local level = ""
		while encoded:find("]" .. level .. "]", 1, true) or encoded:sub(-#level - 1) == "]" .. level do level = level .. "=" end
		local out = {
			"-- " .. spec.name .. ": " .. spec.description,
			"-- Built with Project UAI. Its description is kept on the next line for later edits.",
			"--[" .. level .. "[" .. MARK .. encoded .. "]" .. level .. "]",
			"local FILE = " .. quote(spec.file),
			PRELUDE,
		}
		local function add(text) out[#out + 1] = text end
		add("local specs = {}")
		for _, item in ipairs(spec.commands) do
			local arguments = {}
			for _, argument in ipairs(item.arguments) do
				arguments[#arguments + 1] = "{ name = " .. quote(argument.name) .. ", kind = " .. quote(argument.type)
					.. (argument.default ~= nil and ", default = " .. quote(argument.default) or "")
					.. (argument.optional and ", optional = true" or "")
					.. (argument.min and ", min = " .. tostring(argument.min) or "")
					.. (argument.max and ", max = " .. tostring(argument.max) or "") .. " }"
			end
			add("specs[" .. quote(item.name) .. "] = {\n\tkind = " .. quote(item.kind) .. ",\n\targuments = { " .. table.concat(arguments, ", ") .. " },"
				.. (item.interval and "\n\tinterval = " .. tostring(item.interval) .. "," or "")
				.. (item.signal and "\n\tsignal = " .. body(item, "return " .. item.signal) .. "," or "")
				.. "\n\ton = " .. body(item, item.code, item.kind == "event") .. ","
				.. (item.off and "\n\toff = " .. body(item, item.off) .. "," or "") .. "\n}")
		end
		add("-- A reload stops the copy it replaces.\nUAIPluginCleanup = UAIPluginCleanup or {}\nif UAIPluginCleanup[FILE] then pcall(UAIPluginCleanup[FILE]) end\nUAIPluginCleanup[FILE] = plugin.unload")
		-- Setup runs once. If it fails, what it already started is undone.
		if spec.setup then
			add("local ready, problem = pcall(function()\n" .. spec.setup .. "\nend)\nif not ready then release(everything); error(problem, 0) end\nwatch()")
		end
		add("return {\n\tPluginName = " .. quote(spec.name) .. ",\n\tPluginDescription = " .. quote(spec.description) .. ",\n\tCommands = {")
		for _, item in ipairs(spec.commands) do
			local aliases = {}
			for index, alias in ipairs(item.aliases) do aliases[index] = quote(alias) end
			add("\t\t[" .. quote(item.name) .. "] = { ListName = " .. quote(usage(item)) .. ", Description = " .. quote(hint(item))
				.. ",\n\t\t\tAliases = { " .. table.concat(aliases, ", ") .. " }, Function = command(" .. quote(item.name) .. ", specs[" .. quote(item.name) .. "]) },")
			if item.kind ~= "once" then
				local name = "un" .. item.name
				add("\t\t[" .. quote(name) .. "] = { ListName = " .. quote(name) .. ", Description = " .. quote("Stops " .. item.name)
					.. ", Aliases = {}, Function = off(" .. quote(item.name) .. ") },")
			end
		end
		add("\t},\n}\n")
		return table.concat(out, "\n")
	end

	-- The description inside a built file, or nil when the file was written by hand or
	-- changed since: rebuilding that one would discard someone's edit.
	function M.open(source)
		if type(source) ~= "string" then return nil end
		local level, encoded = source:match("\n%-%-%[(=*)%[" .. MARK:gsub("%-", "%%-") .. "([^\n]*)%]%1%]\n")
		if not level then return nil end
		local spec = M.normalize(util.decode(encoded))
		if not spec or M.source(spec, encoded) ~= source then return nil end
		return spec
	end

	-- A built plugin with some of its parts replaced: commands go by name, and
	-- `remove` lists the ones to drop.
	function M.merge(base, change)
		local out, dropped = util.deepCopy(base), {}
		for _, key in ipairs({ "name", "description", "setup" }) do
			if change[key] ~= nil then out[key] = change[key] end
		end
		for _, name in ipairs(type(change.remove) == "table" and change.remove or {}) do dropped[tostring(name):lower()] = true end
		local commands, replaced = {}, {}
		for _, item in ipairs(type(change.commands) == "table" and change.commands or {}) do
			if type(item) == "table" then replaced[tostring(item.name):lower()] = item end
		end
		for _, item in ipairs(base.commands) do
			if not dropped[item.name] then
				commands[#commands + 1] = replaced[item.name] or item
				replaced[item.name] = nil
			end
		end
		for _, item in ipairs(type(change.commands) == "table" and change.commands or {}) do
			if type(item) ~= "table" or replaced[tostring(item.name):lower()] == item then commands[#commands + 1] = item end
		end
		out.commands = commands
		return out
	end

	-- Checks, writes and, unless told not to, loads. `overwrite` as in plugins.write;
	-- `update` changes parts of a plugin that is already built.
	function M.build(spec, options, ctx)
		options = options or {}
		if type(spec) ~= "table" then return nil, "describe the plugin as an object" end
		if options.update then
			local current, missing, file = plugins.read(fileFor(spec))
			if not current then return nil, missing end
			local base = M.open(current)
			if not base then return nil, file .. " was written or edited by hand; change its source with iy_plugin_write" end
			spec = M.merge(base, spec)
		end
		local clean, why = M.normalize(spec)
		if not clean then return nil, why end
		local source = M.source(clean)
		local ok, problem = compiles(source, clean.file)
		if not ok then return nil, problem end
		if options.preview then return { source = source, spec = clean, plugin = clean.file } end
		local result
		result, why = plugins.write({ plugin = clean.file, source = source, overwrite = options.overwrite or options.update, load = options.load }, ctx)
		if not result then return nil, why end
		result.spec = clean
		-- IY adds a number to a name it already has.
		local live = {}
		for _, name in ipairs(result.commands or {}) do live[name] = true end
		for _, item in ipairs(clean.commands) do
			if result.loaded and not live[item.name] then
				result.renamed = result.renamed or {}
				table.insert(result.renamed, item.name)
			end
		end
		return result
	end
	-- Places to begin from in the plugin maker.
	M.starters = {
		{ id = "blank", label = "Blank command", spec = { name = "My plugin", commands = {
			{ name = "hello", description = "Shows a message", arguments = { { name = "message", type = "text", default = "Hello!" } },
				code = "return message" } } } },
		{ id = "toggle", label = "On and off switch", spec = { name = "Night vision", commands = {
			{ name = "nightvision", aliases = { "nv" }, kind = "toggle", description = "Brightens the map",
				code = "local lighting = game:GetService(\"Lighting\")\nstate.brightness = lighting.Brightness\nlighting.Brightness = 5",
				off = "game:GetService(\"Lighting\").Brightness = state.brightness" } } } },
		{ id = "loop", label = "Repeating command", spec = { name = "Shadow", commands = {
			{ name = "shadow", kind = "repeat", interval = 0.1, description = "Stays behind a player",
				arguments = { { name = "target", type = "player" }, { name = "distance", type = "number", default = "4", min = 1, max = 50 } },
				code = "local mine, theirs = root(), root(target)\nif mine and theirs then\n\tmine.CFrame = theirs.CFrame * CFrame.new(0, 0, distance)\nend" } } } },
		{ id = "event", label = "React to an event", spec = { name = "Join alerts", commands = {
			{ name = "joinalerts", kind = "event", description = "Tells you when someone joins",
				signal = "game:GetService(\"Players\").PlayerAdded", code = "tell(\"Joined\", event[1].Name)" } } } },
	}
	return M
end
