-- Default reasoning_effort + function tools refusal switches lanes on OpenAI-compatible routes.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local Z = require("opencode_catalog_fixture")
local suite = F.suite("Tool effort conflict")
local case, check = suite.case, suite.check

local CONFLICT = "On this model, function tools conflict with the default 'reasoning_effort' in Chat Completions. "
	.. "For reasoning across tool turns, check whether /v1/responses supports your model and settings."

local TOOLS = { { type = "function", ["function"] = { name = "fixture_tool", description = "Synthetic tool",
	parameters = { type = "object", properties = { value = { type = "string" } }, required = { "value" } } } } }

local function conflictReply(f, model)
	return { StatusCode = 400, Body = f.h.json.encode({ error = { type = "invalid_request_error", message = CONFLICT, model = model } }) }
end

local function responsesBody(record, text)
	return { id = "resp_tool_1", object = "response", status = "completed", model = record.model,
		output = { { type = "message", id = "msg_tool_1", content = { { type = "output_text", text = text or "tool lane ok" } } } },
		usage = { input_tokens = 4, output_tokens = 3, total_tokens = 7 } }
end

local function keyedRecord(f)
	local record = f.env.require("provider/registry").blank("zen")
	record.id, record.label = "fixture-zen-tool-effort", "OpenCode Zen"
	record.baseUrl, record.model, record.apiKey = "https://opencode.ai/zen/v1", "hy4-flash-free", "zen-personal-key"
	record.models = { record.model }
	return record
end

local function complete(f, record, request)
	local req = { messages = { { role = "user", content = "go" } }, tools = TOOLS, stream = false, attempts = 1, timeout = 30 }
	for key, value in pairs(request or {}) do req[key] = value end
	return f.run(function() return f.env.require("provider/chat").complete(record, req) end, 2)
end

local function hasRepair(record, key)
	for _, existing in ipairs(record.repairs or {}) do if existing == key then return true end end
	return false
end

case("personal-key Zen model switches to Responses and remembers the lane", function()
	local f = F.new(); local record = keyedRecord(f)
	Z.responses(f, record, true)
	local responses = f.env.require("provider/responses")
	check("catalog chat-first model starts eligible for responses but prefers chat", responses.eligible(record) and not responses.wantsResponses(record))
	local chatBodies, responsesBodies, responsesUrls = {}, {}, {}
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then
			responsesUrls[#responsesUrls + 1] = entry.url
			responsesBodies[#responsesBodies + 1] = f.h.json.decode(entry.body)
			return { StatusCode = 200, Body = f.h.json.encode(responsesBody(record)) }
		end
		chatBodies[#chatBodies + 1] = f.h.json.decode(entry.body)
		return conflictReply(f, record.model)
	end
	local result, why = complete(f, record)
	check("turn recovers on the Responses lane", result ~= nil and why == nil, why)
	check("one Chat probe and one Responses retry", #chatBodies == 1 and #responsesBodies == 1)
	check("Responses lane used official inference endpoint", responsesUrls[1] == "https://opencode.ai/inference/v1/responses")
	check("Responses body carries input and no reasoning_effort", responsesBodies[1].input ~= nil
		and responsesBodies[1].messages == nil and responsesBodies[1].reasoning_effort == nil)
	check("reply text arrives in normalized chat shape", result and result.content == "tool lane ok")
	check("lane remembered on success and reasoning_effort repair never recorded", responses.remembered(record)
		and not hasRepair(record, "reasoning_effort"))
	local second = complete(f, record, { messages = { { role = "user", content = "again" } } })
	check("next turn goes straight to Responses", second ~= nil and #chatBodies == 1 and #responsesBodies == 2)
	f.healthy(); f.close()
end)

case("explicit reasoning_effort parameter is not stripped into a remembered repair", function()
	local f = F.new(); local record = keyedRecord(f)
	Z.responses(f, record, true)
	record.params = { reasoning_effort = "high" }
	local responses = f.env.require("provider/responses")
	local chatBodies, responsesBodies = {}, {}
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then
			responsesBodies[#responsesBodies + 1] = f.h.json.decode(entry.body)
			return { StatusCode = 200, Body = f.h.json.encode(responsesBody(record, "with override lane")) }
		end
		chatBodies[#chatBodies + 1] = f.h.json.decode(entry.body)
		check("Chat attempt carried explicit reasoning_effort", chatBodies[#chatBodies].reasoning_effort == "high")
		return conflictReply(f, record.model)
	end
	local result, why = complete(f, record)
	check("explicit effort conflict recovers on Responses", result ~= nil and result.content == "with override lane" and why == nil)
	check("Responses body never receives Chat-only reasoning_effort override", responsesBodies[1].reasoning_effort == nil)
	check("no reasoning_effort drop learned on the connection", not hasRepair(record, "reasoning_effort"))
	check("Responses lane pinned instead of effort drop", responses.remembered(record))
	f.healthy(); f.close()
end)

case("public Chat-only credential stays on Chat and gets actionable guidance", function()
	local f = F.new(); local record = keyedRecord(f)
	record.apiKey = ""
	Z.observe(f, record)
	local public = f.env.require("provider/opencode_public")
	check("fixture is verified public Chat access", public.credentials(record))
	local chatCount, responsesCount = 0, 0
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then responsesCount = responsesCount + 1 return conflictReply(f, record.model) end
		chatCount = chatCount + 1
		check("public Chat request used public bearer", entry.headers.Authorization == "Bearer public")
		return conflictReply(f, record.model)
	end
	local result, why, res = complete(f, record)
	check("public Chat does not switch protocols", result == nil and chatCount == 1 and responsesCount == 0)
	check("error explains default effort conflict and public credential limit", type(why) == "string"
		and why:find("default reasoning_effort", 1, true) ~= nil and why:find("public free Chat credential", 1, true) ~= nil
		and why:find("personal OpenCode Zen API key", 1, true) ~= nil)
	check("original 400 response preserved for chain handling", res ~= nil and res.status == 400)
	check("neither effort drop nor Responses lane learned", not hasRepair(record, "reasoning_effort")
		and not hasRepair(record, "responses_protocol"))
	f.healthy(); f.close()
end)

case("catalog without Responses support does not attempt Responses", function()
	local f = F.new(); local record = keyedRecord(f)
	Z.observe(f, record)
	local chatCount, responsesCount = 0, 0
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then responsesCount = responsesCount + 1 return { StatusCode = 404, Body = "{}" } end
		chatCount = chatCount + 1
		return conflictReply(f, record.model)
	end
	local result, why = complete(f, record)
	check("ineligible model never posts to Responses", result == nil and chatCount == 1 and responsesCount == 0)
	check("error states /v1/responses unavailability cleanly", type(why) == "string"
		and why:find("/v1/responses is not available", 1, true) ~= nil and not hasRepair(record, "reasoning_effort"))
	f.healthy(); f.close()
end)

case("failed Responses fallback reports both lanes without pinning repairs", function()
	local f = F.new(); local record = keyedRecord(f)
	Z.responses(f, record, true)
	local chatCount, responsesCount = 0, 0
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then
			responsesCount = responsesCount + 1
			return { StatusCode = 400, Body = f.h.json.encode({ error = { message = "responses tool schema refused" } }) }
		end
		chatCount = chatCount + 1
		return conflictReply(f, record.model)
	end
	local result, why, res = complete(f, record)
	check("both lanes failed cleanly", result == nil and res ~= nil and res.status == 400)
	check("one Chat attempt and one Responses attempt, no repair loop replay", chatCount == 1 and responsesCount == 1)
	check("combined error names default conflict and Responses failure detail", type(why) == "string"
		and why:find("default reasoning_effort", 1, true) ~= nil and why:find("Responses also failed:", 1, true) ~= nil
		and why:find("responses tool schema refused", 1, true) ~= nil)
	check("failed lane and effort drop are not remembered", not hasRepair(record, "responses_protocol")
		and not hasRepair(record, "reasoning_effort"))
	f.healthy(); f.close()
end)

case("free-usage and ordinary reasoning_effort refusals keep their own handling", function()
	local f = F.new(); local responses = f.env.require("provider/responses")
	check("free-usage status is never a tool-effort conflict", not responses.isToolEffortConflict({ status = 429,
		body = f.h.json.encode({ error = { message = CONFLICT, code = "FreeUsageLimitError" } }) }))
	check("non-400 status is not a tool-effort conflict", not responses.isToolEffortConflict({ status = 422, body = f.h.json.encode({ error = { message = CONFLICT } }) }))
	check("exact refusal message matches", responses.isToolEffortMessage(CONFLICT))

	local openai = f.env.require("provider/openai")
	local note, key = openai.repairForTest({ reasoning_effort = "low", messages = {} }, CONFLICT)
	check("repairForTest refuses to touch reasoning_effort on tool conflict", note == nil and key == nil)
	local genericNote, genericKey = openai.repairForTest({ reasoning_effort = "low", messages = {} }, "unknown parameter: reasoning_effort is not supported")
	check("generic unsupported reasoning_effort still drops and reports", genericNote == "dropped reasoning_effort" and genericKey == "reasoning_effort")

	local record = f.env.require("provider/registry").blank("custom")
	record.id, record.model, record.baseUrl, record.apiKey = "fixture-custom-effort", "custom-model", "https://custom.fixture/v1", "key"
	record.params = { reasoning_effort = "low" }
	local calls = 0
	f.h.http.handler = function(entry)
		calls = calls + 1
		local body = f.h.json.decode(entry.body)
		if body.reasoning_effort ~= nil then
			return { StatusCode = 400, Body = f.h.json.encode({ error = { message = "unknown parameter: reasoning_effort is not supported" } }) }
		end
		return { StatusCode = 200, Body = '{"choices":[{"message":{"role":"assistant","content":"ok"},"finish_reason":"stop"}]}' }
	end
	local result, why = complete(f, record)
	check("custom endpoint still repairs generic unsupported reasoning_effort", result ~= nil and why == nil and calls == 2)
	check("generic effort drop remembered only on generic refusal", hasRepair(record, "reasoning_effort"))
	f.healthy(); f.close()
end)

case("non-Zen AgentRouter route with the conflict refusal switches to its Responses endpoint", function()
	local f = F.new()
	local record = f.env.require("provider/registry").blank("agentrouter")
	record.id, record.label = "fixture-ar-tool-effort", "AgentRouter"
	record.model, record.apiKey = "fixture-chat-model", "ar-key"
	record.api, record.authStyle = "openai", "bearer"
	check("fixture matches AgentRouter on Chat style", f.env.require("provider/agentrouter").matches(record)
		and f.env.require("provider/chat").styleOf(record) == "openai")
	local chatBodies, responsesBodies, responsesUrls = {}, {}, {}
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then
			responsesUrls[#responsesUrls + 1] = entry.url
			responsesBodies[#responsesBodies + 1] = f.h.json.decode(entry.body)
			return { StatusCode = 200, Body = f.h.json.encode(responsesBody(record, "AgentRouter responses answer")) }
		end
		chatBodies[#chatBodies + 1] = f.h.json.decode(entry.body)
		return conflictReply(f, record.model)
	end
	local result, why = complete(f, record)
	check("AgentRouter turn recovers on Responses", result ~= nil and result.content == "AgentRouter responses answer" and why == nil)
	check("AgentRouter used one Chat and one Responses call", #chatBodies == 1 and #responsesBodies == 1
		and responsesUrls[1] == "https://agentrouter.org/v1/responses")
	check("AgentRouter lane remembered without reasoning_effort drop", f.env.require("provider/responses").remembered(record)
		and not hasRepair(record, "reasoning_effort"))
	f.healthy(); f.close()
end)

case("unknown provider custom OpenAI-compatible gateway probes Responses once on this refusal and pins only on success", function()
	local f = F.new(); local chat = f.env.require("provider/chat")
	local record = f.env.require("provider/registry").blank("custom")
	record.id, record.label = "fixture-unknown-gateway", "Unknown gateway"
	record.baseUrl, record.model, record.apiKey = "https://gateway.unknown.example/v1", "unknown-model-a", "gateway-key"
	record.api = "openai"
	local responses = f.env.require("provider/responses")
	check("unknown gateway is not proactively eligible and canRoute allows handoff", not responses.eligible(record) and responses.canRoute(record))

	-- A generic Chat 400 that is not the tool/default-effort conflict must NOT probe Responses.
	local responsesOnPlain400 = 0
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then responsesOnPlain400 = responsesOnPlain400 + 1 return { StatusCode = 404, Body = "{}" } end
		return { StatusCode = 400, Body = '{"error":{"message":"some unrelated bad request"}}' }
	end
	local plainResult = complete(f, record, { tools = TOOLS })
	check("ordinary Chat 400 never triggers a Responses probe on unknown gateways", plainResult == nil and responsesOnPlain400 == 0)

	-- Now the exact conflict refusal: probe <base>/responses once, remember on success.
	local chatBodies, responsesBodies, responsesUrls = {}, {}, {}
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then
			responsesUrls[#responsesUrls + 1] = entry.url
			responsesBodies[#responsesBodies + 1] = f.h.json.decode(entry.body)
			return { StatusCode = 200, Body = f.h.json.encode(responsesBody(record, "gateway responses ok")) }
		end
		chatBodies[#chatBodies + 1] = f.h.json.decode(entry.body)
		return conflictReply(f, record.model)
	end
	local result, why = complete(f, record)
	check("unknown gateway recovers via /v1/responses", result ~= nil and result.content == "gateway responses ok" and why == nil)
	check("Responses posted to baseUrl /responses", responsesUrls[1] == "https://gateway.unknown.example/v1/responses")
	check("lane pinned and protocol label follows proven route", responses.remembered(record) and chat.protocolOf(record) == "responses"
		and chat.endpointOf(record) == "https://gateway.unknown.example/v1/responses")
	local second = complete(f, record)
	check("next turn on unknown gateway skips Chat entirely", second ~= nil and #chatBodies == 1 and #responsesBodies == 2
		and responsesUrls[2] == "https://gateway.unknown.example/v1/responses")
	check("no reasoning_effort repair recorded anywhere", not hasRepair(record, "reasoning_effort"))

	-- Unknown gateway whose /responses also 404s: not pinned, clear combined message, no future pinning.
	local other = f.env.require("provider/registry").blank("custom")
	other.id, other.model, other.baseUrl, other.apiKey = "fixture-unknown-fail", "unknown-model-b", "https://gateway2.unknown.example/v1", "key2"
	other.api = "openai"
	local chatCalls, responseCalls = 0, 0
	f.h.http.handler = function(entry)
		if entry.url:find("/responses", 1, true) then responseCalls = responseCalls + 1 return { StatusCode = 404, Body = '{"error":{"message":"no such route"}}' } end
		chatCalls = chatCalls + 1
		return conflictReply(f, other.model)
	end
	local failResult, failWhy = complete(f, other)
	check("unsupported /responses on unknown gateway is bounded to one probe", failResult == nil and chatCalls == 1 and responseCalls == 1)
	check("unsupported /responses on unknown gateway is not pinned and explains both", not responses.remembered(other)
		and type(failWhy) == "string" and failWhy:find("Responses also failed:", 1, true) ~= nil
		and not hasRepair(other, "reasoning_effort"))
	f.healthy(); f.close()
end)

suite.finish()
