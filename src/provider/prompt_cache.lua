-- Prompt caching, spelled the way each documented endpoint spells it.
--
-- Every provider caches by exact prefix. The conversation store keeps the prefix
-- unchanged; this module adds what an endpoint needs on top of that. Most need
-- nothing. Some route a conversation to a different server unless it names itself,
-- and Claude and a few Qwen routes cache nothing until the request asks.
--
-- Hints go only to hosts that document them. A refusal that names one removes all
-- of them for that connection, so an unexpected gateway costs one retry.
return function(env)
	local util = env.require("runtime/util")
	local urls = env.require("net/url")
	local registry = env.require("provider/registry")
	local M = { repair = "prompt_cache" }

	-- `key` hosts accept the OpenAI `prompt_cache_key` field.
	local HOSTS = {
		["api.openai.com"] = "key", ["api.x.ai"] = "key", ["api.grok.com"] = "key",
		["api.mistral.ai"] = "key", ["api.together.xyz"] = "key", ["api.together.ai"] = "key",
		["api.fireworks.ai"] = "key", ["api.moonshot.ai"] = "key", ["api.moonshot.cn"] = "key",
		["api.cerebras.ai"] = "cerebras", ["openrouter.ai"] = "openrouter",
		["ai-gateway.vercel.sh"] = "vercel", ["router.requesty.ai"] = "requesty",
		["router.eu.requesty.ai"] = "requesty", ["nano-gpt.com"] = "nanogpt",
	}
	-- OpenRouter's Alibaba routes that cache only behind explicit block markers.
	local MARKED = {
		["deepseek/deepseek-v3.2"] = true, ["qwen/qwen3-max"] = true, ["qwen/qwen-plus"] = true,
		["qwen/qwen3.6-plus"] = true, ["qwen/qwen3-coder-plus"] = true, ["qwen/qwen3-coder-flash"] = true,
	}
	M.fields = { "prompt_cache_key", "session_id", "cache_control", "auto_cache" }

	local function ephemeral() return { type = "ephemeral" } end
	local function modelOf(record) return tostring(record and record.model or ""):lower() end
	function M.isClaude(record) return modelOf(record):find("claude", 1, true) ~= nil end

	-- An opaque conversation ID: never a title, a name or a place.
	function M.key(request)
		local session = request and request.session
		local id = type(session) == "table" and session.id or request and request.sessionId
		if type(id) ~= "string" and type(id) ~= "number" then return nil end
		id = tostring(id):gsub("[^%w_%-]", "-")
		return id ~= "" and ("uai-" .. id):sub(1, 64) or nil
	end

	local function kindOf(record)
		local parsed = urls.parse(registry.normaliseBaseUrl(record and record.baseUrl or ""))
		if not parsed or parsed.scheme ~= "https" then return nil end
		if parsed.host:find("%.openai%.azure%.com$") then return "key" end
		return HOSTS[parsed.host]
	end

	function M.refused(record)
		if not record or record.repairScope ~= nil and record.repairScope ~= registry.compatibilityKey(record) then return false end
		for _, repair in ipairs(record.repairs or {}) do if repair == M.repair then return true end end
		return false
	end

	-- Marks the end of one message. Returns a copy; history is never edited.
	local function marked(message)
		local content = message.content
		if type(content) == "string" then
			if util.trim(content) == "" then return nil end
			content = { { type = "text", text = content } }
		elseif type(content) ~= "table" or #content == 0 then return nil
		else content = util.copy(content) end
		local last = content[#content]
		-- Reasoning blocks cannot carry a marker.
		if type(last) ~= "table" or last.type == "thinking" or last.type == "redacted_thinking" then return nil end
		last = util.copy(last); last.cache_control = ephemeral(); content[#content] = last
		local copy = util.copy(message); copy.content = content
		return copy
	end

	-- The newest user or tool message writes the entry the next request reads. The
	-- one before it still matches when a long batch pushes that entry out of reach.
	local function markConversation(messages)
		local out, left = util.copy(messages), 2
		for index = #out, 1, -1 do
			local role = out[index].role
			if left > 0 and (role == "user" or role == "tool") then
				local copy = marked(out[index])
				if copy then out[index], left = copy, left - 1 end
			end
		end
		return out
	end

	-- The Messages shape for gateways. Anthropic's own API takes one automatic
	-- marker instead, which its adapter adds.
	function M.messages(record, body)
		if body.cache_control ~= nil or not M.isClaude(record) or M.refused(record) then return end
		if type(body.tools) == "table" and #body.tools > 0 then
			body.tools = util.copy(body.tools)
			body.tools[#body.tools] = util.copy(body.tools[#body.tools])
			body.tools[#body.tools].cache_control = ephemeral()
		end
		if type(body.system) == "string" and body.system ~= "" then
			body.system = { { type = "text", text = body.system, cache_control = ephemeral() } }
		end
		if type(body.messages) == "table" then body.messages = markConversation(body.messages) end
	end

	-- Chat Completions and Responses. A field already set by the user's own raw
	-- parameters wins, and `false` there leaves it out.
	function M.apply(record, request, body)
		local function hint(name, value)
			if body[name] == nil then body[name] = value elseif body[name] == false then body[name] = nil end
		end
		local kind = kindOf(record)
		if not kind or M.refused(record) then return body end
		local key = M.key(request)
		if kind == "key" or kind == "cerebras" and modelOf(record):find("inkling", 1, true) then
			hint("prompt_cache_key", key)
		elseif kind == "openrouter" then
			hint("session_id", key)
			if M.isClaude(record) then hint("cache_control", ephemeral())
			elseif MARKED[modelOf(record)] and type(body.messages) == "table" then
				body.messages = markConversation(body.messages)
				local first = body.messages[1]
				if first and first.role == "system" then body.messages[1] = marked(first) or first end
			end
		elseif kind == "vercel" then
			hint("session_id", key)
			hint("caching", "auto")
		elseif kind == "requesty" then hint("requesty", { auto_cache = true })
		elseif kind == "nanogpt" and M.isClaude(record) then hint("cache_control", ephemeral()) end
		return body
	end

	-- Morph reads the conversation from a header instead of the body.
	function M.headers(record, request)
		local parsed = urls.parse(registry.normaliseBaseUrl(record and record.baseUrl or ""))
		if not parsed or parsed.scheme ~= "https" or parsed.host ~= "api.morphllm.com" then return nil end
		local key = M.key(request)
		return key and { ["x-session-id"] = key } or nil
	end

	-- Takes every hint out of a prepared body. Returns whether there were any.
	function M.strip(body)
		local found = false
		for _, name in ipairs({ "prompt_cache_key", "session_id", "cache_control", "caching", "requesty" }) do
			if body[name] ~= nil then body[name], found = nil, true end
		end
		local function clean(list)
			if type(list) ~= "table" then return list end
			local out = util.copy(list)
			for index, item in ipairs(out) do
				if type(item) == "table" then
					local copy = util.copy(item)
					if copy.cache_control ~= nil then copy.cache_control, found = nil, true end
					if type(copy.content) == "table" then copy.content = clean(copy.content) end
					out[index] = copy
				end
			end
			return out
		end
		body.messages, body.tools, body.system = clean(body.messages), clean(body.tools), clean(body.system)
		return found
	end

	function M.isRejection(message)
		local text = tostring(message or ""):lower()
		for _, name in ipairs(M.fields) do if text:find(name, 1, true) then return true end end
		return false
	end

	-- Tool schemas are the very start of the cached prefix, and a table's key order
	-- is not guaranteed to survive a client restart. They are written with sorted
	-- keys, so the same tools are always the same bytes.
	local strings, stringCount = {}, 0
	local function scalar(value)
		if type(value) ~= "string" then return util.encode({ value }):sub(2, -2) end
		local text = strings[value]
		if not text then
			if stringCount >= 8192 then strings, stringCount = {}, 0 end
			text = util.encode({ value }):sub(2, -2)
			strings[value], stringCount = text, stringCount + 1
		end
		return text
	end
	local function ordered(value, depth)
		if type(value) ~= "table" then return scalar(value) end
		if util.isEmptyObject(value) then return "{}" end
		-- Empty and marked tables keep the encoder's own object/array choice.
		if next(value) == nil or getmetatable(value) ~= nil or depth > 24 then return util.encode(value) end
		local parts = {}
		if util.isArray(value) then
			for index, item in ipairs(value) do parts[index] = ordered(item, depth + 1) end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for key in pairs(value) do
			if type(key) ~= "string" then return util.encode(value) end
			keys[#keys + 1] = key
		end
		table.sort(keys)
		for index, key in ipairs(keys) do parts[index] = scalar(key) .. ":" .. ordered(value[key], depth + 1) end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	M.ordered = function(value) return ordered(value, 0) end

	-- The request text for any protocol.
	function M.encode(body)
		if type(body.tools) ~= "table" or #body.tools == 0 then return util.encode(body) end
		local ok, tools = pcall(ordered, body.tools, 0)
		if not ok then return util.encode(body) end
		local copy = util.copy(body); copy.tools = util.rawJson(tools)
		return util.encode(copy)
	end

	return M
end
