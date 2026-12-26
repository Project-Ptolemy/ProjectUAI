-- Relay submission recovery for companion 503 capacity and unacknowledged POSTs.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Relay submission recovery")
local case, check = suite.case, suite.check
local function has(text, needle) return tostring(text or ""):find(needle, 1, true) ~= nil end

local function companion()
	local f = F.new()
	f.h.services.UserInputService.TouchEnabled, f.h.services.UserInputService.MouseEnabled = true, false
	f.token, f.instance = string.rep("a", 64), "relay-recovery-fixture"
	f.submissions, f.polls, f.deletes = 0, 0, 0
	f.ids, f.pollIds = {}, {}
	local http = f.env.require("net/http")
	f.link = f.env.require("net/relay_link")
	local function reply(value, status)
		return { StatusCode = status or 200, Body = f.h.json.encode(value) }
	end
	f.reply = reply
	f.jobs = {}
	f.h.http.relay = function(request)
		if request.url:find("/api/hello", 1, true) then
			return reply({ ok = true, server = "uai-relay", protocol = 2, instance = f.instance,
				capabilities = { inference = { schema = 1, unlimited = true } } })
		elseif request.url:find("/api/status", 1, true) then
			return reply({ ok = true, server = "uai-relay", protocol = 2, instance = f.instance })
		elseif request.url:find("/api/pair", 1, true) then
			return reply({ ok = true, protocol = 2, instance = f.instance, token = f.token })
		elseif request.method == "DELETE" then
			f.deletes = f.deletes + 1
			return reply({ cancelled = true })
		elseif request.method == "POST" then
			f.submissions = f.submissions + 1
			local input = f.h.json.decode(request.body)
			f.id = input.id
			f.ids[#f.ids + 1] = input.id
			return f.onSubmit(request, input)
		end
		f.polls = f.polls + 1
		local jobId = request.url:match("/api/inference/([^?]+)$")
		f.pollIds[#f.pollIds + 1] = jobId
		return f.onGet(request, jobId)
	end
	f.h.http.handler = function() error("provider fallback is not allowed") end
	f.http = http
	check("companion is authenticated", f.run(f.link.scan, 1))
	function f.send(extra)
		local opts = { url = "https://provider.fixture/v1/chat/completions", method = "POST", body = "{}", relay = true,
			attempts = 1, timeout = 90 }
		for key, value in pairs(extra or {}) do opts[key] = value end
		return f.run(function() return http.send(opts) end, 36)
	end
	return f
end

local function running(f, input)
	f.jobs[input.id] = { id = input.id, state = "running" }
	return f.reply({ id = input.id, state = "running" }, 202)
end

case("unacknowledged companion POST recovers the accepted job via receipt GET without re-POSTing", function()
	local f = companion()
	f.onSubmit = function(_, input)
		-- The companion accepted the job, then the executor's local request failed.
		f.jobs[input.id] = { id = input.id, state = "completed", status = 200, body = "recovered after lost ack",
			headers = { ["content-type"] = "application/json" } }
		error("socket closed before response body arrived for " .. f.token, 0)
	end
	f.onGet = function(_, jobId)
		local job = jobId and f.jobs[jobId]
		if not job then return f.reply({ error = "Unknown inference ID" }, 404) end
		return f.reply(job)
	end
	local notices = {}
	local response = f.send({ onRetry = function(info) notices[#notices + 1] = tostring(info.reason or "") end })
	check("lost POST reply recovered authoritative result", response and response.ok and response.body == "recovered after lost ack")
	check("recovery never re-POSTed inference", f.submissions == 1 and f.polls == 1 and f.deletes == 0)
	check("one bounded recovery notice without token leak", #notices == 1 and not has(table.concat(notices, "\n"), f.token))
	f.h.sched.advance(1)
	check("recovery releases native HTTP workers", f.http.workers() == 0 and f.http.relayWorkers() == 0)
	f.healthy(); f.close()
end)

case("404 receipt after lost POST proves job absent and allows same-id retry", function()
	local f = companion()
	f.onSubmit = function(_, input)
		if f.submissions == 1 then error("connection reset before receipt " .. f.token, 0) end
		return running(f, input)
	end
	f.onGet = function(_, jobId)
		local job = jobId and f.jobs[jobId]
		if not job then return f.reply({ error = "Unknown inference ID" }, 404) end
		job.state, job.status, job.body = "completed", 200, "answer on second POST"
		return f.reply(job)
	end
	local response = f.send()
	check("same-id retry after 404 receipt succeeds", response and response.ok and response.body == "answer on second POST")
	check("exactly two POST attempts with identical id and no cancel", f.submissions == 2 and #f.ids == 2 and f.ids[1] == f.ids[2] and f.deletes == 0)
	f.h.sched.advance(1); f.healthy(); f.close()
end)

case("companion 503 at capacity retry shortly gets more than the old three attempts and recovers", function()
	local f = companion()
	f.onSubmit = function(_, input)
		if f.submissions <= 4 then return f.reply({ error = "at capacity; retry shortly" }, 503) end
		return running(f, input)
	end
	f.onGet = function(_, jobId)
		local job = jobId and f.jobs[jobId]
		if not job then return f.reply({ error = "Unknown inference ID" }, 404) end
		job.state, job.status, job.body = "completed", 200, "companion slot freed"
		return f.reply(job)
	end
	local notices = {}
	local response = f.send({ onRetry = function(info) notices[#notices + 1] = tostring(info.reason or "") end })
	check("companion capacity pressure recovers after four refusals", response and response.ok and response.body == "companion slot freed")
	check("all five POSTs used the same id and no HTTP-503 receipt detour occurred", f.submissions == 5 and f.polls == 1 and f.deletes == 0)
	for _, id in ipairs(f.ids) do check("same id on capacity retry", id == f.ids[1]) end
	check("capacity retry notices are bounded", #notices <= 2)
	f.h.sched.advance(1); f.healthy(); f.close()
end)

case("persistent companion capacity 503 reports active job limit and never leaks token", function()
	local f = companion()
	f.onSubmit = function()
		return f.reply({ error = "at capacity; retry shortly " .. f.token }, 503)
	end
	f.onGet = function() return f.reply({ error = "Unknown inference ID" }, 404) end
	local notices = {}
	local response = f.send({ timeout = 120, onRetry = function(info) notices[#notices + 1] = tostring(info.reason or "") end })
	local body = response and response.body or ""
	check("persistent capacity is terminal 599 envelope", response ~= nil and response.status == 599 and response.terminal == true)
	check("message names UAI Relay app active job limit and original capacity reason", has(body, "UAI Relay app is still at its active job limit")
		and has(body, "at capacity; retry shortly") and has(body, "No new inference was started"))
	check("no unexplained old message and no token in response or notices", not has(body, "Could not confirm relay submission")
		and not has(body, f.token) and not has(table.concat(notices, "\n"), f.token))
	check("bounded backoff retried more than three times without runaway loop", f.submissions > 3 and f.submissions < 60)
	check("retry notices capped at two", #notices <= 2)
	f.h.sched.advance(1)
	check("terminal capacity leaves no native waiters", f.http.workers() == 0 and f.http.relayWorkers() == 0)
	f.healthy(); f.close()
end)

case("companion stopped and update-paused 503s fail fast with targeted guidance", function()
	for _, item in ipairs({
		{ error = "relay stopped; no request was submitted", needle = "UAI Relay app has stopped or closed its relay service" },
		{ error = "relay update installation is open; no request was submitted", needle = "UAI Relay app is installing an update" },
	}) do
		local f = companion()
		f.onSubmit = function() return f.reply({ error = item.error }, 503) end
		f.onGet = function() return f.reply({ error = "Unknown inference ID" }, 404) end
		local response = f.send()
		check("state refusal sends one POST and stops", f.submissions == 1 and response and response.status == 599 and response.terminal == true)
		check("state refusal explains companion action", has(response.body, item.needle) and has(response.body, "HTTP 503"))
		f.h.sched.advance(1); f.healthy(); f.close()
	end
end)

case("local capacity before native dispatch clears without ever double-dispatching inference", function()
	local f = companion()
	local relay = f.env.require("net/relay")
	local postAttempts, nativeDispatches, notices = 0, 0, 0
	local jobId, payloads = nil, {}
	local function busyCall(opts)
		if opts.url:find("/api/hello", 1, true) then
			return { ok = true, status = 200, headers = {},
				body = f.h.json.encode({ ok = true, server = "uai-relay", protocol = 2, instance = f.instance }) }
		end
		if opts.method == "DELETE" then return { ok = true, status = 200, body = '{"cancelled":true}', headers = {} } end
		if opts.method == "POST" then
			postAttempts = postAttempts + 1
			if postAttempts <= 12 then
				return nil, "capacity: native HTTP slots are busy; this call was not dispatched", 10, "terminal"
			end
			-- Native HTTP only fires after it actually dispatches a native call.
			nativeDispatches = nativeDispatches + 1
			if opts.onDispatch then opts.onDispatch() end
			local input = f.h.json.decode(opts.body)
			jobId = jobId or input.id
			payloads[#payloads + 1] = opts.body
			return { ok = true, status = 202, headers = {}, body = f.h.json.encode({ id = input.id, state = "completed",
				status = 200, body = "slot cleared answer", headers = {} }) }
		end
		return { ok = true, status = 200, headers = {}, body = f.h.json.encode({ id = jobId, state = "running" }) }
	end
	local spec = { url = "https://provider.fixture/v1/chat/completions", body = "{}", timeout = 90,
		onRetry = function() notices = notices + 1 end }
	local response = f.run(function() return relay.request(spec, { Authorization = "Bearer provider-key" }, busyCall) end, 20)
	check("slot contention cleared and answer returned", response ~= nil and response.status == 200 and response.body == "slot cleared answer")
	check("twelve pre-dispatch refusals happened before the one real dispatch", postAttempts == 13 and nativeDispatches == 1)
	check("notices stayed bounded during short contention", notices <= 1)
	f.healthy(); f.close()
end)

case("persistent undispatched local capacity fails with never-sent message and bounded notices", function()
	local f = companion()
	local relay = f.env.require("net/relay")
	local postAttempts, nativeDispatches, notices = 0, 0, 0
	local function busyCall(opts)
		if opts.url:find("/api/hello", 1, true) then
			return { ok = true, status = 200, headers = {},
				body = f.h.json.encode({ ok = true, server = "uai-relay", protocol = 2, instance = f.instance }) }
		end
		if opts.method == "DELETE" then return { ok = true, status = 200, body = '{"cancelled":true}', headers = {} } end
		if opts.method == "POST" then
			postAttempts = postAttempts + 1
			-- Never reached native dispatch: onDispatch is not called and native work is not started.
			return nil, "capacity: native HTTP slots are busy; this call was not dispatched for " .. f.token, 5, "terminal"
		end
		nativeDispatches = nativeDispatches + 1
		return { ok = true, status = 200, headers = {}, body = '{"id":"none","state":"running"}' }
	end
	local spec = { url = "https://provider.fixture/v1/chat/completions", body = "{}", timeout = 90,
		onRetry = function() notices = notices + 1 end }
	local response = f.run(function() return relay.request(spec, { Authorization = "Bearer provider-key" }, busyCall) end, 27)
	local body = response and response.body or ""
	check("persistent local capacity returns terminal 599", response ~= nil and response.status == 599 and response.terminal == true)
	check("many retries attempted locally with zero native dispatches", postAttempts > 10 and nativeDispatches == 0)
	check("never-sent cause and no-inference guarantee stated without token", has(body, "local HTTP connections stayed busy")
		and has(body, "No inference was sent") and not has(body, f.token))
	check("capacity notices bounded at two", notices <= 2)
	f.healthy(); f.close()
end)

case("nested 4xx error message is surfaced cleanly", function()
	local f = companion()
	f.onSubmit = function()
		return { StatusCode = 400, Body = f.h.json.encode({ error = { message = "request body exceeds the relay limit", code = "too_large" } }) }
	end
	f.onGet = function() return f.reply({ error = "Unknown inference ID" }, 404) end
	local response = f.send()
	check("4xx refusal surfaces nested error.message once", response and response.status == 599
		and has(response.body, "request body exceeds the relay limit") and f.submissions == 1 and f.deletes == 1)
	f.h.sched.advance(1); f.healthy(); f.close()
end)

suite.finish()
