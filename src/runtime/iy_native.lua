-- Direct access to the running Infinite Yield: what a command did, IY's own live
-- globals, and Luau run beside them.
--
-- IY's dispatcher says nothing back. It skips a name it does not know and drops an
-- error unless its debug flag is on, so "sent" was all a caller could be told. The
-- command's own function is watched for one call instead, and put back at once.
return function(env)
	local util = env.require("runtime/util")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local iy = env.require("runtime/iy")
	local M = { history = {} }
	local HISTORY = 20

	-- Commands --------------------------------------------------------------

	function M.find(name)
		name = tostring(name or ""):lower()
		if name == "" then return nil end
		for _, entry in ipairs(iy.cmdsTable() or {}) do
			if type(entry) == "table" and type(entry.NAME) == "string" then
				if entry.NAME:lower() == name then return entry end
				for _, alias in ipairs(type(entry.ALIAS) == "table" and entry.ALIAS or {}) do
					if type(alias) == "string" and alias:lower() == name then return entry end
				end
			end
		end
		local custom = iy.value("customAlias")
		local entry = type(custom) == "table" and custom[name]
		return type(entry) == "table" and entry or nil
	end

	-- Every command with its signature, description and plugin, in IY's order.
	function M.commands()
		local described, out = {}, {}
		for _, entry in ipairs(iy.descriptions() or {}) do
			if type(entry) == "table" and type(entry.NAME) == "string" then
				for part in entry.NAME:gsub("%b[]", ""):gmatch("[^/]+") do
					local token = util.trim(part):match("^(%S+)")
					if token and not described[token:lower()] then described[token:lower()] = entry end
				end
			end
		end
		for _, entry in ipairs(iy.cmdsTable() or {}) do
			if type(entry) == "table" and type(entry.NAME) == "string" then
				local aliases, about = {}, described[entry.NAME:lower()]
				for _, alias in ipairs(type(entry.ALIAS) == "table" and entry.ALIAS or {}) do
					if type(alias) == "string" then
						aliases[#aliases + 1] = alias
						about = about or described[alias:lower()]
					end
				end
				out[#out + 1] = { name = entry.NAME, aliases = aliases,
					plugin = type(entry.PLUGIN) == "string" and entry.PLUGIN ~= "" and entry.PLUGIN or nil,
					signature = about and about.NAME or entry.NAME,
					description = about and type(about.DESC) == "string" and about.DESC or "" }
			end
		end
		return out
	end

	-- The parts of one command line, split and unwrapped the way execCmd does it.
	local function parts(command)
		local out = {}
		for piece in command:gsub("\\\\", "\1"):gmatch("[^\\]+") do
			local rest, count = piece:gsub("\1", "\\"), nil
			local forever = rest:match("^inf%^") ~= nil
			if forever then rest = rest:sub(5) else
				count = rest:match("^(%d+)%^")
				if count then rest = rest:sub(#count + 2) end
			end
			if count or forever then rest = rest:gsub("^[%d%.]+%^", "") end
			out[#out + 1] = { name = rest:match("^%s*(%S+)"), forever = forever }
		end
		return out
	end

	local function similar(name)
		local out, seen = {}, {}
		local short = name:sub(1, 3)
		for pass = 1, 2 do
			for _, entry in ipairs(iy.cmdsTable() or {}) do
				local candidate = type(entry) == "table" and entry.NAME
				if type(candidate) == "string" and not seen[candidate] and #out < 5 then
					local lower = candidate:lower()
					if pass == 1 and lower:find(name, 1, true) or pass == 2 and lower:sub(1, #short) == short then
						seen[candidate] = true
						out[#out + 1] = candidate
					end
				end
			end
		end
		return out
	end

	-- Which commands on this line IY does not have. nil when that cannot be told.
	function M.unknown(command)
		local list = iy.cmdsTable()
		if type(list) ~= "table" or #list == 0 then return nil end
		for _, part in ipairs(parts(command)) do
			-- "!name" repeats a line from IY's private history.
			if part.name and part.name:sub(1, 1) ~= "!" and not M.find(part.name) then
				local near = similar(part.name:lower())
				return "Infinite Yield has no command '" .. part.name .. "'"
					.. (#near > 0 and ". Similar: " .. table.concat(near, ", ") or "")
			end
		end
		return nil
	end

	-- Notices ---------------------------------------------------------------

	-- IY reports most outcomes through its global `notify`. It stays in place and is
	-- only listened to while a command runs, so IY keeps its own function otherwise.
	local listeners, release = {}, nil
	local function listen(fn)
		listeners[fn] = true
		if not release then
			local scope = iy.environment()
			local found = rawget(scope, "notify")
			if type(found) == "function" then
				local function hooked(title, text, ...)
					for listener in pairs(listeners) do
						pcall(listener, text and (tostring(title) .. ": " .. tostring(text)) or tostring(title))
					end
					return found(title, text, ...)
				end
				rawset(scope, "notify", hooked)
				release = function()
					release = nil
					if rawget(scope, "notify") == hooked then rawset(scope, "notify", found) end
				end
			end
		end
		return function()
			listeners[fn] = nil
			if release and next(listeners) == nil then release() end
		end
	end

	-- Runs a line through IY's own dispatcher and reports what happened within
	-- `seconds`: finished, failed, running, repeating, or accepted when IY gave no sign.
	function M.run(command, ctx, seconds)
		local missing = M.unknown(command)
		if missing then return nil, missing end
		local watched, notices, failure, started, finished = {}, {}, nil, 0, 0
		local repeating, reply = false, nil
		local stop = listen(function(text)
			if #notices < 8 then notices[#notices + 1] = util.ellipsis(text:gsub("%s+", " "), 300) end
		end)
		for _, part in ipairs(parts(command)) do
			local entry = part.name and M.find(part.name)
			repeating = repeating or part.forever
			if entry and type(entry.FUNC) == "function" and not watched[entry] then
				local native = entry.FUNC
				local wrapper
				wrapper = function(...)
					-- One call is enough, and a command that replaces itself keeps its choice.
					if entry.FUNC == wrapper then entry.FUNC = native end
					started = started + 1
					local result = { pcall(native, ...) }
					finished = finished + 1
					if not result[1] then
						failure = failure or (part.name .. ": " .. tostring(result[2]))
						error(result[2], 0)
					end
					if type(result[2]) == "string" then reply = result[2] end
					return unpack(result, 2, table.maxn and table.maxn(result) or #result)
				end
				entry.FUNC = wrapper
				watched[entry] = { native = native, wrapper = wrapper }
			end
		end
		local total = util.count(watched)
		local ok, why = iy.exec(command)
		local deadline, first = clock.ms() + (seconds or 1.5) * 1000, clock.ms() + 100
		while ok and not failure and finished < total and clock.ms() < deadline do
			if started == 0 and clock.ms() >= first then break end
			if ctx and ctx.aborted and ctx.aborted() then break end
			clock.wait(0.05)
		end
		for entry, watch in pairs(watched) do
			if entry.FUNC == watch.wrapper then entry.FUNC = watch.native end
		end
		stop()
		local report = { command = command, notices = notices, reply = reply,
			status = failure and "failed" or repeating and started > 0 and "repeating"
				or total > 0 and finished >= total and "finished" or started > 0 and "running" or "accepted" }
		if not ok then report.status, failure = "failed", why end
		report.error = failure and util.ellipsis(tostring(failure), 600) or nil
		table.insert(M.history, 1, { command = command, status = report.status, error = report.error, at = clock.ms() })
		while #M.history > HISTORY do table.remove(M.history) end
		iy.changed:fire("command")
		if failure then return nil, report.error, report end
		return report
	end

	-- Live values -----------------------------------------------------------

	local function describe(value, depth)
		if type(value) ~= "table" then
			return util.ellipsis(env.require("runtime/legacy_values").show(value), 400)
		end
		if depth <= 0 then return "table (" .. util.count(value) .. " entries)" end
		local lines, shown = {}, 0
		for _, key in ipairs(util.keys(value, true)) do
			shown = shown + 1
			if shown > 60 then lines[#lines + 1] = "..."; break end
			lines[#lines + 1] = tostring(key) .. " = " .. describe(value[key], depth - 1):gsub("\n", "\n  ")
		end
		return #lines == 0 and "{}" or "{\n  " .. table.concat(lines, "\n  ") .. "\n}"
	end
	M.describe = describe

	-- IY's own globals. An ambient IY shares its table with every other script.
	function M.globals(filter)
		local needle, out = util.trim(tostring(filter or "")):lower(), {}
		for name, value in pairs(iy.environment()) do
			if type(name) == "string" and (needle == "" or name:lower():find(needle, 1, true)) then
				out[#out + 1] = { name = name, kind = typeof and typeof(value) or type(value) }
			end
		end
		table.sort(out, function(a, b) return a.name < b.name end)
		return out
	end

	-- "WayPoints", "binds.1.COMMAND".
	function M.read(path)
		local value, walked = nil, nil
		for segment in tostring(path or ""):gmatch("[^%.]+") do
			if not walked then value, walked = iy.value(segment), segment
			else
				if type(value) ~= "table" then return nil, walked .. " is not a table" end
				local found = value[segment]
				if found == nil then found = value[tonumber(segment)] end
				value, walked = found, walked .. "." .. segment
			end
			if value == nil then return nil, "Infinite Yield has no value at " .. walked end
		end
		if not walked then return nil, "name a global to read" end
		return describe(value, 2)
	end

	-- Runs Luau with IY's globals in reach, so execCmd, getRoot, getPlayer, addcmd and
	-- IY's settings are plain names. Assigning a global changes IY's own.
	function M.eval(source)
		if type(source) ~= "string" or util.trim(source) == "" then return nil, "source must not be empty" end
		if not caps.fn.loadstring then return nil, "this host cannot compile code (loadstring is unavailable)" end
		if not setfenv then return nil, "this host cannot run code inside Infinite Yield (setfenv is unavailable)" end
		local chunk, problem = caps.fn.loadstring("return " .. source, "iy_script")
		if not chunk then chunk, problem = caps.fn.loadstring(source, "iy_script") end
		if not chunk then return nil, "syntax error: " .. tostring(problem) end
		local scope, output, finished = iy.environment(), {}, false
		-- What the script leaves running prints to the console once it has returned.
		local function capture(native)
			return function(...)
				if finished then return native(...) end
				local line = {}
				for index = 1, select("#", ...) do line[index] = tostring((select(index, ...))) end
				if #output < 100 then output[#output + 1] = util.ellipsis(table.concat(line, " "), 1000) end
			end
		end
		local bound, why = pcall(setfenv, chunk, setmetatable({ print = capture(print), warn = capture(warn), speaker = env.plr },
			{ __index = scope, __newindex = scope }))
		if not bound then return nil, "could not reach Infinite Yield's environment: " .. tostring(why) end
		local count
		local function pack(...) count = select("#", ...); return { ... } end
		local result = pack(pcall(chunk))
		finished = true
		if not result[1] then return nil, "error: " .. tostring(result[2]), output end
		local values = {}
		for index = 2, count do values[#values + 1] = describe(result[index], 2) end
		iy.changed:fire("script")
		return { output = output, values = values }
	end

	env.require("runtime/dispose").add(function()
		listeners = {}
		if release then release() end
	end, "iy.native")
	return M
end
