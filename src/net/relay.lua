-- The relay owns the provider connection; every executor exchange stays short.
-- A lost submission is retried with the same ID, never as a second inference
-- request. The endpoint is resolved per call so a companion that appears or
-- restarts mid-session is picked up without a reload.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local dispose = env.require("runtime/dispose")
	local transport = env.require("net/transport")
	local relayLink = env.require("net/relay_link")
	local rate = env.require("runtime/inference_rate")
	local alive, pending = true, {}
	local M = {}

	local function noRelay()
		return { status = 599, body = util.encode({ error = { message =
			"This request needs a local relay. Start the Project UAI Companion app on this device, "
			.. "or open UAI Bridge on Windows and click Start Cowork." } }), headers = {}, via = "web", terminal = true }, nil
	end

	local function unusableResponse(problem)
		local text = tostring(problem or ""):lower()
		if text:find("response_limit:", 1, true) then
			return "response_limit: Relay response exceeds the native response budget; stopped polling and inference was not resubmitted."
		end
		if text:find("malformed_stream:", 1, true) or text:find("malformed:", 1, true) then
			return "malformed: Relay returned an unusable response; stopped polling and inference was not resubmitted."
		end
		return nil
	end

	function M.request(spec, headers, call)
		local access = config.accessProblem()
		if access then return nil, "vault_required: " .. access end
		local endpoint = spec.relayEndpoint or transport.endpoint()
		if not endpoint then return noRelay() end
		local base, token, target = endpoint.base, endpoint.token, endpoint.target
		-- Keep one native path for the entire job, including receipt recovery and
		-- cancellation. A later discovery scan cannot redirect an accepted request.
		local selected = endpoint.executorProfile
		local executorProfile = selected and { request = selected.request, name = selected.name,
			useTimeout = selected.useTimeout, omitEmptyHeaders = selected.omitEmptyHeaders }
		local via = target == "companion" and "relay" or "web"
		local timeout = math.max(1, math.min(300, tonumber(spec.timeout) or 180))
		local id = "inference_" .. env.services.HttpService:GenerateGUID(false)
		local deadline = math.min(tonumber(spec.deadlineMs) or math.huge,
			clock.ms() + math.max(1, math.min(300, tonumber(spec.timeout) or 120)) * 1000)
		local unlimited = transport.unlimited(spec, endpoint)
		if unlimited then deadline = math.huge end
		deadline = rate.deadline(spec.inference, deadline)
		local nativeOwner = {}
		local ended, counted, prepareSubmission, admissionProblem
		local function short(method, path, body, exchangeDeadline)
			local requestHeaders = { Authorization = "Bearer " .. token }
			if method == "GET" then requestHeaders["Cache-Control"] = "no-cache, no-store" end
			while true do
				local firstSubmission = method == "POST" and path == "/api/inference" and not counted
				local permit
				if firstSubmission and spec.inference then
					permit, admissionProblem = rate.acquire(spec.inference, { deadlineMs = deadline,
						aborted = function() return ended() or config.accessProblem() ~= nil end, onRetry = spec.onRetry })
					if not permit then return nil, admissionProblem, 0, "terminal" end
				end
				local stop = math.min(deadline, exchangeDeadline or deadline)
				if clock.ms() >= stop then
					if permit then permit.release() end
					return nil, "deadline: relay request budget expired"
				end
				local called, response, problem, elapsed, kind = pcall(function()
					if firstSubmission and prepareSubmission then body = prepareSubmission() end
					return call({ url = base .. path, method = method, body = body,
						ratePermit = permit, inference = firstSubmission and spec.inference or nil,
						-- A challenged client cannot start a new inference. Receipt
						-- recovery belongs to the already accepted job and stays visible.
						requiresAccess = not counted,
						onDispatch = method == "POST" and path == "/api/inference" and function()
							if counted then return end
							counted = true
							if spec.onDispatch then pcall(spec.onDispatch) end
						end or nil,
						headers = requestHeaders, identity = "none", silent = true,
						waitForSlot = true, timeout = math.min(5, (stop - clock.ms()) / 1000), deadlineMs = stop,
						aborted = ended, executorProfile = executorProfile, nativeOwner = nativeOwner })
				end)
				if permit then permit.release() end
				if not called then return nil, "malformed: relay submission preparation failed", 0, "terminal" end
				if kind ~= "rate" then return response, problem, elapsed, kind end
				-- A changed cap cancelled an unused permit. Rejoin the full provider
				-- budget before starting another short local network exchange.
			end
		end
		local cancelled = false
		local function cancel()
			if cancelled then return end
			cancelled = true
			clock.spawn(function()
				pcall(call, { url = base .. "/api/inference/" .. id, method = "DELETE",
					headers = { Authorization = "Bearer " .. token }, identity = "none", silent = true, timeout = 2,
					waitForSlot = true, executorProfile = executorProfile, nativeControl = true })
			end)
		end
		pending[id] = cancel
		local discoveredInstance, info = endpoint.instance or "", nil
		ended = function()
			-- Health determines the next request's route. An accepted request keeps
			-- its original endpoint while recovering the same job; only changed
			-- credentials/settings, unload or caller cancellation invalidate it.
			local current = transport.endpoint(target)
			if not alive or not current or current.target ~= target or current.token ~= token
				or current.base ~= base or (spec.aborted and spec.aborted()) then return true end
			local instance = current.instance or ""
			if instance ~= discoveredInstance then
				-- Discovery can catch up to the instance confirmed by this request's hello.
				if not info or instance ~= info.instance then return true end
				discoveredInstance = instance
			end
			return false
		end
		local function failure(message)
			pending[id] = nil
			return { status = 599, body = util.encode({ error = { message = message } }), headers = {},
				via = via, terminal = true }, nil
		end
		if token == "" then
			if target == "companion" then
				return failure("The companion relay is not paired. Open Cowork settings and pair again.")
			end
			return failure("Desktop credentials are unavailable. Open UAI Bridge, click Start Cowork, then reconnect from Cowork settings.")
		end
		local function readHello(response)
			if not response or not response.ok then return nil end
			local decoded = util.decode(response.body)
			if type(decoded) == "table" and decoded.protocol == 2 and type(decoded.instance) == "string"
				and #decoded.instance > 0 and #decoded.instance <= 128
				and (target ~= "companion" or decoded.server == "uai-relay") then return decoded end
		end
		local helloProblem
		local helloDeadline = target == "companion" and math.min(deadline, clock.ms() + 15000) or deadline
		for attempt = 1, target == "companion" and 3 or 1 do
			local hello, problem, _, failureKind = short("GET", "/api/hello", nil, helloDeadline)
			if ended() then pending[id] = nil; return nil, "aborted" end
			local access = config.accessProblem()
			if access then pending[id] = nil; return nil, "vault_required: " .. access end
			if hello and hello.ok then
				info = readHello(hello)
				if not info then helloProblem = "The local relay returned an invalid or incompatible hello." end
				break
			end
			local unusable = not hello and unusableResponse(problem)
			if hello then
				helloProblem = "The local relay returned HTTP " .. tostring(hello.status or 0) .. "."
				if hello.status == 401 then helloProblem = helloProblem .. " Open Cowork settings and scan to repair pairing." end
			else helloProblem = relayLink.describeTransportProblem(problem) end
			if unusable or failureKind == "response" or (hello and hello.status ~= 408 and (hello.status < 500 or hello.status > 599))
				or attempt == 3 or target ~= "companion" or clock.ms() >= helloDeadline then break end
			-- Hello cannot start inference. A transient local failure may recover
			-- before any POST, retaining this native profile and owner throughout.
			-- A timed-out native call keeps its lane; another attempt waits for it.
			local wake = math.min(helloDeadline, clock.ms() + 250)
			while clock.ms() < wake do
				if ended() then pending[id] = nil; return nil, "aborted" end
				clock.wait(math.min(0.05, (wake - clock.ms()) / 1000))
			end
		end
		if not info then
			if target == "companion" then
				return failure("The companion relay could not complete its local connection check. " .. tostring(helloProblem)
					.. " No inference was submitted.")
			end
			return failure("Web runtime cannot connect. Open UAI Bridge, click Start Cowork, then reconnect from Cowork settings.")
		end
		local capability = type(info.capabilities) == "table" and info.capabilities.inferencePreview
		local previews = target == "cowork" and type(spec.onFrame) == "function"
			and type(capability) == "table" and capability.schema == 1
		local cursor, frozen = 0, false
		local function integer(value)
			return type(value) == "number" and value >= 0 and value < 9007199254740992 and value % 1 == 0
		end
		local function limitPreview()
			if frozen then return end
			frozen = true
			if not ended() then pcall(spec.onFrame, { uaiPreviewLimited = true }) end
		end
		local function feedPreview(page)
			if not previews or frozen or page == nil then return end
			if type(page) ~= "table" or page.schema ~= 1 or not integer(page.after) or not integer(page.cursor)
				or page.after > cursor or page.cursor < page.after or type(page.frames) ~= "table" or #page.frames > 128 then
				limitPreview(); return
			end
			if page.cursor < cursor then return end
			if page.gap then limitPreview(); return end
			local previous = page.after
			-- Validate the complete page before displaying any part. Preview errors
			-- cannot cancel a paid request or make its authoritative body unusable.
			for _, frame in ipairs(page.frames) do
				if type(frame) ~= "table" or not integer(frame.seq) or frame.seq <= previous or frame.seq > page.cursor
					or (frame.channel ~= "text" and frame.channel ~= "reasoning") or type(frame.text) ~= "string"
					or #frame.text > 8192 or not util.validUtf8(frame.text) then limitPreview(); return end
				previous = frame.seq
			end
			for _, frame in ipairs(page.frames) do
				if ended() then return end
				if frame.seq > cursor then
					local delta = frame.channel == "text" and { content = frame.text } or { reasoning_content = frame.text }
					local model = type(page.model) == "string" and #page.model <= 1200 and page.model or nil
					if not pcall(spec.onFrame, { model = model, choices = { { delta = delta } } }) then limitPreview(); return end
				end
			end
			cursor = page.cursor
			if page.limited then limitPreview() end
		end
		if clock.ms() >= deadline then return failure("Relay request deadline reached before submission.") end
		local input = { id = id, instance = info.instance, url = spec.url, headers = headers,
			body = spec.body, sessionId = spec.sessionId }
		local payload
		prepareSubmission = function()
			if target == "companion" then
				local inference = type(info.capabilities) == "table" and info.capabilities.inference
				local acceptsUnlimited = type(inference) == "table" and inference.schema == 1 and inference.unlimited == true
				-- Only the local network exchange starts its short timeout after rate
				-- admission. The provider still receives the original remaining budget.
				input.timeout = unlimited and deadline == math.huge and acceptsUnlimited and 0
					or math.max(1, math.ceil(math.min(timeout, (deadline - clock.ms()) / 1000)))
			end
			payload = util.encode(input)
			return payload
		end
		prepareSubmission()
		local checkedMissing = false
		local missingResult = "The local relay could not recover the result for this request. Inference was not resubmitted."
		local function poll(path)
			local response, problem = short("GET", path)
			if not response or response.status ~= 404 or ended() then return response, problem end
			if checkedMissing then return nil, nil, missingResult end
			checkedMissing = true
			-- A replacement relay may still accept the same token but has no
			-- record of this job. Only retry the read, within one short budget.
			local recoveryDeadline = math.min(deadline, clock.ms() + 5000)
			local latest = readHello(short("GET", "/api/hello", nil, recoveryDeadline))
			if ended() then return nil end
			if latest and latest.instance ~= info.instance then
				return nil, nil, "The local relay restarted before returning this request's result. Inference was not resubmitted."
			end
			response, problem = short("GET", path, nil, recoveryDeadline)
			if (response and response.status ~= 404 and response.status < 500)
				or (not response and unusableResponse(problem)) then return response, problem end
			if not response or response.status ~= 404 then cancel() end
			return nil, nil, missingResult
		end
		local submitted, attempts = false, 0
		while clock.ms() < deadline do
			if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
			local response, problem, receiptProblem
			if not submitted then
				attempts = attempts + 1
				response, problem = short("POST", "/api/inference", payload)
			else
				response, problem, receiptProblem = poll("/api/inference/" .. id .. (previews and not frozen and ("?after=" .. cursor) or ""))
			end
			if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
			if receiptProblem then return failure(receiptProblem) end
			if admissionProblem then pending[id] = nil; return nil, admissionProblem end
			if not counted and tostring(problem or ""):find("capacity: request rate", 1, true) then pending[id] = nil; return nil, problem end
			local access = not counted and config.accessProblem()
			if access then pending[id] = nil; return nil, "vault_required: " .. access end
			-- Unknown deadlines/capacity can recover behind the original native
			-- owner. A received response that cannot fit or be decoded cannot improve
			-- by fetching the same completed body again, especially with no deadline.
			local rejected = not response and unusableResponse(problem)
			if rejected then cancel(); return failure(rejected) end
			if response and response.ok then
				local job = util.decode(response.body)
				if type(job) ~= "table" or job.id ~= id then cancel(); return failure("Invalid relay response; inference was not resubmitted.") end
				submitted = true
				if job.state == "running" then feedPreview(job.preview) end
				if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
				if job.state == "completed" then
					pending[id] = nil
					return { status = job.status, headers = job.headers or {}, body = job.body or "", via = via, inferenceId = id }
				elseif job.state ~= "running" then
					return failure(job.error or ("Relay job " .. tostring(job.state) .. "; inference was not resubmitted."))
				end
			elseif response and response.status >= 400 and response.status < 500 then
				cancel()
				local decoded = util.decode(response.body or "")
				local reason = type(decoded) == "table" and type(decoded.error) == "string" and util.truncate(decoded.error, 400) or "Check the bridge token and restart state."
				if target == "companion" and reason == "invalid executor request" then
					reason = "The companion could not read the executor's message. Update UAI Relay and reload the UAI script. Resetting pairing will not fix request encoding."
				end
				return failure("Relay rejected the request (" .. response.status .. "): " .. reason .. " Inference was not resubmitted.")
			elseif not submitted and attempts >= 3 then
				cancel(); return failure("Could not confirm relay submission; stopped without resubmitting inference.")
			end
			local slept = 0
			while slept < 1 and clock.ms() < deadline do
				if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
				slept = slept + (clock.wait(0.1) or 0.1)
			end
		end
		cancel()
		return failure("Relay result deadline reached; inference was cancelled rather than retried.")
	end
	dispose.add(function()
		alive = false
		for _, cancel in pairs(pending) do cancel() end
		pending = {}
	end, "relayed inference")
	return M
end
