-- Repeated work and small runtime contracts: cached digests, one-pass permission
-- checks, checksums, argument repair, provider order and log redaction.
-- Synthetic data only; no provider is contacted.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Internal efficiency")
local case, check = suite.case, suite.check
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local function provider(id, order, enabled)
	return { id = id, preset = "custom", label = id, baseUrl = "https://" .. id .. ".fixture/v1", api = "openai", authStyle = "bearer",
		apiKey = "sk-" .. (id .. string.rep("k", 48)):sub(1, 48), enabled = enabled ~= false, order = order, model = "m", models = { "m" } }
end

case("a key is hashed once across many provider lookups", function()
	local f = F.new()
	local sha = f.env.require("runtime/credential_sha256")
	local digest, count = sha.digest, 0
	sha.digest = function(...) count = count + 1; return digest(...) end
	local config = f.env.require("runtime/config"); config.load()
	local registry, retirement = f.env.require("provider/registry"), f.env.require("runtime/provider_retirement")
	config.set("providers.list", { provider("one", 1) }); config.set("providers.active", "one")
	local record = registry.get("one")
	retirement.hasKey(record); count = 0
	for step = 1, 20 do
		check("not retired", not retirement.hasKey(record))
		config.set("ui.scratch", step)
	end
	check("no digest is repeated", count == 0)
	retirement.forget(); retirement.hasKey(record)
	check("a forgotten key is hashed again", count == 1)
	f.healthy(); f.close()
end)

case("one permission pass gives the same verdicts", function()
	local f = F.new()
	local config, permissions = f.env.require("runtime/config"), f.env.require("agent/permissions")
	config.set("permissions.rules", { file_write = "allow", script_run = "deny" })
	for _, mode in ipairs(permissions.MODES) do
		config.set("permissions.mode", mode)
		local verdict = permissions.checker()
		for _, tool in ipairs({ { name = "file_write", risk = "write" }, { name = "script_run", risk = "danger" },
			{ name = "file_read", risk = "read" }, { name = "other" }, { name = "odd", risk = "unknown" } }) do
			local a, b = permissions.check(tool); local c, d = verdict(tool)
			check(mode .. " " .. tool.name, a == c and b == d and a ~= nil)
		end
	end
	f.close()
end)

case("the shared checksum equals DJB2 one byte at a time", function()
	local f = F.new(); local util = f.env.require("runtime/util")
	for size = 0, 70 do
		local parts = {}
		for index = 1, size do parts[index] = string.char(size % 2 == 0 and 255 or (index * 73 + size) % 256) end
		local text = table.concat(parts)
		for _, seed in ipairs({ 5381, 0, 4294967295 }) do
			local expected = seed
			for index = 1, #text do expected = (expected * 33 + text:byte(index)) % 4294967296 end
			check("length " .. size, util.checksum(text, seed) == expected)
		end
		check("default seed", util.checksum(text) == util.checksum(text, 5381))
	end
	local codec, value = f.env.require("runtime/credential_codec"), { text = string.rep("fixture caf\195\169 ", 90) }
	check("the credential codec still round trips past its mask length", codec.decode(codec.encode(value)).text == value.text)
	f.close()
end)

case("arguments with real line breaks inside quotes are repaired", function()
	local f = F.new(); local schema, util = f.env.require("agent/schema"), f.env.require("runtime/util")
	-- The offline JSON reader takes raw control characters. The JSON standard does not.
	local decode = util.decode
	util.decode = function(text, ...)
		for quoted in text:gsub("\\\\.", ""):gmatch('"([^"]*)"') do if quoted:find("[%z\1-\31]") then return nil end end
		return decode(text, ...)
	end
	local value = schema.repairJson('{"source": "local a = \\"x\\"\n\tprint(a)\r\n", "n": 1}')
	check("every character is kept", type(value) == "table" and value.source == 'local a = "x"\n\tprint(a)\r\n' and value.n == 1)
	value = schema.repairJson('{"path": "a\\\\", "list": [1, {"b": "]}"')
	check("brackets and escapes inside quotes do not confuse the closer", type(value) == "table" and value.path == "a\\" and value.list[2].b == "]}")
	f.close()
end)

case("a secret cut off by the log limit is still masked", function()
	local f = F.new(); local log = f.env.require("runtime/log")
	log.info("http", "request", '{"model":"m","apiKey":"fixture-cut-secret-value')
	log.info("http", "request", '{"model":"plain-model-name')
	local text = log.export()
	check("secret masked", not has(text, "fixture-cut-secret-value"))
	check("ordinary field kept", has(text, "plain-model-name"))
	f.close()
end)

case("providers keep distinct places", function()
	local f = F.new(); local config = f.env.require("runtime/config"); config.load()
	local registry = f.env.require("provider/registry")
	config.set("providers.list", { provider("c", 3), provider("off", 1, false), provider("b", 2) })
	local added = provider("", 0); added.id, added.label = "", "Newest"
	added.apiKey = "sk-new" .. string.rep("k", 40); added.baseUrl = "https://new.fixture/v1"
	check("saved", registry.save(added))
	check("remove", registry.remove("b"))
	local another = provider("", 0); another.id, another.label = "", "Another"; another.baseUrl = "https://another.fixture/v1"
	check("saved after a removal", registry.save(another))
	local seen = {}
	for _, record in ipairs(registry.list()) do check("no shared number", not seen[record.order]); seen[record.order] = true end
	config.set("providers.active", "c"); registry.remove("c")
	check("the next enabled provider shown takes over", config.get("providers.active") == added.id)
	config.set("providers.list", { provider("x", 1), provider("y", 1), provider("z", 1) })
	local second = registry.list()[2].id
	check("moved", registry.reorder(second, -1))
	check("providers that shared a number can be reordered", registry.list()[1].id == second)
	f.healthy(); f.close()
end)

case("an anchored pattern matches the start of the source only", function()
	local f = F.new(); local text = f.env.require("runtime/code_text")
	check("once", text.search("ababab", "^ab", { pattern = true }).total == 1)
	check("a literal caret is not an anchor", text.search("^a ^a", "^a", {}).total == 2)
	check("other patterns still repeat", text.search("ababab", "ab", { pattern = true }).total == 3)
	f.close()
end)

case("updating an older memory changes the entry that is read", function()
	local f = F.new(); local config = f.env.require("runtime/config"); config.load()
	local state = f.env.require("agent/state")
	state.remember("old_key", "first")
	for _, entry in ipairs(state.memoryList()) do if entry.key == "old_key" then entry.key = "old key" end end
	local saved = state.remember("old key", "second")
	local found, copies = nil, 0
	for _, entry in ipairs(state.memoryList()) do
		if entry.key == "old key" then found = entry.value end
		if entry.key:gsub("[ _]", "") == "oldkey" then copies = copies + 1 end
	end
	check("the stored entry is updated", saved and found == "second" and copies == 1)
	f.close()
end)

suite.finish()
