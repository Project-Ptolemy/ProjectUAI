-- Native relay exchanges remain owned after their short Lua wait expires.
-- Synthetic executor continuations only; does not reproduce an Android crash.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Relay poll ownership")
local case, check = suite.case, suite.check

case("timed-out polls wait for the original native exchange before dispatching again", function()
	local f = F.new()
	local http, caps = f.env.require("net/http"), f.env.require("runtime/caps")
	local owner, calls = {}, 0
	caps.fn.request = function()
		calls = calls + 1
		if calls == 1 then f.h.sched.wait(12) end
		return { StatusCode = 200, Body = "answer " .. calls }
	end
	local response, why = f.run(function()
		return http.request({ url = "http://127.0.0.1:8790/poll", identity = "none", timeout = 1, nativeOwner = owner })
	end, 1.2)
	check("timeout retains native ownership", not response and why:find("deadline:", 1, true) and calls == 1 and http.workers() == 1)
	local blocked, blockedWhy = f.run(function()
		return http.request({ url = "http://127.0.0.1:8790/poll", identity = "none", timeout = 2, nativeOwner = owner })
	end, 2.2)
	check("another wait dispatches no duplicate poll", not blocked and blockedWhy:find("capacity:", 1, true) and calls == 1 and http.workers() == 1)
	local fresh = f.run(function()
		return http.request({ url = "http://127.0.0.1:8790/poll", identity = "none", timeout = 20, nativeOwner = owner })
	end, 12)
	check("native completion permits a fresh exchange and discards its stale result", fresh and fresh.body == "answer 2" and calls == 2)
	check("completed exchanges release both ownership and native capacity", owner.pending == nil and http.workers() == 0)
	f.healthy(); f.close()
end)

local function companion()
	local f = F.new()
	f.h.services.UserInputService.TouchEnabled, f.h.services.UserInputService.MouseEnabled = true, false
	f.token, f.instance = string.rep("a", 64), "poll-owner-fixture"
	f.submissions, f.polls, f.deletes = 0, 0, 0
	local http = f.env.require("net/http")
	f.link = f.env.require("net/relay_link")
	local function reply(value, status)
		return { StatusCode = status or 200, Body = f.h.json.encode(value) }
	end
	f.h.http.relay = function(request)
		if request.url:find("/api/hello", 1, true) then
			local response = reply({ ok = true, server = "uai-relay", protocol = 2, instance = f.instance,
				capabilities = { inference = { schema = 1, unlimited = true } } })
			response.delay = f.helloDelay
			return response
		elseif request.url:find("/api/status", 1, true) then
			return reply({ ok = true, server = "uai-relay", protocol = 2, instance = f.instance })
		elseif request.url:find("/api/pair", 1, true) then
			return reply({ ok = true, protocol = 2, instance = f.instance, token = f.token })
		elseif request.method == "DELETE" then
			f.deletes = f.deletes + 1
			f.deletedId = request.url:match("/api/inference/([^?]+)$")
			return reply({ cancelled = true })
		elseif request.method == "POST" then
			f.submissions = f.submissions + 1
			local input = f.h.json.decode(request.body)
			f.id = input.id
			f.submittedInstance = input.instance
			if f.onSubmit then return f.onSubmit(request) end
			return reply({ id = input.id, state = "running" }, 202)
		end
		f.polls = f.polls + 1
		return f.onPoll(request, f.polls)
	end
	f.h.http.handler = function() error("provider fallback is not allowed") end
	f.http = http
	f.onPoll = function()
		return reply({ id = f.id, state = "completed", status = 200, body = "finished" })
	end
	check("companion is authenticated", f.run(f.link.scan, 1))
	function f.send(stopped)
		return http.send({ url = "https://provider.fixture/v1/chat/completions", method = "POST", body = "{}", relay = true,
			aborted = stopped, attempts = 3 })
	end
	return f, reply
end

case("an oversized completed envelope stops unlimited polling after one response", function()
	local f, reply = companion()
	local providerBody = string.rep('"', f.http.limits.body / 2)
	f.onPoll = function()
		local response = reply({ id = f.id, state = "completed", status = 200, body = providerBody })
		check("a provider body within its budget can exceed the native envelope limit", #providerBody < f.http.limits.body and #response.Body > f.http.limits.body)
		return response
	end
	local response, why = f.run(function() return f.send() end, 3)
	check("the unusable result ends the relay with a bounded terminal failure", response and response.terminal and response.status == 599 and not why
		and response.body:find("response_limit:", 1, true) and #response.body < 400)
	check("the same job is cancelled once without a second poll or inference", f.polls == 1 and f.submissions == 1 and f.deletes == 1 and f.deletedId == f.id)
	f.h.sched.advance(20)
	check("no waiter or later poll survives the terminal envelope failure", f.http.workers() == 0 and f.http.relayWorkers() == 0 and f.polls == 1 and f.submissions == 1 and f.deletes == 1)
	f.healthy(); f.close()
end)

for _, stage in ipairs({ "submission", "poll" }) do
	for _, kind in ipairs({ "malformed", "malformed_stream" }) do
		case(stage .. " " .. kind .. " cannot trigger another exchange or provider replay", function()
			local f = companion()
			local function badReply()
				if kind == "malformed" then return { StatusCode = 200, Body = {} } end
				error("malformed_stream: private fixture failure " .. f.token, 0)
			end
			if stage == "submission" then f.onSubmit = badReply else f.onPoll = badReply end
			local response, why = f.run(function() return f.send() end, 3)
			check("invalid native response ends the request without exposing its raw error", response and response.terminal and response.status == 599 and not why
				and response.body:find("malformed:", 1, true) and not response.body:find(f.token, 1, true))
			check("cancellation targets the accepted identity once", f.submissions == 1 and f.deletes == 1 and f.deletedId == f.id and f.polls == (stage == "poll" and 1 or 0))
			f.h.sched.advance(20)
			check("terminal malformed response leaves no native or relay waiter", f.http.workers() == 0 and f.http.relayWorkers() == 0 and f.submissions == 1 and f.deletes == 1
				and f.polls == (stage == "poll" and 1 or 0))
			f.healthy(); f.close()
		end)
	end
end

case("unlimited thinking cannot accumulate overlapping stuck polls and Stop remains independent", function()
	local f, reply = companion()
	f.onPoll = function()
		f.h.sched.wait(60)
		return reply({ id = f.id, state = "completed", status = 200, body = "late discarded answer" })
	end
	local stopped, settled, response, why = false, false, nil, nil
	f.h.sched.spawn(function()
		response, why = f.send(function() return stopped end)
		settled = true
	end)
	f.h.sched.advance(40)
	check("one unfinished native poll owns the job after repeated short deadlines", not settled and f.polls == 1 and f.http.workers() == 1)
	check("one provider submission retains its relay waiter", f.submissions == 1 and f.http.relayWorkers() == 1)
	stopped = true; f.h.sched.advance(1)
	check("Stop settles the Lua request while its native poll remains alive", settled and not response and why == "aborted" and f.http.workers() == 1)
	check("cancellation bypasses the stuck poll and targets the same job once", f.deletes == 1 and f.submissions == 1 and f.http.relayWorkers() == 0)
	f.h.sched.advance(25)
	check("late completion releases the poll without reviving or replaying inference", f.http.workers() == 0 and not response and f.polls == 1 and f.submissions == 1)
	f.healthy(); f.close()
end)

case("a recovered poll keeps its original job and normal polling cadence", function()
	local f, reply = companion()
	f.onPoll = function(_, count)
		if count == 1 then
			f.h.sched.wait(12)
			return reply({ id = f.id, state = "running" })
		end
		return reply({ id = f.id, state = "completed", status = 200, body = "recovered answer" })
	end
	local response = f.run(function() return f.send() end, 16)
	check("poll recovery returns the authoritative result", response and response.ok and response.body == "recovered answer")
	check("recovery sends one fresh poll and no inference replay", f.polls == 2 and f.submissions == 1 and f.deletes == 0)
	check("recovery releases all request ownership", f.http.workers() == 0 and f.http.relayWorkers() == 0)
	f.healthy(); f.close()
end)

case("a replacement relay cannot receive a replay and discovery can catch up on the next request", function()
	local f, reply = companion()
	f.onPoll = function()
		f.instance = "replacement-relay"
		return reply({ error = "Unknown inference ID; do not resubmit" }, 404)
	end
	local response = f.run(function() return f.send() end, 3)
	check("the terminal error identifies the restart", response and response.terminal and response.status == 599
		and response.body:find("local relay restarted", 1, true))
	check("only the original instance received an inference and no cancellation is sent to its replacement",
		f.submissions == 1 and f.submittedInstance == "poll-owner-fixture" and f.polls == 1 and f.deletes == 0)
	check("the background probe has yet to see the replacement", f.link.status().instance == "poll-owner-fixture")

	f.onPoll = function()
		return reply({ id = f.id, state = "completed", status = 200, body = "new turn answer" })
	end
	f.h.sched.spawn(function() response = f.send() end)
	f.h.sched.advance(0.5)
	check("the new request submits to its fresh hello instance", f.submissions == 2 and f.submittedInstance == f.instance)
	check("discovery now verifies the same instance", f.run(f.link.scan, 0.5) and f.link.status().instance == f.instance)
	f.h.sched.advance(2)
	check("the accepted request survives discovery catching up", response and response.ok and response.body == "new turn answer"
		and f.submissions == 2 and f.polls == 2 and f.deletes == 0)
	f.healthy(); f.close()
end)

case("a missing receipt cannot leave unlimited inference waiting for the recovery hello", function()
	local f, reply = companion()
	f.onPoll = function()
		f.helloDelay = 12
		return reply({ error = "Unknown inference ID; do not resubmit" }, 404)
	end
	local response = f.run(function() return f.send() end, 7)
	check("the five-second recovery budget ends with a terminal result", response and response.terminal and response.status == 599
		and response.body:find("could not recover the result", 1, true))
	check("no poll overlaps the unfinished recovery hello", f.polls == 1 and f.submissions == 1 and f.http.relayWorkers() == 0
		and f.http.workers() == 1)
	check("an unconfirmed result releases the original job if it still exists", f.deletes == 1 and f.deletedId == f.id)
	f.h.sched.advance(8)
	check("a late hello releases its slot without restarting inference", f.http.workers() == 0 and f.polls == 1 and f.submissions == 1)
	f.healthy(); f.close()
end)

suite.finish()
