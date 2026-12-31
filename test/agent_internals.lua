-- Agent runtime contracts: signed reasoning replay, prompt stability, preview and
-- budget accounting. Synthetic HTTP and schedulers only; no provider is contacted.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Agent internals")
local case, check = suite.case, suite.check
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local TOOLS = { { type = "function", ["function"] = { name = "fixture_inspect", description = "Inspect the fixture",
	parameters = { type = "object", properties = { target = { type = "string" } } } } } }

local function claude(model, baseUrl)
	local f = F.new()
	local registry = f.env.require("provider/registry")
	local record = registry.blank("anthropic-messages")
	record.id, record.label, record.model, record.apiKey, record.params = "claude", "Claude fixture", model or "claude-opus-5-6", "fixture-key", {}
	if baseUrl then record.baseUrl = baseUrl end
	return f, record, f.env.require("provider/anthropic")
end
local function events(f, list)
	local out = {}
	for _, event in ipairs(list) do out[#out + 1] = "data: " .. (type(event) == "string" and event or f.h.json.encode(event)) .. "\n\n" end
	return table.concat(out)
end
local function interleaved(f)
	return events(f, {
		{ type = "message_start", message = { id = "msg", model = "claude-opus-5-6", usage = { input_tokens = 9 } } },
		{ type = "content_block_start", index = 0, content_block = { type = "thinking", thinking = "" } },
		{ type = "content_block_delta", index = 0, delta = { type = "thinking_delta", thinking = "First" } },
		{ type = "content_block_delta", index = 0, delta = { type = "signature_delta", signature = "sig-one" } },
		{ type = "content_block_start", index = 1, content_block = { type = "text", text = "" } },
		{ type = "content_block_delta", index = 1, delta = { type = "text_delta", text = "Looking " } },
		{ type = "content_block_start", index = 2, content_block = { type = "thinking", thinking = "" } },
		{ type = "content_block_delta", index = 2, delta = { type = "signature_delta", signature = "sig-two" } },
		{ type = "content_block_start", index = 3, content_block = { type = "tool_use", name = "fixture_inspect", input = {} } },
		{ type = "content_block_delta", index = 3, delta = { type = "input_json_delta", partial_json = '{"zeta":{},"alpha":1.50}' } },
		{ type = "message_delta", delta = { stop_reason = "tool_use" }, usage = { output_tokens = 7 } },
		{ type = "message_stop" },
	})
end

case("streamed blocks keep their order and a call without an id stays answerable", function()
	local f, _, adapter = claude()
	local parsed = adapter.parseStream(interleaved(f))
	local kinds = {}
	for _, block in ipairs(parsed.raw) do kinds[#kinds + 1] = block.type end
	check("thinking, text, thinking and call return in order", table.concat(kinds, ",") == "thinking,text,thinking,tool_use")
	check("both signatures survive", parsed.raw[1].signature == "sig-one" and parsed.raw[3].signature == "sig-two")
	check("the joined reply is unchanged", parsed.content == "Looking ")
	local id = parsed.toolCalls[1].id
	check("an omitted id is the same in the call and its replay", type(id) == "string" and id ~= "" and parsed.raw[4].id == id)
	check("a second omitted id is different", adapter.parseStream(interleaved(f)).toolCalls[1].id ~= id)
	f.healthy(); f.close()
end)

case("replay sends tool input as written and keeps signatures on their own route", function()
	local f, record, adapter = claude()
	local ctx = f.env.require("agent/context").new()
	local parsed = adapter.parseStream(interleaved(f))
	parsed.rawScope = "anthropic"
	ctx.pushUser("Inspect"); ctx.pushAssistant(parsed); ctx.pushToolResult(parsed.toolCalls[1].id, "fixture_inspect", "Fine")
	local request = { messages = ctx.wire("Rules"), tools = TOOLS, maxTokens = 1024, stream = false }
	local body = f.env.require("runtime/util").encode(adapter.buildBody(record, request))
	check("nested empty objects, numbers and key order are untouched", has(body, '"input":{"zeta":{},"alpha":1.50}'))
	check("the issuing route gets its signatures", has(body, "sig-one") and has(body, "sig-two"))
	local other = f.env.require("runtime/util").copy(record)
	other.model = "claude-sonnet-5-6"
	local switched = f.env.require("runtime/util").encode(adapter.buildBody(other, request))
	check("Anthropic decides what another of its models can read", has(switched, "sig-one"))
	other.baseUrl = "https://gateway.fixture/v1"
	switched = f.env.require("runtime/util").encode(adapter.buildBody(other, request))
	check("another route gets the text and call only", not has(switched, "sig-one") and not has(switched, '"type":"thinking"')
		and has(switched, "Looking ") and has(switched, "tool_use"))
	f.healthy(); f.close()
end)

case("native requests mark reusable prefixes and tolerate changed history", function()
	local f, record, adapter = claude()
	local seen = {}
	f.h.http.handler = function(entry)
		seen[#seen + 1] = { body = f.h.json.decode(entry.body), headers = entry.headers }
		return { StatusCode = 200, Body = f.h.json.encode({ type = "message", content = { { type = "text", text = "Done" } }, stop_reason = "end_turn", usage = {} }) }
	end
	local request = { messages = { { role = "system", content = "Rules" }, { role = "user", content = "Go" } }, tools = TOOLS, maxTokens = 1024, stream = false }
	record.headers = { ["Anthropic-Beta"] = "fixture-beta" }
	assert(f.run(function() return adapter.complete(record, request) end))
	local body = seen[1].body
	check("tools, system and conversation each get a breakpoint", body.tools[1].cache_control.type == "ephemeral"
		and body.system[1].cache_control.type == "ephemeral" and body.system[1].text == "Rules" and body.cache_control.type == "ephemeral")
	check("the shared tool definition is not edited", TOOLS[1].cache_control == nil)
	check("stale reasoning is dropped rather than refused", body.thinking.block_binding.prefix_mismatch_behavior == "drop_block")
	local beta
	for key, value in pairs(seen[1].headers) do if key:lower() == "anthropic-beta" then beta = value end end
	check("the user's own beta header is kept", beta == "fixture-beta,thinking-binding-controls-2026-08-01")
	record.params = { cache_control = false }
	check("false turns caching off", adapter.buildBody(record, request).cache_control == nil and type(adapter.buildBody(record, request).system) == "string")
	record.params, record.model = {}, "claude-opus-4-6"
	check("models without the check are not sent its control", adapter.buildBody(record, request).thinking.block_binding == nil)
	f.healthy(); f.close()
	local g, gateway, compatible = claude("claude-opus-5-6", "https://gateway.fixture/v1")
	local marked = compatible.buildBody(gateway, request)
	check("a gateway serving Claude gets block markers, not the native controls", marked.cache_control == nil and marked.system[1].cache_control ~= nil
		and marked.tools[1].cache_control ~= nil and marked.thinking.block_binding == nil)
	gateway.params = { cache_control = false }
	local plain = compatible.buildBody(gateway, request)
	check("false gives it the plain request", plain.cache_control == nil and type(plain.system) == "string" and plain.tools[1].cache_control == nil)
	g.healthy(); g.close()
end)

case("an unverifiable signature costs one retry, not the conversation", function()
	local f, record, adapter = claude("claude-opus-5-6", "https://gateway.fixture/v1")
	local bodies = {}
	f.h.http.handler = function(entry)
		bodies[#bodies + 1] = entry.body
		if has(entry.body, "sig-one") then
			return { StatusCode = 400, Body = f.h.json.encode({ type = "error", error = { type = "invalid_request_error",
				message = "messages.1.content.0: Invalid `signature` in `thinking` block" } }) }
		end
		return { StatusCode = 200, Body = f.h.json.encode({ type = "message", content = { { type = "text", text = "Done" } }, stop_reason = "end_turn", usage = {} }) }
	end
	local ctx = f.env.require("agent/context").new()
	local parsed = adapter.parseStream(interleaved(f))
	ctx.pushUser("Inspect"); ctx.pushAssistant(parsed); ctx.pushToolResult(parsed.toolCalls[1].id, "fixture_inspect", "Fine")
	local function send() return f.run(function() return adapter.complete(record, { messages = ctx.wire("Rules"), tools = TOOLS, maxTokens = 1024, stream = false }) end, 2) end
	local result, why = send()
	check("the turn continues: " .. tostring(why), result and result.content == "Done" and #bodies == 2)
	check("the call and its result stay", has(bodies[2], "tool_use") and has(bodies[2], "tool_result") and not has(bodies[2], "sig-one"))
	check("later steps do not repeat the refusal", send() and #bodies == 3)
	f.healthy(); f.close()
end)

case("a turn's prompt does not move with the clock or the player list", function()
	local f = F.new()
	local prompt = f.env.require("agent/prompt")
	local now, players = "2026-12-28 10:00 UTC", { 1 }
	local realDate = f.h.sandbox.os.date
	f.h.sandbox.os.date = function(...) if (...) == "!%Y-%m-%d %H:%M UTC" then return now end return realDate(...) end
	f.env.players = { GetPlayers = function() return players end }
	local snapshot = {}
	local first = prompt.build({ tools = {}, snapshot = snapshot })
	now, players = "2026-12-28 10:01 UTC", { 1, 2 }
	check("later steps reuse the exact text", prompt.build({ tools = {}, snapshot = snapshot }) == first)
	local fresh = prompt.build({ tools = {}, snapshot = {} })
	check("a new turn reads both again", has(fresh, "10:01 UTC") and has(fresh, "Players in server: 2"))
	f.env.require("runtime/config").set("permissions.mode", "ask")
	check("a permission change still applies at once", prompt.build({ tools = {}, snapshot = snapshot }) ~= first)
	f.healthy(); f.close()
end)

case("one loop turn sends one prompt across a minute boundary", function()
	local f = F.new(); f.tools({})
	local now = "10:00 UTC"
	local realDate = f.h.sandbox.os.date
	f.h.sandbox.os.date = function(...) if (...) == "!%Y-%m-%d %H:%M UTC" then return now end return realDate(...) end
	assert(f.registry.register({ name = "fixture_read", risk = "read", group = "fixture", description = "Inspect",
		parameters = { type = "object", properties = {} }, run = function() now = "10:01 UTC"; return "Read" end }))
	local providers = f.env.require("provider/registry")
	local record = providers.blank("custom")
	record.label, record.model, record.baseUrl, record.apiKey = "Main", "fixture-model", "https://main.fixture/v1", "fixture-key"
	assert(providers.save(record)); providers.setActive(record.id)
	local session = assert(f.env.require("agent/session").create({ ephemeral = true }))
	local prompts, shown = {}, {}
	session.events:connect(function(event) shown[#shown + 1] = event.kind end)
	f.loaded["provider/chat"] = { contextOverflow = function() return false end, complete = function(_, request)
		prompts[#prompts + 1] = request.messages[1].content
		if #prompts <= 3 then
			return { content = "", reasoning = "", finish = "tool_calls", toolCalls = { { id = "call-" .. #prompts, type = "function",
				["function"] = { name = "fixture_read", arguments = "{}" } } } }
		end
		return { content = "Done", reasoning = "", toolCalls = {}, finish = "stop" }
	end }
	check("the turn finishes", f.run(function() return f.env.require("agent/loop").run(session, "Inspect") end, 2) == "Done")
	check("every step had the same system prompt", #prompts == 4 and prompts[1] == prompts[2] and prompts[1] == prompts[4])
	local calls, errors = 0, 0
	for _, kind in ipairs(shown) do
		if kind == "tool:call" then calls = calls + 1 elseif kind == "tool:error" then errors = errors + 1 end
	end
	check("a call refused as a repeat is shown", calls == 3 and errors == 1)
	f.healthy(); f.close()
end)

case("previews join only when drawn and stream budgets still hold", function()
	local f = F.new()
	local util, sse, stream = f.env.require("runtime/util"), f.env.require("net/sse"), f.env.require("agent/stream")
	local previews = {}
	local session = { emit = function(_, payload) previews[#previews + 1] = payload end }
	local handle = stream.new(session, "fixture", function() return false end)
	local encodes, encode = 0, util.encode
	util.encode = function(...) encodes = encodes + 1; return encode(...) end
	for index = 1, 200 do handle.feed(f.h.json.encode({ choices = { { delta = { content = "word" .. index .. " " } } } })) end
	f.h.sched.advance(0.3)
	check("no frame is encoded again to be measured", encodes == 0)
	util.encode = encode
	local last = previews[#previews]
	check("the preview holds the whole reply", last.text:sub(1, 6) == "word1 " and last.text:sub(-8) == "word200 " and #previews < 5)
	handle.feed({ choices = { { delta = { content = string.rep("é", 40000) } } } })
	f.h.sched.advance(0.3)
	last = previews[#previews]
	check("the preview limit is announced on a whole character", last.textLimited and #last.text <= stream.previewBytes
		and util.sanitise(last.text) == last.text)
	local assembler, prior = sse.assembler(), sse.limits.frame
	sse.limits.frame = 64
	check("an oversized decoded chunk is refused", not assembler.feedChunk({ choices = { { delta = { content = string.rep("x", 80) } } } }))
	sse.limits.frame = prior
	local cyclic = {}; cyclic.self = cyclic
	check("a cyclic chunk is refused", not sse.assembler().feedChunk(cyclic))
	local typed = sse.assembler(); typed.feedChunk({ id = 5, model = { "x" }, choices = {} })
	check("identity fields must be text", typed.result().id == nil and typed.result().model == nil)
	f.healthy(); f.close()
end)

local function workers(limit)
	local f = F.new()
	f.env.require("runtime/config").set("agent.subagentConcurrency", limit)
	local parent = f.env.require("agent/session").create({ title = "Parent" }); parent.busy = true
	local started, release = {}, false
	f.loaded["agent/loop"] = { run = function(child, text)
		started[#started + 1] = text
		while not release and not child.aborted() do f.h.sched.wait(0.5) end
		return "Report"
	end }
	return f, f.env.require("agent/subagent"), parent, started, function() release = true end
end

case("a queued background worker waits for its slot", function()
	local f, agents, parent, started, finish = workers(1)
	local first = assert(agents.start({ task = "long", parent = parent }))
	local second = assert(agents.start({ task = "queued", parent = parent }))
	f.h.sched.advance(120)
	check("it is still queued after two minutes", first.status == "running" and second.status == "queued" and #started == 1)
	finish(); f.h.sched.advance(2)
	check("it runs when the slot is released", second.status == "done" and #started == 2 and agents.live == 0)
	f.healthy(); f.close()
end)

case("a blocking dispatch that finds no slot says so", function()
	local f, agents, parent, started = workers(1)
	assert(agents.start({ task = "long", parent = parent })); f.h.sched.advance(0.3)
	local result, why = f.run(function() return agents.dispatch({ task = "blocking", parent = parent }) end, 60)
	local record = agents.records[#agents.records].task == "blocking" and agents.records[#agents.records] or agents.records[1]
	check("the reason is the slot, not a stop", result == nil and has(why, "No subagent slot became free") and not has(why, "stopped"))
	check("the record agrees", record.task == "blocking" and record.status == "failed" and record.report == why and #started == 1)
	f.healthy(); f.close()
end)

case("a persistent capture has no expiry", function()
	local f = F.new(); local s = f.h.sandbox
	local real = s.request
	local wrapper
	s.request = function(...) if wrapper then return wrapper(...) end return real(...) end
	s.hookfunction = function(fn, replacement)
		if fn == s.request then wrapper = replacement; return real end
		return fn
	end
	s.newcclosure, s.checkcaller = function(fn) return fn end, function() return true end
	f.tools({ "net_capture" })
	local result = f.dispatch("net_capture", { action = "start", mode = "http", persistent = true, duration = 1 })
	check("it starts without a deadline: " .. tostring(result.text), result.ok and f.env.require("runtime/net_capture").state().expiresAt == nil)
	f.h.sched.advance(400)
	check("it is still running", f.env.require("runtime/net_capture").status == "running")
	result = f.dispatch("net_capture", { action = "stop", session_id = "netcap:other" })
	check("another capture's stop is refused: " .. tostring(result.text), not result.ok and f.env.require("runtime/net_capture").status == "running")
	f.dispatch("net_capture", { action = "stop", session_id = f.env.require("runtime/net_capture").state().sessionId })
	check("its own stop goes through", f.env.require("runtime/net_capture").status == "stopped")
	f.healthy(); f.close()
end)

case("a result that cannot be encoded does not strand an MCP session", function()
	local f = F.new(); f.tools({})
	local cyclic = {}; cyclic.self = cyclic
	assert(f.registry.register({ name = "fixture_cycle", risk = "read", group = "fixture", description = "Return a cycle",
		parameters = { type = "object", properties = {} }, run = function() return { text = "Read", data = cyclic } end }))
	local mcp, encode = f.env.require("net/mcp"), f.env.require("runtime/util").encode
	f.env.require("runtime/util").encode = function(value)
		if value == cyclic then error("cyclic table", 0) end
		return encode(value)
	end
	local function call(id)
		return f.run(function() return mcp.run({ type = "mcp:call", mcpSessionId = "harness-one", callId = id, name = "fixture_cycle", arguments = {} }) end, 2)
	end
	local first = call("one")
	check("the text is returned without the data", first and first.text ~= "" and first.data == nil)
	check("the session accepts another call", call("two") ~= nil)
	f.env.require("runtime/util").encode = encode
	f.healthy(); f.close()
end)

case("limits and figures are read without surprises", function()
	local f = F.new()
	local openai, util = f.env.require("provider/openai"), f.env.require("runtime/util")
	check("grouped limits are read whole", openai.ceilingFromMessage("max_tokens: 2000000 > 1,048,576", 2000000) == 1048576)
	check("a single group is read too", openai.ceilingFromMessage("this model allows 64,000 tokens", 128000) == 64000)
	check("millions do not print as thousands", util.formatCompact(999960) == "1M" and util.formatCompact(999940) == "999.9K")
	check("a minute does not print as sixty seconds", util.formatDuration(59999) == "1m 0s" and util.formatDuration(59900) == "59.9s")
	check("long times use hours and days", util.formatDuration(3599999) == "59m 59s" and util.formatDuration(3600000) == "1h 0m"
		and util.formatDuration(87192000) == "1d 0h" and util.formatDuration(9000000) == "2h 30m")
	check("impossible figures do not raise", util.formatNumber(0 / 0) == "0" and util.formatDuration(math.huge) == "0ms" and util.formatCompact(math.huge) == "0")
	f.healthy(); f.close()
end)

case("restoring reads each saved conversation once", function()
	local f = F.new(); local fsx = f.env.require("runtime/fsx")
	local sessions = f.env.require("agent/session")
	for index = 1, 3 do
		assert(fsx.write("sessions/thread_" .. index .. ".json", f.h.json.encode({ id = "thread_" .. index, title = "Saved " .. index,
			updatedAt = index, context = { messages = { { role = "user", content = "Hello" } } } })))
	end
	local reads, read = 0, fsx.read
	fsx.read = function(path, ...) if path:find("sessions/", 1, true) then reads = reads + 1 end return read(path, ...) end
	check("all three return", sessions.restore() == 3 and sessions.threads.thread_2.title == "Saved 2")
	check("each file is read once: " .. reads, reads == 3)
	f.healthy(); f.close()
end)

case("replacing a prompt refreshes a connected browser", function()
	local h = require("env").new()
	local snapshots = {}
	h.http.handler = function(entry)
		if entry.url:find("/api/agent/inbox", 1, true) then return { StatusCode = 200, Body = '{"commands":[]}', delay = 1 } end
		if entry.url:find("/api/agent/events", 1, true) then
			local body = h.json.decode(entry.body)
			if body.snapshot then snapshots[#snapshots + 1] = body.snapshot end
			return { StatusCode = 204, Body = "" }
		end
		return { StatusCode = 404, Body = "{}" }
	end
	local app = assert(h.boot()); require("password_fixture")(h, app); h.settle(0.2)
	require("automatic_bridge_fixture").connect(h, app); h.settle(1)
	local before = #snapshots
	app.env.require("agent/session").current().emit("rewound", { from = "fixture" }); h.settle(1)
	check("the browser gets what is left", before > 0 and #snapshots == before + 1)
	for _, line in ipairs(h.console.warnings) do check("no handler failed", not line:find("handler failed", 1, true)) end
	app.destroy()
end)

case("a cleared conversation can be named again", function()
	local f = F.new(); local sessions = f.env.require("agent/session")
	local session = assert(sessions.newThread())
	session.rename("Old subject"); session.clear()
	check("the name leaves with its messages", session.title == "New chat" and not session.named)
	check("the agent may name what follows", session.renameByAgent("New subject") ~= false and session.title == "New subject")
	local util = f.env.require("runtime/util")
	check("irregular plurals read correctly", util.pluralise(3, "direct child") == "3 direct children" and util.pluralise(2, "memory entry") == "2 memory entries"
		and util.pluralise(2, "API key") == "2 API keys" and util.pluralise(1, "child") == "1 child")
	f.healthy(); f.close()
end)

case("argument names the tool does not have are settled or reported", function()
	local f = F.new(); f.tools({}); local schema = f.env.require("agent/schema")
	local shape = { type = "object", properties = { instance_id = { type = "string" }, limit = { type = "integer" }, free = { type = "object", properties = {} },
		row = { type = "object", properties = { new_text = { type = "string" } } } }, required = { "instance_id" } }
	local value, errors, _, unknown = schema.validate(shape, { instanceId = "a", Limit = "3", row = { newText = "x", colour = 1 }, free = { any = 1 } })
	check("another spelling of the same letters is read", #errors == 0 and value.instance_id == "a" and value.instanceId == nil and value.limit == 3 and value.row.new_text == "x")
	check("an undeclared nested name is listed with its path", #unknown == 1 and unknown[1] == "row.colour" and value.free.any == 1)
	value, errors, _, unknown = schema.validate(shape, { instance_id = "a", instanceId = "b" })
	check("a declared value is never replaced", value.instance_id == "a" and unknown[1] == "instanceId")
	_, _, _, unknown = schema.validate({ type = "object", properties = {} }, { text = "x" })
	check("a blank field list is left alone", #unknown == 0)
	_, _, _, unknown = schema.validate({ type = "object", properties = f.env.require("runtime/util").emptyObject() }, { text = "x" })
	check("a tool marked as taking nothing reports it", unknown[1] == "text")
	local got
	f.registry.register({ name = "fixture_names", group = "fs", risk = "read", description = "Read the fixture", parameters = shape,
		run = function(args) got = args; return "read" end })
	local result = f.dispatch("fixture_names", { instance_id = "a", depth = 4 })
	check("the call still runs", result.ok and got.instance_id == "a")
	check("the model is told what was ignored and what is accepted: " .. tostring(result.text),
		has(result.modelText or result.text, "Ignored unknown argument depth. Accepted: free, instance_id, limit, row."))
	result = f.dispatch("fixture_names", { target = "a" })
	check("a refusal names it too: " .. tostring(result.text), not result.ok and has(result.text, "instance_id is required") and has(result.text, "unknown argument target"))
	f.healthy(); f.close()
end)

case("shared parameters explain themselves to the model", function()
	local f = F.new(); f.tools({ "coding", "net_capture" })
	local tool = f.registry.tools.code_read.parameters.properties
	check("a bare page offset has a meaning", has(tool.offset.description, "nextOffset"))
	local own = f.registry.tools.net_capture.parameters.properties
	check("a tool's own words are kept", has(own.session_id.description, "refuse if another capture"))
	f.healthy(); f.close()
end)

case("lists sent as JSON text are read as lists", function()
	local f = F.new(); local schema = f.env.require("agent/schema")
	local shape = { type = "object", properties = {
		edits = { type = "array", minItems = 1, items = { type = "object", properties = { old = { type = "string" } }, required = { "old" } } },
		names = { type = "array", items = { type = "string" } }, options = { type = "object", properties = { depth = { type = "integer" } } },
	} }
	local value, errors = schema.validate(shape, { edits = '[{"old":"a"},{"old":"b"}]', names = '["x","y"]', options = '{"depth":"2"}' })
	check("nested values are decoded and checked", #errors == 0 and value.edits[2].old == "b" and value.names[2] == "y" and value.options.depth == 2)
	value, errors = schema.validate(shape, { names = "[draft] plan" })
	check("other text stays one entry", #errors == 0 and value.names[1] == "[draft] plan")
	value, errors = schema.validate(shape, { edits = '[{"new":"a"}]' })
	check("a decoded list still has to fit", #errors == 1 and has(errors[1], "old is required"))
	local choice = { type = "object", properties = { method = { type = "string", enum = { "GET", "POST" } }, mode = { type = "string", enum = { "select_all", "Reset", "reset" } } } }
	local notes
	value, errors, notes = schema.validate(choice, { method = "get", mode = "selectAll" })
	check("an option in another letter case is that option", #errors == 0 and value.method == "GET" and value.mode == "select_all" and #notes == 2)
	value, errors = schema.validate(choice, { method = "fetch", mode = "RESET" })
	check("an unknown or doubtful one is refused", #errors == 2 and value.method == "fetch" and value.mode == "RESET")
	f.healthy(); f.close()
end)

case("a broken search pattern is refused before it runs", function()
	local f = F.new(); local util, text = f.env.require("runtime/util"), f.env.require("runtime/code_text")
	for _, bad in ipairs({ "a[", "a%", "(a", "a)", "%1", "x%b(", "%f(", "[%]" }) do
		local found, why = text.search("aaa x(1)", bad, { pattern = true })
		check("refuses " .. bad, found == nil and why == "Invalid Lua pattern")
	end
	for _, good in ipairs({ "", "^a+$", "[]]", "[^%]]", "(a)%1", "%b()", "%f[%w]%w+", "()a" }) do check("accepts " .. good, util.validPattern(good)) end
	check("a literal bracket is only text", #text.search("a[1]", "a[", {}).items == 1)
	f.healthy(); f.close()
end)
case("a damaged tool call cannot spoil the rest of a conversation", function()
	local f = F.new(); local calls, json = f.env.require("provider/tool_calls"), f.h.json
	local function call(id, name, arguments) return { id = id, type = "function", ["function"] = { name = name, arguments = arguments } } end
	local sound = '{"b":{}, "a":1}'
	local list = { call("same", "file_read", sound), call("same", "run_luau", '{"code":"print('), call("", "", ""),
		call("d", "file_read<|channel|>json", '{"path":"a.txt",}'), call("e", "todo_write", "null") }
	local result = calls.settle({ toolCalls = list, raw = {
		{ type = "text", text = "Working" }, { type = "tool_use", id = "same", name = "file_read", input = { a = 1 } },
		{ type = "tool_use", id = "same", name = "run_luau", input = {} }, { type = "tool_use", id = "", name = "", input = {} },
		{ type = "tool_use", id = "d", name = "file_read<|channel|>json", input = {} }, { type = "tool_use", id = "e", name = "todo_write", input = {} } } })
	local message = { role = "assistant", content = "", toolCalls = list }
	local seen, unique = {}, true
	for _, item in ipairs(list) do unique = unique and item.id ~= "" and not seen[item.id]; seen[item.id] = true end
	check("every call has its own id and the first keeps its own", unique and list[1].id == "same")
	check("a provider copy uses the same ids", result.raw[2].id == "same" and result.raw[3].id == list[2].id and result.raw[4].id == list[3].id)
	local wire = f.env.require("provider/openai").wireMessages({ message })[1].tool_calls
	check("a sound call is replayed byte for byte", wire[1]["function"].arguments == sound and wire[1]["function"].name == "file_read")
	check("cut-off, empty and null arguments become an empty object", wire[2]["function"].arguments == "{}"
		and wire[3]["function"].arguments == "{}" and wire[5]["function"].arguments == "{}")
	check("repaired arguments are replayed as they ran", json.decode(wire[4]["function"].arguments).path == "a.txt")
	check("names hold only what a provider accepts", wire[3]["function"].name == "unnamed_tool" and wire[4]["function"].name == "file_read_channel_json")
	check("the tool still sees what the model wrote", list[2]["function"].arguments == '{"code":"print(')
	for _, saved in ipairs({ message, { role = "assistant", content = "", toolCalls = list, raw = result.raw } }) do
		local blocks = f.env.require("provider/anthropic").wireMessages({ { role = "user", content = "Go" }, saved })[2].content
		local good = true
		for _, block in ipairs(blocks) do if block.type == "tool_use" then good = good and block.name:find("^[%w_]+$") ~= nil and seen[block.id] end end
		check("Anthropic history is accepted too", good)
	end
	local old = f.env.require("provider/openai").wireMessages({ { role = "assistant", toolCalls = { call("x", "run_luau", '{"code":"pri') } } })
	check("an older saved conversation is repaired on the way out", old[1].tool_calls[1]["function"].arguments == "{}")
	f.close()
end)
case("search ignores case in the languages of the interface", function()
	local f = F.new(); local util, search = f.env.require("runtime/util"), f.env.require("runtime/search")
	for upper, lower in pairs({ ["НАСТРОЙКИ Ё"] = "настройки ё", ["ÜBERBLICK ÇÉ"] = "überblick çé", ["ŁÓDŹ ŻŚĆ"] = "łódź żść",
		["ĐĂNG KÝ ƯỚC ẤN"] = "đăng ký ước ấn", ["ŞĞ"] = "şğ", ["ABC 123"] = "abc 123", ["設定 ㄱ × ÷ ß 😀"] = "設定 ㄱ × ÷ ß 😀" }) do
		check(upper .. " and " .. lower .. " are the same", util.lower(upper) == lower and util.lower(lower) == lower and util.lower(util.upper(upper)) == lower and #lower == #upper)
		check(lower .. " is found", util.matches(upper, lower) and search.compile(lower)(upper) ~= nil)
	end
	check("name patterns fold too, and keep their classes", ("дверь 1"):find(util.lowerPattern("^ДВЕРЬ%S?%s%d$")) == 1)
	local found = f.env.require("runtime/code_text").search("local x = 'ПРИВЕТ'", "привет", { caseSensitive = false })
	check("find in code matches either case", found.total == 1 and found.items[1].first == 12 and found.items[1].last == 23)
	local first, last = search.locate("The НАСТРОЙКИ page", "настройки")
	check("the place in the text is exact", first == 5 and last == 22)
	check("the message outline filters the same way",
		#f.env.require("runtime/conversation_outline").filter({ { text = "Сделай ДВЕРЬ", reply = "" }, { text = "Other", reply = "" } }, "дверь") == 1)
	check("curly quotation marks make a phrase", search.compile("“door key”")("the door key") ~= nil and search.compile("“door key”")("key to the door") == nil)
	f.close()
end)
suite.finish()
