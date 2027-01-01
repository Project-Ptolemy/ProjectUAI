-- Exercise the Roblox SHA-256 adapter with synthetic input and local buffers.
-- LuaJIT uses a small buffer stand-in. Lune supplies real Luau buffers.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Vault engine hashing")
local case, check = suite.case, suite.check

local function mockBuffer()
	local B = {}
	function B.create(size) return { data = string.rep("\0", size) } end
	function B.len(b) return #b.data end
	function B.tostring(b) return b.data end
	function B.fromstring(s) return { data = s } end
	function B.writestring(b, at, s)
		assert(at >= 0 and at + #s <= #b.data)
		b.data = b.data:sub(1, at) .. s .. b.data:sub(at + #s + 1)
	end
	function B.copy(b, at, other) B.writestring(b, at, other.data) end
	function B.fill(b, at, byte) B.writestring(b, at, string.rep(string.char(byte), #b.data - at)) end
	function B.writeu32(b, at, value)
		B.writestring(b, at, string.char(value % 256, math.floor(value / 256) % 256,
			math.floor(value / 65536) % 256, math.floor(value / 16777216) % 256))
	end
	function B.readu32(b, at)
		local x, y, z, w = b.data:byte(at + 1, at + 4)
		return x + 256 * (y + 256 * (z + 256 * w))
	end
	return B
end

local function fixture(fault, at)
	local f = F.new()
	local sandbox, B, algorithm = f.h.sandbox, buffer or mockBuffer(), {}
	if not sandbox.bit32.byteswap then
		local swap = require("bit").bswap
		sandbox.bit32 = setmetatable({ byteswap = function(n) return swap(n) % 4294967296 end }, { __index = sandbox.bit32 })
	end
	sandbox.buffer = B
	local sha = f.env.require("runtime/credential_sha256")
	sandbox.Enum = { HashAlgorithm = { Sha256 = algorithm } }
	local service = setmetatable({}, { __type = "Instance" })
	function service:IsA(name) return name == "EncodingService" end
	f.calls, f.inputs = 0, {}
	function service:ComputeBufferHash(input, selected)
		assert(selected == algorithm and B.len(input) == 96)
		f.calls = f.calls + 1
		f.inputs[input] = true
		if f.calls == at then
			if fault == "throw" then error("private host detail") end
			if fault == "short" then return B.create(31) end
			if fault == "wrong" then return B.create(32) end
		end
		return B.fromstring(sha.digest(B.tostring(input)))
	end
	f.env.services.EncodingService = service
	function f.cleared()
		local count = 0
		for input in pairs(f.inputs) do
			count = count + 1
			if B.tostring(input) ~= string.rep("\0", 96) then return false end
		end
		return count == 2
	end
	f.crypto = f.env.require("runtime/credential_crypto")
	return f
end

local password, salt = string.rep("long synthetic phrase ", 4) .. "\0\195\169", "\255test\0salt"
case("both key halves and progress match the portable implementation", function()
	local f = fixture()
	local expected = assert(f.crypto.derive(password, salt, 131))
	check("the portable operation makes no engine calls", f.calls == 0)
	local reports = {}
	local result = f.crypto.derive(password, salt, 131, function(done, total)
		assert(total == 262)
		reports[#reports + 1] = done
	end, true)
	check("the engine participates after its public probe", f.calls == 2 + 4 * 130)
	check("both 32-byte halves agree", result == expected and #result == 64)
	check("the same work is reported once", table.concat(reports, ",") == "0,128,256,262")
	check("buffers are cleared on success", f.cleared())
	f.healthy(); f.close()
end)

case("only a working engine gets keyed buffers", function()
	local f = fixture("wrong", 2)
	local expected = assert(f.crypto.derive(password, salt, 5))
	check("a bad probe switches to portable hashing", f.crypto.derive(password, salt, 5, nil, true) == expected and f.calls == 2)
	local service = f.env.services.EncodingService
	f.env.services.EncodingService = { IsA = service.IsA, ComputeBufferHash = service.ComputeBufferHash }
	check("a table with matching methods cannot receive keyed input", f.crypto.derive(password, salt, 5, nil, true) == expected
		and f.calls == 2)
	f.env.services.EncodingService = nil
	check("missing service is supported", f.crypto.derive(password, salt, 5, nil, true) == expected)
	f.healthy(); f.close()
end)

case("a full-length incorrect digest after the probe cannot open saved data", function()
	local f = fixture("wrong", 4)
	local key = assert(f.crypto.derive(password, salt, 5))
	local sealed = assert(f.crypto.seal(key, "synthetic payload"))
	local derived = assert(f.crypto.derive(password, salt, 5, nil, true))
	local opened, why = f.crypto.open(derived, sealed)
	check("authentication refuses a corrupted derivation", f.calls == 18 and derived ~= key
		and opened == nil and why == f.crypto.error and f.cleared())
	f.healthy(); f.close()
end)

case("interrupted engine calls finish in Luau without losing an iteration", function()
	for _, fault in ipairs({ "short", "throw" }) do
		for _, at in ipairs({ 3, 4, 19, 30 }) do
			local f = fixture(fault, at)
			local expected = assert(f.crypto.derive(password, salt, 8))
			local result = f.crypto.derive(password, salt, 8, nil, true)
			check("exact continuation on " .. fault .. " at " .. at, result == expected and f.calls == at and f.cleared())
			f.healthy(); f.close()
		end
	end
end)

case("the vault routes reads only and cancellation returns no key", function()
	local f = fixture()
	local vault = f.env.require("runtime/credential_vault")
	local value = { version = 1, cipher = "aes-256-siv", kdf = "pbkdf2-hmac-sha256", iterations = 600000,
		salt = "uai-vault-v1:00000000-0000-4000-8000-000000000001", data = string.rep("0", 32) }
	local options = { progress = function(done) return done == 0 end }
	local created, key = vault.create("synthetic fixture words", options)
	check("setup stays portable", not created and not key and f.calls == 0)
	local count
	options.progress = function(done, total) count = total; return done == 0 end
	local partial, why = vault.derive("synthetic fixture words", value, options)
	check("the stored iteration count is respected", count == 1200000 and f.calls == 2 + 2 * 127)
	check("cancellation clears scratch space without activating a key", partial == nil and why == "Cancelled"
		and vault.key(value) == nil and f.cleared())
	f.healthy(); f.close()
end)
suite.finish()
