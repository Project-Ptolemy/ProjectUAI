-- The interface in other languages: the files themselves, the setting, and what is
-- never translated.
-- Run: luajit test/languages.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Languages")
local check, case = suite.check, suite.case

local function read(path) local f = assert(io.open(path, "rb")); local s = f:read("*a"); f:close(); return s end
local function list(command)
	local out, pipe = {}, io.popen(command)
	for line in pipe:lines() do out[#out + 1] = line end
	pipe:close(); return out
end
local files = list("ls src/ui/languages/*.lua")
local function holders(text)
	local out = {}
	for mark in text:gsub("%%%%", ""):gmatch("%%[%d%.]*%a") do out[#out + 1] = mark end
	return table.concat(out, " ")
end

case("every language file is complete and safe to format", function()
	local source = {}
	for _, path in ipairs(list("find src -name '*.lua' -not -path '*/languages/*'")) do source[#source + 1] = read(path) end
	source = table.concat(source, "\n")
	local all, count = {}, 0
	local loaded = {}
	for _, path in ipairs(files) do
		local entry = assert(dofile(path))()
		loaded[path] = entry
		check(path .. " has a name and a Roblox language", type(entry.name) == "string" and #entry.name > 0 and #entry.locales > 0)
		for english in pairs(entry.text) do if not all[english] then all[english] = true; count = count + 1 end end
	end
	for english in pairs(all) do
		check("still used by the client: " .. english, source:find(english, 1, true)
			or source:find((english:gsub("\194\183", "\\194\\183")), 1, true) or source:find((english:gsub(" •$", "")), 1, true)
			-- Written over two lines, or put together from a sentence and its reason.
			or source:find(english:sub(1, 20), 1, true))
	end
	for path, entry in pairs(loaded) do
		local have = 0
		for english, text in pairs(entry.text) do
			have = have + 1
			check(path .. " keeps the values of: " .. english, type(text) == "string" and #text > 0 and holders(text) == holders(english))
		end
		print(string.format("  %s: %d of %d texts", path:match("[^/]+$"), have, count))
	end
end)

local function boot(locale)
	local f = F.ui(1100, 800)
	f.h.services.LocalizationService.RobloxLocaleId = locale or "en-us"
	f.language = f.env.require("ui/language"); f.language.refresh()
	f.P = f.env.require("ui/primitives")
	return f
end

case("Roblox's language is used until another is chosen", function()
	for locale, id in pairs({ ["pt-br"] = "pt", ["es-es"] = "es", ["id-id"] = "id", ["zh-cn"] = "zh", ["zh_CN"] = "zh", ["vi-vn"] = "vi", ["th-th"] = "th",
		["fr-fr"] = "fr", ["de-de"] = "de", ["ru-ru"] = "ru", ["tr-tr"] = "tr", ["pl-pl"] = "pl",
		["ja-jp"] = "ja", ["ko-kr"] = "ko", ["fil-ph"] = "fil", ["en-us"] = "en", ["sv-se"] = "en", [""] = "en" }) do
		local f = boot(locale)
		check(locale .. " gives " .. id, f.language.current() == id)
		f.close()
	end
	local f = boot("es-es")
	check("a label is translated", f.P.text(f.host, { text = "Settings" }).Text == "Ajustes")
	f.env.require("runtime/config").set("ui.language", "vi")
	check("the choice wins over Roblox and applies at once", f.language.current() == "vi" and f.P.text(f.host, { text = "Settings" }).Text == "Cài đặt")
	f.env.require("runtime/config").set("ui.language", "gone")
	check("a language that was removed falls back to Roblox's", f.language.current() == "es")
	f.env.require("runtime/config").set("ui.language", "en")
	check("English stays available", f.P.text(f.host, { text = "Settings" }).Text == "Settings")
	f.healthy(); f.close()
end)

case("content is never translated", function()
	local f = boot("es-es")
	check("raw text", f.P.text(f.host, { text = "Settings", raw = true }).Text == "Settings")
	check("rich text", f.P.text(f.host, { text = "Settings", rich = true }).Text == "Settings")
	check("a text without a translation stays as it is", f.P.text(f.host, { text = "Frobnicate" }).Text == "Frobnicate")
	local field = f.P.field(f.host, { text = "Settings", placeholder = "Search" })
	check("what is typed stays, its hint does not", field.get() == "Settings" and field.instance.PlaceholderText == "Buscar")
	local message = f.env.require("ui/chat/message")
	message.user(f.host, "Settings", 1)
	local found = false
	for _, node in ipairs(f.host:GetDescendants()) do if node:IsA("TextLabel") and node.Text == "Settings" and node.TextWrapped then found = true end end
	check("a message stays as it was written", found)
	check("values are put into the translation", f.language.format("Step %d of %d", 2, 6) == "Paso 2 de 6")
	f.healthy(); f.close()
end)

case("a translated fact label is not cut off", function()
	local f = boot("de-de")
	local label = f.env.require("ui/language").text("Tool calls")
	f.env.require("ui/settingsrows").facts(f.host, { { key = "Messages", value = "1" }, { key = "Tool calls", value = "2" } }, {})
	f.h.settle(0.3)
	local widths = {}
	for _, node in ipairs(f.host:GetDescendants()) do
		if node:IsA("TextLabel") and (node.Text == label or node.Text == f.env.require("ui/language").text("Messages")) then widths[#widths + 1] = node.AbsoluteSize.X end
	end
	check("the label fits and the column lines up", label ~= "Tool calls" and #widths == 2 and widths[1] == widths[2]
		and widths[1] >= f.P.measureText(label, { role = "small" }).X)
	f.healthy(); f.close()
end)

case("a new language needs one file and nothing else", function()
	local f = boot("sv-se")
	check("it is not there yet", f.language.current() == "en" and not f.language.valid("sv"))
	f.close()
	f = F.ui(1100, 800)
	f.h.services.LocalizationService.RobloxLocaleId = "sv-fi"
	local listed = f.env.modulesIn
	f.env.modulesIn = function(prefix) local ids = listed(prefix); if prefix == "ui/languages/" then ids[#ids + 1] = prefix .. "sv"; ids[#ids + 1] = prefix .. "broken" end; return ids end
	f.env.loadedModules["ui/languages/sv"] = { name = "Svenska", locales = { "sv" }, text = { Settings = "Inställningar", ["Step %d of %d"] = "Steg %s" .. "%d%d%d" } }
	for id in pairs(f.env.loadedModules) do if id == "ui/language" then f.env.loadedModules[id] = nil end end
	local language = f.env.require("ui/language")
	check("Roblox's language finds it", language.current() == "sv" and language.text("Settings") == "Inställningar")
	check("the rest stays in English", language.text("Save") == "Save")
	check("a template that does not fit falls back to English", language.format("Step %d of %d", 1, 2) == "Step 1 of 2")
	local shown = false
	for _, option in ipairs(language.options()) do
		if option.value == "sv" then shown = option.label == "Svenska" end
		check("a file that cannot be read is not offered", option.value ~= "broken")
	end
	check("Settings offers it by its own name", shown)
	f.close()
end)

case("settings are found by their translated name", function()
	local f = boot("es-es")
	local catalog = f.env.require("runtime/settings_catalog")
	local hits = catalog.search("idioma de las respuestas", nil, f.language.text)
	check("the Spanish name finds it", #hits == 1 and hits[1].path == "agent.replyLanguage")
	check("the English name still does", #catalog.search("reply language", nil, f.language.text) >= 1)
	f.healthy(); f.close()
end)

suite.finish()
