-- Settings with a value of the wrong kind.
--
-- A file edited by hand or written by another script can be valid JSON and still
-- hold text where a number belongs. One such value used to stop startup, so each is
-- put back to its default here and the rest is kept. Unknown fields are left alone.
return function(env)
	local util = env.require("runtime/util")
	local M = {}
	local SCALAR = { string = true, number = true, boolean = true }
	-- Maps whose keys are the user's own, and what each may hold.
	local MAPS = {
		{ "agent.forceReasoning", { boolean = true } }, { "agent.forceSampling", { boolean = true } },
		{ "agent.forceContext", { number = true } }, { "agent.disabledGroups", { boolean = true } },
		{ "skills.disabled", { boolean = true } }, { "ui.modelFavorites", { table = true } }, { "ui.recentModels", { table = true } },
		{ "identity.extraHeaders", SCALAR },
	}
	local TEXT = { "label", "baseUrl", "apiKey", "model" }
	local OPTIONAL = { preset = "string", authStyle = "string", api = "string", wsUrl = "string", note = "string",
		requires = "string", opencodeSession = "string", stream = "boolean", claudeUa = "boolean", enabled = "boolean",
		order = "number", headers = "table", query = "table", params = "table", health = "table", keyRotation = "table" }
	local HEALTH = { ok = 0, fail = 0, streak = 0, lastError = "", cooldownUntil = 0, lastMs = 0 }

	-- A list where a map belongs. An empty table is either.
	local function isList(value) return next(value) ~= nil and util.isArray(value) end

	-- Returns the paths that were put back, which never include a value.
	function M.apply(data, defaults)
		local fixed = {}
		local function note(path) fixed[#fixed + 1] = path end
		-- With `optional`, a missing field stays missing and a bad one is removed.
		local function typed(value, default, path, optional)
			for key, wanted in pairs(default) do
				local at, current = path .. key, value[key]
				if type(current) ~= type(wanted) or type(wanted) == "table" and next(wanted) ~= nil and isList(current) then
					if not optional then
						value[key] = util.deepCopy(wanted); note(at)
						-- Damaged permissions must not become broader ones.
						if at == "permissions" or at == "permissions.mode" then data.permissions.mode = "ask" end
					elseif current ~= nil then value[key] = nil; note(at) end
				elseif type(wanted) == "table" and next(wanted) ~= nil then typed(current, wanted, at .. ".", optional) end
			end
		end
		typed(data, defaults, "")
		-- Keeps the entries of a list that `check` accepts.
		local function filter(owner, key, path, check)
			if type(owner[key]) ~= "table" then owner[key] = {}; note(path); return end
			local kept, total = {}, 0
			for _ in pairs(owner[key]) do total = total + 1 end
			for index, item in ipairs(owner[key]) do if check(item, path .. "." .. index) then kept[#kept + 1] = item end end
			if #kept ~= total then owner[key] = kept; note(path) end
		end
		local function text(value) return type(value) == "string" end

		local function named(map, path, allowed)
			for key, value in pairs(util.copy(map)) do
				if type(key) ~= "string" or not allowed[type(value)] then map[key] = nil; note(path) end
			end
		end
		for _, spec in ipairs(MAPS) do named(util.get(data, spec[1]), spec[1], spec[2]) end
		for key, verdict in pairs(util.copy(data.permissions.rules)) do
			if type(key) ~= "string" then data.permissions.rules[key] = nil; note("permissions.rules")
			elseif verdict ~= "allow" and verdict ~= "ask" and verdict ~= "deny" then data.permissions.rules[key] = "ask"; note("permissions.rules") end
		end
		for id, list in pairs(data.ui.recentModels) do filter(data.ui.recentModels, id, "ui.recentModels", text) end
		filter(data.memory, "entries", "memory.entries", function(entry)
			if type(entry) ~= "table" or not text(entry.key) or not text(entry.value) then return false end
			if entry.at ~= nil and type(entry.at) ~= "number" then entry.at = nil end
			return true
		end)
		filter(data.providers, "list", "providers.list", function(record, path)
			-- Nothing can be shown, chosen or removed without an id.
			if type(record) ~= "table" or not text(record.id) or util.trim(record.id) == "" then return false end
			for _, key in ipairs(TEXT) do
				if record[key] ~= nil and not text(record[key]) then record[key] = ""; note(path .. "." .. key) end
			end
			for key, kind in pairs(OPTIONAL) do
				local value = record[key]
				if value ~= nil and (type(value) ~= kind or kind == "table" and isList(value)) then record[key] = nil; note(path .. "." .. key) end
			end
			for _, key in ipairs({ "headers", "query" }) do
				if record[key] then named(record[key], path .. "." .. key, SCALAR) end
			end
			if record.health then typed(record.health, HEALTH, path .. ".health.", true) end
			if record.keyRotation then
				local rotation = record.keyRotation
				if type(rotation.index) ~= "number" or rotation.index < 1 or rotation.index % 1 ~= 0 or type(rotation.cooldowns) ~= "table" then
					record.keyRotation = nil; note(path .. ".keyRotation")
				else named(rotation.cooldowns, path .. ".keyRotation", { number = true }) end
			end
			if record.models ~= nil then filter(record, "models", path .. ".models", text) end
			return true
		end)
		table.sort(fixed)
		return fixed
	end
	return M
end
