-- Reuse encoded JSON for list entries that did not change since the last save.
--
-- A long conversation is saved at every tool step, and nearly all of it is the
-- same as the previous checkpoint. Entries are compared with a private copy, so
-- a public in-place edit is always encoded again. Strings compare by identity.
return function(env)
	local util = env.require("runtime/util")
	local M = {}

	local function same(left, right, depth)
		if left == right then return true end
		depth = depth or 1
		if type(left) ~= "table" or type(right) ~= "table" or depth > 24 then return false end
		for key, value in pairs(left) do if not same(value, right[key], depth + 1) then return false end end
		for key in pairs(right) do if left[key] == nil then return false end end
		return true
	end

	M.same = same

	function M.new()
		local cache = { encoded = 0, reused = 0 }
		local entries = {}
		-- `keys[index]` is the stable identity of `values[index]`. Entries that left
		-- the list are released by the same pass that encodes the remaining ones.
		function cache.array(keys, values)
			local kept, parts = {}, {}
			cache.encoded, cache.reused = 0, 0
			for index, value in ipairs(values) do
				local key = keys[index]
				local entry = entries[key]
				if entry and same(entry.value, value, 1) then cache.reused = cache.reused + 1
				else
					entry = { value = util.deepCopy(value), json = util.encode(value) }
					cache.encoded = cache.encoded + 1
				end
				kept[key], parts[index] = entry, entry.json
			end
			entries = kept
			return util.rawJson("[" .. table.concat(parts, ",") .. "]")
		end
		function cache.release() entries = {} end
		return cache
	end
	return M
end
