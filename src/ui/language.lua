-- The language of the interface.
--
-- The client's code is written in English and stays that way: the English text is the
-- key, and a text without a translation is shown as it is. The shared components in
-- ui/primitives translate what they are given, so a panel needs nothing for a fixed
-- text. A text with a value in it goes through `format`. What a person, a model or the
-- game wrote is passed with `raw = true` and is never translated.
--
-- Every file in ui/languages is one language and is found by itself. Adding a file
-- adds the language to Settings; nothing here has to change. See docs/LANGUAGES.md.
return function(env)
	local config = env.require("runtime/config")
	local PREFIX = "ui/languages/"
	local M = {}
	local loaded, ids = {}, nil
	local active, activeId = nil, nil

	local function known()
		if not ids then
			ids = {}
			for _, id in ipairs(env.modulesIn and env.modulesIn(PREFIX) or {}) do ids[#ids + 1] = id:sub(#PREFIX + 1) end
		end
		return ids
	end
	-- A language that cannot be read leaves the interface in English.
	local function load(id)
		if loaded[id] == nil then
			local ok, entry = pcall(env.require, PREFIX .. id)
			loaded[id] = ok and type(entry) == "table" and type(entry.text) == "table" and entry or false
		end
		return loaded[id] or nil
	end

	-- The language for a Roblox locale such as "pt-br". The longest match wins, so a
	-- file for "zh-tw" can be added beside the one for "zh".
	function M.match(locale)
		locale = tostring(locale or ""):lower():gsub("_", "-")
		local best, length = "en", 0
		if locale:sub(1, 2) == "en" then return best end
		for _, id in ipairs(known()) do
			local entry = load(id)
			for _, prefix in ipairs(entry and entry.locales or {}) do
				if #prefix > length and (locale == prefix or locale:sub(1, #prefix + 1) == prefix .. "-") then best, length = id, #prefix end
			end
		end
		return best
	end
	function M.valid(value)
		if value == "auto" or value == "en" then return true end
		for _, id in ipairs(known()) do if id == value then return true end end
		return false
	end
	-- The choices for Settings, each in its own language.
	function M.options()
		local out = {}
		for _, id in ipairs(known()) do
			local entry = load(id)
			if entry then out[#out + 1] = { value = id, label = tostring(entry.name or id) } end
		end
		table.sort(out, function(a, b) return a.label < b.label end)
		table.insert(out, 1, { value = "auto", label = "Match Roblox" })
		table.insert(out, 2, { value = "en", label = "English" })
		return out
	end

	-- Reads the setting again. The theme calls it before it rebuilds the interface.
	function M.refresh()
		local id = config.get("ui.language", "auto")
		if id ~= "en" and (id == "auto" or not M.valid(id)) then
			local ok, locale = pcall(function() return env.services.LocalizationService.RobloxLocaleId end)
			id = M.match(ok and locale or "en")
		end
		local entry = id ~= "en" and load(id) or nil
		active, activeId = entry and entry.text or nil, entry and id or "en"
		return activeId
	end
	function M.current() return activeId or M.refresh() end

	function M.text(value)
		if not activeId then M.refresh() end
		return active and active[value] or value
	end
	-- string.format with a translated template.
	function M.format(template, ...)
		local ok, text = pcall(string.format, M.text(template), ...)
		return ok and text or string.format(template, ...)
	end
	return M
end
