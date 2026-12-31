-- Reviewed catalog rates, accounting and model limits; no external requests.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Model pricing")
local case, check = suite.case, suite.check
local function near(a, b) return a and math.abs(a - b) < 0.000000001 end
local function provider(baseUrl) return { baseUrl = baseUrl } end
local OPENAI = provider("https://api.openai.com/v1")
local ZEN = provider("https://opencode.ai/zen/v1")
local GO = provider("https://opencode.ai/inference/go/v1")
local ROUTER = provider("https://openrouter.ai/api/v1")
local KILO = provider("https://api.kilo.ai/api/gateway")
local CLINE = provider("https://uai-tunnel.invalid/cline/v1")

case("current model rates stay exact and scoped to the endpoint", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing")
	check("GPT 6.1 Sol current base price", pricing.priceFor("gpt-6.1-sol", OPENAI)[1] == 2)
	check("Opus 5.5 current base price", pricing.priceFor("claude-opus-5-5")[1] == 4)
	check("direct scheduled DeepSeek rates are known at any hour", pricing.priceFor("deepseek-v4-flash", provider("https://api.deepseek.com/v1")) ~= nil)
	check("Zen DeepSeek has its own rate", pricing.priceFor("deepseek-v4-flash", ZEN)[1] == 0.14)
	check("OpenRouter DeepSeek has its own rate", pricing.priceFor("deepseek/deepseek-v4-flash", ROUTER)[1] == 0.09)
	check("invented snapshots do not borrow a family rate", pricing.priceFor("gpt-4o-2099-01-01", OPENAI) == nil)
	check("substrings do not borrow a model rate", pricing.priceFor("not-gpt-4o-custom", OPENAI) == nil)
	check("OpenRouter retains its provider namespace", pricing.priceFor("gpt-4o", ROUTER) == nil)
	check("a changed preset URL is not a direct-provider price", pricing.priceFor("gpt-4o", { preset = "openai", baseUrl = "https://custom.example/v1" }) == nil)
	f.healthy(); f.close()
end)

case("free variants never change paid model prices", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing")
	check("CLI free model is zero", pricing.priceFor("deepseek-v4.1-flash-free", ZEN)[1] == 0)
	check("official inference alias retains its free rate", pricing.priceFor("cat-jam-free", provider("https://opencode.ai/inference/v1"))[1] == 0)
	check("official OpenAI inference alias retains its free rate", pricing.priceFor("cat-jam-free", provider("https://opencode.ai/inference/openai/v1"))[1] == 0)
	check("paid model remains priced", pricing.priceFor("deepseek-v4.1-flash", ZEN)[1] > 0)
	check("invented free model stays unknown", pricing.priceFor("invented-model:free", ZEN) == nil)
	check("same free id is not priced on a custom host", pricing.priceFor("deepseek-v4.1-flash-free", provider("https://relay.example/v1")) == nil)
	f.healthy(); f.close()
end)

case("Go metadata retains independent limits without inventing subscription charges", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing"); local info = f.env.require("provider/model_info")
	local traits = f.env.require("provider/traits")
	check("Go uses its separate provider catalog", info.provider(GO) == "opencode-go"
		and info.provider(provider("https://opencode.ai/zen/go/v1/messages")) == "opencode-go")
	check("Go DeepSeek limits are known", traits.contextWindow("deepseek-v4.1-flash", GO) == 1000000
		and traits.maxOutput("deepseek-v4.1-flash", GO) == 384000)
	check("Go subscription token rates do not become an additional charge", pricing.priceFor("deepseek-v4.1-flash", GO) == nil)
	check("Go does not borrow a Zen free rate", pricing.priceFor("cat-jam-free", GO) == nil)
	f.healthy(); f.close()
end)

case("Kilo and Cline prices stay scoped to exact supported routes", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing"); local traits = f.env.require("provider/traits")
	check("Kilo auto free has a verified zero rate", pricing.priceFor("kilo-auto/free", KILO)[1] == 0)
	check("Kilo paid model keeps its published rate", pricing.priceFor("openai/gpt-6.1-sol", KILO)[2] == 10)
	check("Kilo documented limits enrich discovered models", traits.contextWindow("recursive/flint-v1.1:free", KILO) == 262144
		and traits.maxOutput("recursive/flint-v1.1:free", KILO) == 235929)
	check("Kilo zero placeholders remain unknown", pricing.priceFor("google/lyria-3-pro-preview", KILO) == nil)
	for _, base in ipairs({ "https://api.kilo.ai/unrelated", "http://api.kilo.ai/api/gateway", "https://api.kilo.ai:8443/api/gateway",
		"https://api.kilo.ai.example/api/gateway", "https://custom.example/v1" }) do
		check("Kilo prices cannot cross route " .. base, pricing.priceFor("kilo-auto/free", provider(base)) == nil)
	end
	check("documented Kilo gateway alias retains scoped prices", pricing.priceFor("kilo-auto/free", provider("https://ai-gateway.kilo.ai:443/api/v1/chat/completions"))[1] == 0)
	for _, id in ipairs({ "cline-free/nemotron-3.5-super-vl" }) do
		check("current Cline promotion has a zero rate " .. id, pricing.priceFor(id, CLINE)[1] == 0)
	end
	check("retired Cline promotions no longer establish free access", pricing.priceFor("reflection/beam-free", CLINE) == nil
		and pricing.priceFor("poolside/laguna-s-2.1-free", CLINE) == nil and pricing.priceFor("cline-free/solar-mini4", CLINE) == nil
		and pricing.priceFor("nvidia/nemotron-3.5-lightning-free", CLINE) == nil)
	check("Cline cannot borrow another free or paid ID", pricing.priceFor("reflection/beam", CLINE) == nil
		and pricing.priceFor("invented:free", CLINE) == nil)
	check("Cline promotion does not price another endpoint", pricing.priceFor("cline-free/nemotron-3.5-super-vl", provider("https://custom.example/v1")) == nil)
	check("unsupported Cline routes have no price", pricing.priceFor("cline-free/nemotron-3.5-super-vl", provider("https://uai-tunnel.invalid/cline/v1/responses")) == nil)
	f.healthy(); f.close()
end)

case("current catalog data supplies billing estimates and provider limits", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing"); local traits = f.env.require("provider/traits")
	local mistral = pricing.priceFor("mistral-large-4", provider("https://api.mistral.ai/v1"))
	check("Mistral Large 4 uses the updated public rate", mistral[1] == 0.7 and mistral[2] == 2.1)
	check("new exact Mistral model retains documented limits", pricing.priceFor("zai-glm-5-4", provider("https://api.mistral.ai/v1"))[1] == 1.4
		and traits.maxOutput("zai-glm-5-4", provider("https://api.mistral.ai/v1")) == 128000)
	local together = provider("https://api.together.xyz/v1")
	check("Together Qwen has its provider-specific updated rate", pricing.priceFor("qwen/qwen3.7-max", together)[1] == 2.5)
	check("Together Qwen reply limit comes from current catalog", traits.maxOutput("qwen/qwen3.6-plus", together) == 65536)
	check("new Together Kimi exact ID is priced independently", pricing.priceFor("moonshotai/kimi-k3.1-pro", together)[1] == 2
		and traits.maxOutput("moonshotai/kimi-k3.1-pro", together) == 1048576)
	check("new Fireworks Kimi exact ID retains its own rate", pricing.priceFor("accounts/fireworks/models/kimi-k3p1-pro", provider("https://api.fireworks.ai/inference/v1"))[2] == 10)
	check("retired Mistral model is no longer priced", pricing.priceFor("mistral-large-2411", provider("https://api.mistral.ai/v1")) == nil)
	check("direct DeepSeek context uses its corrected size", traits.contextWindow("deepseek-v4-flash", provider("https://api.deepseek.com/v1")) == 1048576)
	f.healthy(); f.close()
end)

case("reviewed primary releases retain exact rates, limits and controls", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing"); local traits = f.env.require("provider/traits")
	local terra = pricing.ratesFor("gpt-6.1-terra", OPENAI, 272000)
	check("Terra base and cache categories match the official reference", terra.input == 1 and terra.output == 5
		and terra.cacheRead == 0.05 and terra.cacheWrite == 1.25)
	local large = pricing.ratesFor("gpt-6.1-terra", OPENAI, 272001)
	check("Terra long context charges the whole request at its documented tier", large.input == 2 and large.output == 7.5
		and large.cacheRead == 0.1 and large.cacheWrite == 2.5)
	check("Terra reserves room for its output budget", traits.contextWindow("gpt-6.1-terra", OPENAI) == 922000
		and traits.maxOutput("gpt-6.1-terra", OPENAI) == 128000)
	check("documented none effort remains a real level", traits.nearestEffort("gpt-6.1-terra", "none") == "none"
		and traits.nearestEffort("gpt-6-sol", "none") == "none" and traits.nearestEffort("gpt-6-luna", "none") == "none")
	check("Astra and Sol 6.1 retain mandatory reasoning", traits.nearestEffort("gpt-6-astra", "none") == "low"
		and traits.nearestEffort("gpt-6.1-sol", "none") == "low" and not traits.allowsSampling("gpt-6.1-sol"))
	local anthropic = provider("https://api.anthropic.com/v1")
	for _, id in ipairs({ "claude-fable-5-2", "claude-mythos-5-2" }) do
		local rate = pricing.ratesFor(id, anthropic)
		check("exact Claude primary rates " .. id, rate.input == 8 and rate.output == 40 and rate.cacheRead == 0.2 and rate.cacheWrite == 10)
		check("exact Claude limits and adaptive controls " .. id, traits.contextWindow(id, anthropic) == 1000000
			and traits.maxOutput(id, anthropic) == 128000 and traits.thinkingStyle(id) == "adaptive"
			and traits.alwaysThinks(id) and traits.defaultEffort(id) == "high" and not traits.allowsSampling(id))
	end
	check("new primary aliases are never inferred", pricing.priceFor("gpt-6.1-terra-pro", OPENAI) == nil
		and pricing.priceFor("claude-fable-5.2", anthropic) == nil
		and pricing.priceFor("deepseek-v4.1-flash-1017", provider("https://api.deepseek.com/v1")) == nil)
	local nextAstra = pricing.ratesFor("gpt-6.3-astra", OPENAI, 272000)
	check("GPT 6.3 Astra base rate covers the documented boundary", nextAstra.input == 8 and nextAstra.output == 40
		and nextAstra.cacheRead == 0.4 and nextAstra.cacheWrite == 10)
	local nextAstraLong = pricing.ratesFor("gpt-6.3-astra", OPENAI, 272001)
	check("GPT 6.3 Astra long-context tier applies above 272000 input tokens", nextAstraLong.input == 16 and nextAstraLong.output == 60
		and nextAstraLong.cacheRead == 0.8 and nextAstraLong.cacheWrite == 20)
	check("GPT 6.3 Astra limits and effort scale come from official reference", traits.contextWindow("gpt-6.3-astra", OPENAI) == 922000
		and traits.maxOutput("gpt-6.3-astra", OPENAI) == 128000 and traits.nearestEffort("gpt-6.3-astra", "none") == "low"
		and not traits.allowsSampling("gpt-6.3-astra"))
	local opus56 = pricing.ratesFor("claude-opus-5-6", anthropic)
	local sonnet56 = pricing.ratesFor("claude-sonnet-5-6", anthropic)
	check("Claude 5.6 direct primary rates", opus56.input == 4 and opus56.output == 20 and opus56.cacheRead == 0.2 and opus56.cacheWrite == 5
		and sonnet56.input == 2 and sonnet56.output == 10 and sonnet56.cacheRead == 0.1 and sonnet56.cacheWrite == 2.5)
	for _, id in ipairs({ "claude-opus-5-6", "claude-sonnet-5-6" }) do
		check("Claude 5.6 limits, adaptive thinking and medium default " .. id, traits.contextWindow(id, anthropic) == 1000000
			and traits.maxOutput(id, anthropic) == 128000 and traits.thinkingStyle(id) == "adaptive"
			and traits.alwaysThinks(id) and traits.defaultEffort(id) == "medium" and not traits.allowsSampling(id))
	end
	f.healthy(); f.close()
end)

case("current Gemini promotional expiries, redirects and Helium follow official pages", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing"); local traits = f.env.require("provider/traits")
	local clock = f.env.require("runtime/clock")
	local google = provider("https://generativelanguage.googleapis.com/v1beta")
	local expiry = 1798761600000
	local realNow = clock.ms
	clock.ms = function() return expiry - 1 end
	local promo = pricing.priceFor("gemini-3.8-flash", google)
	local helium = pricing.priceFor("gemini-helium", google)
	clock.ms = function() return expiry end
	check("Flash promo and Helium paid rates apply before expiry", promo ~= nil and promo[1] == 0.75 and promo[2] == 3.75
		and helium ~= nil and helium[1] == 1.5 and helium[2] == 7.5)
	local after = pricing.ratesFor("gemini-3.8-flash", google)
	check("the published January 1 rate replaces the Flash promo while limits stay known", after ~= nil and after.input == 1.5
		and after.output == 7.5 and after.cacheRead == 0.15 and pricing.priceFor("gemini-3.6-flash", google)[1] == 1.5 and traits.contextWindow("gemini-3.8-flash", google) == 1048576
		and traits.maxOutput("gemini-3.8-flash", google) == 65536)
	clock.ms = realNow
	check("redirected and per-song routes never keep placeholder fixed rates", traits.contextWindow("gemini-2.5-pro", google) == 1048576
		and pricing.priceFor("lyria-4", google) == nil and pricing.priceFor("lyria-realtime-exp", google) == nil)
	check("Helium thinking scale includes minimal and defaults to high", traits.thinkingStyle("gemini-helium") == "gemini-level"
		and traits.nearestEffort("gemini-helium", "minimal") == "minimal" and traits.defaultEffort("gemini-helium") == "high"
		and traits.nearestEffort("gemini-helium", "xhigh") == "xhigh")
	f.healthy(); f.close()
end)

case("reseller thresholds and unknown scheduled rates remain provider scoped", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing"); local traits = f.env.require("provider/traits")
	check("OpenRouter inclusive threshold leaves the prior token at base", pricing.priceFor("openai/gpt-6.1-terra", ROUTER, 271999)[1] == 1)
	check("OpenRouter inclusive threshold starts the new tier exactly", pricing.priceFor("openai/gpt-6.1-terra", ROUTER, 272000)[1] == 2)
	check("the direct vendor retains its separately published boundary", pricing.priceFor("gpt-6.1-terra", OPENAI, 272000)[1] == 1)
	check("Kilo rates do not borrow unpublished OpenRouter tiers", pricing.priceFor("openai/gpt-6.1-terra", KILO, 300000)[1] == 1)
	for _, id in ipairs({ "minimax/minimax-m3.1-flash" }) do
		check("scheduled reseller price is unknown " .. id, pricing.priceFor(id, ROUTER) == nil)
		check("scheduled reseller limits remain available " .. id, traits.contextWindow(id, ROUTER) > 0 and traits.maxOutput(id, ROUTER) > 0)
	end
	for _, entry in ipairs({ { "kimi-k3.1-pro", "https://api.moonshot.ai/v1", 2 }, { "glm-5.4", "https://api.z.ai/api/paas/v4", 1.4 },
		{ "MiniMax-M4", "https://api.minimax.io/anthropic/v1", 0.8 }, { "mimo-v2.6-pro", "https://api.xiaomimimo.com/v1", 0.435 } }) do
		check("the maker's own host has its published rate " .. entry[1], pricing.priceFor(entry[1], provider(entry[2]))[1] == entry[3]
			and traits.contextWindow(entry[1], provider(entry[2])) >= 1000000)
	end
	check("a subscription route on the same host stays unpriced", pricing.priceFor("glm-5.4", provider("https://api.z.ai/api/coding/paas/v4")) == nil)
	check("a mainland host is not priced in dollars", pricing.priceFor("kimi-k3.1-pro", provider("https://api.moonshot.cn/v1")) == nil)
	check("removed Tencent OpenRouter routes no longer inherit prices", pricing.priceFor("tencent/hy3", ROUTER) == nil
		and pricing.priceFor("tencent/hy4-preview", ROUTER) == nil)
	check("current HY4 has a published fixed reseller rate", pricing.priceFor("tencent/hy4", ROUTER)[1] == 0.417)
	for _, id in ipairs({ "deepseek-flash", "deepseek-v4-flash", "deepseek-v4-flash-vision-exp", "deepseek-v4-pro" }) do
		local direct = provider("https://api.deepseek.com/v1")
		local realNow, clock = f.env.require("runtime/clock").ms, f.env.require("runtime/clock")
		-- 2026-12-28 is a Monday; 1798416000000 is its midnight in UTC.
		local function at(day, hour) clock.ms = function() return 1798416000000 + (day * 24 + hour) * 3600000 end; return pricing.ratesFor(id, direct) end
		local peak, off = at(0, 1), at(0, 0.5)
		check("DeepSeek peak rates are twice the off-peak rates " .. id, near(peak.input, off.input * 2) and near(peak.output, off.output * 2)
			and near(peak.cacheRead, off.cacheRead * 2))
		check("DeepSeek peak windows end on the hour " .. id, at(0, 3.99) == peak and at(0, 4) == off and at(0, 6) == peak and at(0, 10) == off
			and at(4, 7) == peak and at(5, 7) == off and at(6, 7) == off and at(7, 7) == peak)
		clock.ms = realNow
		check("scheduled direct DeepSeek limits remain exact " .. id, traits.contextWindow(id, direct) == 1048576 and traits.maxOutput(id, direct) == 393216)
	end
	f.healthy(); f.close()
end)

case("current standard rates replace expired introductory estimates", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing"); local traits = f.env.require("provider/traits")
	local google = provider("https://generativelanguage.googleapis.com/v1beta")
	for _, entry in ipairs({ { "gpt-5.6-sol", OPENAI, 5, 30 }, { "gpt-5.6", OPENAI, 5, 30 },
		{ "gemini-4-carbon", google, 4, 20 }, { "gemini-4-argon", google, 4, 20 } }) do
		local rate = pricing.ratesFor(entry[1], entry[2])
		check("standard pricing and limits are available " .. entry[1], rate.input == entry[3] and rate.output == entry[4]
			and traits.contextWindow(entry[1], entry[2]) > 0 and traits.maxOutput(entry[1], entry[2]) > 0)
	end
	check("Hydrogen paid tiers stay priced", pricing.priceFor("gemini-4-hydrogen", google)[1] == 1.5)
	check("Neon uses its current rate and output ceiling", pricing.priceFor("gemini-4-neon", google)[2] == 15
		and traits.maxOutput("gemini-4-neon", google) == 65536
		and traits.thinkingStyle("gemini-4-neon") == "gemini-level" and traits.nearestEffort("gemini-4-neon", "xhigh") == "xhigh")
	check("unpublished reseller cache-write rates stay unknown", pricing.ratesFor("google/gemini-4-carbon", KILO).cacheWrite == nil
		and pricing.ratesFor("google/gemini-4-carbon", KILO).input == 4
		and pricing.ratesFor("gemini-4-carbon", google).cacheWrite == nil)
	local result = f.env.require("agent/usage").record({ input_tokens = 100, output_tokens = 20 }, "gemini-4-carbon", nil, google)
	check("new rates are included in usage estimates", result.costKnown and near(result.cost, 0.0008))
	f.healthy(); f.close()
end)

case("introductory rates expire at UTC midnight and retain model limits", function()
	local f = F.new()
	local id, cutoff = "expires-fixture", 1796083200000
	local models = f.env.require("provider/model_data")
	models.providers.openai[id] = { price = { input = 4, output = 20, expiresAt = cutoff }, context = 1000000, output = 65536 }
	local clock = f.env.require("runtime/clock")
	local now = cutoff - 1
	clock.ms = function() return now end
	local pricing = f.env.require("agent/pricing")
	check("introductory price is known up to the expiry", pricing.priceFor(id, OPENAI)[1] == 4)
	now = cutoff
	check("price and cost become unknown at expiry", pricing.priceFor(id, OPENAI) == nil and pricing.costFor(id, OPENAI, 100, 20, 0, 0) == nil)
	check("expired price retains its model limits", f.env.require("provider/traits").maxOutput(id, OPENAI) == 65536)
	f.healthy(); f.close()
end)

case("custom gateways never inherit bundled pricing or free model claims", function()
	local f = F.new(); local registry = f.env.require("provider/registry")
	local record = registry.blank("custom"); local pricing = f.env.require("agent/pricing")
	record.baseUrl, record.apiKey = "https://gateway.fixture/v1", "personal-fixture-key"
	check("an unknown custom gateway has no assumed prices", pricing.priceFor("agnes-3.0-flash", record) == nil
		and pricing.priceFor("gpt-6.1-sol", record) == nil)
	check("a personal model has no inherited free badge", not f.env.require("provider/models").isFree(record, "gpt-6.1-sol"))
	record.headers = { Authorization = "Bearer personal-fixture-key" }
	check("explicit personal headers do not establish free pricing", pricing.priceFor("gpt-6.1-sol", record) == nil)
	f.healthy(); f.close()
end)

case("local cost depends on the parsed host", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing")
	for _, base in ipairs({ "http://localhost:11434/v1", "http://127.0.0.1:1234/v1", "http://[::1]:8000/v1" }) do
		check("loopback costs zero " .. base, pricing.priceFor("local-model", provider(base))[1] == 0)
	end
	check("query text is not a loopback host", pricing.priceFor("gpt-4o", provider("https://custom.example/v1?host=localhost")) == nil)
	check("hostname suffix is not loopback", pricing.priceFor("gpt-4o", provider("https://localhost.example/v1")) == nil)
	f.healthy(); f.close()
end)

case("cache tokens and long-context tiers affect actual request cost", function()
	local f = F.new(); local pricing = f.env.require("agent/pricing")
	check("threshold itself keeps base rate", pricing.priceFor("gpt-6.1-sol", OPENAI, 272000)[1] == 2)
	check("above threshold selects long-context rate", pricing.priceFor("gpt-6.1-sol", OPENAI, 272001)[1] == 4)
	check("cached input uses discounted rate", near(pricing.costFor("gpt-6.1-sol", OPENAI, 1000, 100, 800, 0), 0.00148))
	check("long context applies the selected tier to all tokens", near(pricing.costFor("gpt-6.1-sol", OPENAI, 300000, 1000, 100000, 0), 0.835))
	local anthropic = provider("https://api.anthropic.com/v1")
	check("cache creation is charged once at its write rate", near(pricing.costFor("claude-opus-5-5", anthropic, 1000, 100, 600, 200), 0.00392))
	check("excess cached tokens cannot produce a negative charge", near(pricing.costFor("gpt-6.1-sol", OPENAI, 100, 0, 1000, 0), 0.00001))
	f.healthy(); f.close()
end)

case("usage preserves known versus unknown estimates and cache-write details", function()
	local f = F.new(); local usage = f.env.require("agent/usage")
	local result = usage.record({ prompt_tokens = 1000, completion_tokens = 100,
		prompt_tokens_details = { cached_tokens = 600, cache_creation_tokens = 200 } }, "claude-opus-5-5", nil, provider("https://api.anthropic.com/v1"))
	check("normalized cache-write detail contributes to cost", result.costKnown and near(result.cost, 0.00392))
	local responses = usage.record({ input_tokens = 1000, output_tokens = 100,
		input_tokens_details = { cached_tokens = 600 }, output_tokens_details = { reasoning_tokens = 20 },
		cache_creation_input_tokens = 200 }, "claude-opus-5-5", { prompt = 9999, completion = 9999 }, provider("https://api.anthropic.com/v1"))
	check("Responses reports counts instead of estimates", responses.prompt == 1000 and responses.completion == 100 and responses.estimated == false)
	check("Responses cache writes and reads are costed", near(responses.cost, 0.00392) and usage.session.reasoning == 20)
	local unknown = usage.record({ prompt_tokens = 100, completion_tokens = 10 }, "custom-model", nil, provider("https://custom.example/v1"))
	check("unknown rate is separate from zero", unknown.costKnown == false and unknown.cost == 0)
	check("a very small cost is not shown as free", usage.formatCost(0.00002) == "<$0.0001" and usage.formatCost(0.0001) == "$0.0001" and usage.formatCost(0) == "")
	check("partial totals are labeled", usage.line():find("some costs unknown", 1, true) and usage.line():find("est.", 1, true))
	usage.reset(); check("reset clears missing-rate state", usage.session.unpriced == nil)
	f.healthy(); f.close()
end)

case("documented free-route limits and direct provider limits reach model traits", function()
	local f = F.new(); local traits = f.env.require("provider/traits")
	local expected = {
		["cat-jam-free"] = { 1048576, 131072 }, ["longcat-2.5-preview-free"] = { 1000000, 131072 },
		["space-bunny-free"] = { 524288, 524288 }, ["mimo-v2.6-flash-free"] = { 200000, 32000 },
		["step-5-preview-free"] = { 1000000, 65536 }, ["deepseek-v4.1-flash-free"] = { 200000, 32000 },
		["glm-5.3-flash-free"] = { 200000, 32000 },
		["muse-spark-1.3-contributor-free"] = { 1048576, 131072 }, ["nemotron-3.5-lightning-free"] = { 262144, 262144 },
		["nemotron-3-ultra-free"] = { 1000000, 128000 }, ["big-pickle"] = { 160000, 32000 },
	}
	for id, limits in pairs(expected) do
		check("CLI input window " .. id, traits.contextWindow(id, ZEN) == limits[1])
		check("CLI output ceiling " .. id, traits.maxOutput(id, ZEN) == limits[2])
	end
	check("explicit GPT input cap is respected", traits.contextWindow("gpt-6.1-sol", OPENAI) == 922000)
	check("Zen output differs from direct DeepSeek", traits.maxOutput("deepseek-v4-flash", ZEN) == 384000
		and traits.maxOutput("deepseek-v4-flash", provider("https://api.deepseek.com/v1")) == 393216)
	f.healthy(); f.close()
end)

case("native Gemini current models enforce their distinct hop limits and effort scales", function()
	local f = F.new(); local registry = f.env.require("provider/registry"); local config = f.env.require("runtime/config")
	local adapter = f.env.require("provider/gemini"); local record = registry.blank("google")
	record.id, record.apiKey = "gemini-current-fixture", "fixture-key"
	record.params = { generationConfig = { maxOutputTokens = 1000000, temperature = 0.7, topP = 0.9, topK = 4 } }
	for _, id in ipairs({ "gemini-4-carbon", "gemini-4-argon" }) do
		record.model = id
		local request = { messages = { { role = "user", content = "Hello" } }, effort = "xhigh", stream = false,
			extra = { generationConfig = { maxOutputTokens = 999999 } } }
		local body = adapter.buildBody(record, request)
		check("native nonstreaming cap survives both raw override layers " .. id, body.generationConfig.maxOutputTokens == 32768)
		check("current Gemini effort clamps to high " .. id, body.generationConfig.thinkingConfig.thinkingLevel == "HIGH")
		check("current Gemini omits unsupported sampling " .. id, body.generationConfig.temperature == nil
			and body.generationConfig.topP == nil and body.generationConfig.topK == nil)
		request.stream = true
		check("native streaming retains the larger ceiling " .. id, adapter.buildBody(record, request).generationConfig.maxOutputTokens == 65536)
		request.outputCeiling = 8192
		check("temporary request ceiling remains lower " .. id, adapter.buildBody(record, request).generationConfig.maxOutputTokens == 8192)
	end
	record.model = "gemini-4-hydrogen"
	local hydrogen = adapter.buildBody(record, { messages = {}, effort = "xhigh", stream = false })
	check("Hydrogen keeps its separate nonstreaming ceiling and xhigh", hydrogen.generationConfig.maxOutputTokens == 65536
		and hydrogen.generationConfig.thinkingConfig.thinkingLevel == "XHIGH")
	config.set("agent.forceSampling", { ["gemini-4-hydrogen"] = true })
	check("an explicit sampling claim stays effective", adapter.buildBody(record, { messages = {}, stream = false }).generationConfig.temperature == 0.7)
	config.set("agent.forceContext", { ["gemini-4-hydrogen"] = 77777 })
	check("new model metadata preserves a user context override", f.env.require("provider/traits").contextWindow(record.model, record) == 77777)
	check("builder leaves provider raw overrides unchanged", record.params.generationConfig.maxOutputTokens == 1000000 and record.params.generationConfig.temperature == 0.7)
	f.healthy(); f.close()
end)

case("Gemini dispatch uses its resolved stream choice for the native hop limit", function()
	local f = F.new(); local registry = f.env.require("provider/registry"); local config = f.env.require("runtime/config")
	local adapter = f.env.require("provider/gemini"); local transport = f.env.require("net/transport")
	local record = registry.blank("google"); record.id, record.apiKey, record.model = "gemini-hop-fixture", "fixture-key", "gemini-4-carbon"
	record.params = { generationConfig = { maxOutputTokens = 1000000 } }
	local sent = {}
	f.h.http.handler = function(entry)
		sent[#sent + 1] = { url = entry.url, body = f.h.json.decode(entry.body) }
		return { StatusCode = 200, Body = f.h.json.encode({ candidates = { { content = { parts = { { text = "Fixture answer" } } }, finishReason = "STOP" } } }) }
	end
	local function complete(request)
		request = request or {}; request.messages = { { role = "user", content = "Hello" } }; request.attempts = 1
		return f.run(function() return adapter.complete(record, request) end)
	end
	config.set("agent.stream", false); record.stream = true
	assert(complete())
	check("global nonstreaming preference reaches the builder", sent[1].body.generationConfig.maxOutputTokens == 32768
		and sent[1].url:find(":generateContent?", 1, true))
	assert(complete({ stream = true }))
	check("explicit streaming preference reaches the larger cap", sent[2].body.generationConfig.maxOutputTokens == 65536
		and sent[2].url:find(":streamGenerateContent?", 1, true))
	config.set("agent.stream", true); record.stream = false
	assert(complete())
	check("record-level nonstreaming preference is respected", sent[3].body.generationConfig.maxOutputTokens == 32768)
	transport.streamForced = function() return true end
	assert(complete({ stream = false }))
	check("forced transport streaming is resolved before building", sent[4].body.generationConfig.maxOutputTokens == 65536
		and sent[4].url:find(":streamGenerateContent?", 1, true))
	f.healthy(); f.close()
end)

case("catalog reasoning flags preserve protocol rules and user overrides", function()
	local f = F.new(); local traits = f.env.require("provider/traits")
	local config = f.env.require("runtime/config")
	check("reasoning support does not imply Anthropic adaptive shape", traits.of("gpt-6.1-sol").reasoning == true and traits.thinkingStyle("gpt-6.1-sol") == nil)
	check("existing cat-jam protocol rule is preserved", traits.thinkingStyle("cat-jam-free") == "adaptive" and traits.maxTools("cat-jam-free") == 128)
	config.set("agent.forceContext", { ["big-pickle"] = 64000 })
	config.set("agent.forceReasoning", { ["gpt-6.1-sol"] = true })
	check("manual context wins over current catalog", traits.contextWindow("big-pickle", ZEN) == 64000)
	check("manual reasoning claim remains effective", traits.thinkingStyle("gpt-6.1-sol") == "adaptive")
	f.healthy(); f.close()
end)

suite.finish()
