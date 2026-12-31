-- Redacted, local-only diagnostics for a support report.
--
-- This is deliberately not a full configuration export: API keys, authorization
-- values, conversation text, file contents and captured payloads are excluded.
-- What a provider or tool said when it failed is kept, because that is what
-- identifies a bug. `scrubber` then removes this user's own secrets and name.
return function(env)
	local util = env.require("runtime/util")
	local log = env.require("runtime/log")
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")
	local credentials = env.require("runtime/credentials")

	local M = { format = "uai-support", version = 1 }
	local caps

	local SECRET_KEYS = {
		apikey = true, key = true, token = true, accesstoken = true, refreshtoken = true,
		password = true, secret = true, clientsecret = true, authorization = true,
		cookie = true, setcookie = true, xapikey = true, proxyauthorization = true,
		subscribe = true, webhook = true,
	}

	local function secretKey(key)
		local clean = tostring(key):lower():gsub("[_%-%s]", "")
		return SECRET_KEYS[clean] == true
	end

	local function redactHeaderTable(headers)
		local out = {}
		if type(headers) ~= "table" then return out end
		for key in pairs(headers) do out[key] = "<redacted>" end
		return out
	end

	local function redactTree(value, depth)
		if depth > 12 then return "<depth limit>" end
		local kind = type(value)
		if kind == "string" then return log.redact(value)
		elseif kind == "number" or kind == "boolean" or kind == "nil" then return value
		elseif kind ~= "table" then return "<" .. kind .. ">" end
		local out = {}
		for key, item in pairs(value) do
			if type(key) == "string" and secretKey(key) then out[key] = "<redacted>"
			else out[redactTree(key, depth + 1)] = redactTree(item, depth + 1) end
		end
		return out
	end

	local function safely(fn, fallback)
		local ok, value = pcall(fn)
		return ok and value or fallback
	end

	-- Pattern redaction only knows common key shapes. This removes the exact values
	-- saved on this device, wherever an error or a log line happened to echo them.
	local function secretValues()
		local found, seen = {}, {}
		local function add(value, least)
			if type(value) ~= "string" then return end
			value = util.trim(value)
			if #value >= (least or 8) and not seen[value] then seen[value] = true; found[#found + 1] = value end
		end
		local function addAll(value, depth, least)
			if type(value) == "table" and depth < 8 then for _, item in pairs(value) do addAll(item, depth + 1, least) end
			else add(value, least) end
		end
		local function walk(value, depth)
			if type(value) ~= "table" or depth > 8 then return end
			for key, item in pairs(value) do
				-- Extra body fields are mostly ordinary words such as "medium".
				if key == "params" then addAll(item, depth, 10)
				elseif type(key) == "string" and (secretKey(key) or key == "headers" or key == "extraHeaders" or key == "query") then addAll(item, depth)
				elseif key ~= "memory" then walk(item, depth + 1) end
			end
		end
		walk(config.data, 0)
		local registry = safely(function() return env.require("provider/registry") end, nil)
		for _, record in ipairs(util.get(config.data, "providers.list", {})) do
			for _, key in ipairs(registry and type(record) == "table" and safely(function() return registry.keysOf(record) end, {}) or {}) do add(key) end
		end
		-- A long secret can contain a shorter one, so the longest goes first.
		table.sort(found, function(a, b) return #a > #b end)
		return found
	end

	-- Returns a function that cleans one string for sharing in public.
	function M.scrubber()
		local secrets, names = secretValues(), {}
		local function word(value, least)
			value = value ~= nil and tostring(value) or ""
			if #value < least then return end
			-- A boundary only exists next to a Latin letter, a digit or an underscore. A
			-- name in another script, or one that starts with a symbol, has none there.
			local before = value:find("^[%w_]") and "%f[%w_]" or ""
			local after = value:find("[%w_]$") and "%f[^%w_]" or ""
			names[#names + 1] = before .. value:gsub("%p", "%%%0") .. after
		end
		safely(function() word(env.plr.Name, 3) end)
		safely(function() word(env.plr.DisplayName, 3) end)
		safely(function() word(env.plr.UserId, 5) end)
		return function(text)
			text = log.redact(text)
			for _, secret in ipairs(secrets) do
				local from, to = text:find(secret, 1, true)
				while from do
					text = text:sub(1, from - 1) .. "<secret>" .. text:sub(to + 1)
					from, to = text:find(secret, from + 8, true)
				end
			end
			for _, name in ipairs(names) do text = text:gsub(name, "<player>") end
			-- A desktop path names the person who owns the computer. A Windows account can
			-- have spaces in it, and then the whole folder name goes.
			text = text:gsub("(\\[Uu]sers\\+)[^\\/:%c\"'<>|]+(\\)", "%1<user>%2")
			text = text:gsub("([\\/][Uu]sers[\\/]+)[^\\/%s\"']+", "%1<user>"):gsub("(/home/)[^/%s\"']+", "%1<user>")
			return text
		end
	end

	local function scrubTree(value, clean, depth)
		if type(value) == "string" then return clean(value) end
		if type(value) ~= "table" or depth > 16 then return value end
		local out = {}
		for key, item in pairs(value) do out[type(key) == "string" and clean(key) or key] = scrubTree(item, clean, depth + 1) end
		return out
	end

	local function providerSummary(record)
		local health = record.health or {}
		return {
			id = record.id, label = record.label, baseUrl = log.redact(credentials.cleanUrl(record.baseUrl)),
			model = record.model, api = record.api, enabled = record.enabled ~= false, order = record.order,
			health = { ok = health.ok or 0, fail = health.fail or 0, streak = health.streak or 0,
				lastMs = health.lastMs or 0, cooldownUntil = health.cooldownUntil or 0,
				lastError = health.lastError and log.redact(health.lastError) or nil },
			toolsCap = record.toolsCap,
		}
	end

	local function sessionsSummary()
		local sessions = safely(function() return env.require("agent/session") end, nil)
		if not sessions then return { available = false } end
		local out = {}
		local current = sessions.activeId and sessions.threads and sessions.threads[sessions.activeId] or nil
		for _, session in ipairs(safely(function() return sessions.list() end, {})) do
			-- No title: until it is renamed, that is the start of the first message.
			local messages = type(session.ctx) == "table" and session.ctx.messages
			out[#out + 1] = { id = session.id, busy = session.busy == true,
				removed = session.removed == true, turns = session.turns,
				messages = type(messages) == "table" and #messages or 0,
				updatedAt = session.updatedAt }
		end
		return { available = true, currentId = current and current.id or nil, count = #out, items = out }
	end

	local function toolsSummary()
		local registry = safely(function() return env.require("agent/registry") end, nil)
		if not registry then return { available = false } end
		local stats = safely(function() return registry.stats() end, {})
		local groups = {}
		for _, group in ipairs(safely(function() return registry.groups() end, {})) do
			groups[#groups + 1] = { id = group.id, label = group.label, enabled = group.enabled, total = group.total }
		end
		return { available = true, stats = stats, groups = groups, profile = config.get("agent.toolProfile", "all") }
	end

	-- What the open conversation did, in order. Kinds, tool names and timings only:
	-- never a message, a reply or a tool's arguments.
	local function activitySummary()
		local sessions = safely(function() return env.require("agent/session") end, nil)
		local session = sessions and sessions.activeId and sessions.threads and sessions.threads[sessions.activeId]
		local entries = session and type(session.log) == "table" and session.log or {}
		local timeline, failures, names = {}, {}, {}
		for _, event in ipairs(entries) do
			if event.kind == "tool:call" and event.id then names[event.id] = event.name end
			local failed = event.kind == "error" or event.kind == "tool:error" or event.kind == "tool:result" and event.ok == false
			local name = event.name or names[event.id or ""]
			timeline[#timeline + 1] = { at = event.at, kind = event.kind, name = event.kind:find("tool", 1, true) and name or nil,
				ms = event.ms, model = event.model, failed = failed or nil }
			if failed then
				failures[#failures + 1] = { at = event.at, kind = event.kind, name = name, code = event.code,
					text = util.truncate(env.require("runtime/support").plain(event.message or event.text or event.error or "No message recorded"), 1200) }
			end
		end
		return util.slice(timeline, math.max(1, #timeline - 79), #timeline), util.slice(failures, math.max(1, #failures - 19), #failures)
	end

	local function runtimeSummary()
		local out = { clock = clock.stamp(), utcOffsetMinutes = safely(clock.offsetMinutes, nil) }
		if caps then
			-- identifyexecutor returns a version second on most hosts.
			local ok, _, version = pcall(caps.fn.identify or function() end)
			out.executorVersion = ok and version ~= nil and tostring(version) or nil
			out.functions, out.missing = {}, {}
			for _, name in ipairs({ "request", "readfile", "writefile", "appendfile", "isfile", "isfolder", "makefolder", "listfiles", "delfile",
				"delfolder", "loadstring", "getgenv", "gethui", "clipboard", "identify", "websocket", "getconnections", "hookmetamethod",
				"getnamecallmethod", "setnamecallmethod", "hookfunction", "newcclosure", "checkcaller", "getidentity", "setidentity",
				"getcallingscript", "firesignal", "fireclickdetector", "firetouchinterest", "getnilinstances", "getinstances", "getscripts",
				"decompile", "getscriptbytecode", "cloneref", "queueTeleport", "setfflag", "customasset" }) do
				local list = caps.fn[name] and out.functions or out.missing
				list[#list + 1] = name
			end
			out.identity = caps.identity
		end
		out.roblox = safely(function() return version() end, nil)
		out.platform = safely(function() return env.uis:GetPlatform().Name end, nil)
		out.locale = safely(function() return env.services.LocalizationService.RobloxLocaleId end, nil)
		out.pingMs = safely(function() return math.floor(env.plr:GetNetworkPing() * 1000 + 0.5) end, nil)
		out.serverSeconds = safely(function() return math.floor(env.services.Workspace.DistributedGameTime) end, nil)
		out.luaMemoryKb = safely(function() return math.floor(collectgarbage("count")) end, nil)
		out.handles = safely(function() return env.require("runtime/dispose").count() end, nil)
		return out
	end

	-- The model in use and how it is asked, without its key or address parameters.
	local function activeSummary()
		local registry = safely(function() return env.require("provider/registry") end, nil)
		local record = registry and safely(registry.active, nil)
		if not record then return nil end
		local traits, paused = env.require("provider/traits"), 0
		for _, value in pairs(type(record.keyPaused) == "table" and record.keyPaused or {}) do if value == true then paused = paused + 1 end end
		return { label = record.label, preset = record.preset, model = record.model, api = record.api or "openai",
			protocol = safely(function() return env.require("provider/chat").protocolOf(record) end, nil),
			host = safely(function() return env.require("net/url").host(record.baseUrl) end, nil),
			keys = safely(function() return registry.keyPoolSize(record) end, nil), pausedKeys = paused,
			stream = record.stream ~= false, cooling = safely(function() return registry.cooling(record) end, false) and true or false,
			problem = safely(function() return registry.protocolProblem(record) end, nil),
			context = safely(function() return traits.contextWindow(record.model, record) end, nil),
			maxOutput = safely(function() return traits.maxOutput(record.model, record) end, nil),
			repairs = safely(function() return table.concat(record.repairs, ", ") end, nil) }
	end

	local function relaySummary()
		local status = safely(function() return env.require("net/relay_link").status() end, nil)
		return status and { mode = status.mode, state = status.state, port = status.port, transport = status.transport,
			error = status.error, unlimited = status.unlimited } or nil
	end

	-- Likely causes in plain words. They help a reader start; they are not a verdict.
	local function findings(bundle)
		local out = {}
		local function add(text) out[#out + 1] = text end
		local active = bundle.active
		if not active then add("No provider is set up or enabled.")
		elseif active.problem then add("The provider cannot be used yet: " .. active.problem) end
		local last
		for index = #(bundle.http.items or {}), 1, -1 do
			local entry = bundle.http.items[index]
			if entry.error or (entry.status or 0) >= 400 then last = entry; break end
		end
		if last then
			local status = last.status or 0
			local reason = ({ [400] = "the provider rejected something in the request", [401] = "the API key was rejected",
				[402] = "the account is out of credit", [403] = "access was refused by the provider or a filter in front of it",
				[404] = "the address or model name was not found", [413] = "the request was too large",
				[429] = "a rate limit or quota was reached", [599] = "the relay lost the connection" })[status]
				or status >= 500 and "the provider had a problem of its own" or status == 0 and "no answer arrived, so this is a connection or executor limit"
				or "the request failed"
			add(string.format("Last failed request: %s, %s.", status > 0 and "HTTP " .. status or "no HTTP status", reason))
			if last.mitigated then add("A firewall in front of the provider blocked a request.") end
			if status == 0 and (last.ms or 0) >= 25000 then
				add(string.format("It stopped after %d seconds, which often means the executor limits how long a request may take.", math.floor(last.ms / 1000)))
			end
		end
		for _, item in ipairs(bundle.hostGaps or {}) do
			if item.tier ~= "minor" then add("Executor lacks " .. item.name .. ": " .. item.effect) end
		end
		if active and (active.pausedKeys or 0) > 0 then add(active.pausedKeys .. " API key(s) are paused.") end
		if active and active.cooling then add("The provider is cooling down after repeated failures.") end
		return out
	end

	local function httpSummary()
		local ok, http = pcall(env.require, "net/http")
		if not ok or not http or type(http.history) ~= "table" then return { available = false } end
		local out = {}
		local first = math.max(1, #http.history - 29)
		for index = first, #http.history do
			local entry = http.history[index]
			-- A successful body is the model's reply, so only a refusal's text is kept.
			local refused = entry.error ~= nil or (tonumber(entry.status) or 0) >= 400
			out[#out + 1] = { at = entry.at, stamp = entry.stamp, attempt = entry.attempt,
				response = refused and entry.response or nil, method = entry.method, url = credentials.cleanUrl(entry.url), status = entry.status,
				ms = entry.ms, bytes = entry.bytes, via = entry.via, identity = entry.identity,
				uaSent = entry.uaSent, error = entry.error, server = entry.server, trace = entry.trace,
				mitigated = entry.mitigated, tag = entry.tag }
		end
		return { available = true, count = http.count or #http.history, items = out }
	end

	local function placeSummary()
		local workspace = safely(function() return env.require("runtime/workspace").describe() end, {})
		return { placeId = game and game.PlaceId, gameId = game and game.GameId, placeVersion = game and game.PlaceVersion,
			name = workspace.displayName, root = workspace.root, files = workspace.path }
	end

	local function uiSummary()
		local viewport = safely(function() return env.services.Workspace.CurrentCamera.ViewportSize end, nil)
		local gui = safely(function() return env.guisvc:IsTenFootInterface() end, false)
		return { viewport = viewport and { x = viewport.X, y = viewport.Y } or nil,
			touch = safely(function() return env.uis.TouchEnabled end, nil),
			mouse = safely(function() return env.uis.MouseEnabled end, nil),
			keyboard = safely(function() return env.uis.KeyboardEnabled end, nil),
			console = caps and caps.console or gui, studio = caps and caps.studio or nil,
			layout = config.get("ui.layout"), theme = config.get("ui.theme"), textScale = config.get("ui.fontScale") }
	end

	-- opts.problem is the failure the user is looking at; opts.details their own words.
	function M.build(opts)
		opts = opts or {}
		caps = safely(function() return env.require("runtime/caps") end, nil)
		-- Use the same credential projection as ordinary exports. Header names and
		-- key shapes cannot identify every custom secret; entire authentication
		-- maps and key-indexed cooldown state must be excluded before redaction.
		local safeConfig = redactTree(credentials.sanitise(config.data or {}), 0)
		local providerList = {}
		for _, record in ipairs(util.get(safeConfig, "providers.list", {})) do
			if type(record) == "table" then providerList[#providerList + 1] = providerSummary(record) end
		end
		local permissions = safely(function() return env.require("agent/permissions") end, nil)
		local httpSection = httpSummary()
		local logs = safely(function() return log.tail(120) end, {})
		if type(safeConfig.agent) == "table" then safeConfig.agent.customInstructions = "<omitted>" end
		if type(safeConfig.memory) == "table" then safeConfig.memory.entries = "<omitted>" end
		if type(safeConfig.identity) == "table" and type(safeConfig.identity.extraHeaders) == "table" then
			safeConfig.identity.extraHeaders = redactHeaderTable(safeConfig.identity.extraHeaders)
		end
		if type(safeConfig.providers) == "table" and type(safeConfig.providers.list) == "table" then
			for _, record in ipairs(safeConfig.providers.list) do
				if type(record) == "table" then
					-- Private labels and usage identities belong in explicit configuration transfers.
					record.keyNames, record.keyIds = nil, nil
					if type(record.params) == "table" and type(record.params.headers) == "table" then
						record.params.headers = redactHeaderTable(record.params.headers)
					end
				end
			end
		end
		local timeline, failures = activitySummary()
		local bundle = {
			format = M.format, version = M.version, createdAt = clock.ms(),
			problem = opts.problem and tostring(opts.problem) or nil, details = opts.details and tostring(opts.details) or nil,
			runtime = runtimeSummary(), active = activeSummary(), relay = relaySummary(),
			hostGaps = safely(function() return env.require("runtime/host_check").assess().missing end, {}),
			usage = safely(function() return util.copy(env.require("agent/usage").session) end, nil),
			failures = failures, timeline = timeline,
			info = env.info,
			place = placeSummary(),
			capabilities = caps and { summary = caps.summary(), executor = caps.executor, http = caps.http,
				requestName = caps.requestName, uaSupported = caps.uaSupported, studio = caps.studio,
				console = caps.console, available = caps.available } or { available = false },
			config = safeConfig,
			providers = providerList,
			permissions = permissions and { mode = permissions.mode(), rules = permissions.listRules() } or nil,
			tools = toolsSummary(),
			sessions = sessionsSummary(),
			http = httpSection,
			logs = logs,
			ui = uiSummary(),
			counts = { logs = #logs, http = httpSection and #(httpSection.items or {}) or 0 },
		}
		bundle.findings = findings(bundle)
		return scrubTree(bundle, M.scrubber(), 0)
	end

	function M.write(destination, opts)
		local bundle = opts and opts.bundle or M.build(opts)
		local encoded = util.encode(bundle)
		if #encoded > 2 * 1024 * 1024 then
			bundle = util.copy(bundle)
			bundle.logs, bundle.http = {}, { available = false, truncated = true }
			encoded = util.encode(bundle)
		end
		if #encoded > 2 * 1024 * 1024 then return nil, "Support bundle exceeds the 2 MiB single-file limit even without logs." end
		local exports = env.require("runtime/native_exports")
		local path = destination or ("exports/uai-support-" .. tostring(clock.ms()) .. ".json")
		local result, why = exports.write(encoded, path)
		if not result then return nil, why end
		result.sections = { "place", "capabilities", "config", "providers", "permissions", "tools", "sessions", "http", "logs", "ui",
			"runtime", "active", "relay", "usage", "failures", "timeline", "findings" }
		result.bytes = #encoded
		return result
	end

	return M
end
