-- Optional native streaming for gateways accepting UAI's chat envelope protocol.
-- This is not the OpenAI Responses or Realtime WebSocket API.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local sse = env.require("net/sse")
	local urls = env.require("net/url")
	local rate = env.require("runtime/inference_rate")
	local limits = sse.limits
	local M = { available = caps.ws }
	local workers, connections, alive, active = 0, 0, true, {}
	local function streamAttempt(spec)
		if not alive then return nil, "aborted" end
		local access = config.accessProblem()
		if access then return nil, "vault_required: " .. access end
		if not caps.fn.websocket then return nil, caps.reason("ws") end
		local parsedUrl = urls.parse(spec.url)
		if not parsedUrl or (parsedUrl.scheme ~= "ws" and parsedUrl.scheme ~= "wss") then
			return nil, "socket URL must use ws:// or wss://; nothing was dispatched"
		end
		local socket, messageConn, closeConn, mode
		local frames, bytes, messages = {}, 0, 0
		local accepting, finished, failure, failureKind, sawFinish, released, dispatched = true, false, nil, nil, false, false, false
		local deadline = rate.deadline(spec.inference, env.require("net/deadline").at(spec.timeout, spec.deadlineMs))
		if clock.ms() >= deadline then return nil, "deadline: socket request budget expired before dispatch" end
		local function aborted()
			if not alive then return true end
			if not spec.aborted then return false end
			local ok, value = pcall(spec.aborted); return not ok or value == true
		end
		local function fail(message)
			failure, finished = message, true
			return false, message
		end
		local function payload(text, eventName)
			if finished then return true end
			text = util.trim(text)
			if text == "" then return true end
			if text == "[DONE]" then finished = true; return true end
			if #text > limits.frame or #frames >= limits.chunks then return fail("malformed_stream: socket frame budget exceeded") end
			local decoded = util.decode(text)
			local providerError = sse.providerError(decoded or text, eventName)
			if providerError then return fail(providerError) end
			if type(decoded) ~= "table" then return fail("malformed_stream: invalid socket JSON") end
			if type(decoded.choices) ~= "table" and type(decoded.usage) ~= "table" then
				return fail("malformed_stream: gateway must return Chat Completions chunks, not Responses or Realtime events")
			end
			local choice = type(decoded.choices) == "table" and decoded.choices[1]
			sawFinish = sawFinish or (type(choice) == "table" and type(choice.finish_reason) == "string" and choice.finish_reason ~= "")
			-- Canonical JSON keeps pretty-printed/multiline frames valid in the
			-- assembled SSE body without adding unprefixed data lines.
			local canonical = util.encode(decoded)
			frames[#frames + 1] = "data: " .. canonical
			if spec.onFrame and not pcall(spec.onFrame, canonical) then return fail("malformed_stream: socket frame callback failed") end
			return true
		end
		local decoder = sse.decoder(function(frame) return payload(frame.data, frame.event) end)
		local function receive(message)
			if not accepting or finished or aborted() then return end
			messages = messages + 1
			if type(message) ~= "string" or messages > limits.chunks or bytes + #message > limits.body then
				fail("malformed_stream: socket frame budget exceeded"); return
			end
			bytes = bytes + #message
			if message == "" then return end
			if not mode then message = message:gsub("^\239\187\191", "") end
			local clean = util.trim(message)
			if decoder.idle() and (clean:sub(1, 1) == "{" or clean == "[DONE]") then
				payload(clean); return
			end
			mode = "sse"
			-- Older gateways send one complete data: line per socket message,
			-- without SSE delimiters. Continue accepting those at event boundaries.
			local single = message:match("^data: ?([^\r\n]*)$")
			if decoder.idle() and single and (util.trim(single) == "[DONE]" or type(util.decode(single)) == "table") then
				message = message .. "\n\n"
			end
			local ok, why = decoder.push(message)
			if not ok then fail(why) end
		end
		local permit
		local function close()
			if not released then released = true; connections = math.max(0, connections - 1) end
			accepting = false
			if permit then permit.release() end
			if messageConn then pcall(function() messageConn:Disconnect() end); messageConn = nil end
			if closeConn then pcall(function() closeConn:Disconnect() end); closeConn = nil end
			if socket then local old = socket; socket = nil; pcall(function() old:Close() end) end
		end
		if aborted() then return nil, "aborted" end
		-- Fail fast before rate admission when all four socket workers are held:
		-- otherwise rate.acquire's ready gate queues a fifth socket for a slot that
		-- HTTP fallback could use immediately instead of waiting on worker release.
		if workers >= 4 or connections >= 4 then return nil, "native socket worker limit reached before dispatch" end
		if spec.inference then
			local problem
			permit, problem = rate.acquire(spec.inference, { deadlineMs = deadline,
				aborted = function() return aborted() or config.accessProblem() ~= nil end,
				ready = function() return workers < 4 and connections < 4 end, onRetry = spec.onRetry })
			if not permit then return nil, problem end
			spec.ratePermit = permit
		end
		if workers >= 4 or connections >= 4 then return nil, "native socket worker limit reached before dispatch" end
		active[close] = true; workers, connections = workers + 1, connections + 1
		local workerStarted, workerReleased = false, false
		local function releaseWorker()
			if workerReleased then return end
			workerReleased = true; workers = math.max(0, workers - 1)
		end
		local spawned = pcall(clock.spawn, function()
			workerStarted = true
			local ok = pcall(function()
				if not accepting or aborted() or clock.ms() >= deadline then return end
				local access = config.accessProblem()
				if access then fail("vault_required: " .. access); return end
				local envelope = util.encode({ path = spec.path or "/v1/chat/completions", headers = spec.headers or {}, body = spec.body })
				local connected = caps.fn.websocket(spec.url)
				if not accepting or aborted() or clock.ms() >= deadline then
					if connected then pcall(function() connected:Close() end) end
					return
				end
				socket = connected
				access = config.accessProblem()
				if access then fail("vault_required: " .. access); return end
				if not socket or not socket.OnMessage or not socket.OnClose then error("socket does not expose events", 0) end
				messageConn = socket.OnMessage:Connect(function(message)
					if not pcall(receive, message) then fail("malformed_stream: socket frame processing failed") end
				end)
				closeConn = socket.OnClose:Connect(function()
					if not accepting or finished then return end
					if mode == "sse" then
						local complete, why = decoder.finish()
						if not complete then fail(why); return end
					end
					if not finished and not sawFinish then
						fail(dispatched and "malformed_stream: socket closed before completion" or "socket closed before dispatch")
					end
					finished = true
				end)
				if accepting and not finished and not aborted() then
					if permit then
						local committed, problem, kind = permit.commit()
						if not committed then failureKind = kind; fail(problem); return end
					end
					-- Once Send is entered, even an exception may follow delivery. No
					-- automatic HTTP fallback is safe from this point onward.
					dispatched = true
					if spec.onDispatch then pcall(spec.onDispatch) end
					socket:Send(envelope)
				end
			end)
			releaseWorker()
			if not ok and accepting then
				fail(dispatched and "deadline: native socket send failed; outcome unknown; automatic retry is disabled"
					or "native socket setup failed before dispatch")
			end
		end)
		if not spawned then
			if not workerStarted then releaseWorker() end
			fail("malformed: native socket worker could not start before dispatch")
		end
		while not finished and not aborted() and clock.ms() < deadline do clock.wait(0.05) end
		if aborted() then failure = "aborted"
		elseif not finished then
			failure = dispatched and "deadline: socket outcome is unknown; automatic retry is disabled"
				or "socket connection did not complete before dispatch"
		end
		close(); active[close] = nil
		if failure then return nil, failure, failureKind end
		if #frames == 0 then return nil, "malformed_stream: socket closed without data" end
		return table.concat(frames, "\n\n") .. "\n\ndata: [DONE]\n\n"
	end
	function M.stream(spec)
		local copy = util.copy(spec)
		copy.deadlineMs = rate.deadline(copy.inference, env.require("net/deadline").at(copy.timeout, copy.deadlineMs))
		while true do
			local called, body, problem, kind = pcall(streamAttempt, copy)
			if copy.ratePermit then copy.ratePermit.release(); copy.ratePermit = nil end
			if not called then return nil, "malformed: socket request preparation failed before dispatch" end
			if kind ~= "rate" then return body, problem end
		end
	end
	function M.state() return { workers = workers, connections = connections, alive = alive, limit = 4 } end
	env.require("runtime/dispose").add(function() alive = false; for close in pairs(active) do close() end; active = {} end, "native sockets")
	return M
end
