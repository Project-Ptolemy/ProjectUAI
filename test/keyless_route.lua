-- The keyless route offered when OpenCode declines a free model.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Keyless route")
local case, check = suite.case, suite.check

case("the first use adds a keyless connection and later uses keep it", function()
	local f = F.new()
	local registry, route = f.env.require("provider/registry"), f.env.require("provider/keyless_route")
	local before = registry.count()
	local ok, record = route.use()
	check("the connection is saved, free, keyless and active", ok and registry.count() == before + 1 and record.authStyle == "none"
		and record.apiKey == "" and record.model == "kilo-auto/free" and registry.active().id == record.id)
	check("it goes to the official gateway directly", registry.endpoint(record, "/chat/completions") == "https://api.kilo.ai/api/gateway/chat/completions")
	registry.setModel(record.id, "recursive/flint-v1.1:free")
	registry.get(record.id).enabled = false
	local again, same = route.use()
	check("a second use reuses it, turned on, with the chosen free model", again and same.id == record.id
		and registry.count() == before + 1 and same.enabled and same.model == "recursive/flint-v1.1:free")
	registry.setModel(record.id, "stealth/glyph-cluster")
	route.use()
	check("a free model without free in its name is kept", registry.get(record.id).model == "stealth/glyph-cluster")
	registry.setModel(record.id, "anthropic/claude-haiku-4.5")
	route.use()
	check("a paid model without a key returns to a free one", registry.get(record.id).model == "kilo-auto/free")
	local keyed = registry.get(record.id)
	keyed.authStyle = "bearer"
	assert(f.env.require("runtime/provider_keys").add(keyed, "fixture-key")); assert(registry.save(keyed))
	registry.setModel(record.id, "anthropic/claude-haiku-4.5")
	route.use()
	check("a keyed connection keeps its own model", registry.get(record.id).model == "anthropic/claude-haiku-4.5")
	f.healthy(); f.close()
end)

case("only a free-model refusal offers the switch", function()
	local f = F.new()
	local support = f.env.require("runtime/support")
	for _, text in ipairs({ "HTTP 429: FreeUsageLimitError", "OpenCode's free tier can only be used from within OpenCode",
		"Free usage limit reached. Free models work in OpenCode" }) do
		check("recognised: " .. text, support.opencodeFreeRefusal(text))
		check("explained once", support.error(support.error(text)) == support.error(text))
	end
	for _, text in ipairs({ "HTTP 429: rate limit exceeded", "HTTP 401: invalid API key", "deadline: nothing returned" }) do
		check("ignored: " .. text, not support.opencodeFreeRefusal(text))
	end
	f.healthy(); f.close()
end)

case("the failed turn switches provider and retries", function()
	local f = F.new()
	local message, registry = f.env.require("ui/chat/message"), f.env.require("provider/registry")
	local frame = f.h.Instance.new("Frame", f.h.screen() or f.env.root)
	frame.Size = f.h.dt.UDim2.fromOffset(400, 600)
	local retried = 0
	local function notice(text)
		return message.notice(frame, { tone = "bad", text = text, onContinue = function() end, onRetry = function() retried = retried + 1 end }, 1)
	end
	notice("HTTP 401: invalid API key")
	check("an ordinary failure has no switch", f.h.byName("UseKeylessRoute", frame) == nil)
	notice(f.env.require("runtime/support").error("OpenCode's free tier can only be used from within OpenCode"))
	local button = f.h.byName("UseKeylessRoute", frame)
	check("the refusal offers it", button and f.h.textOf(button):find("Kilo Code", 1, true) ~= nil and retried == 0)
	f.h.click(button)
	check("one press selects it and retries once", retried == 1 and registry.active().preset == "kilo")
	f.healthy(); f.close()
end)

suite.finish()
