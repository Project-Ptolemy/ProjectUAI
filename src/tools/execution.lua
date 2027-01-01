-- Bounded Luau execution. The wrapper captures output without replacing the
-- executor's globals; checkpoints are inserted only into executable loop bodies.
return function(env)
	local util = env.require("runtime/util")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local W = env.require("tools/workspace")
	local H = env.require("tools/helpers")
	local hints = env.require("runtime/source_hints")
	local M = { CHUNK = "UAI run_luau", DEFAULT_TIMEOUT = 10, MAX_TIMEOUT = 60 }
	local active = {}
	local checkedSources, checkedOrder, checkedBytes, checkedCompiler = {}, {}, 0, nil
	local OUTPUT_BYTES, OUTPUT_LINES = 16000, 120
	local STOP = {}
	local unpackValues = table.unpack or unpack

	local function pack(...)
		return { n = select("#", ...), ... }
	end

	local function clip(text, limit)
		text = tostring(text)
		if #text <= limit then return text, false end
		if limit <= 3 then return string.rep(".", math.max(0, limit)), true end
		local last = limit - 3
		while last > 0 do
			local byte = text:byte(last + 1)
			if not byte or byte < 128 or byte >= 192 then break end
			last = last - 1
		end
		return text:sub(1, last) .. "...", true
	end

	-- Skip literals and comments, including long brackets and nested interpolated
	-- strings. Inserting into a quoted example would change the program's data.
	local skipQuoted
	local function skipLong(code, at)
		local equals = code:match("^%[(=*)%[", at)
		if not equals then return nil end
		local _, finish = code:find("]" .. equals .. "]", at + #equals + 2, true)
		return finish and finish + 1 or #code + 1
	end
	local function skipComment(code, at)
		return skipLong(code, at + 2) or code:find("\n", at + 2, true) or #code + 1
	end
	local function skipExpression(code, at)
		local depth = 1
		while at <= #code do
			at = code:find("['\"`{}%-%[]", at)
			if not at then return #code + 1 end
			local char = code:sub(at, at)
			if char == "'" or char == '"' or char == "`" then
				at = skipQuoted(code, at)
			elseif code:sub(at, at + 1) == "--" then
				at = skipComment(code, at)
			elseif char == "[" then
				at = skipLong(code, at) or at + 1
			elseif char == "{" then
				depth = depth + 1
				at = at + 1
			elseif char == "}" then
				depth = depth - 1
				at = at + 1
				if depth == 0 then return at end
			else
				at = at + 1
			end
		end
		return at
	end
	function skipQuoted(code, at)
		local quote = code:sub(at, at)
		local stops = quote == "`" and "[\\`{]" or "[\\" .. quote .. "]"
		at = at + 1
		while at <= #code do
			at = code:find(stops, at)
			if not at then return #code + 1 end
			local char = code:sub(at, at)
			if char == "\\" then
				at = at + 2
			elseif char == quote then
				return at + 1
			else
				at = skipExpression(code, at + 1)
			end
		end
		return at
	end

	function M.instrument(code)
		local name = "__uai_checkpoint"
		while code:find(name, 1, true) do name = name .. "_" end
		local parts, at, copied = {}, 1, 1
		while at <= #code do
			-- Jump straight to the next character that can start a word, string or
			-- comment instead of testing every byte of the source.
			at = code:find("[%a_'\"`%-%[]", at)
			if not at then break end
			local char = code:sub(at, at)
			if char == "'" or char == '"' or char == "`" then
				at = skipQuoted(code, at)
			elseif code:sub(at, at + 1) == "--" then
				at = skipComment(code, at)
			elseif char == "[" then
				at = skipLong(code, at) or at + 1
			elseif char:match("[%a_]") then
				local _, last = code:find("^[%w_]+", at)
				local word = code:sub(at, last)
				if word == "do" or word == "repeat" then
					parts[#parts + 1] = code:sub(copied, last) .. " " .. name .. "();"
					copied = last + 1
				end
				at = last + 1
			else
				at = at + 1
			end
		end
		parts[#parts + 1] = code:sub(copied)
		return table.concat(parts), name
	end

	-- The code with comments and text blanked out, so what is left can be searched.
	local function plain(code)
		local parts, at, copied = {}, 1, 1
		while at <= #code do
			at = code:find("['\"`%-%[]", at)
			if not at then break end
			local char, stop = code:sub(at, at), nil
			if char == "'" or char == '"' or char == "`" then stop = skipQuoted(code, at)
			elseif code:sub(at, at + 1) == "--" then stop = skipComment(code, at)
			elseif char == "[" then stop = skipLong(code, at) end
			if stop then
				parts[#parts + 1] = code:sub(copied, at - 1) .. code:sub(at, stop - 1):gsub("[^\n]", " ")
				copied = stop
			end
			at = stop or at + 1
		end
		parts[#parts + 1] = code:sub(copied)
		return table.concat(parts)
	end
	-- `local old = hookfunction(f, function(...) return old(...) end)`: a local does not
	-- exist yet inside its own statement, so `old` is nil there and every call the game
	-- makes through the hook fails until the player rejoins. Returns the name and line.
	function M.lostOriginal(code)
		if not code:find("hook", 1, true) then return nil end
		local text = plain(code)
		for start, name, maker, open in text:gmatch("()local%s+([%a_][%w_]*)%s*=%s*([%w_]+)%s*()%(") do
			if maker == "hookfunction" or maker == "hookmetamethod" then
				local body = text:match("^%b()", open)
				local word = "%f[%w_]" .. name .. "%f[^%w_]"
				-- Any other declaration or assignment of the name may be the one that is meant.
				if body and body:find(word .. "%s*%(") and not text:sub(1, start - 1):find(word)
					and not body:find(word .. "%s*=[^=]") and not body:find("local%s+[^=\n]*" .. word)
					and not body:find("function[%s%w_]*%([^)]*" .. word) then
					return name, select(2, text:sub(1, start):gsub("\n", "")) + 1
				end
			end
		end
		return nil
	end

	function M.timeout(args)
		local seconds = tonumber(args and args.timeout) or M.DEFAULT_TIMEOUT
		if seconds ~= seconds then seconds = M.DEFAULT_TIMEOUT end
		return util.clamp(seconds, 1, M.MAX_TIMEOUT)
	end

	local function compile(code)
		if not caps.fn.loadstring then return nil, caps.reason("exec") end
		local ok, fn, err = pcall(caps.fn.loadstring, code, M.CHUNK)
		if not ok then return nil, tostring(fn) end
		if type(fn) ~= "function" then return nil, err or "The host compiler returned no function." end
		return fn, err
	end

	-- An error names a line by number, and whoever wrote the source rarely has it by heart:
	-- show what that line says and, for a runtime error, which lines led there.
	local function compileError(code, err)
		err = tostring(err)
		return { ok = false, text = "Compile error: " .. err .. hints.quote(code, hints.named(err, M.CHUNK, true)), data = { status = "compile_error" } }
	end
	local function runtimeError(code, text, trace)
		local at, callers, seen = hints.named(text, M.CHUNK), {}, {}
		for _, number in ipairs(at) do seen[number] = true end
		for _, number in ipairs(hints.named(trace or "", M.CHUNK)) do
			if not seen[number] then seen[number] = true; callers[#callers + 1] = number end
		end
		return text .. hints.quote(code, at) .. hints.quote(code, callers, 3, "through ")
	end

	function M.check(code)
		if type(code) ~= "string" or util.trim(code) == "" then return { ok = false, text = "Nothing to compile.", data = { status = "source_error" } } end
		if #code > W.MAX_BYTES then return { ok = false, text = "Source exceeds the 2 MiB execution limit.", data = { status = "source_error" } } end
		if checkedCompiler ~= caps.fn.loadstring then
			checkedSources, checkedOrder, checkedBytes, checkedCompiler = {}, {}, 0, caps.fn.loadstring
		end
		if checkedSources[code] then
			return { ok = true, text = "Luau syntax is unchanged since its successful check. No code was executed.", data = { status = "compiled", reused = true } }
		end
		local compiler = caps.fn.loadstring
		local fn, err = compile(code)
		if not fn then return compileError(code, err) end
		local lost, line = M.lostOriginal(code)
		if lost then
			return { ok = false, data = { status = "source_error" }, text = string.format("Not run. The hook on line %d calls `%s`, "
				.. "but `%s` is still nil inside the statement that declares it, so every call the game makes through this hook would fail. "
				.. "Write `local %s` on its own line first, then `%s = ...`.", line, lost, lost, lost, lost) }
		end
		if compiler == caps.fn.loadstring and compiler == checkedCompiler and not checkedSources[code] then
			while #checkedOrder >= 16 or checkedBytes + #code > W.MAX_BYTES do
				local oldest = table.remove(checkedOrder, 1)
				checkedSources[oldest], checkedBytes = nil, checkedBytes - #oldest
			end
			checkedSources[code], checkedOrder[#checkedOrder + 1], checkedBytes = {}, code, checkedBytes + #code
		end
		return { ok = true, text = "Luau compiled successfully. No code was executed.", data = { status = "compiled", reused = false } }
	end

	-- Tables are useful results, not the opaque "{table}" that used to reach the
	-- model. Bound both traversal and text, and never recurse through a cycle.
	local function display(value)
		local seen, visited, omitted = {}, 0, false
		local function bounded(text, limit)
			local value, cropped = clip(text, limit)
			omitted = omitted or cropped
			return value
		end
		local function show(item, depth)
			visited = visited + 1
			if visited > 128 then omitted = true; return "..." end
			if type(item) == "table" and (typeof or type)(item) == "table" then
				if seen[item] then return "<cycle>" end
				if depth >= 4 then omitted = true; return "{...}" end
				seen[item] = true
				local parts, count = {}, 0
				for key, child in pairs(item) do
					count = count + 1
					if count > 24 or visited > 128 then omitted = true; parts[#parts + 1] = "..."; break end
					parts[#parts + 1] = show(key, depth + 1) .. " = " .. show(child, depth + 1)
				end
				seen[item] = nil
				return "{" .. table.concat(parts, ", ") .. "}"
			end
			if type(item) == "string" then return bounded(item, depth == 0 and 2048 or 256) end
			local ok, text = pcall(H.show, item)
			return ok and bounded(text, 256) or "<unprintable value>"
		end
		local ok, text = pcall(show, value, 0)
		local result = ok and bounded(text, 4096) or "<unprintable value>"
		return result, omitted
	end

	env.require("runtime/dispose").add(function()
		for execution in pairs(active) do execution.stop("aborted") end
		checkedSources, checkedOrder, checkedBytes, checkedCompiler = {}, {}, 0, nil
	end, "Luau executions")

	-- Source comes either inline via `code` or by reference via `path`. The path
	-- form reads a workspace file on the client and runs it without the contents
	-- ever crossing the model's context -- a file it just wrote does not need to be
	-- read back and pasted in to be executed.
	local function sourceFor(args)
		if type(args) ~= "table" then return nil, "Provide source arguments with either code or path." end
		if args.path ~= nil and args.code ~= nil then return nil, "Pass either code or path, not both." end
		if args.path ~= nil then
			if type(args.path) ~= "string" or util.trim(args.path) == "" then return nil, "path must be a nonempty string." end
			-- Let the shared resolver preserve or reject spaces without changing paths.
			local path = args.path
			local content, err = W.read(path)
			if not content then return nil, "Could not read '" .. path .. "': " .. tostring(err) end
			if #content > W.MAX_BYTES then return nil, "'" .. path .. "' exceeds the 2 MiB execution limit." end
			if util.trim(content) == "" then return nil, "'" .. path .. "' is empty." end
			return content
		end
		if type(args.code) ~= "string" or util.trim(args.code) == "" then
			return nil, "Provide inline code, or a files/... or pastes/... path."
		end
		return tostring(args.code)
	end

	-- Likely faults in source that compiled, written below the result as advice. This never
	-- decides what compiles or runs, and a run repeats no advice this source already had.
	function M.advise(result, code, ctx, once)
		local entry = checkedSources[code]
		if not entry or (once and entry.advised) then return result end
		local notes, count = env.require("runtime/script_review").text(code, ctx)
		if not notes then return result end
		entry.advised = true
		if count > 0 then result.text, result.data.reviewNotes = result.text .. "\n\n" .. notes, count end
		return result
	end

	-- A check also takes a Code document as it is now, including edits not saved to a file.
	function M.checkSource(args, ctx)
		if type(args) == "table" and args.document_id ~= nil then
			if args.code ~= nil or args.path ~= nil then return { ok = false, text = "Pass one of code, path or document_id.", data = { status = "source_error" } } end
			local doc, why = env.require("runtime/code_store").resolve(args.document_id)
			if not doc then return { ok = false, text = tostring(why), data = { status = "source_error" } } end
			local result = M.advise(M.check(doc.source), doc.source, ctx)
			result.data.documentId, result.data.revision = doc.id, doc.revision
			return result
		end
		local code, err = sourceFor(args)
		if not code then return { ok = false, text = err, data = { status = "source_error" } } end
		return M.advise(M.check(code), code, ctx)
	end

	-- A run asked for by the agent. The client's own runs use M.run and get no advice.
	function M.runSource(args, ctx)
		local code, err = sourceFor(args)
		if not code then return { ok = false, text = err, data = { status = "source_error" } } end
		return M.advise(M.run({ code = code, timeout = args.timeout, parameters = args.parameters }, ctx), code, ctx, true)
	end

	function M.run(args, ctx, onReturn)
		local code, sourceErr = sourceFor(args)
		if not code then return { ok = false, text = sourceErr, data = { status = "source_error" } } end
		if args.parameters ~= nil and type(args.parameters) ~= "table" then
			return { ok = false, text = "Execution parameters must be a table.", data = { status = "source_error" } }
		end
		local checked = M.check(code)
		if not checked.ok then return checked end
		local patched, guard = M.instrument(code)
		-- Parameters provide capture and managed scheduling even on hosts where
		-- setfenv is absent. No extra leading newline: error line numbers stay useful.
		local factory, err = compile("return function(print, warn, task, wait, " .. guard .. ", ...) " .. patched .. "\nend")
		if not factory then return compileError(code, err) end
		local built, fn = pcall(factory)
		if not built or type(fn) ~= "function" then return { ok = false, text = "Execution wrapper error: " .. tostring(fn), data = { status = "runtime_error" } } end

		local started, seconds = clock.ms(), M.timeout(args)
		local deadline = started + seconds * 1000
		local root, done, returns, failure, stopped
		local released = false
		local fullyCancelled = true
		local children = {}
		local cancelled = setmetatable({}, { __mode = "k" })
		local owned = setmetatable({}, { __mode = "k" })
		local logs, bytes, truncated, omittedCalls = {}, 0, false, 0
		local function recordFailure(why, trace)
			local text, cropped = display(why)
			truncated = truncated or cropped
			if failure then return end
			local explain = args.explain or runtimeError
			local explained, longer = pcall(explain, code, text, trace)
			failure = explained and longer or text
		end
		-- Runs inside the failing call, the only place that still knows who called it.
		local function caught(work)
			local trace
			local result = pack(xpcall(work, function(why)
				if why ~= STOP and debug and debug.traceback then
					local ok, text = pcall(debug.traceback, "", 2)
					trace = ok and type(text) == "string" and text or nil
				end
				return why
			end))
			return result, trace
		end
		local execution = {}
		-- Never close a coroutine that Roblox or the executor may still resume.
		-- task.cancel can leave an engine/HTTP continuation targeting a dead thread;
		-- pcall around the cancellation cannot catch that later scheduler failure.
		-- Our waits and queued callbacks instead observe a cancellation flag.
		local function cancelManaged(thread)
			if type(thread) ~= "thread" then error("managed task.cancel expects a thread", 2) end
			if coroutine.status(thread) == "dead" then return end
			if not owned[thread] then error("managed task.cancel can only stop this script's tasks", 2) end
			cancelled[thread] = true
			children[thread] = nil
			if thread == coroutine.running() then error(STOP, 0) end
			if owned[thread] ~= "waiting" and owned[thread] ~= "queued" then fullyCancelled = false end
		end
		function execution.stop(reason)
			stopped = stopped or reason
			if root and coroutine.status(root) ~= "dead" and owned[root] == "running" then fullyCancelled = false end
			for thread in pairs(children) do
				if coroutine.status(thread) ~= "dead" and owned[thread] == "running" then fullyCancelled = false end
			end
		end
		active[execution] = true

		local function check()
			-- A successful parent releases engine callbacks, but must never release
			-- a child whose host could only cancel it cooperatively.
			if cancelled[coroutine.running()] then error(STOP, 0) end
			if released then return end
			if not stopped and ctx and ctx.aborted and ctx.aborted() then stopped = "aborted" end
			if not stopped and clock.ms() >= deadline then stopped = "timeout" end
			if stopped or failure then error(STOP, 0) end
		end
		local function capture(prefix, ...)
			check()
			if released then
				if onReturn then if prefix == "[warn]" then warn(...) else print(...) end end
				return
			end
			if #logs >= OUTPUT_LINES or bytes >= OUTPUT_BYTES then truncated = true; omittedCalls = omittedCalls + 1; return end
			local parts = { prefix }
			for index = 1, math.min(select("#", ...), 32) do
				local text, cropped = display((select(index, ...)))
				parts[#parts + 1] = text
				truncated = truncated or cropped
			end
			if select("#", ...) > 32 then parts[#parts + 1] = "..."; truncated = true end
			local line = table.concat(parts, "\t"):gsub("^\t", "")
			local bounded = clip(line, math.min(4096, OUTPUT_BYTES - bytes))
			if bounded ~= line then truncated = true end
			logs[#logs + 1] = bounded
			bytes = bytes + #bounded + 1
			if type(args.onOutput) == "function" then pcall(args.onOutput, bounded) end
		end
		local function wait(secondsToWait)
			check()
			local requested = math.max(tonumber(secondsToWait) or 0, 0)
			local elapsed = 0
			local current = coroutine.running()
			repeat
				if owned[current] then owned[current] = "waiting" end
				elapsed = elapsed + (task.wait(math.min(math.max(requested - elapsed, 0), 0.1)) or 0)
				if owned[current] then owned[current] = "running" end
				check()
			until elapsed >= requested
			return elapsed
		end
		local ticks, lastYield = 0, started
		local function checkpoint()
			if released and onReturn then check(); return end
			ticks = ticks + 1
			if ticks % 128 ~= 0 then return end
			check()
			if ticks >= 8192 or clock.since(lastYield) >= 16 then
				wait()
				ticks, lastYield = 0, clock.ms()
			end
		end
		local function launch(kind, delay, callback, ...)
			check()
			if type(callback) ~= "function" then error("managed task." .. kind .. " expects a function", 2) end
			local values = pack(...)
			local function work()
				local current = coroutine.running()
				owned[current] = "running"
				if stopped or cancelled[current] then children[current] = nil; return end
				local result, trace = caught(function()
					check()
					if kind == "delay" then wait(delay) end
					callback(unpackValues(values, 1, values.n))
				end)
				local ok, why = result[1], result[2]
				children[current] = nil
				owned[current] = nil
				if not ok and why ~= STOP then
					if released then error(why, 0) end
					recordFailure(why, trace)
				end
			end
			-- A sliced delay can exit promptly on Stop without closing its thread or
			-- retaining a cancelled callback until an arbitrarily distant due date.
			local thread = kind == "spawn" and task.spawn(work) or task.defer(work)
			if coroutine.status(thread) ~= "dead" and not cancelled[thread] then
				owned[thread] = owned[thread] or "queued"
				if not released then children[thread] = true end
			end
			return thread
		end
		local managed = setmetatable({
			wait = wait,
			spawn = function(callback, ...) return launch("spawn", nil, callback, ...) end,
			defer = function(callback, ...) return launch("defer", nil, callback, ...) end,
			delay = function(delay, callback, ...) return launch("delay", delay, callback, ...) end,
			cancel = cancelManaged,
		}, { __index = task })
		root = task.spawn(function()
			root = coroutine.running()
			owned[root] = "running"
			local result, trace = caught(function()
				check()
				return fn(function(...) capture("", ...) end, function(...) capture("[warn]", ...) end,
					managed, wait, checkpoint, unpackValues(args.parameters or {}, 1, args.parameters and (args.parameters.n or #args.parameters) or 0))
			end)
			if result[1] then returns = result
			elseif result[2] ~= STOP then recordFailure(result[2], trace) end
			owned[root] = nil
			done = true
		end)

		while not done or next(children) do
			if ctx and ctx.aborted and ctx.aborted() then stopped = "aborted" end
			if clock.ms() >= deadline then stopped = stopped or "timeout" end
			if stopped or failure then break end
			task.wait()
		end
		local pendingOnFailure = failure and (not done or next(children) ~= nil)
		if stopped or failure then execution.stop(stopped or "error") end
		active[execution] = nil

		local output, status = {}, "completed"
		if stopped == "aborted" then
			status = "aborted"
			output[1] = "Stopped. Changes already made were not undone."
		elseif stopped == "timeout" then
			status = "timeout"
			output[1] = string.format("Timed out after %gs. Inspect any changes before retrying.", seconds)
		elseif failure then
			status = "runtime_error"
			output[1] = "Runtime error: " .. failure
		else
			output[1] = "Ran in " .. util.formatDuration(clock.since(started)) .. "."
			if returns and returns.n > 1 then
				local values = {}
				for index = 2, math.min(returns.n, 33) do
					local text, cropped = display(returns[index])
					values[#values + 1] = text
					truncated = truncated or cropped
				end
				if returns.n > 33 then values[#values + 1] = "..."; truncated = true end
				output[#output + 1] = "Returned: " .. table.concat(values, "\t")
			end
		end
		if stopped == "aborted" or stopped == "timeout" or pendingOnFailure or not fullyCancelled then
			output[#output + 1] = fullyCancelled and "Managed Luau tasks were stopped cooperatively."
				or "Cooperative cancellation requested. Code blocked outside managed waits may still resume before its next checkpoint. Its thread was left alive so Roblox can finish the pending callback. Do not retry the same code."
		end
		if #logs > 0 then output[#output + 1] = "Output:\n" .. table.concat(logs, "\n") end
		if truncated then output[#output + 1] = "(output truncated to the capture limit" .. (omittedCalls > 0 and "; " .. omittedCalls .. " print/warn calls omitted" or "") .. ")" end
		released = status == "completed"
		-- Internal callers can consume a validated module table without serialising
		-- its closures. Future plugin callbacks use ordinary, released execution.
		if released and onReturn and returns then onReturn(unpackValues(returns, 2, returns.n)) end
		return { ok = status == "completed", text = table.concat(output, "\n"),
			data = { status = status, ms = clock.since(started), outputTruncated = truncated, outputOmittedCalls = omittedCalls } }
	end

	-- Callable operations share deadlines, cancellation and the unload registry.
	-- They do not require a compiler. A dispatched native call is never killed or retried.
	function M.runOperation(fn, args, ctx)
		args = args or {}
		if ctx and ctx.aborted and ctx.aborted() then return { ok = false, text = "Stopped before dispatch", data = { status = "aborted", dispatched = false } } end
		local started, seconds = clock.ms(), M.timeout(args)
		local done, result, stopped, dispatched = false, nil, nil, false
		local operation = { stop = function(reason) stopped = reason end }
		active[operation] = true
		task.spawn(function()
			if stopped or (ctx and ctx.aborted and ctx.aborted()) then done = true; return end
			dispatched = true; result = pack(pcall(fn)); done = true
		end)
		while not done do
			if stopped or (ctx and ctx.aborted and ctx.aborted()) or clock.since(started) >= seconds * 1000 then break end
			task.wait()
		end
		active[operation] = nil
		if not done then
			return { ok = false, text = "The native call is still outstanding. It was dispatched once and must not be retried automatically.", data = { status = "outstanding", dispatched = dispatched, ms = clock.since(started) } }
		end
		if not result then return { ok = false, text = "Stopped before dispatch", data = { status = "aborted", dispatched = false } } end
		if not result[1] then return { ok = false, text = "Native call error: " .. tostring(result[2]), data = { status = "errored", dispatched = dispatched, ms = clock.since(started) } } end
		local returns = { n = result.n - 1 }; for i = 2, result.n do returns[i - 1] = result[i] end
		if args.onReturn then pcall(args.onReturn, unpackValues(returns, 1, returns.n)) end
		return { ok = true, text = "Native call returned", data = { status = "returned", dispatched = dispatched, resultCount = returns.n, ms = clock.since(started) }, returns = returns }
	end
	return M
end
