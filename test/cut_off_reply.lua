-- Replies cut off before their completion marker, through the real agent loop and
-- Chat Completions adapter. Synthetic provider bodies; never sends network requests.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Cut-off replies")
local case, check = suite.case, suite.check
local function has(value, part) return tostring(value):find(part, 1, true) ~= nil end

local function fixture(replies)
	local f = F.new(); f.ran = 0
	f.tools({})
	assert(f.registry.register({ name = "fixture_action", group = "fixture", risk = "read", description = "Fixture action",
		parameters = { type = "object", properties = {} },
		run = function() f.ran = f.ran + 1; return "Action finished" end }))
	local providers = f.env.require("provider/registry")
	f.env.require("runtime/config").set("agent.fallback", true)
	for index, name in ipairs({ "Primary", "Fallback" }) do
		local record = providers.blank("custom")
		record.label, record.model, record.models = name, "cut-model", { "cut-model" }
		record.baseUrl, record.apiKey, record.order = "https://" .. name:lower() .. ".fixture/v1", "fixture-cut-key", index
		assert(providers.save(record)); if index == 1 then providers.setActive(record.id) end
	end
	f.sent, f.events = {}, {}
	f.env.require("net/http").send = function(spec)
		f.sent[#f.sent + 1] = spec
		local reply = replies[math.min(#f.sent, #replies)]
		if type(reply) == "function" then return reply(f) end
		if reply.error then return nil, reply.error end
		return { ok = true, status = 200, headers = {}, body = reply.body, ms = 60000 }
	end
	f.session = assert(f.env.require("agent/session").create({ ephemeral = true }))
	f.session.events:connect(function(event) f.events[#f.events + 1] = event end)
	function f.of(kind)
		local out = {}
		for _, event in ipairs(f.events) do if event.kind == kind then out[#out + 1] = event end end
		return out
	end
	function f.ask() return f.run(function() return f.env.require("agent/loop").run(f.session, "Build it") end, 10) end
	return f
end
local CALL = [[data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call-a","function":{"name":"fixture_action","arguments":"{}"}}]}}]}]] .. "\n\n"
local TEXT = [[data: {"choices":[{"delta":{"content":"All done"}}]}]] .. "\n\n"
local DONE = "data: [DONE]\n\n"

case("a cut-off tool call never runs and the next request asks for less", function()
	local f = fixture({ { body = CALL }, { body = CALL .. DONE }, { body = TEXT .. DONE } })
	check("the turn finishes by itself", f.ask() == "All done")
	check("only the complete call ran", f.ran == 1 and #f.sent == 3)
	local first, second = f.sent[1].body, f.sent[2].body
	check("the retry carries the reason once", not has(first, "cut off your reply") and has(second, "cut off your reply")
		and has(second, "none of its tool calls ran"))
	local at = assert(second:find("Step 1, attempt 1", 1, true))
	check("the note does not repeat on later steps", select(2, f.sent[3].body:gsub("cut off your reply", "")) == 1 and at > 0)
	local retry = f.of("request:retry")
	check("the wait explains itself", #retry == 1 and has(retry[1].reason, "1m 0s") and has(retry[1].reason, "KB received")
		and retry[1].attempt == 2 and retry[1].attempts == 3)
	check("a recovered turn reports no error", #f.of("error") == 0)
	check("a cut-off reply does not switch providers", #f.of("provider:switch") == 0)
	f.healthy(); f.close()
end)

case("repeated cut-offs stop after three tries and say when each stopped", function()
	local f = fixture({ { body = TEXT } }); f.ask()
	local errors = f.of("error")
	check("requests are bounded", #f.sent == 3 and #errors == 1)
	check("the error keeps its cause and adds the measurements", has(errors[1].message, "missing [DONE] or finish_reason")
		and has(errors[1].message, "UAI tried 3 times; the last reply stopped after 1m 0s with"))
	check("each attempt is told apart", has(f.sent[3].body, "Step 1, attempt 2") and not has(f.sent[3].body, "Step 1, attempt 1"))
	f.healthy(); f.close()
end)

case("other terminal failures are never sent again", function()
	for _, reply in ipairs({
		{ error = "deadline: transport outcome is unknown; automatic retry is disabled" },
		{ body = "data: {broken\n\n" },
		{ body = [[data: {"error":{"message":"Provider stopped this request"}}]] .. "\n\n" },
		{ body = [[event: message_start]] .. "\n" .. [[data: {"type":"message_start","message":{}}]] .. "\n\n" },
	}) do
		local f = fixture({ reply }); f.ask()
		check("one request only", #f.sent == 1 and #f.of("error") == 1 and #f.of("request:retry") == 0)
		f.healthy(); f.close()
	end
end)

case("Stop during a cut-off reply sends nothing more", function()
	local f = fixture({ function(f) f.session.abort(); return { ok = true, status = 200, headers = {}, body = TEXT, ms = 1000 } end })
	f.ask()
	check("the stopped turn is not retried", #f.sent == 1 and #f.of("request:retry") == 0)
	f.healthy(); f.close()
end)

suite.finish()
