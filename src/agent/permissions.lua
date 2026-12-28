-- Permission engine.
--
-- New configurations allow all tool risk levels. Saved modes and per-tool rules
-- still apply. When a mode or rule asks, the loop yields until the user decides,
-- with a deadline so an unattended session cannot hang forever.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local signal = env.require("runtime/signal")

	local ASK_TIMEOUT = 180

	local M = {
		ASK_TIMEOUT = ASK_TIMEOUT,
		pending = {},
		changed = signal.new("permissions"),
		-- Fires with a prompt's id once nothing is waiting on it, however that came
		-- about, so a dialog never outlives the call it asks for.
		settled = signal.new("permission settled"),
	}

	-- mode -> what each risk level resolves to before rules are consulted.
	local MATRIX = {
		readonly = { read = "allow", write = "deny", danger = "deny" },
		ask = { read = "allow", write = "ask", danger = "ask" },
		auto = { read = "allow", write = "allow", danger = "ask" },
		full = { read = "allow", write = "allow", danger = "allow" },
	}

	M.MODES = { "readonly", "ask", "auto", "full" }

	M.MODE_LABELS = {
		readonly = "Read only",
		ask = "Ask first",
		auto = "Auto (ask for dangerous)",
		full = "Allow everything",
	}

	M.MODE_HINTS = {
		readonly = "Reads are allowed; writes and execution are denied unless a tool rule overrides this.",
		ask = "Reads run freely; writes and execution request approval unless a tool rule overrides this.",
		auto = "Reads and writes run freely; execution and deletion ask unless a tool rule overrides this.",
		full = "Reads, writes and execution run without approval unless a tool rule says otherwise. Required user questions still use ask_user.",
	}

	function M.mode()
		local value = config.get("permissions.mode", "full")
		return MATRIX[value] and value or "ask"
	end

	function M.setMode(mode)
		if not MATRIX[mode] then return false end
		config.set("permissions.mode", mode)
		M.changed:fire("mode", mode)
		return true
	end

	local function rules()
		local stored = config.get("permissions.rules", {})
		return type(stored) == "table" and stored or {}
	end

	-- A rule may name a tool exactly or end in '*' to cover a group. The most
	-- specific match wins, so `instance_*` = allow with `instance_destroy` = deny
	-- behaves the way it reads.
	function M.ruleFor(name, list)
		local best, bestLength = nil, -1
		for pattern, verdict in pairs(list or rules()) do
			local matches = false
			local length = #pattern
			if pattern == name then
				matches = true
				length = math.huge
			elseif pattern:sub(-1) == "*" and util.startsWith(name, pattern:sub(1, -2)) then
				matches = true
			end
			if matches and length > bestLength then
				best, bestLength = verdict, length
			end
		end
		return best
	end

	function M.setRule(pattern, verdict)
		local list = util.copy(rules())
		if verdict == nil or verdict == "default" then
			list[pattern] = nil
		else
			list[pattern] = verdict
		end
		config.set("permissions.rules", list)
		M.changed:fire("rule", pattern)
	end

	function M.listRules()
		local out = {}
		for pattern, verdict in pairs(rules()) do
			out[#out + 1] = { pattern = pattern, verdict = verdict }
		end
		table.sort(out, function(a, b) return a.pattern < b.pattern end)
		return out
	end

	function M.clearRules()
		config.set("permissions.rules", {})
		M.changed:fire("rules", nil)
	end

	-- "allow" | "ask" | "deny", without any user interaction.
	function M.check(tool)
		return M.checker()(tool)
	end

	-- The same verdict for many tools: the mode and the rules are read once. Use it
	-- within one synchronous pass, since it does not see a later change.
	function M.checker()
		local list, byRisk = rules(), MATRIX[M.mode()]
		return function(tool)
			local rule = M.ruleFor(tool.name, list)
			if rule == "allow" or rule == "deny" or rule == "ask" then return rule, "rule" end
			return byRisk[tool.risk or "write"] or "ask", "mode"
		end
	end

	-- Yields until answered. `emit` is the session's event emitter; the interface
	-- subscribes to permission:ask and calls the resolve function it is handed.
	--
	-- Nothing here trusts the interface to exist: with no subscriber the request
	-- times out and is denied, which is the safe direction.
	function M.request(tool, args, ctx)
		local verdict, source = M.check(tool)
		if verdict ~= "ask" then
			return verdict == "allow", source
		end

		local id = util.uid("perm")
		local answered, allowed, answerSource = false, false, nil
		-- Which conversation is waiting. A prompt is per-session state -- the thread
		-- parked on it belongs to one turn -- and sweeping the whole table when any
		-- turn ended is what made a second conversation unusable.
		local session = ctx and ctx.session or nil
		local release = env.require("agent/user_wait").begin(session)

		local function settle(decision, remember, reason)
			if answered then return end
			answered = true
			release()
			allowed = decision == true
			answerSource = reason
			M.pending[id] = nil
			if remember == true and config.get("permissions.remember", true) then
				M.setRule(tool.name, allowed and "allow" or "deny")
			end
			M.settled:fire(id)
		end
		local function resolve(decision, remember)
			settle(decision, remember, remember == true and "remembered" or "asked")
		end
		local function cancel()
			settle(false, false, "cancelled")
		end

		M.pending[id] = {
			tool = tool,
			args = args,
			at = clock.ms(),
			session = session,
			resolve = resolve,
			cancel = cancel,
			settle = settle,
		}

		if ctx and ctx.emit then
			ctx.emit("permission:ask", {
				id = id,
				name = tool.name,
				group = tool.group,
				risk = tool.risk or "write",
				description = tool.description,
				args = args,
				resolve = resolve,
			})
		end

		local waited = 0
		while not answered and waited < ASK_TIMEOUT do
			if ctx and ctx.aborted and ctx.aborted() then
				settle(false, false, "aborted")
				return false, "aborted"
			end
			waited = waited + (clock.wait(0.1) or 0.1)
		end

		if not answered then
			settle(false, false, "timeout")
			log.warn("permissions", "no answer for " .. tool.name .. ", denied after " .. tostring(ASK_TIMEOUT) .. "s")
			return false, "timeout"
		end

		return allowed, answerSource
	end

	-- Called when a turn ends mid-prompt: an unanswered request must not leave a
	-- thread parked forever.
	--
	-- Scoped to one conversation when it is given one. Without that, every turn that
	-- finished anywhere in the client refused whatever another conversation was
	-- waiting on -- and the model on the other end is told the user said no, so it
	-- stops asking and works around a refusal that never happened. A nil session
	-- still clears everything, which is what an unload wants.
	function M.denyAll(reason, session)
		-- All of them leave the table before any is announced, so a dialog closing on
		-- the first cannot open the next one that is about to go too.
		local taken = {}
		for id, entry in pairs(M.pending) do
			if session == nil or entry.session == session then taken[#taken + 1], M.pending[id] = entry, nil end
		end
		for _, entry in ipairs(taken) do entry.cancel() end
		local swept = #taken
		if reason and swept > 0 then
			log.info("permissions", "cleared " .. tostring(swept) .. " pending prompt(s): " .. reason)
		end
		return swept
	end

	-- A new mode or rule also answers the prompts it covers: remembering one of four
	-- parallel calls settles the other three. Only a change to the permissions can
	-- allow a waiting call; replacing the whole configuration can only refuse it.
	local unsubscribe = config.changed:connect(function(path)
		local direct = tostring(path):match("^permissions") ~= nil
		if path ~= nil and not direct or next(M.pending) == nil then return end
		local verdict, decided = M.checker(), {}
		for id, entry in pairs(M.pending) do
			local now, source = verdict(entry.tool)
			if now == "deny" or now == "allow" and direct then
				decided[#decided + 1], M.pending[id] = { entry = entry, allowed = now == "allow", source = source }, nil
			end
		end
		for _, item in ipairs(decided) do item.entry.settle(item.allowed, false, item.source) end
	end)
	env.require("runtime/dispose").add(unsubscribe, "permission prompts")

	function M.pendingCount(session)
		if session == nil then return util.count(M.pending) end
		local total = 0
		for _, entry in pairs(M.pending) do
			if entry.session == session then total = total + 1 end
		end
		return total
	end

	return M
end
