-- What script mods remember between runs. One small JSON file per mod; a damaged or
-- oversized file reads as empty and is replaced by the next save.
return function(env)
	local util = env.require("runtime/util")
	local fsx = env.require("runtime/fsx")
	local document = env.require("runtime/ui_mod_document")
	local M = { limits = { file = 65536, keys = 64, key = 64 } }
	local cache = {}
	local function path(id) return "ui_mods/data/" .. id .. ".json" end
	local function load(id)
		if cache[id] then return cache[id] end
		local raw = fsx.enabled and fsx.read(path(id)) or nil
		local value = type(raw) == "string" and #raw <= M.limits.file and util.decode(raw) or nil
		cache[id] = type(value) == "table" and value or {}
		return cache[id]
	end
	-- Plain data only. A cycle, a function or an instance would not survive the file.
	local function plain(value, depth)
		local kind = type(value)
		if kind == "string" then return util.validUtf8(value) end
		if kind == "boolean" then return true end
		if kind == "number" then return value == value and math.abs(value) < math.huge end
		if kind ~= "table" or depth > 6 then return false end
		for key, item in pairs(value) do
			if type(key) ~= "string" and type(key) ~= "number" or not plain(item, depth + 1) then return false end
		end
		return true
	end
	local function validKey(key) return type(key) == "string" and #key >= 1 and #key <= M.limits.key and util.validUtf8(key) end
	function M.get(id, key)
		if not document.validId(id) or not validKey(key) then return nil end
		return util.deepCopy(load(id)[key])
	end
	function M.set(id, key, value)
		if not document.validId(id) or not validKey(key) then return nil, "Use a key of 1-64 bytes" end
		if value ~= nil and not plain(value, 1) then return nil, "Only text, numbers, booleans and plain tables can be saved" end
		local values = util.copy(load(id)); values[key] = util.deepCopy(value)
		if util.count(values) > M.limits.keys then return nil, "A mod can keep at most 64 values" end
		local json = util.encode(values)
		if type(json) ~= "string" or #json > M.limits.file then return nil, "A mod can keep at most 64 KiB" end
		cache[id] = values
		if not fsx.enabled then return true, "This host keeps the value for this run only" end
		if not fsx.write(path(id), json) or fsx.read(path(id)) ~= json then return nil, "The value could not be written; it is kept for this run" end
		return true
	end
	env.require("runtime/dispose").add(function() cache = {} end, "UI mod data")
	return M
end
