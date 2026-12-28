-- Transient previews from real transport frames; buffered replies bypass this.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local sse = env.require("net/sse")
	local text = env.require("runtime/code_text")
	local M = { previewBytes = 65536 }
	function M.new(session, model, aborted)
		local handle = { id = util.uid("stream") }
		-- Previews need prose only. The transport's authoritative assembler owns
		-- tool arguments and validates them; retaining them here duplicates source.
		local assembly = sse.assembler({ toolCalls = false })
		local content, reasoning = { parts = {}, bytes = 0 }, { parts = {}, bytes = 0 }
		local closed, pending, last, generation = false, false, nil, 0
		local full = {}
		-- Pieces are kept apart and joined when a preview is drawn. Joining on arrival
		-- copied the whole reply for every token.
		local function append(buffer, parts, channel)
			if full[channel] or #parts == 0 then return false end
			for _, part in ipairs(parts) do
				buffer.parts[#buffer.parts + 1] = part
				buffer.bytes = buffer.bytes + #part
			end
			if buffer.bytes > M.previewBytes then
				full[channel] = true
				local joined = table.concat(buffer.parts)
				joined = joined:sub(1, text.clamp(joined, M.previewBytes + 1) - 1)
				buffer.parts, buffer.bytes = { joined }, #joined
			end
			return true
		end
		local function read(buffer)
			if #buffer.parts > 1 then buffer.parts = { table.concat(buffer.parts) } end
			return buffer.parts[1] or ""
		end
		local function flush()
			pending = false; generation = generation + 1
			if closed or aborted() then return end
			last = clock.ms()
			session.emit("assistant:preview", { streamId = handle.id, model = model,
				text = read(content), reasoning = read(reasoning), limited = full.content == true or full.reasoning == true,
				textLimited = full.content == true, reasoningLimited = full.reasoning == true })
		end
		function handle.feed(frame)
			if closed or aborted() then return end
			local chunk = type(frame) == "table" and frame or util.decode(frame)
			if type(chunk) == "table" and chunk.uaiPreviewLimited == true then
				full.content, full.reasoning = true, true
				flush(); return
			end
			if type(chunk) ~= "table" or chunk.error or not assembly.feedChunk(chunk, type(frame) == "string" and #frame or nil) then return end
			if type(assembly.model) == "string" and util.trim(assembly.model) ~= "" then model = assembly.model end
			local grew = append(content, assembly.content, "content")
			grew = append(reasoning, assembly.reasoning, "reasoning") or grew
			assembly.content, assembly.reasoning = {}, {}
			if not grew then return end
			if not last or clock.ms() - last >= 100 then flush()
			elseif not pending then
				pending = true; local queued = generation
				clock.delay(0.1, function() if queued == generation then flush() end end)
			end
		end
		function handle.close() closed, pending, assembly = true, false, nil; generation = generation + 1 end
		return handle
	end
	return M
end
