-- The bytes a provider caches: every request must begin with the previous one.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Prompt cache")
local check, case = suite.check, suite.case
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end

local function provider(f, preset, model, fields)
	local providers = f.env.require("provider/registry")
	local record = providers.blank(preset)
	record.model, record.models, record.apiKey, record.stream = model, { model }, "fixture-key", false
	for key, value in pairs(fields or {}) do record[key] = value end
	local saved, problems = providers.save(record)
	assert(saved, table.concat(type(problems) == "table" and problems or {}, ", "))
	assert(providers.setActive(record.id) ~= false)
	return record
end

-- A scripted Chat Completions server that asks for one tool per step.
local function agent(f, steps)
	local bodies, step = {}, 0
	f.h.http.handler = function(entry)
		local body = f.h.json.decode(entry.body)
		bodies[#bodies + 1] = { body = body, raw = entry.body, headers = entry.headers, url = entry.url }
		step = step + 1
		local action = steps[step]
		local message = { role = "assistant", content = "Done " .. step, reasoning_content = "Thought " .. step }
		if action then
			message.content = ""
			message.tool_calls = { { id = "call_" .. step, type = "function", ["function"] = {
				name = action.name, arguments = f.h.json.encode(action.args) } } }
		end
		return { StatusCode = 200, Body = f.h.json.encode({ model = "m", choices = { { message = message,
			finish_reason = action and "tool_calls" or "stop" } }, usage = { prompt_tokens = 10, completion_tokens = 2 } }) }
	end
	return bodies
end

local function appendOnly(f, bodies)
	local same = f.env.require("runtime/json_fragments").same
	for index = 2, #bodies do
		local before, after = bodies[index - 1].body, bodies[index].body
		if #after.messages <= #before.messages then return false, "request " .. index .. " did not grow" end
		for position, message in ipairs(before.messages) do
			if not same(message, after.messages[position]) then
				return false, string.format("request %d rewrote message %d (%s): %s", index, position, message.role,
					f.h.json.encode(after.messages[position]):sub(1, 300))
			end
		end
		if not same(before.tools, after.tools) then return false, "request " .. index .. " changed its tools" end
	end
	return true
end

case("a working DeepSeek conversation only ever appends to the previous request", function()
	local f = F.new(); f.tools({ "agentself", "skills", "fs" })
	provider(f, "deepseek", "deepseek-flash")
	local bodies = agent(f, {
		{ name = "todo_write", args = { items = { { text = "Inspect the dock", status = "active" } } } },
		{ name = "memory_write", args = { key = "dock", value = "Owner is the host" } },
		{ name = "todo_write", args = { items = { { text = "Inspect the dock", status = "done" }, { text = "Report", status = "active" } } } },
		false,
		{ name = "todo_write", args = { items = {} } },
	})
	local clock = os.time()
	f.h.sandbox.os = setmetatable({ date = function(format) return os.date(format, clock) end }, { __index = f.h.sandbox.os or os })
	local session = assert(f.env.require("agent/session").create({ ephemeral = true }))
	local loop, permissions = f.env.require("agent/loop"), f.env.require("runtime/config")
	f.run(function() return loop.run(session, "Fix the dock") end, 2)
	clock = clock + 3600
	permissions.set("permissions.mode", "ask")
	permissions.set("permissions.mode", "full")
	f.run(function() return loop.run(session, "And now the pier") end, 2)
	check("every step reached the provider (" .. #bodies .. ")", #bodies == 6)
	local ok, why = appendOnly(f, bodies)
	check("history, tools and system prompt are never rewritten: " .. tostring(why), ok)
	local first, last = bodies[1].body.messages, bodies[#bodies].body.messages
	check("moving facts are not in the system prompt", not has(first[1].content, "Players in server:")
		and not has(first[1].content, "Permission mode:") and not has(first[1].content, "\nDate:"))
	check("the first user message carries them", has(first[2].content, "Fix the dock\n\n<uai_context>")
		and has(first[2].content, "Permission mode: full") and has(first[2].content, "Date: "))
	check("a tool result announces only what changed", has(last[4].content, "Current task list:\n[>] Inspect the dock")
		and not has(last[4].content, "Permission mode") and not has(last[4].content, "Date: "))
	check("a new memory key is announced once", has(last[6].content, "\"dock\"") and not has(last[8].content, "Saved memory keys"))
	check("a cleared section says so", has(last[#last].content, "Current task list: empty."))
	check("the user's own text is stored without client state", session.ctx.messages[1].content == "Fix the dock")
	check("the tools are encoded in one fixed order", bodies[1].raw:match('"tools":(%b[])') == bodies[6].raw:match('"tools":(%b[])'))
	f.healthy(); f.close()
end)

case("live state survives a reload, compaction and rewinding", function()
	local f = F.new()
	local context = f.env.require("agent/context")
	local ctx = context.new()
	local sections = { { key = "date", text = "Date: one" }, { key = "tasks", none = "Current task list: empty." } }
	ctx.pushUser("First")
	check("an absent section stays silent", ctx.syncLive(sections) and #ctx.messages[1].live == 1)
	check("repeating the same state changes nothing", not ctx.syncLive(sections))
	local before = f.h.json.encode(ctx.wire("Rules"))
	local restored = context.new()
	assert(restored.restore(f.h.json.decode(f.h.json.encode(ctx.serialise()))))
	check("a reloaded conversation sends the same bytes", f.h.json.encode(restored.wire("Rules")) == before and not restored.syncLive(sections))
	ctx.pushAssistant({ content = "Reply" }); ctx.pushUser("Second")
	sections[1].text, sections[2].text = "Date: two", "Current task list:\n[ ] Pier"
	check("only the newest message changes", ctx.syncLive(sections) and ctx.messages[1].live[1].text == "Date: one" and #ctx.messages[3].live == 2)
	sections[2].text = nil
	check("a retry before new history updates the same block", ctx.syncLive(sections) and #ctx.messages[3].live == 2
		and ctx.messages[3].live[2].text == "Current task list: empty.")
	table.remove(ctx.messages, 3)
	ctx.pushUser("Third")
	check("dropped history is announced again", ctx.syncLive(sections) and ctx.messages[3].live[1].text == "Date: two")
	local rich = context.new()
	rich.push({ role = "user", content = { { type = "text", text = "Look" } } }); rich.syncLive(sections)
	local wired = rich.wire()[1]
	check("block content gains a block", #wired.content == 2 and wired.content[2].text:find("<uai_context>", 1, true) == 1
		and #rich.messages[1].content == 1 and wired.live == nil)
	local damaged = context.new()
	damaged.restore({ messages = { { role = "user", content = "x", live = { 1, { key = "a" }, { key = "b", text = "B" } } }, { role = "user", content = "y", live = "no" } } })
	check("damaged saved state is dropped", #damaged.messages[1].live == 1 and damaged.messages[2].live == nil)
	f.healthy(); f.close()
end)

case("each documented endpoint gets its own cache hint and no other does", function()
	local f = F.new()
	local providers, openai = f.env.require("provider/registry"), f.env.require("provider/openai")
	local request = { session = { id = "s_7" }, messages = { { role = "system", content = "Rules" }, { role = "user", content = "Go" } } }
	local function body(preset, model, params)
		local record = providers.blank(preset); record.model, record.params = model, params or {}
		return openai.buildBody(record, request), record
	end
	for _, preset in ipairs({ "xai", "mistral", "together", "fireworks", "moonshot" }) do
		check(preset .. " routes the conversation by key", body(preset, "fixture").prompt_cache_key == "uai-s_7")
	end
	for _, preset in ipairs({ "deepseek", "groq", "custom", "ollama", "cerebras", "zai" }) do
		local built = body(preset, "claude-fixture")
		check(preset .. " gets the plain request", built.prompt_cache_key == nil and built.session_id == nil and built.cache_control == nil)
	end
	local router = body("openrouter", "deepseek/deepseek-v4-flash")
	check("OpenRouter keeps one upstream provider", router.session_id == "uai-s_7" and router.cache_control == nil)
	check("OpenRouter Claude asks for caching", body("openrouter", "anthropic/claude-opus-5.6").cache_control.type == "ephemeral")
	local qwen = body("openrouter", "qwen/qwen3-max")
	check("OpenRouter Qwen marks its blocks", qwen.messages[1].content[1].cache_control.type == "ephemeral"
		and qwen.messages[2].content[1].cache_control.type == "ephemeral")
	check("Vercel and Requesty use their switches", body("vercel", "anthropic/claude-x").caching == "auto"
		and body("requesty", "claude-x").requesty.auto_cache == true)
	check("raw parameters win", body("openrouter", "anthropic/claude-x", { cache_control = false }).cache_control == nil
		and body("mistral", "m", { prompt_cache_key = "mine" }).prompt_cache_key == "mine")
	local refused, record = body("mistral", "m")
	local note, key = openai.repairForTest(refused, "Unknown parameter: prompt_cache_key")
	check("a refusal removes the hint", note and key == "prompt_cache" and refused.prompt_cache_key == nil)
	record.repairs, record.repairScope = { "prompt_cache" }, providers.compatibilityKey(record)
	check("and is remembered", openai.buildBody(record, request).prompt_cache_key == nil)
	f.healthy(); f.close()
end)

case("Claude behind a gateway is cached, and a refusal costs one retry", function()
	local f = F.new()
	local providers, adapter = f.env.require("provider/registry"), f.env.require("provider/anthropic")
	local record = providers.blank("custom")
	record.id, record.api, record.baseUrl, record.apiKey, record.model = "relay", "anthropic", "https://relay.fixture/v1", "k", "claude-opus-5-6"
	local tools = { { type = "function", ["function"] = { name = "look", description = "Look", parameters = { type = "object", properties = {} } } } }
	local request = { stream = false, attempts = 1, tools = tools, messages = { { role = "system", content = "Rules" }, { role = "user", content = "Go" },
		{ role = "assistant", content = "", toolCalls = { { id = "c", ["function"] = { name = "look", arguments = "{}" } } } },
		{ role = "tool", tool_call_id = "c", content = "Seen" } } }
	local bodies = {}
	f.h.http.handler = function(entry)
		bodies[#bodies + 1] = f.h.json.decode(entry.body)
		if #bodies == 2 then return { StatusCode = 400, Body = '{"error":{"message":"cache_control: Extra inputs are not permitted"}}' } end
		return { StatusCode = 200, Body = f.h.json.encode({ type = "message", content = { { type = "text", text = "Done" } }, stop_reason = "end_turn", usage = {} }) }
	end
	assert(f.run(function() return adapter.complete(record, request) end))
	local first = bodies[1]
	check("tools, system and the newest messages are marked", first.cache_control == nil and first.tools[1].cache_control
		and first.system[1].cache_control and first.messages[1].content[1].cache_control and first.messages[3].content[1].cache_control)
	check("nothing the client keeps was edited", tools[1].cache_control == nil and request.messages[2].content == "Go")
	assert(f.run(function() return adapter.complete(record, request) end))
	check("a refusing gateway gets the plain request", #bodies == 3 and not has(f.h.json.encode(bodies[3]), "cache_control"))
	assert(f.run(function() return adapter.complete(record, request) end))
	check("from then on at once", #bodies == 4 and not has(f.h.json.encode(bodies[4]), "cache_control"))
	f.healthy(); f.close()
end)

case("a conversation stays on one key while others spread out", function()
	local f = F.new()
	local providers = f.env.require("provider/registry")
	local record = providers.blank("deepseek"); record.id, record.apiKey = "pool", "one\ntwo\nthree"
	local a, b = { session = { id = "a" } }, { session = { id = "b" } }
	check("one account keeps the cache", providers.nextKey(record, a) == "one" and providers.nextKey(record, a) == "one")
	check("another conversation takes the next key", providers.nextKey(record, b) == "two" and providers.nextKey(record, a) == "one")
	check("requests without a conversation still rotate", providers.nextKey(record) == "three" and providers.nextKey(record) == "one")
	providers.cooldownKey(record, "one", 30)
	local moved = providers.nextKey(record, a)
	check("a cooling key moves the conversation once", moved ~= "one" and providers.nextKey(record, a) == moved)
	f.h.sched.advance(31)
	check("it does not move back and lose the new cache", providers.nextKey(record, a) == moved)
	f.healthy(); f.close()
end)

case("cached tokens are read from every documented usage shape", function()
	local f = F.new()
	local usage = f.env.require("agent/usage")
	local seen; usage.recorded:connect(function(delta) seen = delta.cached end)
	for label, report in pairs({
		DeepSeek = { prompt_tokens = 100, completion_tokens = 1, prompt_cache_hit_tokens = 64, prompt_cache_miss_tokens = 36 },
		Moonshot = { prompt_tokens = 100, completion_tokens = 1, cached_tokens = 64 },
		OpenAI = { prompt_tokens = 100, completion_tokens = 1, prompt_tokens_details = { cached_tokens = 64 } },
		Responses = { input_tokens = 100, output_tokens = 1, input_tokens_details = { cached_tokens = 64 } },
	}) do
		usage.record(report, "fixture"); check(label .. " cache reads are counted", seen == 64)
	end
	f.healthy(); f.close()
end)

suite.finish()
