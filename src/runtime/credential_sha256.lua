-- SHA-256 (FIPS 180-4), HMAC (RFC 2104) and PBKDF2 (RFC 8018).
-- Internal binary primitives for the password vault. No executor crypto or randomness.
-- PBKDF2 caches keyed SHA states and keeps intermediate digests as 32-bit words.
return function(env)
	local M = { error = "Credential cryptography failed.", maxIterations = 2000000, available = false }
	if type(bit32) ~= "table" or type(bit32.band) ~= "function" or type(bit32.bxor) ~= "function"
		or type(bit32.rshift) ~= "function" or type(bit32.rrotate) ~= "function" then
		function M.digest() return nil, M.error end
		function M.hmac() return nil, M.error end
		function M.derive64() return nil, M.error end
		return M
	end
	M.available = true
	local band, bxor = bit32.band, bit32.bxor
	local rshift, rotate = bit32.rshift, bit32.rrotate
	local byte, char, concat = string.byte, string.char, table.concat
	local MOD = 4294967296
	-- How often a new vault's derivation repeats an engine round in Luau.
	local CHECK_EVERY = 64
	local INITIAL = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
		0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
	local K = {
		0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
		0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
		0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
		0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
		0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
		0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
		0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
		0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
	}
	local function copy(state)
		local out = {}
		for index = 1, 8 do out[index] = state[index] end
		return out
	end
	local function word(value)
		return char(rshift(value, 24), band(rshift(value, 16), 255), band(rshift(value, 8), 255), band(value, 255))
	end
	local function readWord(text, offset)
		local a, b, c, d = byte(text, offset, offset + 3)
		return ((a * 256 + b) * 256 + c) * 256 + d
	end
	local function raw(state)
		local out = {}
		for index = 1, 8 do out[index] = word(state[index]) end
		return concat(out)
	end
	-- Password unlocking runs this 400,000 times, so the eight working variables are
	-- renamed by unrolling eight rounds instead of being shifted along in every one.
	-- choice(e, f, g) is g ~ (e & (f ~ g)). majority(a, b, c) is b ~ ((a ~ b) & (b ~ c)),
	-- and its a ~ b is the next round's b ~ c, carried between rounds in x and y.
	-- Sums stay unreduced until they are stored: at most seven words, well inside 2^53.
	local function compress(state, words)
		for index = 17, 64 do
			local p, q = words[index - 15], words[index - 2]
			words[index] = (words[index - 16] + bxor(rotate(p, 7), rotate(p, 18), rshift(p, 3))
				+ words[index - 7] + bxor(rotate(q, 17), rotate(q, 19), rshift(q, 10))) % MOD
		end
		local a, b, c, d, e, f, g, h = state[1], state[2], state[3], state[4], state[5], state[6], state[7], state[8]
		local t, x, y = 0, 0, bxor(b, c)
		for index = 1, 57, 8 do
			t = h + bxor(rotate(e, 6), rotate(e, 11), rotate(e, 25)) + bxor(g, band(e, bxor(f, g))) + K[index] + words[index]
			x = bxor(a, b)
			d, h = (d + t) % MOD, (t + bxor(rotate(a, 2), rotate(a, 13), rotate(a, 22)) + bxor(b, band(x, y))) % MOD
			t = g + bxor(rotate(d, 6), rotate(d, 11), rotate(d, 25)) + bxor(f, band(d, bxor(e, f))) + K[index + 1] + words[index + 1]
			y = bxor(h, a)
			c, g = (c + t) % MOD, (t + bxor(rotate(h, 2), rotate(h, 13), rotate(h, 22)) + bxor(a, band(y, x))) % MOD
			t = f + bxor(rotate(c, 6), rotate(c, 11), rotate(c, 25)) + bxor(e, band(c, bxor(d, e))) + K[index + 2] + words[index + 2]
			x = bxor(g, h)
			b, f = (b + t) % MOD, (t + bxor(rotate(g, 2), rotate(g, 13), rotate(g, 22)) + bxor(h, band(x, y))) % MOD
			t = e + bxor(rotate(b, 6), rotate(b, 11), rotate(b, 25)) + bxor(d, band(b, bxor(c, d))) + K[index + 3] + words[index + 3]
			y = bxor(f, g)
			a, e = (a + t) % MOD, (t + bxor(rotate(f, 2), rotate(f, 13), rotate(f, 22)) + bxor(g, band(y, x))) % MOD
			t = d + bxor(rotate(a, 6), rotate(a, 11), rotate(a, 25)) + bxor(c, band(a, bxor(b, c))) + K[index + 4] + words[index + 4]
			x = bxor(e, f)
			h, d = (h + t) % MOD, (t + bxor(rotate(e, 2), rotate(e, 13), rotate(e, 22)) + bxor(f, band(x, y))) % MOD
			t = c + bxor(rotate(h, 6), rotate(h, 11), rotate(h, 25)) + bxor(b, band(h, bxor(a, b))) + K[index + 5] + words[index + 5]
			y = bxor(d, e)
			g, c = (g + t) % MOD, (t + bxor(rotate(d, 2), rotate(d, 13), rotate(d, 22)) + bxor(e, band(y, x))) % MOD
			t = b + bxor(rotate(g, 6), rotate(g, 11), rotate(g, 25)) + bxor(a, band(g, bxor(h, a))) + K[index + 6] + words[index + 6]
			x = bxor(c, d)
			f, b = (f + t) % MOD, (t + bxor(rotate(c, 2), rotate(c, 13), rotate(c, 22)) + bxor(d, band(x, y))) % MOD
			t = a + bxor(rotate(f, 6), rotate(f, 11), rotate(f, 25)) + bxor(h, band(f, bxor(g, h))) + K[index + 7] + words[index + 7]
			y = bxor(b, c)
			e, a = (e + t) % MOD, (t + bxor(rotate(b, 2), rotate(b, 13), rotate(b, 22)) + bxor(c, band(y, x))) % MOD
		end
		state[1], state[2], state[3], state[4] = (state[1] + a) % MOD, (state[2] + b) % MOD, (state[3] + c) % MOD, (state[4] + d) % MOD
		state[5], state[6], state[7], state[8] = (state[5] + e) % MOD, (state[6] + f) % MOD, (state[7] + g) % MOD, (state[8] + h) % MOD
	end
	local function block(state, text, offset, words)
		for index = 1, 16 do words[index] = readWord(text, offset + (index - 1) * 4) end
		compress(state, words)
	end
	local function finish(initial, text, preceding, onProgress)
		local state, words = copy(initial), {}
		local complete = #text - #text % 64
		local function progress(completed)
			if not onProgress then return true end
			local ok, keepGoing = pcall(onProgress, completed, #text)
			return ok and keepGoing ~= false
		end
		if not progress(0) then return nil end
		for offset = 1, complete, 64 do
			block(state, text, offset, words)
			if onProgress and (offset + 63) % 16384 == 0 and not progress(offset + 63) then return nil end
		end
		local bits = ((preceding or 0) + #text) * 8
		local tail = text:sub(complete + 1) .. "\128" .. string.rep("\0", (55 - #text) % 64)
			.. word(math.floor(bits / MOD)) .. word(bits % MOD)
		for offset = 1, #tail, 64 do block(state, tail, offset, words) end
		if onProgress and #text % 16384 ~= 0 and not progress(#text) then return nil end
		return state
	end
	function M.digest(text, onProgress)
		if type(text) ~= "string" or (onProgress ~= nil and type(onProgress) ~= "function") then return nil, M.error end
		local state = finish(INITIAL, text, 0, onProgress)
		if not state then return nil, M.error end
		return raw(state)
	end
	local function keyed(key)
		if #key > 64 then key = M.digest(key) end
		key = key .. string.rep("\0", 64 - #key)
		local inner, outer = {}, {}
		for index = 1, 64 do
			inner[index], outer[index] = char(bxor(byte(key, index), 0x36)), char(bxor(byte(key, index), 0x5c))
		end
		local inside, outside, words = copy(INITIAL), copy(INITIAL), {}
		local innerPad, outerPad = concat(inner), concat(outer)
		block(inside, innerPad, 1, words)
		block(outside, outerPad, 1, words)
		return inside, outside, innerPad, outerPad
	end
	local function authenticate(inside, outside, text)
		return finish(outside, raw(finish(inside, text, 64)), 64)
	end
	function M.hmac(key, text)
		if type(key) ~= "string" or type(text) ~= "string" then return nil, M.error end
		local inside, outside = keyed(key)
		return raw(authenticate(inside, outside, text))
	end
	-- Exactly one remaining block for a 32-byte message after a 64-byte HMAC pad.
	local function digestBlock(words)
		words[9] = 0x80000000
		for index = 10, 15 do words[index] = 0 end
		words[16] = 768
	end
	-- Only the fixed-size HMAC calls inside PBKDF2 can use Roblox's local
	-- SHA-256 primitive. The first HMAC, iteration count, XOR and progress
	-- stay in the same implementation on every host.
	local function engineHmac()
		local service = env.services and env.services.EncodingService
		if typeof(service) ~= "Instance" or not service:IsA("EncodingService") then return end
		local hash, algorithm = service.ComputeBufferHash, Enum.HashAlgorithm.Sha256
		local swap = bit32.byteswap
		local inner, outer = buffer.create(96), buffer.create(96)
		local function setPads(left, right)
			buffer.writestring(inner, 0, left)
			buffer.writestring(outer, 0, right)
		end
		local function clear()
			buffer.fill(inner, 0, 0)
			buffer.fill(outer, 0, 0)
		end
		local function step(current, result)
			-- Luau buffers store integers little-endian. SHA words are big-endian.
			for index = 1, 8 do buffer.writeu32(inner, 64 + (index - 1) * 4, swap(current[index])) end
			local middle = hash(service, inner, algorithm)
			if buffer.len(middle) ~= 32 then return false end
			buffer.copy(outer, 64, middle)
			local digest = hash(service, outer, algorithm)
			if buffer.len(digest) ~= 32 then return false end
			for index = 1, 8 do result[index] = swap(buffer.readu32(digest, (index - 1) * 4)) end
			return true
		end
		-- Check the complete binary round, including byte order, before putting
		-- any password-derived material in these buffers.
		local inside, outside, left, right = keyed("Project UAI self-test")
		setPads(left, right)
		local result = {}
		if not step(INITIAL, result) or raw(result) ~= raw(authenticate(inside, outside, raw(INITIAL))) then return end
		clear()
		return { step = step, setPads = setPads, clear = clear }
	end
	-- `engineUse` allows the local service: "open" when an authentication tag will
	-- check the key afterwards, "create" when nothing will. Creation therefore
	-- repeats the first, last and every 64th engine round of each half in Luau. Any
	-- fault discards the whole result and derives it again without the service.
	function M.derive64(password, salt, iterations, onProgress, engineUse)
		if type(password) ~= "string" or #password > 1024 or type(salt) ~= "string" or #salt > 1024
			or type(iterations) ~= "number" or iterations < 1 or iterations > M.maxIterations or iterations % 1 ~= 0
			or (onProgress ~= nil and type(onProgress) ~= "function") then return nil, M.error end
		local completed, total = 0, iterations * 2
		local function progress()
			if not onProgress then return true end
			local ok, keepGoing = pcall(onProgress, completed, total)
			return ok and keepGoing ~= false
		end
		if not progress() then return nil, M.error end
		local inside, outside, left, right = keyed(password)
		local engine
		local function release()
			if engine then pcall(engine.clear); engine = nil end
		end
		local creating = engineUse == "create"
		if (creating or engineUse == "open") and iterations > 1 and type(buffer) == "table" then
			local ok, candidate = pcall(engineHmac)
			if ok and candidate then
				engine = candidate
				if not pcall(engine.setPads, left, right) then release() end
			end
		end
		left, right = nil, nil
		local output, intermediate, words, inner, expected = {}, {}, {}, {}, {}
		local function bundledStep(current, result)
			for index = 1, 8 do words[index], inner[index], result[index] = current[index], inside[index], outside[index] end
			digestBlock(words)
			compress(inner, words)
			for index = 1, 8 do words[index] = inner[index] end
			digestBlock(words)
			compress(result, words)
		end
		for counter = 1, 2 do
			local u = authenticate(inside, outside, salt .. word(counter))
			local aggregate = copy(u)
			completed = completed + 1
			for iteration = 2, iterations do
				if engine then
					-- Commit only a complete HMAC. A failed call leaves u untouched,
					-- so an unlock finishes this exact iteration without restarting.
					local ok, complete = pcall(engine.step, u, intermediate)
					local sound = ok and complete
					if sound and creating and (iteration == 2 or iteration == iterations or iteration % CHECK_EVERY == 0) then
						bundledStep(u, expected)
						for index = 1, 8 do sound = sound and expected[index] == intermediate[index] end
					end
					if not sound then
						release()
						-- A new vault cannot trust the unchecked rounds before a fault.
						if creating then return M.derive64(password, salt, iterations, onProgress) end
					end
				end
				if not engine then bundledStep(u, intermediate) end
				u, intermediate = intermediate, u
				for index = 1, 8 do aggregate[index] = bxor(aggregate[index], u[index]) end
				completed = completed + 1
				-- Keep cancellation responsive in native Luau; the vault separately
				-- throttles frame yields by elapsed time rather than every batch.
				if completed % 128 == 0 and not progress() then release(); return nil, M.error end
			end
			output[counter] = raw(aggregate)
		end
		release()
		if not progress() then return nil, M.error end
		return concat(output)
	end
	return M
end
