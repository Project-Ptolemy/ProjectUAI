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
	local log = env.require("runtime/log")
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
		local lastPostDispatched = false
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
							lastPostDispatched = true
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
		-- Older relays never advertise this, so they keep the completed-body exchange.
		local previews = type(spec.onFrame) == "function"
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
			local previous, arrived = page.after, false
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
					arrived = true
				end
			end
			cursor = page.cursor
			if page.limited then limitPreview() end
			return arrived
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
				local nextTimeout = unlimited and deadline == math.huge and acceptsUnlimited and 0
					or math.max(1, math.ceil(math.min(timeout, (deadline - clock.ms()) / 1000)))
				if payload and input.timeout == nextTimeout then return payload end
				input.timeout = nextTimeout
			elseif payload then
				return payload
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
		local tokenPattern = token:gsub("([^%w])", "%%%1")
		local appName = target == "companion" and "UAI Relay app" or "UAI Bridge"
		local function cleanDetail(value, limit)
			if type(value) ~= "string" or value == "" then return nil end
			local text = value:gsub(tokenPattern, "[redacted]")
			text = util.ellipsis(log.redact(text), limit or 360)
			if text == "" then return nil end
			return text
		end
		local function serverReason(body)
			if type(body) ~= "string" or body == "" then return nil end
			local decoded = util.decode(body)
			if type(decoded) == "table" then
				local raw
				if type(decoded.error) == "string" then raw = decoded.error
				elseif type(decoded.error) == "table" and type(decoded.error.message) == "string" then raw = decoded.error.message
				elseif type(decoded.message) == "string" then raw = decoded.message end
				local text = cleanDetail(raw, 360)
				if text and text:sub(1, 1) ~= "<" then return text end
				return nil
			elseif type(decoded) == "string" then
				return cleanDetail(decoded, 360)
			end
			if body:find("^%s*<") then return nil end
			return cleanDetail(body, 360)
		end
		local function serverCode(body)
			local decoded = type(body) == "string" and util.decode(body) or nil
			if type(decoded) ~= "table" then return nil end
			if type(decoded.code) == "string" then return decoded.code end
			if type(decoded.error) == "table" and type(decoded.error.code) == "string" then return decoded.error.code end
			return nil
		end
		local function refused(response)
			cancel()
			local reason = serverReason(response.body) or "Check the bridge token and restart state."
			if target == "companion" and reason == "invalid executor request" then
				reason = "The companion could not read the executor's message. Update UAI Relay and reload the UAI script. Resetting pairing will not fix request encoding."
			end
			return failure("Relay rejected the request (" .. response.status .. "): " .. reason .. " Inference was not resubmitted.")
		end
		local function causeSummary(problem)
			local text = tostring(problem or ""):lower()
			if text:find("capacity:", 1, true) then return "local HTTP connections stayed busy" end
			if text:find("deadline:", 1, true) or text:find("timed out", 1, true) or text:find("timeout", 1, true) then
				return "no reply arrived within the local exchange time limit"
			end
			if text:find("refused", 1, true) or text:find("connectfail", 1, true) or text:find("failed to connect", 1, true) then
				return "the local relay refused the connection"
			end
			return cleanDetail(problem, 120) or "local transport failure"
		end
		local function sleepStep(seconds, limitMs)
			local stop = math.min(deadline, limitMs or deadline, clock.ms() + seconds * 1000)
			while clock.ms() < stop do
				if ended() then return false end
				clock.wait(math.min(0.1, (stop - clock.ms()) / 1000))
			end
			return not ended()
		end
		local submitted, attempts = false, 0
		local submissionStart = clock.ms()
		-- Pre-admission capacity refusals ("at capacity; retry shortly" from the
		-- companion, or HTTP 503 capacity from the bridge) never created a job.
		-- Give them a bounded backoff window so a busy companion can finish a
		-- slot instead of failing after three blind seconds.
		local capacityWindowStop = math.min(deadline, submissionStart + 25000)
		local localAdmissionStop = math.min(deadline, submissionStart + 20000)
		local maxDispatchedAttempts = 6
		local failedSubmissionAttempts = 0
		local failureMode, failureDetail, failureStatus, failureCode = nil, nil, nil, nil
		local receiptMissing, capacityNotices, recoveryNotified = 0, 0, false
		local function isCapacityRefusal(status, detail, code)
			if status ~= 503 then return false end
			if code == "inference_capacity" then return true end
			local lower = tostring(detail or ""):lower()
			return lower:find("at capacity", 1, true) ~= nil or lower:find("inference capacity reached", 1, true) ~= nil
		end
		local function submissionFailureMessage()
			if failureMode == "local_capacity" then
				return "The local relay request could not be sent because local HTTP connections stayed busy. "
					.. "No inference was sent to the " .. appName .. " or provider. Stop other busy tasks or close hung requests, then retry."
			elseif failureMode == "companion_stopped" then
				return "The UAI Relay app has stopped or closed its relay service. Open the UAI Relay app on this device, "
					.. "make sure the relay is running, then retry. The companion refused this request before starting inference (HTTP 503: "
					.. tostring(failureDetail or "relay stopped") .. ")."
			elseif failureMode == "companion_update" then
				return "The UAI Relay app is installing an update and paused new requests. Wait for the update to finish in the companion app, "
					.. "then retry. No new inference was started (HTTP 503: " .. tostring(failureDetail or "update installation is open") .. ")."
			elseif failureMode == "http_capacity" then
				return "The " .. appName .. " is still at its active job limit after waiting for a slot (HTTP "
					.. tostring(failureStatus or 503) .. ": " .. tostring(failureDetail or "at capacity") .. "). "
					.. "Let running requests or subagent tasks finish (or stop unused ones in UAI), then retry. No new inference was started."
			elseif failureMode == "bridge_http" then
				local status = tostring(failureStatus or 0)
				local detail = failureDetail or "No error detail was returned"
				local stop = (detail:sub(-1) == "." or detail:sub(-1) == "!") and "" or "."
				local reasonText = detail:lower()
				if failureCode == "inference_history_full" or reasonText:find("history is full", 1, true) then
					return "The local relay refused to start this request (HTTP " .. status .. "): " .. detail .. stop
						.. " Restart UAI Bridge while idle, then retry. No new inference was started."
				end
				return "The " .. appName .. " returned an error starting this request (HTTP " .. status .. "): " .. detail .. stop
					.. " Retry after other requests finish, or check " .. appName .. " if the error persists. Submission stopped retrying."
			elseif failureMode == "undispatched" then
				return "The relay request was never sent to the " .. appName .. " (" .. (failureDetail or "local transport error")
					.. "). No inference was submitted to the relay or provider. Check that the " .. appName .. " is running and reachable, then retry."
			end
			return "Could not confirm whether the local relay accepted this request (" .. (failureDetail or "local transport failure")
				.. "). Stopped without resubmitting inference. Check the " .. appName .. " for a stuck job, then retry."
		end
		local function boundedNotice(notice)
			if type(spec.onRetry) == "function" then pcall(spec.onRetry, notice) end
		end
		while clock.ms() < deadline do
			if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
			local response, problem, receiptProblem
			local sleepSeconds, sleepLimit = 1, deadline
			if not submitted then
				attempts = attempts + 1
				lastPostDispatched = false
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
			local rejected = not response and unusableResponse(problem)
			if rejected then cancel(); return failure(rejected) end

			-- Only when this POST reached native dispatch and lost its HTTP reply
			-- can a job already exist under our id. Confirm that receipt on the
			-- same serialized native owner before re-POSTing the same id.
			if not submitted and not response and lastPostDispatched and clock.ms() < deadline then
				if not recoveryNotified then
					recoveryNotified = true
					boundedNotice({ attempt = attempts, attempts = maxDispatchedAttempts, wait = 0,
						reason = "Confirming an unacknowledged relay request", status = 0 })
				end
				local receipt, receiptErr = short("GET", "/api/inference/" .. id, nil, math.min(deadline, clock.ms() + 5000))
				if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
				local receiptRejected = not receipt and unusableResponse(receiptErr)
				if receiptRejected then cancel(); return failure(receiptRejected) end
				if receipt and receipt.ok then
					response = receipt
					receiptMissing = 0
				elseif receipt and receipt.status == 404 then
					receiptMissing = receiptMissing + 1
					if receiptMissing >= 2 then
						local latest = readHello(short("GET", "/api/hello", nil, math.min(deadline, clock.ms() + 5000)))
						if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
						if latest and latest.instance ~= info.instance then
							cancel()
							return failure("The local relay restarted before confirming submission. Inference was not resubmitted.")
						end
					end
				elseif receipt and receipt.status >= 400 and receipt.status < 500 then
					return refused(receipt)
				else
					receiptMissing = 0
				end
			elseif not response then
				receiptMissing = 0
			end

			if response and response.ok then
				local job = util.decode(response.body)
				if type(job) ~= "table" or job.id ~= id then cancel(); return failure("Invalid relay response; inference was not resubmitted.") end
				submitted = true
				-- Text that is arriving now is read again sooner, so it flows. A quiet
				-- provider keeps the slower pace.
				if job.state == "running" and feedPreview(job.preview) and not frozen then sleepSeconds = 0.4 end
				if ended() then cancel(); pending[id] = nil; return nil, "aborted" end
				if job.state == "completed" then
					if type(job.status) ~= "number" then
						return failure("The local relay finished without the provider's status; inference was not resubmitted.")
					end
					pending[id] = nil
					return { status = job.status, headers = job.headers or {}, body = job.body or "", via = via, inferenceId = id }
				elseif job.state ~= "running" then
					return failure(job.error or ("Relay job " .. tostring(job.state) .. "; inference was not resubmitted."))
				end
			elseif not submitted and response and response.status >= 400 and response.status < 500 then
				return refused(response)
			elseif not submitted then
				failedSubmissionAttempts = failedSubmissionAttempts + 1
				local canRetry = false
				if response then
					failureDetail, failureStatus, failureCode = serverReason(response.body), response.status, serverCode(response.body)
					if target == "companion" and response.status == 503 and failureDetail then
						local lower = failureDetail:lower()
						if lower:find("relay stopped", 1, true) then failureMode = "companion_stopped"
						elseif lower:find("update installation is open", 1, true) then failureMode = "companion_update" end
					end
					if failureMode == "companion_stopped" or failureMode == "companion_update" then
						cancel()
						return failure(submissionFailureMessage())
					end
					if isCapacityRefusal(response.status, failureDetail, failureCode) then
						failureMode = "http_capacity"
						canRetry = clock.ms() < capacityWindowStop
						sleepSeconds = math.min(2, 0.5 + failedSubmissionAttempts * 0.25)
						sleepLimit = capacityWindowStop
						local waitedMs = clock.ms() - submissionStart
						local nextNotice = (capacityNotices == 0 and waitedMs >= 2000)
							or (capacityNotices == 1 and waitedMs >= 11000)
						if canRetry and capacityNotices < 2 and nextNotice then
							capacityNotices = capacityNotices + 1
							boundedNotice({ attempt = attempts, attempts = maxDispatchedAttempts, wait = sleepSeconds,
								reason = appName .. " is at its active job limit; waiting for a free slot", status = response.status })
						end
					else
						failureMode = "bridge_http"
						canRetry = failedSubmissionAttempts < maxDispatchedAttempts
						sleepSeconds = 0.75
					end
				elseif not lastPostDispatched then
					local localCapacity = tostring(problem or ""):find("capacity:", 1, true) ~= nil
					if localCapacity then
						failureMode = "local_capacity"
						canRetry = clock.ms() < localAdmissionStop
						sleepSeconds, sleepLimit = 0.3, localAdmissionStop
						local waitedMs = clock.ms() - submissionStart
						local nextNotice = (capacityNotices == 0 and waitedMs >= 4000)
							or (capacityNotices == 1 and waitedMs >= 11000)
						if canRetry and capacityNotices < 2 and nextNotice then
							capacityNotices = capacityNotices + 1
							boundedNotice({ attempt = math.max(1, attempts), attempts = maxDispatchedAttempts, wait = sleepSeconds,
								reason = "Waiting for local HTTP capacity to send the relay request", status = 0 })
						end
					else
						failureMode, failureDetail = "undispatched", causeSummary(problem)
						canRetry = failedSubmissionAttempts < maxDispatchedAttempts
						sleepSeconds = 0.5
					end
				else
					failureMode, failureDetail = "uncertain", causeSummary(problem)
					canRetry = failedSubmissionAttempts < maxDispatchedAttempts
					sleepSeconds = 0.75
				end
				canRetry = canRetry and clock.ms() < deadline
				if not canRetry then
					cancel(); return failure(submissionFailureMessage())
				end
			end
			if not sleepStep(sleepSeconds, sleepLimit) then
				cancel(); pending[id] = nil; return nil, "aborted"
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
