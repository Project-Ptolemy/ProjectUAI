-- Server-sent-events parsing and delta assembly for chat completions.
--
-- No Roblox transport can read a response body incrementally, so `stream = true`
-- does not buy token-by-token delivery here -- the whole SSE stream arrives at
-- once. It is still worth asking for: the streamed shape is where providers put
-- reasoning text, and its per-chunk usage block is the only place some gateways
-- report token counts at all. This module replays a finished stream into the same
-- deltas a real stream would have produced, so the assembler below is also what
-- net/ws feeds when a genuine socket is available.
return function(env)
	local util = env.require("runtime/util")

	-- The byte caps are the real bounds. The frame count guards against a body
	-- made of millions of tiny frames, not against a legitimate answer: a
	-- token-per-event gateway sends one frame per token, so a long reply runs to
	-- tens of thousands of frames, and 10,000 cut it off -- discarding a whole
	-- answer as "frame count exceeded".
	local M = { limits = { body = 8 * 1024 * 1024, frame = 1024 * 1024, chunks = 200000, calls = 64, arguments = 256000 } }
	local PROTOCOLS = {
		chat = { label = "Chat Completions", marker = "[DONE] or finish_reason" },
		anthropic = { label = "Anthropic Messages", marker = "message_stop or stop_reason" },
		responses = { label = "Responses", marker = "response.completed" },
		gemini = { label = "Google Gemini", marker = "finishReason" },
	}
	local RESPONSE_EVENTS = {
		["response.created"] = true, ["response.in_progress"] = true, ["response.completed"] = true,
		["response.failed"] = true, ["response.incomplete"] = true, ["response.cancelled"] = true,
		["response.output_text.delta"] = true, ["response.output_text.done"] = true,
		["response.output_item.added"] = true, ["response.output_item.done"] = true,
		["response.content_part.added"] = true, ["response.content_part.done"] = true,
		["response.function_call_arguments.delta"] = true, ["response.function_call_arguments.done"] = true,
		["response.reasoning_summary_text.delta"] = true, ["response.reasoning_summary_text.done"] = true,
		["response.reasoning_text.delta"] = true, ["response.reasoning_text.done"] = true,
	}

	-- Missing completion markers can mean truncation or the wrong wire protocol.
	-- Observe only recognizable structures, retain no response text, and diagnose
	-- a mismatch only when no events of the requested protocol were recognized.
	-- This does not change completion criteria or reject optional vendor metadata.
	function M.completionDiagnostic(protocol)
		local expected = assert(PROTOCOLS[protocol], "unknown stream protocol")
		local seen = {}
		local self = {}
		function self.observe(value, eventName)
			if type(value) ~= "table" then return end
			local kind = type(value.type) == "string" and value.type or eventName
			local actual
			if type(value.choices) == "table" and (type(value.choices[1]) == "table" or type(value.usage) == "table") then actual = "chat"
			elseif (kind == "message_start" and type(value.message) == "table")
				or (kind == "content_block_start" and type(value.content_block) == "table")
				or ((kind == "content_block_delta" or kind == "message_delta") and type(value.delta) == "table")
				or kind == "message_stop" then actual = "anthropic"
			elseif RESPONSE_EVENTS[kind] and (type(value.response) == "table" or type(value.item) == "table"
				or type(value.part) == "table" or type(value.delta) == "string" or type(value.text) == "string"
				or type(value.arguments) == "string") then actual = "responses"
			elseif (type(value.candidates) == "table" and type(value.candidates[1]) == "table")
				or type(value.promptFeedback) == "table" then actual = "gemini" end
			if actual then seen[actual] = (seen[actual] or 0) + 1 end
		end
		function self.error()
			local actual, count
			if not seen[protocol] then
				for _, candidate in ipairs({ "chat", "anthropic", "responses", "gemini" }) do
					if seen[candidate] and (not count or seen[candidate] > count) then actual, count = candidate, seen[candidate] end
				end
			end
			local prefix = "malformed_stream: stream ended before completion; "
			if actual then
				return prefix .. "received " .. PROTOCOLS[actual].label .. " events while expecting " .. expected.label
					.. ". Check the provider Protocol and Base URL."
			end
			return prefix .. "missing " .. expected.marker .. ". The provider or connection may have ended the response early."
		end
		return self
	end

	-- Keep a provider's actionable reason without retaining arbitrary response
	-- objects. The terminal prefix prevents a failed stream from being retried.
	function M.providerError(value, eventName)
		local object = type(value) == "table" and value or nil
		if eventName ~= "error" and not (object and (object.error or object.type == "error")) then return nil end
		local detail = object and (object.error or object) or value
		local message, code
		if type(detail) == "table" then
			local plain = env.require("runtime/support").reason
			message, code = plain(detail.message) or plain(detail.detail) or plain(detail.reason), detail.code or detail.type
		elseif type(detail) == "string" then message = detail end
		if type(message) ~= "string" then message = "provider reported a stream error" end
		if type(code) ~= "string" and type(code) ~= "number" then code = nil end
		local log = env.require("runtime/log")
		local text = (code and (util.ellipsis(log.redact(util.sanitise(tostring(code))), 80) .. ": ") or "")
			.. util.ellipsis(log.redact(util.sanitise(message)), 600)
		return "malformed_stream: " .. text
	end

	-- Incremental SSE framing. A socket message may contain several events or a
	-- fraction of one, including a CRLF split between messages. HTTP reuses it for
	-- buffered bodies so the two transports accept exactly the same SSE syntax.
	function M.decoder(onFrame)
		local self = {}
		local pending, pendingBytes, data, eventName = {}, 0, {}, nil
		local bytes, blockBytes, chunks = 0, 0, 0
		local skipLF, first, failure, prefix = false, true, nil, ""
		local function fail(message)
			failure = failure or ("malformed_stream: " .. message)
			return false, failure
		end
		local function dispatch()
			if #data > 0 then
				chunks = chunks + 1
				if chunks > M.limits.chunks then return fail("frame count exceeded") end
				local ok, accepted, why = pcall(onFrame, { event = eventName, data = table.concat(data, "\n") })
				if not ok then return fail(tostring(accepted)) end
				if accepted == false then return fail(why or "frame callback failed") end
			end
			data, eventName, blockBytes = {}, nil, 0
			return true
		end
		local function line(text)
			if text == "" then return dispatch() end
			blockBytes = blockBytes + #text + 1
			if blockBytes > M.limits.frame then return fail("frame exceeds 1 MiB") end
			local field, value = text:match("^([^:]+): ?(.*)$")
			if not field then field, value = text, "" end
			if field == "data" then data[#data + 1] = value
			elseif field == "event" then eventName = value end
			return true
		end
		function self.push(fragment)
			if failure then return false, failure end
			if type(fragment) ~= "string" then return fail("body is not text") end
			bytes = bytes + #fragment
			if bytes > M.limits.body then return fail("body exceeds 8 MiB") end
			if first then
				prefix = prefix .. fragment
				if #prefix < 3 and ("\239\187\191"):sub(1, #prefix) == prefix then return true end
				fragment = prefix:gsub("^\239\187\191", "")
				prefix, first = "", false
			end
			if skipLF and fragment ~= "" then
				if fragment:sub(1, 1) == "\n" then fragment = fragment:sub(2) end
				skipLF = false
			end
			if fragment:sub(-1) == "\r" then skipLF = true end
			fragment = fragment:gsub("\r\n", "\n"):gsub("\r", "\n")
			local from = 1
			while true do
				local at = fragment:find("\n", from, true)
				if not at then break end
				local part = fragment:sub(from, at - 1)
				if pendingBytes + #part > 0 and pendingBytes + #part + blockBytes + 1 > M.limits.frame then return fail("frame exceeds 1 MiB") end
				if pendingBytes > 0 then
					pending[#pending + 1] = part
					part = table.concat(pending)
					pending, pendingBytes = {}, 0
				end
				local ok, why = line(part)
				if not ok then return false, why end
				from = at + 1
			end
			local tail = fragment:sub(from)
			if pendingBytes + #tail + blockBytes > M.limits.frame then return fail("frame exceeds 1 MiB") end
			-- Keep partial lines as fragments. Copying the entire unfinished line
			-- on every socket message made a byte-fragmented frame quadratic.
			if tail ~= "" then pending[#pending + 1] = tail; pendingBytes = pendingBytes + #tail end
			return true
		end
		function self.finish()
			if failure then return false, failure end
			if first and prefix ~= "" then return fail("incomplete UTF-8 BOM") end
			if pendingBytes > 0 then
				local ok, why = line(table.concat(pending)); pending, pendingBytes = {}, 0
				if not ok then return false, why end
			end
			return dispatch()
		end
		function self.idle() return pendingBytes == 0 and #data == 0 and blockBytes == 0 end
		return self
	end

	function M.frames(body)
		local out = {}
		local decoder = M.decoder(function(frame) out[#out + 1] = frame end)
		local ok, err = decoder.push(body)
		if ok then ok, err = decoder.finish() end
		return ok and out or {}, err
	end

	-- Accumulates streamed chunks into one assistant message.
	--
	-- The tool_calls contract is the fiddly part: `index` identifies the call,
	-- `id` and `function.name` arrive once (usually on the first fragment) and
	-- `function.arguments` arrives as string fragments that must be concatenated
	-- in order. Providers also disagree about whether index starts at 0, so the
	-- newest slot is found by the raw index and all are flattened at the end.
	function M.assembler(opts)
		local collectCalls = not opts or opts.toolCalls ~= false
		local self = {
			content = {},
			reasoning = {},
			slots = {},
			order = {},
			finish = nil,
			model = nil,
			id = nil,
			usage = nil,
			details = {},
			chunks = 0,
			bytes = 0,
			streamError = nil,
		}

		-- Some gateways leave out the index or send 0 for every call. A new ID and name
		-- after a finished argument object is then the next call, not more of this one.
		local function begins(slot, call)
			local fn = call["function"]
			return slot.id ~= nil and type(call.id) == "string" and call.id ~= "" and call.id ~= slot.id
				and type(fn) == "table" and type(fn.name) == "string" and fn.name ~= ""
				and slot.bytes > 0 and type(util.decode(table.concat(slot.args))) == "table"
		end

		local function slotFor(index, call)
			local key = tostring(index or 0)
			local slot = self.slots[key]
			if not slot or begins(slot, call) then
				if #self.order >= M.limits.calls then error("too many tool calls", 0) end
				slot = { id = nil, name = nil, args = {}, bytes = 0, index = tonumber(index) or 0, serial = #self.order + 1 }
				self.slots[key], self.order[#self.order + 1] = slot, slot
			end
			return slot
		end

		-- Approximate wire size of a decoded chunk: the budget needs a bound, not the
		-- exact bytes, and encoding every token's frame again cost more than reading it.
		local function measure(value, depth)
			local kind = type(value)
			if kind == "string" then return #value + 3 end
			if kind ~= "table" then return 6 end
			if depth > 48 then error("chunk is nested too deeply", 0) end
			local size = 2
			for key, item in pairs(value) do
				size = size + (type(key) == "string" and #key + 4 or 0) + measure(item, depth + 1)
				if size > M.limits.frame then return size end
			end
			return size
		end

		local function feed(chunk, size)
			if type(chunk) ~= "table" then error("chunk is not an object", 0) end
			size = size or measure(chunk, 0)
			if size > M.limits.frame or self.bytes + size > M.limits.body or self.chunks >= M.limits.chunks then error("stream budget exceeded", 0) end
			self.bytes = self.bytes + size
			self.chunks = self.chunks + 1
			self.id = self.id or type(chunk.id) == "string" and chunk.id or nil
			self.model = self.model or type(chunk.model) == "string" and chunk.model or nil
			if type(chunk.usage) == "table" then self.usage = chunk.usage end

			if chunk.choices ~= nil and type(chunk.choices) ~= "table" then error("choices is not an array", 0) end
			local choice = chunk.choices and chunk.choices[1]
			if type(choice) ~= "table" then return end
			if choice.finish_reason and choice.finish_reason ~= "" then
				self.finish = choice.finish_reason
			end

			-- A non-streamed response is a `message`; a streamed one is a `delta`.
			-- Accepting both means one code path assembles either.
			local part = choice.delta or choice.message
			if type(part) ~= "table" then return end

			if type(part.content) == "string" and part.content ~= "" then
				self.content[#self.content + 1] = part.content
			elseif type(part.content) == "table" then
				-- Multi-part content: text segments go to content, thinking blocks to reasoning.
				for _, piece in ipairs(part.content) do
					if type(piece) == "table" then
						if piece.type == "thinking" or piece.type == "reasoning" then
							local think = piece.thinking or piece.text
							if type(think) == "string" and think ~= "" then
								self.reasoning[#self.reasoning + 1] = think
							end
						elseif type(piece.text) == "string" and piece.text ~= "" then
							self.content[#self.content + 1] = piece.text
						end
					end
				end
			end

			-- OpenAI puts a refusal in its own field. It is still what the model said.
			if type(part.refusal) == "string" and part.refusal ~= "" and (part.content == nil or part.content == "") then
				self.content[#self.content + 1] = part.refusal
			end

			local reasoning = part.reasoning_content or part.reasoning or part.thinking
				or (choice and (choice.reasoning_content or choice.reasoning))
			if type(reasoning) == "string" and reasoning ~= "" then
				self.reasoning[#self.reasoning + 1] = reasoning
			elseif type(reasoning) == "table" then
				local text = reasoning.text or reasoning.thinking
				if type(text) == "string" and text ~= "" then
					self.reasoning[#self.reasoning + 1] = text
				end
			end

			-- OpenRouter's structured reasoning, including encrypted blocks some models
			-- require back. Fragments of one block share its index and type.
			if type(part.reasoning_details) == "table" then
				for _, detail in ipairs(part.reasoning_details) do
					if type(detail) == "table" then
						local last = self.details[#self.details]
						if last and last.type == detail.type and last.index == detail.index
							and (detail.index ~= nil or detail.type ~= "reasoning.encrypted" and type(last.signature) ~= "string")
							and (detail.id == nil or last.id == nil or last.id == detail.id) then
							for key, value in pairs(detail) do
								if (key == "text" or key == "summary" or key == "data") and type(value) == "string" and type(last[key]) == "string" then
									last[key] = last[key] .. value
								else last[key] = value end
							end
						elseif #self.details < 4096 then self.details[#self.details + 1] = util.copy(detail) end
					end
				end
			end

			if collectCalls and type(part.tool_calls) == "table" then
				for position, call in ipairs(part.tool_calls) do
					-- Streamed fragments carry index; a whole message does not, so its
					-- array position stands in.
					if type(call) ~= "table" then error("tool call is not an object", 0) end
					local index = call.index or (position - 1)
					if type(index) ~= "number" or index < 0 or index > 1024 or index ~= math.floor(index) then error("tool call index is invalid", 0) end
					local slot = slotFor(index, call)
					if call.id and (type(call.id) ~= "string" or #call.id > 256) then error("tool call ID is invalid", 0) end
					if call.id and call.id ~= "" then slot.id = call.id end
					-- Opaque provider state, such as Gemini's thought signature.
					if type(call.extra_content) == "table" and next(call.extra_content) ~= nil then slot.extra = call.extra_content end
					local fn = call["function"]
					if type(fn) == "table" then
						if fn.name and (type(fn.name) ~= "string" or #fn.name > 256) then error("tool name is invalid", 0) end
						if fn.name and fn.name ~= "" then slot.name = fn.name end
						local arguments = fn.arguments
						if type(arguments) == "table" then
							-- Some compatible servers send a whole argument object. It
							-- is a single value, never a fragment to merge or ignore.
							if slot.bytes > 0 then error("mixed object and fragmented tool arguments", 0) end
							if next(arguments) ~= nil and util.isArray(arguments) then error("tool arguments must be an object, not an array", 0) end
							arguments = next(arguments) == nil and "{}" or util.encode(arguments)
							slot.objectArgs = true
						elseif arguments ~= nil and type(arguments) ~= "string" then
							error("tool arguments must be a string or object", 0)
						elseif slot.objectArgs and arguments and arguments ~= "" then
							error("mixed object and fragmented tool arguments", 0)
						end
						if type(arguments) == "string" and arguments ~= "" then
							slot.bytes = slot.bytes + #arguments
							if slot.bytes > M.limits.arguments then error("tool arguments exceed 256000 bytes", 0) end
							slot.args[#slot.args + 1] = arguments
						end
					end
				end
			end
		end

		-- `size` is the frame's length when the caller still has its text.
		function self.feedChunk(chunk, size)
			if self.streamError then return false, self.streamError end
			self.streamError = M.providerError(chunk)
			if self.streamError then return false, self.streamError end
			local ok = pcall(feed, chunk, size)
			if not ok then self.streamError = "malformed_stream: invalid chunk or stream budget exceeded" end
			return ok, self.streamError
		end

		-- Returns the assembled assistant message plus what the loop needs to
		-- decide the next step.
		function self.result()
			local calls = {}
			table.sort(self.order, function(a, b)
				if a.index ~= b.index then return a.index < b.index end
				return a.serial < b.serial
			end)
			for _, slot in ipairs(self.order) do
				if slot.name then
					-- The result has to name the call, also after later steps made their own.
					slot.id = slot.id or util.uid("call")
					calls[#calls + 1] = {
						id = slot.id,
						type = "function",
						["function"] = {
							name = slot.name,
							arguments = table.concat(slot.args),
						},
						extraContent = slot.extra,
					}
				end
			end
			return {
				role = "assistant",
				content = table.concat(self.content),
				reasoning = table.concat(self.reasoning),
				reasoningDetails = #self.details > 0 and self.details or nil,
				toolCalls = calls,
				finish = self.finish,
				model = self.model,
				id = self.id,
				usage = self.usage,
				chunks = self.chunks,
				streamError = self.streamError,
			}
		end

		return self
	end

	-- Whole SSE body -> assembled message. `[DONE]` ends the stream; a frame that
	-- carries an error object is surfaced rather than silently dropped, because
	-- several gateways report mid-stream failures that way and a client that
	-- ignores them reports "empty reply" instead of the real reason.
	--
	-- Frames go to the assembler as they are decoded instead of being collected
	-- first: a long answer is thousands of small frames, and it is the assembled
	-- text that has to be kept, not a second copy of every frame on the way in.
	function M.parse(body)
		local assembler = M.assembler()
		local completion = M.completionDiagnostic("chat")
		local streamError, done, frames = nil, false, 0
		local decoder = M.decoder(function(frame)
			frames = frames + 1
			if done then return true end
			local payload = util.trim(frame.data)
			local decoded = util.decode(payload)
			local providerError = M.providerError(decoded or payload, frame.event)
			if providerError then streamError = streamError or providerError; return true end
			if payload == "[DONE]" then done = true; return true end
			if payload ~= "" then
				if type(decoded) == "table" then
					completion.observe(decoded, frame.event)
					assembler.feedChunk(decoded, #payload)
				else streamError = streamError or "malformed_stream: invalid JSON frame" end
			end
			return true
		end)
		local ok, why = decoder.push(body)
		if ok then ok, why = decoder.finish() end
		streamError = streamError or why
		local result = assembler.result()
		result.frames = frames
		result.streamError = streamError or result.streamError or (not done and not result.finish and completion.error() or nil)
		return result
	end

	-- A plain (non-streamed) JSON response goes through the same assembler so both
	-- paths return one shape.
	function M.fromResponse(decoded)
		local assembler = M.assembler()
		assembler.feedChunk(decoded)
		local result = assembler.result()
		result.frames = 0
		return result
	end

	-- True when the body looks like an event stream rather than a JSON document.
	function M.looksStreamed(body)
		if type(body) ~= "string" then return false end
		body = body:gsub("^\239\187\191", "")
		return body:find("^%s*data:") ~= nil or body:find("[\r\n]data:") ~= nil
	end

	return M
end
