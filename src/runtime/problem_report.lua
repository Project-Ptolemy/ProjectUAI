-- The report a person pastes in Discord: the support bundle written to be read.
--
-- Every value comes from `support_bundle`, which has already removed credentials,
-- conversation text and the player's name. Nothing here is uploaded.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local textUtil = env.require("runtime/code_text")
	local support = env.require("runtime/support")
	local bundles = env.require("runtime/support_bundle")
	local M = {}
	-- Discord's limit for one message, with room for the code fence around it.
	M.MESSAGE_LIMIT = 2000
	local FULL_LIMIT = 200000
	local ROOM = M.MESSAGE_LIMIT - 20

	local function yes(value) return value and "yes" or "no" end
	local function joined(...)
		local out = {}
		for index = 1, select("#", ...) do
			local value = select(index, ...)
			if value ~= nil and value ~= false and tostring(value) ~= "" then out[#out + 1] = tostring(value) end
		end
		return #out > 0 and table.concat(out, ", ") or "unknown"
	end
	local function indent(text) return (tostring(text):gsub("\n", "\n    ")) end
	-- Milliseconds of the day, in the player's own time like the log stamps.
	local function timeOf(at, offset)
		at = tonumber(at)
		if not at then return "--:--:--" end
		local seconds = math.floor(at / 1000) + (offset or 0) * 60
		return string.format("%02d:%02d:%02d", math.floor(seconds / 3600) % 24, math.floor(seconds / 60) % 60, seconds % 60)
	end

	local function glance(bundle)
		local info, caps, runtime, ui = bundle.info or {}, bundle.capabilities or {}, bundle.runtime or {}, bundle.ui or {}
		local active, place = bundle.active, bundle.place or {}
		local viewport = ui.viewport
		local input = {}
		for _, name in ipairs({ "touch", "mouse", "keyboard", "console" }) do if ui[name] then input[#input + 1] = name end end
		local out = {
			"UAI: " .. joined(info.version, info.channel, info.build),
			"Executor: " .. joined(caps.executor, runtime.executorVersion ~= caps.executor and runtime.executorVersion or nil),
			"Device: " .. joined(runtime.platform, viewport and string.format("%dx%d", viewport.x, viewport.y), #input > 0 and table.concat(input, "/")),
			"Roblox: " .. joined(runtime.roblox, runtime.locale),
			"Game: " .. joined(place.name, place.placeId),
		}
		if active then
			out[#out + 1] = "Provider: " .. joined(active.label, active.host, active.protocol or active.api)
			out[#out + 1] = "Model: " .. joined(active.model, active.stream and "streaming" or "not streaming")
		else out[#out + 1] = "Provider: none" end
		return out
	end

	local function lastFailure(bundle)
		local items = bundle.http and bundle.http.items or {}
		for index = #items, 1, -1 do
			local entry = items[index]
			if entry.error or (entry.status or 0) >= 400 then return entry end
		end
	end
	local function requestLine(entry)
		return string.format("%s %s %s -> %s in %s", entry.stamp or "", entry.method or "GET", tostring(entry.url),
			(entry.status or 0) > 0 and "HTTP " .. entry.status or "no response", util.formatDuration(entry.ms or 0))
	end

	-- Fits one Discord message, whatever the error said.
	function M.short(opts, bundle)
		bundle = bundle or bundles.build(opts)
		local lines = { "Project UAI problem report" }
		if bundle.details then lines[#lines + 1] = "What happened: " .. util.ellipsis(bundle.details, 500) end
		if bundle.problem then lines[#lines + 1] = "Error: " .. util.ellipsis(support.plain(bundle.problem), 400) end
		for _, line in ipairs(glance(bundle)) do lines[#lines + 1] = util.ellipsis(line, 120) end
		local failed = lastFailure(bundle)
		if failed then
			lines[#lines + 1] = "Last failed request: " .. util.ellipsis(requestLine(failed), 200)
			local said = failed.response or failed.error
			if said then lines[#lines + 1] = "It said: " .. util.ellipsis(tostring(said), 250) end
		end
		-- Fences would let a reply inside an error end this block early.
		local text = table.concat(lines, "\n"):gsub("```", ("'"):rep(3))
		return "```\n" .. (#text > ROOM and textUtil.slice(text, 1, ROOM + 1) .. "..." or text) .. "\n```"
	end

	function M.text(opts, bundle)
		bundle = bundle or bundles.build(opts)
		local runtime = bundle.runtime or {}
		local offset = runtime.utcOffsetMinutes
		local lines = {}
		local function add(text) lines[#lines + 1] = text end
		local function section(title) add(""); add("== " .. title .. " ==") end
		add("PROJECT UAI PROBLEM REPORT")
		add("Post this in our Discord so it can be fixed: " .. support.invite)
		add("Made at " .. tostring(runtime.clock) .. " (UTC " .. string.format("%+.1f", (offset or 0) / 60) .. " h). No API keys or chat messages are included.")

		section("What happened")
		add(bundle.details or "(no description was written)")
		if bundle.problem then add("Error shown: " .. indent(support.plain(bundle.problem))) end

		section("At a glance")
		for _, line in ipairs(glance(bundle)) do add(line) end

		section("Possible causes")
		for _, text in ipairs(bundle.findings or {}) do add("- " .. text) end
		if #(bundle.findings or {}) == 0 then add("Nothing obvious was found.") end

		section("Errors in this conversation")
		for index = #(bundle.failures or {}), 1, -1 do
			local item = bundle.failures[index]
			add(string.format("%s %s%s", timeOf(item.at, offset), item.kind == "error" and "reply" or "tool " .. tostring(item.name or "unknown"),
				item.code and " [" .. tostring(item.code) .. "]" or ""))
			add("    " .. indent(support.plain(item.text)))
		end
		if #(bundle.failures or {}) == 0 then add("None recorded.") end

		section("Recent requests, newest first")
		local items = bundle.http and bundle.http.items or {}
		for index = #items, 1, -1 do
			local entry = items[index]
			add(requestLine(entry))
			local facts = { entry.tag or "http", "via " .. tostring(entry.via or "unknown"), util.formatNumber(entry.bytes or 0) .. " bytes" }
			if (entry.attempt or 1) > 1 then facts[#facts + 1] = "attempt " .. entry.attempt end
			if entry.identity and entry.identity ~= "none" then
				facts[#facts + 1] = entry.identity .. " identity" .. (entry.uaSent and "" or ", user-agent dropped")
			end
			if entry.server then facts[#facts + 1] = "server " .. tostring(entry.server) end
			if entry.trace then facts[#facts + 1] = "trace " .. tostring(entry.trace) end
			if entry.mitigated then facts[#facts + 1] = "mitigated " .. tostring(entry.mitigated) end
			add("    " .. table.concat(facts, ", "))
			if entry.error then add("    error: " .. indent(util.truncate(tostring(entry.error), 1200))) end
			if entry.response then add("    answer: " .. indent(entry.response)) end
		end
		if #items == 0 then add("None in this run.") end

		section("What the conversation did")
		for _, event in ipairs(bundle.timeline or {}) do
			add(timeOf(event.at, offset) .. " " .. tostring(event.kind) .. (event.name and " " .. tostring(event.name) or "")
				.. (event.model and " (" .. tostring(event.model) .. ")" or "") .. (event.ms and " " .. util.formatDuration(event.ms) or "")
				.. (event.failed and " FAILED" or ""))
		end
		if #(bundle.timeline or {}) == 0 then add("Nothing yet.") end

		section("Providers")
		for _, record in ipairs(bundle.providers or {}) do
			local health = record.health or {}
			add(string.format("%s%s: %s, %s, %s", record.enabled and "" or "(off) ", tostring(record.label), tostring(record.model ~= "" and record.model or "no model"),
				tostring(record.api or "openai"), tostring(record.baseUrl)))
			add(string.format("    %d ok, %d failed, %d in a row, last took %s", health.ok or 0, health.fail or 0, health.streak or 0, util.formatDuration(health.lastMs or 0)))
		end
		local active = bundle.active
		if active then
			add(string.format("In use: %s keys (%d paused), context %s, longest reply %s%s", tostring(active.keys or 0), active.pausedKeys or 0,
				active.context and util.formatNumber(active.context) or "unknown", active.maxOutput and util.formatNumber(active.maxOutput) or "unknown",
				active.repairs and active.repairs ~= "" and ", adjusted for: " .. active.repairs or ""))
		end

		section("Settings that matter here")
		local agent = bundle.config and bundle.config.agent or {}
		local names = {}
		for name, value in pairs(agent) do
			if type(value) == "number" or type(value) == "boolean" or type(value) == "string" and #value <= 60 and name ~= "customInstructions" then names[#names + 1] = name end
		end
		table.sort(names)
		for index = 1, #names, 4 do
			local row = {}
			for at = index, math.min(#names, index + 3) do row[#row + 1] = names[at] .. "=" .. tostring(agent[names[at]]) end
			add(table.concat(row, "  "))
		end
		local permissions, ui = bundle.permissions or {}, bundle.ui or {}
		add("permissions=" .. tostring(permissions.mode) .. "  layout=" .. tostring(ui.layout) .. "  theme=" .. tostring(ui.theme) .. "  textScale=" .. tostring(ui.textScale))

		section("Executor and connection")
		local caps, relay = bundle.capabilities or {}, bundle.relay
		add(tostring(caps.summary or "unknown"))
		add("Has: " .. (#(runtime.functions or {}) > 0 and table.concat(runtime.functions, ", ") or "nothing detected"))
		add("Missing: " .. (#(runtime.missing or {}) > 0 and table.concat(runtime.missing, ", ") or "nothing"))
		if relay then
			add("Relay: " .. joined(relay.mode, relay.state, relay.port and "port " .. relay.port, relay.transport, relay.error))
		end
		add("Studio: " .. yes(caps.studio) .. ", thread identity: " .. tostring(runtime.identity or "unknown") .. ", ping: " .. tostring(runtime.pingMs or "unknown")
			.. " ms, time in server: " .. util.formatDuration((runtime.serverSeconds or 0) * 1000))

		section("Client state")
		local usage, sessions, tools = bundle.usage or {}, bundle.sessions or {}, bundle.tools or {}
		add(string.format("%s requests, %s tokens in, %s tokens out", tostring(usage.requests or 0), util.formatNumber(usage.prompt or 0), util.formatNumber(usage.completion or 0)))
		local on, total = 0, 0
		for _, group in ipairs(tools.groups or {}) do
			total = total + (tonumber(group.total) or 0)
			if group.enabled then on = on + (tonumber(group.total) or 0) end
		end
		add(string.format("%s conversations, tool profile %s, %d of %d tools on", tostring(sessions.count or 0), tostring(tools.profile), on, total))
		add("Lua memory " .. tostring(runtime.luaMemoryKb or "unknown") .. " KB, " .. tostring(runtime.handles or "unknown") .. " cleanup handles")

		section("Log, newest first")
		local logs = bundle.logs or {}
		for index = #logs, 1, -1 do
			local entry = logs[index]
			add(string.format("%s %s %s: %s", tostring(entry.stamp), tostring(entry.level):upper(), tostring(entry.source),
				indent(util.truncate(support.plain(entry.message), 1200))))
			if entry.detail then add("    " .. indent(util.truncate(entry.detail, 1200))) end
		end
		if #logs == 0 then add("Empty.") end
		return util.truncate(table.concat(lines, "\n"), FULL_LIMIT)
	end

	-- A text file to attach, for hosts without a clipboard or a phone that cannot
	-- paste this much. The JSON beside it carries the settings in full.
	function M.save(opts, bundle)
		bundle = bundle or bundles.build(opts)
		local base = "exports/uai-report-" .. tostring(clock.ms())
		local result, why = env.require("runtime/native_exports").write(M.text(opts, bundle), base .. ".txt")
		if not result then return nil, why end
		local data = bundles.write(base .. ".json", { bundle = bundle })
		return { path = result.path, bytes = result.bytes, data = data and data.path or nil }
	end

	return M
end
