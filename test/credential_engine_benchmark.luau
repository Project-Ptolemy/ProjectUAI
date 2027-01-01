-- Run from the repository root with lune run test/credential_engine_benchmark.luau
-- Synthetic vault only. Lune's native SHA-256 and hex conversion stand in for
-- EncodingService. Timings exclude frame waits and cannot predict Roblox latency.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local calls, bytes = 0, {}
for i = 0, 255 do bytes[string.format("%02x", i)] = string.char(i) end
roblox.implementMethod("EncodingService", "ComputeBufferHash", function(_, input, algorithm)
	assert(algorithm == roblox.Enum.HashAlgorithm.Sha256)
	calls = calls + 1
	local digest = serde.hash("sha256", buffer.tostring(input))
	return buffer.fromstring((digest:gsub("..", bytes)))
end)

local scheduler = { wait = function() end }
local service = roblox.Instance.new("EncodingService")
local loaded, env = {}, { services = { EncodingService = service }, hs = {} }
function env.hs:GenerateGUID() return "00000000-0000-4000-8000-000000000001" end
function env.hs:JSONEncode(value) return serde.encode("json", value) end
function env.hs:JSONDecode(value) return serde.decode("json", value) end
function env.require(id)
	if not loaded[id] then
		local source = fs.readFile("src/" .. id .. ".lua")
		-- Bind just the two Roblox globals as locals. A custom environment
		-- disables Luau's fast calls to built-ins and skews the comparison.
		local chunk = luau.load("local Enum, task = ...\n" .. source, { debugName = id })
		loaded[id] = chunk(roblox.Enum, scheduler)(env)
	end
	return loaded[id]
end

local vault = env.require("runtime/credential_vault")
local password = "synthetic benchmark passphrase only"
local function create(engine)
	env.services.EncodingService = engine
	local started = os.clock()
	local template, key, why = vault.create(password)
	local elapsed = os.clock() - started
	assert(template and #key == 64, why)
	return elapsed, template, key
end
local portableSetup, template, key = create(nil)
assert(calls == 0)
local acceleratedSetup, _, sameKey = create(service)
-- The fixed GUID above gives both vaults the same salt, so the keys must match.
assert(sameKey == key and calls == 2 + 4 * (template.iterations - 1))
calls = 0
local sealed = assert(vault.seal(template, key, { marker = "synthetic payload" }))

local function unlock(engine)
	env.services.EncodingService = engine
	local started = os.clock()
	local derived = assert(vault.derive(password, sealed))
	local payload = assert(vault.open(sealed, derived))
	local elapsed = os.clock() - started
	assert(derived == key and payload.marker == "synthetic payload")
	return elapsed
end
local portable = unlock(nil)
assert(calls == 0)
local accelerated = unlock(service)
local expectedCalls = 2 + 4 * (sealed.iterations - 1)
assert(calls == expectedCalls, "the native SHA-256 adapter did not run to completion")
local wrong = assert(vault.derive("a different synthetic phrase", sealed))
local rejected, reason = vault.open(sealed, wrong)
assert(calls == expectedCalls * 2 and rejected == nil and reason == vault.passwordError)
print(string.format("Lune synthetic setup, %d iterations, portable %.3fs, native SHA-256 adapter %.3fs (%.2fx)",
	sealed.iterations, portableSetup, acceleratedSetup, portableSetup / acceleratedSetup))
print(string.format("Lune synthetic unlock, %d iterations, portable %.3fs, native SHA-256 adapter %.3fs (%.2fx)",
	sealed.iterations, portable, accelerated, portable / accelerated))
print("Both 64-byte keys match. Authenticated open succeeded and the incorrect password was rejected.")
