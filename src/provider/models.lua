-- Model discovery and the record's own model list.
--
-- The endpoint is the only authority on what it serves, so nothing here invents a
-- model id. Two sources, in this order:
--
--   1. what the user added by hand, which always wins because they typed it
--   2. what GET /v1/models reported, cached for the session
--
-- Generic lists retain all IDs. Documented catalog schemas can explicitly
-- exclude non-chat APIs without guessing capabilities from a model's name.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local http = env.require("net/http")
	local registry = env.require("provider/registry")
	local proxy = env.require("provider/proxy")
	local signal = env.require("runtime/signal")
	local urls = env.require("net/url")
	local modelCatalog = env.require("provider/model_catalog")
	local cloudflareCatalog = env.require("provider/cloudflare_catalog")
	local modelId = env.require("provider/model_id")
	local support = env.require("runtime/support")
	local providerKeys = env.require("runtime/provider_keys")
	local config = env.require("runtime/config")

	local CACHE_MS = 10 * 60 * 1000
	local KILO_CATALOG_PATHS = {
		["/api/gateway/models"] = true,
		["/api/gateway/v1/models"] = true,
		["/api/v1/models"] = true,
	}
	local function kiloCatalog(url)
		local parsed = urls.parse(url)
		return parsed and parsed.scheme == "https" and (parsed.host == "api.kilo.ai" or parsed.host == "ai-gateway.kilo.ai")
			and (parsed.authority:lower() == parsed.host or parsed.authority:lower() == parsed.host .. ":443")
			and KILO_CATALOG_PATHS[parsed.path] == true
	end
	local function kiloDecodeProblem(res)
		local encoding = tostring(http.header(res, "Content-Encoding") or ""):lower()
		local body = tostring(res.body or "")
		if encoding == "br" or encoding == "gzip" or encoding == "deflate" or body:sub(1, 2) == "\31\139" then
			return "Kilo returned compressed model data this host did not decode. Remove any custom Accept-Encoding header and fetch again."
		end
		local contentType = tostring(http.header(res, "Content-Type") or ""):lower()
		if contentType:find("text/html", 1, true) or body:sub(1, 200):find("^%s*<") then
			return "Kilo returned a web page instead of its JSON model list. Check Requests for the response status, or enter an exact model ID."
		end
		return "Kilo returned a model list this host could not parse as JSON. Fetch again or enter an exact model ID."
	end
	local function kiloTransportProblem(err)
		local text = tostring(err or ""):lower()
		if text:find("json", 1, true) then
			return "The host could not parse Kilo's response as JSON. Remove any custom Accept-Encoding header and fetch again."
		end
		if text:find("capacity:", 1, true) then
			return "Kilo model discovery could not start while earlier native HTTP calls were still running. Fetch again after they finish."
		end
		if text:find("deadline", 1, true) or text:find("timeout", 1, true) or text:find("timed out", 1, true) then
			return "Kilo model discovery timed out. Let the native HTTP call finish before fetching again, or enter an exact model ID."
		end
		return "Kilo model discovery could not complete the host's HTTP request. Check Requests for the transport diagnostic, or enter an exact model ID."
	end

	-- Kilo's public catalog states which models are free. The latest reading wins over
	-- the bundled prices, so a new free model needs no client update to be recognised.
	local kiloFree = {}
	local function zeroPrice(value) return tonumber(value) == 0 end
	local function observeKilo(rows)
		local facts, seen = {}, 0
		for index, row in ipairs(rows) do
			if index > 10000 then break end
			local id = type(row) == "table" and modelId.parse(row.id) or nil
			if id then
				local pricing = type(row.pricing) == "table" and row.pricing or nil
				if type(row.isFree) == "boolean" then facts[id:lower()] = row.isFree; seen = seen + 1
				elseif pricing and pricing.prompt ~= nil and pricing.completion ~= nil then
					facts[id:lower()] = zeroPrice(pricing.prompt) and zeroPrice(pricing.completion); seen = seen + 1
				end
			end
		end
		if seen > 0 then kiloFree = facts end
	end

	local M = {
		cache = setmetatable({}, { __mode = "k" }),
		changed = signal.new("models"),
	}

	local pending = setmetatable({}, { __mode = "k" })
	local function keyFor(record)
		return util.trim(record.id) ~= "" and record.id or record
	end
	local function scopeFor(record)
		local scope = { baseUrl = registry.normaliseBaseUrl(record.baseUrl), api = record.api or "openai",
			apiKey = record.apiKey, authStyle = record.authStyle, headers = record.headers or {}, query = record.query or {},
			wsUrl = record.wsUrl, params = record.params, credentialsOmitted = record.credentialsOmitted,
			credentialStorageError = record.credentialStorageError, storedCredentials = record.storedCredentials ~= nil,
			keyMode = providerKeys.mode(record), selectedKey = providerKeys.mode(record) == "single" and providerKeys.selected(record) or nil,
			keyPaused = providerKeys.pauseFlags(record),
			claudeUa = record.claudeUa }
		if registry.isCline(record) then
			local status = env.require("net/bridge").clineStatus()
			-- Signing in can finish during an explicit refresh. Transient status
			-- text does not change the authenticated owner of its catalog.
			scope.cline = { enabled = status.enabled, version = status.version }
			scope.bridge = env.require("net/bridge_connection").get()
			scope.bridge.instance = env.require("net/bridge").status().instance or scope.bridge.instance
		end
		return util.deepCopy(scope)
	end
	local function same(a, b, depth)
		depth = (depth or 0) + 1
		if depth > 32 then return false end
		if type(a) ~= type(b) then return false end
		if type(a) ~= "table" then return a == b end
		for key, value in pairs(a) do if not same(value, b[key], depth) then return false end end
		for key in pairs(b) do if a[key] == nil then return false end end
		return true
	end

	function M.cached(recordOrId)
		local record = type(recordOrId) == "table" and recordOrId or registry.get(recordOrId)
		local entry = M.cache[record and keyFor(record) or recordOrId]
		if not entry then return nil end
		if clock.since(entry.at) > CACHE_MS then return nil end
		if record and not same(entry.scope, scopeFor(record)) then return nil end
		return entry.models
	end

	function M.discovered(record)
		return M.cached(record) or {}
	end

	-- Whether Kilo's own catalog prices an exact model at zero, whatever its name.
	function M.kiloFree(record, id)
		local info = env.require("provider/model_info")
		if info.provider(record) ~= "kilo" then return false end
		local listed = kiloFree[util.trim(id):lower()]
		if listed ~= nil then return listed end
		local row = info.lookup(id, record)
		local price = row and row.price
		return price ~= nil and price.input == 0 and price.output == 0
	end

	-- Zen prices come from its official catalog, independently of public auth.
	-- Other providers retain their existing name labels, without auth implications.
	function M.isFree(record, id)
		if registry.isCline(record) then return env.require("net/bridge").clineHasModel(id) == true end
		if registry.isOpencodeGo(record) then return false end
		if registry.isOpencodeZen(record) then
			local info = env.require("provider/opencode_public").info(record, id)
			return info ~= nil and info.free == true
		end
		local name = tostring(id or ""):lower()
		return name:find("%f[%a]free%f[%A]") ~= nil or M.kiloFree(record, id)
	end

	-- Manual entry. The id is stored on the record, so it survives a restart and is
	-- offered first from then on.
	local function mutationProblem(opts)
		if opts.persist == false then return nil end
		local access = config.accessProblem()
		if access then return access end
		local vault = config.vaultStatus()
		if vault.locked or vault.busy then return "Unlock the credential vault and finish any vault operation before editing models." end
	end
	local function commitModels(record, known, selected, opts)
		local previous, previousModel = record.models, record.model
		record.models, record.model = known, selected
		if opts.persist ~= false then
			local ok, why = registry.save(record, { force = true })
			if not ok then
				record.models, record.model = previous, previousModel
				return false, type(why) == "table" and table.concat(why, "; ") or why
			end
			if selected ~= previousModel and util.trim(selected) ~= "" then env.require("provider/model_preferences").remember(record, selected) end
		end
		M.changed:fire(record.id, known)
		return true
	end
	function M.add(record, id, opts)
		opts = opts or {}
		local problem = mutationProblem(opts)
		if problem then return false, problem end
		local clean, why = modelId.parse(id)
		if not clean then return false, why end
		local known = util.deepCopy(record.models or {})
		for _, existing in ipairs(known) do
			if existing == clean then
				if opts.select and record.model ~= clean then
					local ok, problem = commitModels(record, known, clean, opts)
					return ok, ok and clean or problem
				end
				return false, "already in the list"
			end
		end
		table.insert(known, 1, clean)
		local ok, problem = commitModels(record, known, opts.select ~= false and clean or record.model, opts)
		return ok, ok and clean or problem
	end

	function M.remove(record, id, opts)
		opts = opts or {}
		local problem = mutationProblem(opts)
		if problem then return false, problem end
		local kept = {}
		local removed = false
		for _, existing in ipairs(record.models or {}) do
			if existing == id then
				removed = true
			else
				kept[#kept + 1] = existing
			end
		end
		if removed then
			return commitModels(record, kept, record.model == id and (kept[1] or "") or record.model, opts)
		end
		return removed
	end

	-- The merged list, without touching the network.
	function M.list(record)
		local out, seen = {}, {}
		for _, id in ipairs(record.models or {}) do
			if util.trim(id) ~= "" and not seen[id] then
				seen[id] = true
				out[#out + 1] = id
			end
		end
		for _, id in ipairs(M.cached(record) or {}) do
			if not seen[id] then
				seen[id] = true
				out[#out + 1] = id
			end
		end
		return out
	end

	-- Yields. Returns the discovered ids and a note describing what happened, which
	-- the panel shows next to the fetch control. A provider with no /models route is
	-- a normal outcome, not an error: the user types the id instead.
	function M.discover(record, opts)
		opts = opts or {}
		local problem = registry.protocolProblem(record, { discovery = true })
		if problem then return {}, support.error(problem) end
		if not opts.force then
			local hit = M.cached(record)
			if hit then return hit, "cached" end
		end

		local key, token, scope = keyFor(record), {}, scopeFor(record)
		pending[key] = token
		local snapshot, nativeGemini, url, cloudflare, headers, kilo, credential
		-- Everything below follows the connection, so a recovery that moves it to
		-- another address has to build all of it again, headers included.
		local function target()
			snapshot = registry.shareKeyRotation(record, util.deepCopy(record))
			nativeGemini = env.require("provider/chat").styleOf(snapshot) == "gemini"
			if nativeGemini and (snapshot.query and snapshot.query.alt ~= nil or tostring(snapshot.baseUrl):find("[?&]alt=")) then
				snapshot.query = util.copy(snapshot.query or {}); snapshot.query.alt = "json"
			end
			url, cloudflare = cloudflareCatalog.endpoint(registry.endpoint(snapshot, "/models"))
			-- One discovery uses one key of the pool, also when it is asked twice.
			credential = credential or registry.nextKey(snapshot) or ""
			local signed = util.copy(snapshot)
			signed.apiKey, signed.keyIds, signed.keyPaused, signed.keyMode, signed.selectedKey = credential, nil, nil, nil, nil
			headers = env.require("provider/chat").headers(signed)
			kilo = kiloCatalog(url)
			if kilo then
				-- Some executor wrappers advertise Brotli without decoding the reply.
				-- This public catalog supports plain JSON; explicit host headers still win.
				headers = env.require("net/headers").merge({ Accept = "application/json", ["Accept-Encoding"] = "identity" }, headers)
			end
		end
		target()
		local deadline = env.require("net/deadline").at(opts.timeout, opts.deadlineMs)
		local recovery = proxy.new(record, { aborted = opts.aborted, onRetry = opts.onRetry, deadlineMs = deadline })
		local function fetch()
			return http.send({
				requiresAccess = true,
				relayUnlimited = false,
				url = url,
				method = "GET",
				headers = headers,
				identity = registry.identityFor(snapshot),
				identityRequired = registry.requiresClaude(snapshot),
				attempts = 2,
				timeout = opts.timeout,
				deadlineMs = deadline,
				aborted = opts.aborted,
				tag = "models:" .. tostring(record.id or "draft"),
			})
		end
		local res, err, decoded, decodeError
		-- Zen's API catalog carries protocol and price facts that the normalized
		-- CLI id list omits. Discover the API independently of optional CLI state.
		local cli = registry.isCline(snapshot) and "cline"
		if cli then
			decoded, err = env.require("net/bridge").clineModels(opts)
			if decoded then res = { ok = true, status = 200 } end
		else
			res, err = fetch()
		end
		if not cli and pending[key] == token and same(scope, scopeFor(record)) and recovery.recover(res, err) then
			scope = scopeFor(record)
			target()
			if pending[key] == token then res, err = fetch() end
		end
		if res and not cli then decoded, decodeError = util.decode(res.body) end
		err = err or decodeError
		local partial = false
		if cloudflare and res and res.ok then
			local pageRows = cloudflareCatalog.rows(decoded)
			local rows, pages = {}, 1
			if not pageRows then err = "could not read the Workers AI model catalog"; res = nil end
			while pageRows do
				for _, row in ipairs(pageRows) do if #rows >= 10000 then partial = true; break end; rows[#rows + 1] = row end
				local nextPage = cloudflareCatalog.nextPage(decoded, pages)
				if not nextPage then break end
				if pages >= 10 or #rows >= 10000 then partial = true; break end
				if pending[key] ~= token or not same(scope, scopeFor(record)) then break end
				pages = nextPage; url = cloudflareCatalog.page(url, pages)
				res, err = fetch()
				decoded = res and res.ok and util.decode(res.body)
				pageRows = cloudflareCatalog.rows(decoded)
				if not pageRows then err = err or "could not read the next Workers AI model page"; res = nil; break end
			end
			if res then decoded = { data = rows } end
		end
		if nativeGemini and res and res.ok and type(decoded) == "table" and type(decoded.models) == "table" then
			local rows, tokens, pages = {}, {}, 1
			for index, row in ipairs(decoded.models) do if index > 10000 then partial = true; break end; rows[#rows + 1] = row end
			local pageToken = decoded.nextPageToken
			while type(pageToken) == "string" and pageToken ~= "" and pages < 10 and #rows < 10000 do
				if #pageToken > 4096 or tokens[pageToken] then err = "invalid Gemini model pagination"; res = nil; break end
				if pending[key] ~= token or not same(scope, scopeFor(record)) then break end
				tokens[pageToken], pages = true, pages + 1
				local page = util.copy(snapshot); page.query = util.copy(snapshot.query or {}); page.query.pageToken = pageToken
				url = registry.endpoint(page, "/models")
				res, err = fetch()
				local nextPage = res and res.ok and util.decode(res.body)
				if type(nextPage) ~= "table" or type(nextPage.models) ~= "table" then err = err or "could not read the next Gemini model page"; res = nil; break end
				for _, row in ipairs(nextPage.models) do if #rows >= 10000 then partial = true; break end; rows[#rows + 1] = row end
				pageToken = nextPage.nextPageToken
			end
			partial = partial or type(pageToken) == "string" and pageToken ~= ""
			decoded.models = rows
		end

		if pending[key] ~= token or not same(scope, scopeFor(record)) then
			if pending[key] == token then pending[key] = nil end
			return {}, support.error("model discovery was superseded or the connection changed; fetch again")
		end
		pending[key] = nil
		if not res or not res.ok or type(decoded) ~= "table" or decoded.error ~= nil then
			if cli then return {}, support.error(err or "Could not read Cline's free model list.") end
			local note = "could not read the model list"
			if kilo and res and res.ok and decodeError then note = kiloDecodeProblem(res) end
			if res and res.status == 404 then note = "this endpoint has no /models route; add a model by hand" end
			if res and res.status == 401 then note = "the API key was rejected" end
			if res and res.status == 403 then note = "the key is not allowed to list models" end
			if cloudflare and not res and err then
				note = note .. ": " .. err
			elseif kilo and not res and err then
				note = kiloTransportProblem(err)
			elseif proxy.isClientRefusal(res) or registry.isOpencode(record) then
				note = "the endpoint rejected this client: " .. env.require("provider/chat").errorText(snapshot, res, err)
			elseif res and res.status ~= 401 and res.status ~= 403 and res.status ~= 404 and not (kilo and res.ok and decodeError) then
				note = note .. ": " .. env.require("provider/chat").errorText(snapshot, res, err)
			end
			local detail = err
			if kilo and (decodeError or not res) then detail = nil end
			log.info("models", tostring(record.label) .. ": " .. note, detail)
			return {}, support.error(note)
		end

		-- The documented shape is { data = { { id = ... } } }. Some servers answer
		-- with a bare array, and Ollama answers with { models = { { name = ... } } }.
		local rows = decoded.data or decoded.models or decoded
		if not cli then env.require("provider/opencode_public").observe(record, url, decoded) end
		if kilo and type(rows) == "table" then observeKilo(rows) end
		local found, seen, excluded, invalid = {}, {}, 0, 0
		local owner = env.require("provider/model_info").provider(record)
		local vendor = owner == "google" and env.require("provider/gemini_models")
			or owner == "openai" and env.require("provider/openai_models") or nil
		if type(rows) == "table" then
			for index, row in ipairs(rows) do
				if index > 10000 then partial = true; break end
				local id
				if cloudflare then
					id = cloudflareCatalog.id(row)
				elseif type(row) == "string" then
					id = row
				elseif type(row) == "table" then
					id = row.id or row.name or row.model
				end
				id = type(id) == "string" and util.trim(id) or ""
				if id ~= "" and (not modelCatalog.accepts(url, row) or cloudflare and not cloudflareCatalog.accepts(row)) then
					id, excluded = "", excluded + 1
				end
				if id ~= "" and vendor and not vendor.isChat(id) then id, excluded = "", excluded + 1 end
				if nativeGemini then
					id = id:gsub("^models/", "")
					if type(row) == "table" and type(row.supportedGenerationMethods) == "table" then
						local generates = false
						for _, method in ipairs(row.supportedGenerationMethods) do if method == "generateContent" or method == "streamGenerateContent" then generates = true end end
						if not generates then id = "" end
					end
				end
				if id ~= "" then
					local clean = modelId.parse(id)
					if not clean then invalid = invalid + 1 end
					id = clean or ""
				end
				if id ~= "" and not seen[id] then
					seen[id] = true
					found[#found + 1] = id
				end
			end
		end

		table.sort(found)
		if #found == 0 then
			M.cache[key] = nil
			if invalid > 0 then return {}, support.error("the catalog returned invalid model ids; enter an exact valid id manually") end
			if excluded > 0 then return {}, support.error("the catalog has no compatible chat models; check the provider's API documentation or add an id manually") end
			return {}, support.error("the endpoint returned an empty list; add a model by hand")
		end
		M.cache[key] = { at = clock.ms(), models = found, scope = scope }
		M.changed:fire(record.id, found)
		local note = string.format("%d model%s from %s", #found, #found == 1 and "" or "s",
			cli and "Cline through Project UAI Bridge" or urls.display(url))
		if partial then note = note .. "; catalog page limit reached, additional IDs may be entered manually" end
		if excluded > 0 then note = note .. string.format("; %d non-chat entries hidden", excluded) end
		if invalid > 0 then note = note .. string.format("; %d invalid model ids hidden", invalid) end
		if registry.isOpencodeGo(record) then note = note .. "; public list, subscription access is checked when you send" end
		return found, note
	end

	function M.invalidate(providerId)
		env.require("provider/opencode_public").invalidate(providerId)
		if providerId then
			local key = type(providerId) == "table" and keyFor(providerId) or providerId
			M.cache[key], pending[key] = nil, nil
		else
			M.cache = setmetatable({}, { __mode = "k" })
			pending = setmetatable({}, { __mode = "k" })
		end
	end

	return M
end
