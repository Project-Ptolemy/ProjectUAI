-- One real request per live model, checked against its vendor's documented rules.
-- Lists and rules were read from the official references on 2026-12-28.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Live model contracts")
local case, check = suite.case, suite.check

local TOOLS = { { type = "function", ["function"] = { name = "read_fixture", description = "Read",
	parameters = { type = "object", properties = { path = { type = "string" } } } } } }

local function sender(preset)
	local f = F.new(); f.tools({})
	local record = f.env.require("provider/registry").blank(preset)
	record.id, record.apiKey = preset .. "-fixture", "fixture-key"
	return f, function(model, effort, stream)
		record.model, record.repairs, record.repairScope = model, nil, nil
		local sent
		f.h.http.handler = function(entry) sent = sent or entry; return { StatusCode = 418, Body = "{}" } end
		f.run(function()
			return f.env.require("provider/chat").complete(record, { messages = { { role = "system", content = "Rules" }, { role = "user", content = "Go" } },
				tools = TOOLS, stream = stream ~= false, effort = effort, maxTokens = 200000, attempts = 1, timeout = 5 })
		end, 0.3)
		assert(sent, model .. " sent nothing")
		return f.h.json.decode(sent.body), sent.url, sent.headers or {}
	end
end
local function has(list, value) for _, item in ipairs(list) do if item == value then return true end end return false end
local EFFORTS = { "off", "none", "low", "medium", "high", "xhigh", "max" }

local FIVE, FOUR = { "low", "medium", "high", "xhigh", "max" }, { "low", "medium", "high", "max" }
local SIX = { "none", "low", "medium", "high", "xhigh", "max" }
local TO_XHIGH, PRO = { "none", "low", "medium", "high", "xhigh" }, { "medium", "high", "xhigh" }

case("Claude models get adaptive thinking, a supported effort and no refused sampling", function()
	local f, send = sender("anthropic-messages")
	for _, row in ipairs({ { "claude-fable-5-2", FIVE }, { "claude-mythos-5-2", FIVE }, { "claude-opus-5-6", FIVE }, { "claude-sonnet-5-6", FIVE },
		{ "claude-opus-5-5", FIVE }, { "claude-sonnet-5-5", FIVE }, { "claude-haiku-5-5", FIVE }, { "claude-fable-5-1", FIVE }, { "claude-mythos-5-1", FIVE },
		{ "claude-fable-5", FIVE }, { "claude-mythos-5", FIVE }, { "claude-opus-5", FIVE }, { "claude-sonnet-5", FIVE }, { "claude-opus-4-8", FIVE },
		{ "claude-opus-4-7", FIVE }, { "claude-opus-4-6", FOUR }, { "claude-sonnet-4-6", FOUR }, { "claude-mythos-preview", FOUR } }) do
		for _, effort in ipairs(EFFORTS) do
			local body, url = send(row[1], effort)
			local level = body.output_config and body.output_config.effort
			check(row[1] .. " at " .. effort, url:find("/v1/messages", 1, true) and body.thinking.type == "adaptive" and body.thinking.budget_tokens == nil
				and body.temperature == nil and body.top_p == nil and body.top_k == nil and body.max_tokens == 128000
				and (level == nil and effort == "off" or has(row[2], level)) and body.cache_control ~= nil)
		end
	end
	f.healthy(); f.close()
end)

case("GPT models use Responses with a cacheable prompt and a supported effort", function()
	local f, send = sender("openai")
	for _, row in ipairs({ { "gpt-6.3-astra", FIVE }, { "gpt-6.2-astra", FIVE }, { "gpt-6.2-sol", FIVE }, { "gpt-6.1-sol", FIVE }, { "gpt-6.1-terra", SIX },
		{ "gpt-6-astra", FIVE }, { "gpt-6-sol", SIX }, { "gpt-6-luna", SIX }, { "gpt-6-cyber", {} }, { "gpt-5.6-sol", SIX }, { "gpt-5.6-terra", SIX },
		{ "gpt-5.6-luna", SIX }, { "gpt-5.6-cyber", {} }, { "gpt-daybreak-blue-latest", SIX }, { "gpt-daybreak-red-latest", {} }, { "gpt-5.5", TO_XHIGH },
		{ "gpt-5.5-pro", PRO, true }, { "gpt-5.4", TO_XHIGH }, { "gpt-5.4-mini", TO_XHIGH }, { "gpt-5.4-nano", TO_XHIGH }, { "gpt-5.4-pro", PRO },
		{ "gpt-5.3-codex", { "low", "medium", "high", "xhigh" } }, { "gpt-5.2", TO_XHIGH }, { "gpt-5.2-pro", PRO }, { "gpt-5.1", { "none", "low", "medium", "high" } } }) do
		for _, effort in ipairs(EFFORTS) do
			local body, url = send(row[1], effort)
			local level = body.reasoning and body.reasoning.effort
			check(row[1] .. " at " .. effort, url == "https://api.openai.com/v1/responses" and body.instructions == nil and body.input[1].role == "developer"
				and (level == nil and (effort == "off" or #row[2] == 0) or has(row[2], level))
				and (level == "none" or body.temperature == nil) and body.stream == not row[3])
		end
	end
	for _, model in ipairs({ "gpt-4.1", "gpt-4.1-mini", "gpt-4o", "gpt-4o-mini", "chat-latest" }) do
		local body, url = send(model, "high")
		check(model .. " stays on Chat without an effort", url == "https://api.openai.com/v1/chat/completions" and body.reasoning_effort == nil)
	end
	f.healthy(); f.close()
end)

case("Gemini models get a thinking level they accept", function()
	local f, send = sender("google")
	local three, minimal = { "LOW", "MEDIUM", "HIGH" }, { "MINIMAL", "LOW", "MEDIUM", "HIGH" }
	local xhigh = { "LOW", "MEDIUM", "HIGH", "XHIGH" }
	for _, row in ipairs({ { "gemini-4-carbon", three }, { "gemini-4-neon", xhigh }, { "gemini-4-hydrogen", xhigh },
		{ "gemini-helium", { "MINIMAL", "LOW", "MEDIUM", "HIGH", "XHIGH" } }, { "gemini-3.8-flash", three }, { "gemini-3.6-flash", minimal },
		{ "gemini-3.5-flash-lite", minimal }, { "gemini-3.1-flash-lite", minimal }, { "gemini-3.1-pro-preview", three }, { "gemini-3-flash-preview", minimal } }) do
		for _, effort in ipairs(EFFORTS) do
			local body = send(row[1], effort)
			local thinking = body.generationConfig.thinkingConfig
			check(row[1] .. " at " .. effort, has(row[2], thinking.thinkingLevel) and thinking.thinkingBudget == nil
				and body.generationConfig.temperature == nil and body.generationConfig.maxOutputTokens == 65536)
		end
	end
	check("Carbon keeps its smaller limit without streaming", send("gemini-4-carbon", "low", false).generationConfig.maxOutputTokens == 32768)
	f.healthy(); f.close()
end)

case("DeepSeek models get one of their three effort levels", function()
	local f, send = sender("deepseek")
	for _, model in ipairs({ "deepseek-flash", "deepseek-v4-pro" }) do
		for _, effort in ipairs(EFFORTS) do
			local body = send(model, effort)
			check(model .. " at " .. effort, body.reasoning_effort == nil and effort == "off" or has({ "low", "high", "max" }, body.reasoning_effort))
		end
	end
	f.healthy(); f.close()
end)

suite.finish()
