-- Native Claude 5.2 protocol restrictions from the November 14 model references.
-- Synthetic HTTP only: no account, server, model inference or executor is used.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Current Anthropic models")
local case, check = suite.case, suite.check
local MODELS = { "claude-fable-5-2", "claude-mythos-5-2" }
local TOOLS = { { type = "function", ["function"] = { name = "fixture_inspect",
	description = "Inspect the fixture", parameters = { type = "object", properties = {} } } } }
local function fixture(model)
	local f = F.new()
	local registry = f.env.require("provider/registry")
	local record = registry.blank("anthropic-messages")
	record.id, record.label, record.model, record.apiKey = "current-claude", "Current Claude fixture", model, "fixture-key"
	record.params = {}
	return f, record, f.env.require("provider/anthropic")
end
local function request()
	return { messages = { { role = "user", content = "Inspect the current state." } },
		tools = TOOLS, maxTokens = 1024, stream = false }
end
local function complete(f, adapter, record, req)
	return f.run(function() return adapter.complete(record, req) end)
end
local function reply(f, record)
	return { StatusCode = 200, Body = f.h.json.encode({ type = "message", id = "fixture-result",
		model = record.model, role = "assistant", content = { { type = "text", text = "Inspected." } },
		stop_reason = "end_turn", usage = { input_tokens = 32, output_tokens = 4 } }) }
end

case("native models keep adaptive thinking with valid automatic and disabled tools", function()
	for _, model in ipairs(MODELS) do
		local f, record, adapter = fixture(model)
		local config, bodies = f.env.require("runtime/config"), {}
		f.h.http.handler = function(entry)
			check("uses the native Messages route", entry.url == "https://api.anthropic.com/v1/messages")
			bodies[#bodies + 1] = f.h.json.decode(entry.body)
			return reply(f, record)
		end
		local req = request(); req.toolChoice = "auto"
		local result, why = complete(f, adapter, record, req)
		check("valid automatic request succeeds: " .. tostring(why), result and result.content == "Inspected.")
		config.set("ui.showReasoning", false)
		req.toolChoice = "none"
		check("valid none request succeeds", complete(f, adapter, record, req) ~= nil)
		check("keeps tools and automatic thinking", bodies[1].tool_choice.type == "auto"
			and bodies[1].thinking.type == "adaptive" and bodies[1].thinking.display == "summarized" and #bodies[1].tools == 1)
		check("hidden summaries do not disable thinking", bodies[2].tool_choice.type == "none"
			and bodies[2].thinking.type == "adaptive" and bodies[2].thinking.display == "omitted")
		check("unsupported sampling stays omitted", bodies[1].temperature == nil and bodies[1].top_p == nil and bodies[1].top_k == nil)
		check("only intended requests dispatch", f.h.http.requestCount == 2)
		f.healthy(); f.close()
	end
end)

case("incompatible raw thinking settings fail before native dispatch", function()
	for _, model in ipairs(MODELS) do
		local f, record, adapter = fixture(model)
		for _, invalid in ipairs({ false, { type = "disabled" }, { type = "enabled", budget_tokens = 100 },
			{ type = "adaptive", budget_tokens = 100 } }) do
			local req = request(); req.extra = { thinking = invalid }
			local result, why = complete(f, adapter, record, req)
			check("invalid thinking is an actionable preparation failure", result == nil
				and tostring(why):find("requires adaptive thinking", 1, true) ~= nil)
		end
		check("rejects before sending or retrying", f.h.http.requestCount == 0)
		f.healthy(); f.close()
	end
end)

case("both raw and abstract forced choices fail without reinterpreting the request", function()
	for _, model in ipairs(MODELS) do
		local f, record, adapter = fixture(model)
		for _, choice in ipairs({ { type = "any" }, { type = "tool", name = "fixture_inspect" }, "auto" }) do
			record.params.tool_choice = choice
			local result, why = complete(f, adapter, record, request())
			check("unsupported raw choice is refused", result == nil and tostring(why):find("only auto or none", 1, true) ~= nil)
		end
		record.params.tool_choice = nil
		for _, choice in ipairs({ "required", { type = "function", ["function"] = { name = "fixture_inspect" } } }) do
			local req = request(); req.toolChoice = choice
			local result, why = complete(f, adapter, record, req)
			check("explicit force is refused rather than ignored", result == nil and tostring(why):find("forced tool use", 1, true) ~= nil)
		end
		check("forced choices dispatch no inference", f.h.http.requestCount == 0)
		f.healthy(); f.close()
	end
end)

case("final compatible raw overrides retain their precedence and bytes", function()
	local f, record, adapter = fixture(MODELS[1])
	record.params = { thinking = { type = "disabled" }, tool_choice = { type = "any" } }
	local req = request()
	req.toolChoice = "required"
	req.extra = { thinking = { type = "adaptive", display = "omitted" }, tool_choice = { type = "none" } }
	local body = adapter.buildBody(record, req)
	check("compatible final settings win", body.thinking.type == "adaptive" and body.thinking.display == "omitted" and body.tool_choice.type == "none")
	check("source provider and request settings stay unchanged", record.params.thinking.type == "disabled"
		and record.params.tool_choice.type == "any" and req.toolChoice == "required" and req.extra.tool_choice.type == "none")
	f.healthy(); f.close()
end)

case("native guards do not attach to custom endpoints or older model identities", function()
	for _, row in ipairs({
		{ "https://fixture.test/v1", MODELS[1] },
		{ "https://api.anthropic.com/custom/v1", MODELS[1] },
		{ "https://api.anthropic.com:8443/v1", MODELS[2] },
		{ "https://api.anthropic.com/v1", "claude-opus-4-6" },
		{ "https://api.anthropic.com/v1", "claude-fable-5.2" },
	}) do
		local f, record, adapter = fixture(row[2]); record.baseUrl = row[1]
		record.params.thinking = { type = "disabled" }
		local req = request(); req.toolChoice = "required"
		local body = adapter.buildBody(record, req)
		check("retains explicit nonnative or older model settings", body.thinking.type == "disabled" and body.tool_choice.type == "any")
		local named = { type = "function", ["function"] = { name = "fixture_inspect" } }
		req.toolChoice = named
		body = adapter.buildBody(record, req)
		check("translates named choice without mutating its source", body.tool_choice.type == "tool"
			and body.tool_choice.name == "fixture_inspect" and named.type == "function" and named["function"].name == "fixture_inspect")
		f.healthy(); f.close()
	end
end)

case("Claude 5.6 native models enforce adaptive thinking and auto/none tool choice", function()
	for _, model in ipairs({ "claude-opus-5-6", "claude-sonnet-5-6" }) do
		local f, record, adapter = fixture(model)
		local bodies = {}
		f.h.http.handler = function(entry)
			bodies[#bodies + 1] = f.h.json.decode(entry.body)
			return reply(f, record)
		end
		local req = request(); req.toolChoice = "auto"; req.temperature = 0.7; req.effort = "medium"
		local result, why = complete(f, adapter, record, req)
		check("5.6 native request succeeds: " .. tostring(why), result ~= nil and result.content == "Inspected.")
		check("5.6 omits sampling and keeps adaptive thinking with medium effort", bodies[1].temperature == nil and bodies[1].top_p == nil
			and bodies[1].top_k == nil and bodies[1].thinking.type == "adaptive" and bodies[1].output_config.effort == "medium"
			and f.env.require("provider/traits").defaultEffort(model) == "medium")
		for _, invalid in ipairs({ false, { type = "disabled" }, { type = "between_tools" }, { type = "enabled", budget_tokens = 100 } }) do
			local bad = request(); bad.extra = { thinking = invalid }
			local r = complete(f, adapter, record, bad)
			check("5.6 rejects non-adaptive thinking override before dispatch", r == nil)
		end
		for _, choice in ipairs({ "required", { type = "function", ["function"] = { name = "fixture_inspect" } } }) do
			local bad = request(); bad.toolChoice = choice
			local r, reason = complete(f, adapter, record, bad)
			check("5.6 rejects forced tool choice before dispatch", r == nil and tostring(reason):find("forced tool use", 1, true) ~= nil)
		end
		check("5.6 invalid settings dispatch zero HTTP requests", f.h.http.requestCount == 1)
		f.healthy(); f.close()
	end
end)

case("a blank text block is not sent back", function()
	local f, _, adapter = fixture("claude-opus-5-6")
	local wired = adapter.wireMessages({ { role = "user", content = "Look" }, { role = "assistant", content = "",
		raw = { { type = "text", text = "\n\n" }, { type = "tool_use", id = "t1", name = "fixture_inspect", input = {} } },
		toolCalls = { { id = "t1", ["function"] = { name = "fixture_inspect", arguments = "{}" } } } },
		{ role = "tool", tool_call_id = "t1", content = "ok" } })
	check("only the call is replayed", #wired == 3 and #wired[2].content == 1 and wired[2].content[1].type == "tool_use")
	f.healthy(); f.close()
end)

case("a prompt that leaves less room than the reply asks for the reply that fits", function()
	local f, record, adapter = fixture("claude-sonnet-4-5-20250929")
	local sent = {}
	f.h.http.handler = function(entry)
		sent[#sent + 1] = f.h.json.decode(entry.body).max_tokens
		if #sent > 1 then return reply(f, record) end
		return { StatusCode = 400, Body = f.h.json.encode({ type = "error", error = { type = "invalid_request_error",
			message = "input length and `max_tokens` exceed context limit: 188240 + 21333 > 200000, decrease input length or `max_tokens` and try again" } }) }
	end
	local req = request(); req.maxTokens = 21333
	local result, why = complete(f, adapter, record, req)
	check("the same prompt is answered: " .. tostring(why), result and result.content == "Inspected.")
	check("with exactly the room that was left", #sent == 2 and sent[1] == 21333 and sent[2] == 11760)
	check("and no later reply is made smaller for it", record.maxTokensCap == nil)
	f.healthy(); f.close()
end)

suite.finish()
