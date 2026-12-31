-- The Anthropic Messages adapter.
--
-- Same contract as provider/openai: one request in, one normalised result out. The
-- wire format is a different API rather than a dialect of the same one -- the system
-- prompt is hoisted to a top-level field, a tool declares `input_schema` instead of
-- nesting under `function`, a tool call arrives as a `tool_use` content block, and
-- its result goes back as a `tool_result` block inside a USER turn. All of that
-- conversion lives here so the context store, the loop and the transcript keep
-- speaking one internal shape.
--
-- Sampling follows the same documented model traits as chat completions. Raw
-- provider and request parameters remain explicit overrides, spread in last.
-- Exact native models reject documented incompatible thinking/tool choices
-- before dispatch, rather than changing the requested tool behavior.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local http = env.require("net/http")
	local sse = env.require("net/sse")
	local registry = env.require("provider/registry")
	local proxy = env.require("provider/proxy")
	local openai = env.require("provider/openai")
	local traits = env.require("provider/traits")
	local headerMap = env.require("net/headers")

	local promptCache = env.require("provider/prompt_cache")
	local M = {}

	-- Requested budget; native HTTP caps its wait at 300 seconds and the executor
	-- or provider may impose a shorter deadline.
	local function requestTimeout(request)
		if request.timeout then return request.timeout end
		if config.get("agent.requestUnlimited", false) then return 86400 end
		return config.get("agent.requestTimeout", 86400)
	end

	-- The executor's transport wall, answered with a smaller ask. Same reasoning as
	-- the chat adapter: executors may hard-cap HTTP at thirty or sixty seconds
	-- and ignore the Timeout option entirely, so no config value lifts that wall. A
	-- model that thinks for ninety seconds finishes inside sixty when asked to think
	-- less. The effort lives in `output_config.effort` on this wire; the reply ceiling
	-- is `max_tokens`, which is mandatory here.
	local function smallerAsk(body)
		local changes = {}
		local lowered = util.copy(body)

		local order = { "low", "medium", "high", "xhigh", "max" }
		local current = 0
		for index, level in ipairs(order) do
			if level == tostring(body.output_config and body.output_config.effort or "") then current = index break end
		end
		if current > 1 then
			lowered.output_config = util.copy(body.output_config)
			lowered.output_config.effort = order[current - 1]
			changes[#changes + 1] = "effort " .. order[current - 1]
		end

		local ceiling = tonumber(body.max_tokens)
		if ceiling and ceiling > 4000 then
			lowered.max_tokens = math.floor(ceiling / 2)
			changes[#changes + 1] = "max_tokens " .. lowered.max_tokens
		end

		if #changes == 0 then return nil end
		return lowered, table.concat(changes, ", ")
	end


	local VERSION = "2023-06-01"

	-- These models tie a thinking block's signature to the system prompt, tools and
	-- messages before it. Compaction and a new turn's environment change that text on
	-- purpose, so the API is asked to drop a stale block rather than refuse the request.
	local BINDING_BETA = "thinking-binding-controls-2026-08-01"
	local BOUND_THINKING = {
		["claude-fable-5-1"] = true, ["claude-mythos-5-1"] = true, ["claude-fable-5-2"] = true,
		["claude-mythos-5-2"] = true, ["claude-opus-5-5"] = true, ["claude-sonnet-5-5"] = true,
		["claude-haiku-5-5"] = true, ["claude-opus-5-6"] = true, ["claude-sonnet-5-6"] = true,
	}
	local function isNative(record) return env.require("provider/model_info").provider(record) == "anthropic" end
	-- Anthropic decides per block which of its models can read it and quietly drops the
	-- rest, so a model switch there replays everything. Anywhere else the pair of
	-- endpoint and model is all that is known to understand a signature.
	local function replayScope(record)
		return isNative(record) and "anthropic" or registry.compatibilityKey(record)
	end
	local function isThinking(block)
		return type(block) == "table" and (block.type == "thinking" or block.type == "redacted_thinking")
	end

	-- The API can write a blank text block but refuses to take one back.
	local function isBlank(block)
		return type(block) == "table" and block.type == "text" and util.trim(tostring(block.text or "")) == ""
	end

	-- Anthropic stop reasons mapped onto the finish reasons the loop already reads,
	-- so nothing downstream has to learn a second vocabulary.
	local FINISH = {
		end_turn = "stop",
		stop_sequence = "stop",
		pause_turn = "stop",
		max_tokens = "length",
		tool_use = "tool_calls",
		refusal = "refusal",
	}

	function M.endpoint(record)
		return registry.endpoint(record, "/messages")
	end

	function M.headers(record, explicitKey)
		-- Native Anthropic presets select x-api-key. Explicit bearer auth is useful
		-- for compatible Messages gateways and must remain a real choice.
		local authRecord = record
		if record.authStyle == nil and not registry.isOpencodeGo(record) then
			explicitKey = explicitKey or registry.nextKey(record) or ""
			authRecord = util.copy(record); authRecord.authStyle = "x-api-key"
		end
		return headerMap.merge(registry.authHeaders(authRecord, explicitKey), { ["anthropic-version"] = VERSION }, record.headers)
	end

	-- Internal messages are OpenAI-shaped. Anthropic wants the system prompt lifted
	-- out, tool results carried inside user turns, and every result for one assistant
	-- turn merged into a SINGLE user message -- splitting them across several is
	-- documented to train the model out of calling tools in parallel.
	--
	-- `scope` names the route about to receive them. A signature only means something to
	-- the route that issued it, so another route gets the text and calls without it.
	function M.wireMessages(messages, scope)
		local system, out = {}, {}
		local wireCalls = env.require("provider/tool_calls")

		local function push(role, content)
			out[#out + 1] = { role = role, content = content }
		end

		for _, message in ipairs(messages or {}) do
			local role = message.role
			if role == "system" then
				local text = util.trim(tostring(message.content or ""))
				if text ~= "" then system[#system + 1] = text end
			elseif role == "tool" then
				local block = {
					type = "tool_result",
					tool_use_id = message.tool_call_id,
					content = tostring(message.content or ""),
				}
				local last = out[#out]
				if last and last.role == "user" and type(last.content) == "table"
					and last.content[1] and last.content[1].type == "tool_result" then
					last.content[#last.content + 1] = block
				else
					push("user", { block })
				end
			elseif role == "assistant" then
				if type(message.raw) == "table" and #message.raw > 0 then
					-- Replayed verbatim. Thinking blocks in particular have to come back
					-- unchanged on the same model -- they carry a signature that cannot
					-- be rebuilt -- and reassembling them from text would not be
					-- unchanged. Tool input is sent back as the text the model wrote:
					-- decoding and encoding it again can reorder keys and turns a nested
					-- {} into [].
					local signed = message.rawStale ~= true
						and (scope == nil or message.rawScope == nil or message.rawScope == scope)
					local written = {}
					for _, call in ipairs(message.toolCalls or {}) do
						if call.id then written[call.id] = wireCalls.arguments(call) end
					end
					local blocks = {}
					for _, block in ipairs(message.raw) do
						if type(block) == "table" and block.type == "tool_use" then
							local text = written[block.id]
							local decoded = type(text) == "string" and util.decode(text) or nil
							if type(decoded) == "table" and util.trim(text):sub(1, 1) == "{" then
								block = util.copy(block); block.input = util.rawJson((util.sanitise(text)))
							elseif type(block.input) ~= "table" or util.count(block.input) == 0 then
								block = util.copy(block); block.input = util.emptyObject()
							end
							local name = wireCalls.name(block.name)
							if name ~= block.name then block = util.copy(block); block.name = name end
							blocks[#blocks + 1] = block
						elseif (signed or not isThinking(block)) and not isBlank(block) then
							blocks[#blocks + 1] = block
						end
					end
					if #blocks > 0 then push("assistant", blocks) end
				else
					local blocks = {}
					local text = tostring(message.content or "")
					if util.trim(text) ~= "" then
						blocks[#blocks + 1] = { type = "text", text = text }
					end
					for _, call in ipairs(message.toolCalls or {}) do
						local fn = call["function"] or {}
						local input = util.decode(wireCalls.arguments(call))
						-- `input` is a schema-shaped object, so an empty one has to encode
						-- as {} rather than as [].
						if type(input) ~= "table" or util.count(input) == 0 then
							input = util.emptyObject()
						end
						blocks[#blocks + 1] = {
							type = "tool_use",
							id = call.id,
							name = wireCalls.name(fn.name or call.name),
							input = input,
						}
					end
					if #blocks > 0 then push("assistant", blocks) end
				end
			else
				push("user", env.require("runtime/images").anthropic(message.content, message.images))
			end
		end

		-- The API requires the first turn to be a user one.
		if out[1] and out[1].role ~= "user" then
			table.insert(out, 1, { role = "user", content = "Continue." })
		end
		return out, table.concat(system, "\n\n")
	end

	-- A tool definition loses its `function` wrapper and its schema is renamed.
	function M.wireTools(tools)
		local out = {}
		for _, definition in ipairs(tools or {}) do
			local fn = definition["function"] or definition
			if fn.name then
				out[#out + 1] = {
					name = fn.name,
					description = fn.description,
					input_schema = fn.parameters or fn.input_schema or util.emptyObject(),
				}
			end
		end
		return out
	end

	local function wireToolChoice(choice)
		if choice == "auto" or choice == "none" then return { type = choice } end
		if choice == "required" then return { type = "any" } end
		if type(choice) == "table" then
			local fn = choice["function"]
			if choice.type == "function" and type(fn) == "table" then
				return { type = "tool", name = fn.name }
			end
			return util.deepCopy(choice)
		end
		return choice
	end

	local function nativeThinkingContract(record, body)
		local model = tostring(record.model or ""):lower()
		if model ~= "claude-fable-5-2" and model ~= "claude-mythos-5-2"
			and model ~= "claude-opus-5-6" and model ~= "claude-sonnet-5-6" then return end
		if not isNative(record) then return end
		-- 5.6 models also allow omitting thinking entirely; non-nil overrides must be adaptive.
		if body.thinking ~= nil and (type(body.thinking) ~= "table" or body.thinking.type ~= "adaptive"
			or body.thinking.budget_tokens ~= nil) then
			error("This native Claude model requires adaptive thinking; remove the incompatible thinking override.", 0)
		end
		local choice = body.tool_choice
		if choice ~= nil and (type(choice) ~= "table" or choice.type ~= "auto" and choice.type ~= "none") then
			error("This native Claude model accepts only auto or none tool choice; forced tool use is unavailable.", 0)
		end
	end

	-- An agent step resends everything before it. Marking the tools, the system prompt
	-- and the end of the conversation lets Anthropic charge a repeat of each at its
	-- cache-read rate. The three are separate because they change at different rates.
	-- A gateway serving Claude gets the block markers every Messages client sends;
	-- one that refuses them is remembered and gets the plain request. A raw
	-- `cache_control` parameter on the record replaces this, and false turns it off.
	local function cachePrefix(record, body)
		if body.cache_control ~= nil then
			if body.cache_control == false then body.cache_control = nil end
			return
		end
		if not isNative(record) then return promptCache.messages(record, body) end
		if type(body.tools) ~= "table" or #body.tools == 0 then return end
		local last = body.tools[#body.tools]
		if type(last) ~= "table" or last.cache_control ~= nil then return end
		body.tools = util.copy(body.tools)
		body.tools[#body.tools] = util.copy(last)
		body.tools[#body.tools].cache_control = { type = "ephemeral" }
		if type(body.system) == "string" and body.system ~= "" then
			body.system = { { type = "text", text = body.system, cache_control = { type = "ephemeral" } } }
		end
		body.cache_control = { type = "ephemeral" }
	end

	local function bindThinking(record, body)
		if not BOUND_THINKING[tostring(record.model or ""):lower()] or not isNative(record) then return end
		local thinking = body.thinking
		if type(thinking) ~= "table" or thinking.type ~= "adaptive" or thinking.block_binding ~= nil then return end
		body.thinking = util.copy(thinking)
		body.thinking.block_binding = { prefix_mismatch_behavior = "drop_block" }
	end

	function M.buildBody(record, request)
		local messages, system = M.wireMessages(request.messages, replayScope(record))
		-- Clamped to whatever this record's model was last told it allows, which is
		-- shared with the chat-completions adapter because the lesson is the same one.
		local maxTokens = openai.cappedMaxTokens(record,
			request.maxTokens or config.get("agent.maxTokens", 4096))
		local body = {
			model = record.model,
			messages = messages,
			-- Required here, unlike chat completions, and it must be positive.
			max_tokens = (maxTokens and maxTokens > 0) and maxTokens or 4096,
		}
		if system ~= "" then body.system = system end
		local tools = M.wireTools(request.tools)
		if #tools > 0 then body.tools = tools end
		if request.toolChoice ~= nil then body.tool_choice = wireToolChoice(request.toolChoice) end
		if request.stream then body.stream = true end

		-- Reasoning. Adaptive is the only shape the current generations accept: a
		-- fixed `budget_tokens` was removed after 4.6 and answers 400 on everything
		-- since. `display` is the part that matters to a client with a transcript --
		-- it defaults to omitted, so the thinking blocks arrive with empty text, and a
		-- client that never asks for a summary looks like it has no reasoning support
		-- at all rather than like one that was never told to show any.
		if traits.thinkingStyle(record.model) == "adaptive" then
			body.thinking = {
				type = "adaptive",
				display = (config.get("ui.showReasoning", true) ~= false) and "summarized" or "omitted",
			}
		end

		-- Depth, on the wire field the Messages API uses for it. Same setting and same
		-- clamping as the chat-completions adapter, which spells it differently.
		local effort = openai.effortFor(record, request)
		if effort then body.output_config = { effort = effort } end

		for key, value in pairs(record.params or {}) do body[key] = value end
		for key, value in pairs(request.extra or {}) do body[key] = value end
		env.require("provider/sampling").apply(record, request, body)
		if isNative(record) then
			-- Claude 4.6 takes only its default temperature while it thinks, and no
			-- model takes temperature and top_p together.
			local thinks = type(body.thinking) == "table" and (body.thinking.type == "adaptive" or body.thinking.type == "enabled")
			if thinks then
				if body.temperature ~= 1 then body.temperature = nil end
				body.top_k = nil
				if (tonumber(body.top_p) or 0) < 0.95 then body.top_p = nil end
			end
			if body.top_p ~= nil then body.temperature = nil end
		end
		openai.enforceOutputCeiling(record, body, request.outputCeiling)
		nativeThinkingContract(record, body)
		bindThinking(record, body)
		cachePrefix(record, body)
		-- This adapter has no WebSocket path; SSE here still arrives over HTTP.
		return body
	end

	-- Anthropic reports failures as {"type":"error","error":{"type":...,"message":...}},
	-- which is the shape provider/openai already extracts, so the status-to-prose
	-- table and the empty-body handling are shared rather than duplicated.
	function M.errorText(res, err)
		return openai.errorText(res, err)
	end

	local function normaliseUsage(usage)
		usage = type(usage) == "table" and usage or {}
		local function tokens(value)
			local number = tonumber(value)
			return number and number == number and number > 0 and number < math.huge and math.floor(number) or 0
		end
		local cached, created = tokens(usage.cache_read_input_tokens), tokens(usage.cache_creation_input_tokens)
		-- All three input categories occupy context, including cached history.
		local input = tokens(usage.input_tokens) + cached + created
		local output = tokens(usage.output_tokens)
		-- Renamed to the OpenAI keys the usage panel reads, originals kept alongside.
		return {
			prompt_tokens = input,
			completion_tokens = output,
			output_tokens_reported = env.require("runtime/response_rate").validCount(usage.output_tokens),
			total_tokens = input + output,
			cache_read_input_tokens = usage.cache_read_input_tokens,
			cache_creation_input_tokens = usage.cache_creation_input_tokens,
			prompt_tokens_details = { cached_tokens = cached },
		}
	end

	-- One whole Anthropic message -> the result shape provider/openai returns.
	function M.fromMessage(decoded)
		local content, reasoning, calls = {}, {}, {}
		for _, block in ipairs(type(decoded.content) == "table" and decoded.content or {}) do
			if type(block) == "table" then
				if block.type == "text" and type(block.text) == "string" then
					content[#content + 1] = block.text
				elseif block.type == "thinking" and type(block.thinking) == "string" then
					reasoning[#reasoning + 1] = block.thinking
				elseif block.type == "tool_use" then
					-- The result has to name the call, and ids are unique per conversation.
					if type(block.id) ~= "string" or block.id == "" then block.id = util.uid("toolu") end
					calls[#calls + 1] = {
						id = block.id,
						type = "function",
						["function"] = {
							name = tostring(block.name or ""),
							arguments = util.encode(block.input or util.emptyObject()),
						},
					}
				end
			end
		end
		return {
			role = "assistant",
			content = table.concat(content),
			reasoning = table.concat(reasoning),
			toolCalls = calls,
			finish = FINISH[tostring(decoded.stop_reason or "")] or decoded.stop_reason,
			stopReason = decoded.stop_reason,
			model = decoded.model,
			id = decoded.id,
			usage = normaliseUsage(decoded.usage),
			-- Kept so the next turn can replay this assistant message byte for byte.
			raw = decoded.content,
			chunks = 0,
			frames = 0,
		}
	end

	-- The streamed form. Frame splitting is shared with net/sse -- that part is the
	-- SSE spec, not a vendor decision -- but the events inside are Anthropic's own:
	-- message_start, content_block_start/delta/stop, message_delta, message_stop.
	local function parseStream(body)
		local completion = sse.completionDiagnostic("anthropic")
		local content, reasoning = {}, {}
		local slots, order = {}, {}
		local model, id, usage, stop, streamError
		local outputReported = false
		local frameCount = 0
		local done = false
		local function validIndex(index)
			if index ~= nil and (type(index) ~= "number" or index < 0 or index > 1024 or index ~= math.floor(index)) then error("invalid block index", 0) end
		end

		local function slotFor(index)
			validIndex(index)
			local key = tostring(index or 0)
			if not slots[key] then
				if #order >= sse.limits.calls then error("tool call limit", 0) end
				slots[key] = { index = tonumber(index) or 0, json = {}, bytes = 0 }
				order[#order + 1] = key
			end
			return slots[key]
		end

		-- Thinking is collected per block rather than only as flat text, because a
		-- thinking block carries a signature and the next turn has to hand both back
		-- exactly as they arrived. Rebuilding one from its text would produce a block
		-- the API cannot verify, and dropping it -- which this path used to do -- makes
		-- extended thinking unusable the moment a turn calls a tool.
		local thinking, thinkingOrder = {}, {}
		-- Text is also kept per block, for the same replay. A stream of many short blocks
		-- continues the last one, so this cannot grow without bound.
		local texts, textOrder = {}, {}
		local function addText(index, text)
			content[#content + 1] = text
			local key = tostring(type(index) == "number" and index or 0)
			if not texts[key] then
				if #textOrder >= sse.limits.calls then key = textOrder[#textOrder]
				else
					texts[key] = { index = tonumber(key) or 0, text = {} }
					textOrder[#textOrder + 1] = key
				end
			end
			local parts = texts[key].text
			parts[#parts + 1] = text
		end

		local function thinkingFor(index)
			validIndex(index)
			local key = tostring(index or 0)
			if not thinking[key] then
				if #thinkingOrder >= sse.limits.calls then error("thinking block limit", 0) end
				thinking[key] = { index = tonumber(index) or 0, text = {} }
				thinkingOrder[#thinkingOrder + 1] = key
			end
			return thinking[key]
		end

		local decoder = sse.decoder(function(frame)
			frameCount = frameCount + 1
			local payload = util.trim(frame.data)
			if payload ~= "" and payload ~= "[DONE]" then
				local event = util.decode(payload)
				local providerError = sse.providerError(event or payload, frame.event)
				if providerError then streamError = streamError or providerError; return true end
				if type(event) == "table" then
					completion.observe(event, frame.event)
					local kind = event.type or frame.event
					if kind == "message_stop" then done = true
					elseif kind == "message_start" and type(event.message) == "table" then
						model, id, usage = event.message.model, event.message.id, event.message.usage
					elseif kind == "content_block_start" and type(event.content_block) == "table" then
						local block = event.content_block
						if block.type == "tool_use" then
							local slot = slotFor(event.index)
							slot.id, slot.name = block.id, block.name
							if type(block.input) == "table" and next(block.input) ~= nil then
								slot.input = util.encode(block.input)
								if #slot.input > sse.limits.arguments then error("tool argument limit", 0) end
							end
						elseif block.type == "text" and type(block.text) == "string" and block.text ~= "" then
							addText(event.index, block.text)
						elseif block.type == "thinking" then
							local slot = thinkingFor(event.index)
							if type(block.thinking) == "string" and block.thinking ~= "" then
								slot.text[#slot.text + 1] = block.thinking
								reasoning[#reasoning + 1] = block.thinking
							end
							if type(block.signature) == "string" then slot.signature = block.signature end
						elseif block.type == "redacted_thinking" then
							-- Nothing to show and nothing to read, but it still has to be
							-- replayed: the turn it belongs to is incomplete without it.
							thinkingFor(event.index).redacted = block.data
						end
					elseif kind == "content_block_delta" and type(event.delta) == "table" then
						local delta = event.delta
						if delta.type == "text_delta" and type(delta.text) == "string" then
							addText(event.index, delta.text)
						elseif delta.type == "thinking_delta" and type(delta.thinking) == "string" then
							reasoning[#reasoning + 1] = delta.thinking
							local slot = thinkingFor(event.index)
							slot.text[#slot.text + 1] = delta.thinking
						elseif delta.type == "signature_delta" and type(delta.signature) == "string" then
							local slot = thinkingFor(event.index)
							slot.signature = (slot.signature or "") .. delta.signature
						elseif delta.type == "input_json_delta" and type(delta.partial_json) == "string" then
							local slot = slotFor(event.index)
							if slot.input and delta.partial_json ~= "" then error("mixed object and fragmented tool input", 0) end
							slot.bytes = slot.bytes + #delta.partial_json
							if slot.bytes > sse.limits.arguments then error("tool argument limit", 0) end
							slot.json[#slot.json + 1] = delta.partial_json
						end
					elseif kind == "message_delta" then
						if type(event.delta) == "table" and event.delta.stop_reason then
							stop = event.delta.stop_reason
						end
						if type(event.usage) == "table" then
							usage = type(usage) == "table" and util.merge(usage, event.usage) or event.usage
							if event.usage.output_tokens ~= nil then
								outputReported = env.require("runtime/response_rate").validCount(event.usage.output_tokens)
							end
						end
					end
				else streamError = "malformed_stream: invalid JSON frame" end
			end
			return true
		end)
		local pushed, why = decoder.push(body)
		if pushed then pushed, why = decoder.finish() end
		streamError = streamError or why

		local text = table.concat(content)
		local calls, blocks = {}, {}

		-- Blocks go back in the order they arrived. A model can think, call a tool or
		-- speak, and think again, and a rearranged turn is not the one it signed. A
		-- gateway that omits the index gets thinking, then text, then calls.
		local function keep(rank, index, block)
			blocks[#blocks + 1] = { index = index, rank = rank, serial = #blocks, block = block }
		end
		for _, key in ipairs(thinkingOrder) do
			local slot = thinking[key]
			if slot.redacted ~= nil then
				keep(1, slot.index, { type = "redacted_thinking", data = slot.redacted })
			elseif slot.signature and slot.signature ~= "" then
				-- Only a signed block is worth replaying. An unsigned one cannot be
				-- verified, so sending it back is a refusal where omitting it is merely
				-- an incomplete record of the turn.
				keep(1, slot.index, {
					type = "thinking",
					thinking = table.concat(slot.text),
					signature = slot.signature,
				})
			end
		end

		for _, key in ipairs(textOrder) do
			local said = table.concat(texts[key].text)
			if util.trim(said) ~= "" then keep(2, texts[key].index, { type = "text", text = said }) end
		end
		table.sort(order, function(a, b) return slots[a].index < slots[b].index end)
		for _, key in ipairs(order) do
			local slot = slots[key]
			if slot.name then
				local arguments = slot.input or table.concat(slot.json)
				if util.trim(arguments) == "" then arguments = "{}" end
				local callId = type(slot.id) == "string" and slot.id ~= "" and slot.id or util.uid("toolu")
				calls[#calls + 1] = {
					id = callId,
					type = "function",
					["function"] = { name = tostring(slot.name), arguments = arguments },
				}
				local input = util.decode(arguments)
				if type(input) ~= "table" or util.count(input) == 0 then input = util.emptyObject() end
				keep(3, slot.index, { type = "tool_use", id = callId, name = slot.name, input = input })
			end
		end
		table.sort(blocks, function(a, b)
			if a.index ~= b.index then return a.index < b.index end
			if a.rank ~= b.rank then return a.rank < b.rank end
			return a.serial < b.serial
		end)
		local raw = {}
		for index, entry in ipairs(blocks) do raw[index] = entry.block end

		local normalizedUsage = normaliseUsage(usage)
		-- message_start counts precede generation; only later usage measures output.
		normalizedUsage.output_tokens_reported = outputReported
		return {
			role = "assistant",
			content = text,
			reasoning = table.concat(reasoning),
			toolCalls = calls,
			finish = FINISH[tostring(stop or "")] or stop,
			stopReason = stop,
			model = model,
			id = id,
			usage = normalizedUsage,
			raw = raw,
			chunks = frameCount,
			frames = frameCount,
			streamError = streamError or (not done and not stop and completion.error() or nil),
		}
	end
	function M.parseStream(body)
		local ok, result = pcall(parseStream, body)
		if ok then return result end
		return { role = "assistant", content = "", reasoning = "", toolCalls = {}, raw = {}, chunks = 0, frames = 0,
			streamError = "malformed_stream: invalid chunk or stream budget exceeded" }
	end

	-- Performs one completion against one provider. Same return contract as
	-- provider/openai: result, nil on success or nil, message, res on failure, so the
	-- chain in agent/loop cannot tell the two adapters apart.
	--
	-- A record with several keys rotates on a 429 or quota refusal with no sleep
	-- between keys, exactly as the chat adapter does: the next key's quota is
	-- untouched, so waiting would only spend the deadline the reply still needs.
	local function quotaRefusal(res)
		if not res then return false end
		if res.status == 429 then return true end
		if res.status == 402 or res.status == 403 then
			local body = tostring(res.body or ""):lower()
			if body:find("resource_exhausted", 1, true) then return true end
			if body:find("quota", 1, true) then return true end
			if body:find("rate limit", 1, true) then return true end
		end
		return false
	end

	function M.isSignatureRefusal(message)
		local text = tostring(message or ""):lower()
		return text:find("signature", 1, true) ~= nil and text:find("thinking", 1, true) ~= nil
	end

	function M.complete(record, request)
		local owns = env.require("provider/sampling").owner(record)
		local problem = registry.protocolProblem(record)
		if problem then return nil, problem end
		request = util.copy(request or {})
		if request.onRetry then
			local callback = request.onRetry
			request.onRetry = function(info) if not pcall(callback, info) then log.warn("provider", "retry callback failed safely") end end
		end
		local wantStream = request.stream
		if wantStream == nil then
			wantStream = record.stream ~= false and config.get("agent.stream", true)
		end
		if env.require("net/transport").streamForced() then wantStream = true end

		local prepared, body = pcall(M.buildBody, record, util.merge(request, { stream = wantStream }))
		if not prepared then return nil, "Unable to prepare Messages request: " .. tostring(body) end
		local requestScope = registry.compatibilityKey(record)
		local url = M.endpoint(record)
		local pool = registry.requestKeys(record)
		local currentKey = registry.nextKey(record, request)
		local accounting = env.require("runtime/request_accounting").new(record, request)

		local function rebuildHeaders()
			local accept = body.stream and "text/event-stream" or "application/json"
			if registry.isOpencode(record) then accept = headerMap.get(record.headers, "Accept") or "*/*" end
			local merged = headerMap.merge(M.headers(record, currentKey), registry.opencodeHeaders(record, request),
				record.headers, { Accept = accept })
			if type(body.thinking) == "table" and body.thinking.block_binding ~= nil then
				local betas = tostring(headerMap.get(merged, "anthropic-beta") or "")
				if not betas:find(BINDING_BETA, 1, true) then
					merged = headerMap.merge(merged, { ["anthropic-beta"] = util.trim(betas) ~= "" and (betas .. "," .. BINDING_BETA) or BINDING_BETA })
				end
			end
			return merged
		end

		local headers = rebuildHeaders()

		local started = clock.ms()
		local relayUnlimited = env.require("net/transport").unlimited(request)
		local deadline = registry.inferenceDeadline(request, requestTimeout(request), started, relayUnlimited)
		local inference = registry.inferenceContext(record, function() return owns() and registry.compatibilityKey(record) == requestScope end, deadline)
		local recovery = proxy.new(record, { aborted = request.aborted, onRetry = request.onRetry, deadlineMs = deadline })
		local lastRequestMs = 0
		local rotationsLeft = math.max(#pool - 1, 0)
		-- Same as the chat adapter: with a pool, a 429 is rotation's to answer, not
		-- the transport's to sleep on.
		local skip429 = (#pool > 1) and { [429] = true } or nil

		local function fire(payload)
			if not owns() or registry.compatibilityKey(record) ~= requestScope then return nil, "aborted" end
			if clock.ms() >= deadline then return nil, "deadline: request budget expired" end
			local requestStarted = clock.ms()
			local res, err = http.send({
				inference = inference,
				requiresAccess = true,
				onDispatch = function() accounting.dispatch(currentKey, headers) end,
				relay = env.require("net/transport").shouldRelay(env.require("runtime/images").hasReferences(request.messages)),
				relayUnlimited = relayUnlimited,
				sessionId = request.sessionId,
				url = url,
				method = "POST",
				headers = headers,
				body = promptCache.encode(payload),
				identity = registry.identityFor(record),
				identityRequired = registry.requiresClaude(record),
				attempts = request.attempts or config.get("agent.retries", 5),
				skipStatus = skip429,
				aborted = request.aborted,
				onRetry = request.onRetry,
				tag = "messages:" .. record.id,
				onFrame = request.onFrame,
				-- Same reasoning as the chat adapter: a thinking model emits nothing
				-- until it answers, so the wall has to outlast the think.
				timeout = requestTimeout(request),
				deadlineMs = deadline,
			})
			lastRequestMs = clock.since(requestStarted)
			if request.aborted and request.aborted() then return nil, "aborted" end
			if recovery.recover(res, err) then
				requestScope = registry.compatibilityKey(record)
				url = M.endpoint(record)
				headers = rebuildHeaders()
				return fire(payload)
			end
			return res, err
		end

		local function fireWithRotation(payload)
			local res, err = fire(payload)
			while res and not res.ok and quotaRefusal(res) and rotationsLeft > 0 do
				rotationsLeft = rotationsLeft - 1
				registry.cooldownKey(record, currentKey or pool[1])
				currentKey = registry.nextKey(record, request)
				headers = rebuildHeaders()
				local index = 0
				for position, key in ipairs(pool) do
					if key == currentKey then index = position end
				end
				local label = "rate limited, rotating to key #" .. index
				log.info("provider", record.label .. ": " .. label)
				if request.onRetry then
					request.onRetry({ attempt = 1, attempts = 2, wait = 0, reason = label, status = res.status })
				end
				res, err = fire(payload)
			end
			return res, err
		end

		local res, err = fireWithRotation(body)
		if request.aborted and request.aborted() then return nil, "aborted" end
		if not http.terminal(err) and env.require("provider/sampling").repair(record, body, res, M.errorText(res, err), requestScope, owns) then
			if request.onRetry then request.onRetry({ attempt = 1, attempts = 2, wait = 0, reason = "omitted unsupported temperature", status = res.status }) end
			res, err = fireWithRotation(body)
		end

		-- A gateway that does not know the cache markers names them. Send the request
		-- without them, and leave them out on this connection from now on.
		if res and (res.status == 400 or res.status == 422) and not res.terminal and not http.terminal(err)
			and promptCache.isRejection(M.errorText(res, nil)) and promptCache.strip(body) then
			if registry.compatibilityKey(record) == requestScope and not isNative(record) then
				if record.repairScope ~= nil and record.repairScope ~= requestScope then record.repairs = {} end
				record.repairScope, record.repairs = requestScope, util.copy(record.repairs or {})
				record.repairs[#record.repairs + 1] = promptCache.repair
				if registry.get(record.id) == record then registry.save(record, { force = true }) end
			end
			if request.onRetry then
				request.onRetry({ attempt = 1, attempts = 2, wait = 0, reason = "dropped prompt cache markers", status = res.status })
			end
			res, err = fireWithRotation(body)
			if request.aborted and request.aborted() then return nil, "aborted" end
		end

		-- A route that cannot verify a replayed signature refuses the same history every
		-- time, so the conversation would stay broken. Continue without the old
		-- reasoning, once, and remember it on those messages.
		if res and res.status == 400 and not http.terminal(err) and M.isSignatureRefusal(M.errorText(res, nil)) then
			local dropped = false
			for _, message in ipairs(request.messages or {}) do
				if message.role == "assistant" and message.rawStale ~= true and type(message.raw) == "table" then
					for _, block in ipairs(message.raw) do
						if isThinking(block) then message.rawStale, dropped = true, true; break end
					end
				end
			end
			if dropped then
				body.messages = M.wireMessages(request.messages, replayScope(record))
				if not isNative(record) and body.cache_control == nil then
					-- Tools and system keep their markers; only the history was rebuilt.
					local history = { messages = body.messages }
					promptCache.messages(record, history); body.messages = history.messages
				end
				log.info("provider", record.label .. ": earlier reasoning could not be verified, retrying without it")
				if request.onRetry then
					request.onRetry({ attempt = 1, attempts = 2, wait = 0, reason = "continuing without earlier reasoning", status = 400 })
				end
				res, err = fireWithRotation(body)
				if request.aborted and request.aborted() then return nil, "aborted" end
			end
		end

		-- max_tokens is mandatory on this API and its limit is per model, so a reply
		-- ceiling chosen for the widest Claude is a hard 400 on a narrower one -- and
		-- there is no alternative shape to fall back to, the way chat completions can
		-- rename a field. Lower it to the number the refusal names, try once more, and
		-- keep it on the record so no later turn pays for the lesson twice. One retry:
		-- a second refusal is a different problem and belongs in the transcript.
		if res and res.status == 400 and tonumber(body.max_tokens) then
			local message = M.errorText(res, nil)
			local room, window = openai.replyRoom(message)
			if room and room < body.max_tokens and not (type(body.thinking) == "table"
				and (tonumber(body.thinking.budget_tokens) or 0) >= room) then
				-- Only this prompt is too long for a full reply. Ask for the reply that fits,
				-- and keep the window rather than a smaller ceiling for every later turn.
				local note = string.format("lowered max_tokens from %d to %d", body.max_tokens, room)
				log.info("provider", record.label .. ": " .. note .. ", retrying")
				body.max_tokens = room
				if registry.compatibilityKey(record) == requestScope then openai.rememberContextWindow(record, window) end
				if request.onRetry then
					request.onRetry({ attempt = 1, attempts = 2, wait = 0, reason = note, status = 400 })
				end
				res, err = fireWithRotation(body)
			elseif not openai.isContextError(message) and tostring(message):lower():find("max_tokens", 1, true) then
				local allowed = openai.ceilingFromMessage(message, body.max_tokens)
				if allowed and allowed < body.max_tokens then
					local note = string.format("lowered max_tokens from %d to %d", body.max_tokens, allowed)
					log.info("provider", record.label .. ": " .. note .. ", retrying")
					body.max_tokens = allowed
					if registry.compatibilityKey(record) == requestScope then openai.rememberMaxTokens(record, allowed) end
					if request.onRetry then
						request.onRetry({ attempt = 1, attempts = 2, wait = 0, reason = note, status = 400 })
					end
					res, err = fireWithRotation(body)
				end
			end
		end

		-- The executor's transport wall: no body, no headers, an executor raise for
		-- the error text. Same one smaller-ask retry as the chat adapter, so a model
		-- can finish inside the wall. Only after 20-130 seconds without a response,
		-- and only when the smaller ask is actually smaller.
		local recoveredTokens
		if not res and err and not http.terminal(err) and lastRequestMs >= 20000 and lastRequestMs <= 130000 then
			local lowered, note = smallerAsk(body)
			if lowered and util.encode(lowered) ~= util.encode(body) then
				log.info("provider", record.label .. ": hit the transport wall, retrying smaller (" .. note .. ")")
				if request.onRetry then
					request.onRetry({ attempt = 1, attempts = 2, wait = 0, reason = note, status = 0 })
				end
				res, err = fireWithRotation(lowered)
				if res and res.ok then recoveredTokens = lowered.max_tokens end
			end
		end

		if not res or not res.ok then
			if registry.compatibilityKey(record) == requestScope then openai.learnContextWindow(record, res) end
			local message = M.errorText(res, err)
			registry.markFail(record, message)
			return nil, message, res
		end

		local parsed
		if sse.looksStreamed(res.body) then
			parsed = M.parseStream(res.body)
		else
			local decoded, decodeErr = util.decode(res.body)
			if type(decoded) ~= "table" then
				local message = "provider returned a body that is not JSON: " .. tostring(decodeErr)
				registry.markFail(record, message)
				return nil, message, res
			end
			if decoded.type == "error" or decoded.error then
				local message = M.errorText(res, nil)
				registry.markFail(record, message)
				return nil, message, res
			end
			parsed = M.fromMessage(decoded)
		end

		parsed.rawScope = replayScope(record)
		accounting.attach(parsed)
		if parsed.streamError then
			registry.markFail(record, parsed.streamError)
			return nil, "stream error: " .. parsed.streamError, res
		end

		-- A policy refusal is a 200 with nothing to act on, so it is reported as the
		-- reason rather than as an empty completion.
		if parsed.stopReason == "refusal" then
			local message = "the model declined this request (stop_reason refusal)"
			registry.markFail(record, message)
			return nil, message, res
		end

		local hasText = util.trim(parsed.content) ~= ""
		local hasCalls = #(parsed.toolCalls or {}) > 0
		if not hasText and not hasCalls and util.trim(parsed.reasoning) == "" and parsed.finish ~= "length" then
			local message = "the provider returned an empty completion"
			registry.markFail(record, message)
			return nil, message, res
		end

		if recoveredTokens and registry.compatibilityKey(record) == requestScope then
			openai.rememberMaxTokens(record, recoveredTokens)
			log.info("provider", record.label .. ": smaller request succeeded; remembered max_tokens " .. tostring(recoveredTokens))
		end
		parsed.ms = clock.since(started)
		parsed.provider = record.id
		parsed.providerLabel = record.label
		parsed.via = res.via
		parsed.requestId = res.inferenceId
		parsed.streamed = (parsed.frames or 0) > 0
		registry.markOk(record, parsed.ms)
		return parsed, nil, res
	end
	return M
end
