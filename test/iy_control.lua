-- Adapter regressions against IY's public editor/loader contracts. No network or
-- Roblox executor required: luajit test/iy_control.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock, luau = require("env"), require("luau")
local passed, failed = 0, 0
local function check(label, condition) assert(condition, label); passed = passed + 1 end
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local function scenario(name, fn)
	local ok, err = pcall(fn)
	if ok then print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. ": " .. tostring(err)) end
end

local function fixture()
	local h = envMock.new()
	local env = { hs = h.services.HttpService, services = h.services, plr = h.localPlayer,
		info = { folder = "UAI", version = "test" }, context = {} }
	local cache = {}
	function env.require(id)
		if cache[id] then return cache[id] end
		local file = assert(io.open("src/" .. id .. ".lua", "rb"))
		local source = file:read("*a"); file:close()
		local chunk = assert(luau.load(source, id)); setfenv(chunk, h.sandbox)
		cache[id] = chunk()(env)
		return cache[id]
	end
	-- Native IY contracts from master/source (reviewed 2026-09-20): ordered
	-- {command, filters, delay} tuples, LoadData merging only known events, and
	-- LoadPlugin executing loadfile exactly once and suffixing colliding names.
	local native = assert(loadstring([=[
HttpService = game:GetService("HttpService")
Players = game:GetService("Players")
prefix, StayOpen, KeepInfYield, logsEnabled, jLogsEnabled, espTransparency = ";", false, true, false, false, 0.3
nosaves, binds, PluginsTable, toggleOn, dispatches, saveCalls, refreshCalls = false, {}, {}, {}, {}, 0, 0
cmds = { { NAME = "example", ALIAS = {}, FUNC = function() end }, { NAME = "speed", ALIAS = {}, FUNC = function() end } }
cmds[2].ALIAS = { "ws" }
cmds[3] = { NAME = "guiscale", ALIAS = {}, FUNC = function() end }
cmds[4] = { NAME = "chatlogswebhook", ALIAS = { "logswebhook" }, FUNC = function() end }
CMDs = { { NAME = "speed / ws [num]", DESC = "Set walk speed" }, { NAME = "example / ex", DESC = "Example command" } }
aliases, customAlias, WayPoints, AllWaypoints, PlaceId, guiScale = {}, {}, {}, {}, 123, 1
function getPlayer(selector, speaker)
	lastSelector, lastSpeaker = selector, speaker
	if selector == "all" then return { speaker.Name, "Guest", "Visitor" } end
	if selector == "me" then return { speaker.Name } end
	return {}
end
function getRoot(character) return character and character:FindFirstChild("HumanoidRootPart") end
function refreshaliases() refreshCalls = refreshCalls + 1 end
function refreshwaypoints() refreshCalls = refreshCalls + 1 end
local eventCommands = { OnExecute = {}, OnSpawn = {}, OnDied = {}, OnDamage = {}, OnKilled = {}, OnJoin = {}, OnLeave = {}, OnChatted = {}, CustomPluginEvent = {} }
eventEditor = {
	SaveData = function() return HttpService:JSONEncode(eventCommands) end,
	LoadData = function(source)
		for event, commands in pairs(HttpService:JSONDecode(source)) do
			if eventCommands[event] then eventCommands[event] = commands end
		end
	end,
	Refresh = function() refreshCalls = refreshCalls + 1 end,
	FireEvent = function(name, ...)
		local args = {...}
		for _, binding in ipairs(eventCommands[name]) do
			local filters, matches = binding[2], true
			if name ~= "OnExecute" then
				matches = filters[1] == 1 or (filters[1] == 0 and args[1] == Players.LocalPlayer.Name) or filters[1] == args[1]
			end
			if name == "OnChatted" and filters[2] ~= 0 then matches = matches and string.find(args[2]:lower(), filters[2]:lower()) end
			if name == "OnDamage" and filters[2] ~= 0 then matches = matches and args[2] <= filters[2] end
			if matches then task.spawn(function()
				wait(binding[3] or 0)
				local command = binding[1]
				for index, value in ipairs(args) do command = command:gsub("%$" .. index, tostring(value)) end
				execCmd(command)
			end) end
		end
	end,
}
function execCmd(command, speaker, history)
	dispatches[#dispatches + 1] = { command = command, speaker = speaker, history = history }
end
function updatesaves()
	saveCalls = saveCalls + 1
	writefile("IY_FE.iy", HttpService:JSONEncode({ prefix = prefix, binds = binds, aliases = aliases, WayPoints = AllWaypoints, eventBinds = eventEditor.SaveData(), untouched = "keep" }))
end
function refreshbinds() refreshCalls = refreshCalls + 1 end
function loadfile(name) return assert(loadstring(readfile(name))) end
function findCmd(name)
	for _, cmd in ipairs(cmds) do
		if cmd.NAME == name then return cmd end
		for _, alias in ipairs(cmd.ALIAS) do if alias == name then return cmd end end
	end
end
function deletePlugin(name)
	for index = #cmds, 1, -1 do if cmds[index].PLUGIN == name then table.remove(cmds, index) end end
	for index = #PluginsTable, 1, -1 do if PluginsTable[index] == name then table.remove(PluginsTable, index) end end
end
function addPlugin(name)
	for _, item in ipairs(PluginsTable) do if item == name then return end end
	table.insert(PluginsTable, name)
	local ok, plugin = pcall(function() return loadfile(name)() end)
	if not ok then deletePlugin(name); return end -- IY catches plugin setup errors.
	for base, command in pairs(plugin.Commands) do
		local name, suffix = base, 0
		while findCmd(name) do suffix = suffix + 1; name = base .. suffix end
		cmds[#cmds + 1] = { NAME = name, ALIAS = command.Aliases, FUNC = command.Function, PLUGIN = PluginsTable[#PluginsTable] }
	end
	updatesaves()
end
]=]))
	setfenv(native, h.sandbox); native()
	local caps = env.require("runtime/caps")
	-- The executor compiler accepts plugin globals; the repository's static
	-- authoring lint is intentionally only for UAI modules.
	caps.fn.loadstring = function(source, name)
		local fn, err = loadstring(source, name)
		if fn then setfenv(fn, h.sandbox) end
		return fn, err
	end
	local registry = env.require("agent/registry")
	registry.loaded = true
	for _, tool in ipairs(env.require("tools/iy")) do tool.group = "iy"; registry.register(tool) end
	env.require("runtime/config").set("permissions.mode", "full")
	local ctx = { session = {}, aborted = function() return false end }
	local function run(name, args)
		local result
		h.sched.spawn(function() result = registry.dispatch({ id = "iy-test", name = name, arguments = h.json.encode(args or {}) }, ctx) end)
		h.sched.advance(0.25)
		assert(result, "tool did not return: " .. name)
		return result
	end
	return h, env, registry, run, ctx
end

scenario("command discovery exposes live signatures and descriptions with an older-IY fallback", function()
	local h, env, registry, run = fixture()
	local result = run("iy_cmds", { filter = "WS" })
	check("alias search includes the signature and description", result.ok and has(result.text, "speed / ws [num]") and has(result.text, "Set walk speed"))
	h.sandbox.CMDs = { false, { NAME = "WS [amount]", DESC = "Alias-only description" }, { NAME = "ws [other]", DESC = "Duplicate loses" } }
	result = run("iy_cmds", { filter = "speed" })
	check("replacement tables and aliases resolve with first mapping winning", result.ok and has(result.text, "Alias-only description") and not has(result.text, "Duplicate loses"))
	h.sandbox.CMDs = { { NAME = "speed [on/off] / ws [num]", DESC = string.rep("d", 200) } }
	result = run("iy_cmds", { filter = "speed" })
	check("descriptions are bounded", result.ok and has(result.text, "speed [on/off] / ws [num]") and not has(result.text, string.rep("d", 121)))
	h.sandbox.CMDs = nil
	result = run("iy_cmds", { filter = "speed" })
	check("missing descriptions preserve the original output", result.ok and result.text == "1 of 4 commands matched\n1. speed (alias: ws)")
end)

scenario("player selectors use IY's live resolver and expose bounded readable results", function()
	local h, env, registry, run = fixture()
	local tool = registry.get("iy_players")
	check("selector resolution is read-only without host requirements", tool.risk == "read" and tool.needs == nil)
	for _, keyword in ipairs({ "all", "others", "me", "random", "#<n>", "%<team>", "allies", "enemies", "team", "nonteam", "friends", "nonfriends", "guests", "bacons", "age<n>", "nearest", "farthest", "group<id>", "alive", "dead", "rad<n>", "cursor", "npcs", "@name" }) do
		check("selector documented: " .. keyword, has(tool.description, keyword))
	end
	local all = run("iy_players", { selector = " all ", limit = 1 })
	check("all names remain in structured data", all.ok and all.data.count == 3 and all.data.names[2] == "Guest" and all.data.names[3] == "Visitor")
	check("text honours the limit", has(all.text, "2 more") and not has(all.text, "Guest"))
	check("resolver receives the local speaker and trimmed selector", h.sandbox.lastSpeaker == h.localPlayer and h.sandbox.lastSelector == "all")
	local me = run("iy_players", { selector = "me" })
	check("me resolves through IY", me.ok and me.data.names[1] == h.localPlayer.Name)
	local none = run("iy_players", { selector = "unknown" })
	check("empty matches are explicit and structured", none.ok and none.data.count == 0 and has(none.text, "matched no players right now"))
	check("blank selectors are rejected", not run("iy_players", { selector = " " }).ok)
	h.sandbox.getPlayer = function() error("selector failed") end
	check("resolver errors are reported", has(run("iy_players", { selector = "all" }).text, "selector failed"))
	h.sandbox.getPlayer = function() return { {} } end
	check("malformed lists fail cleanly", not run("iy_players", { selector = "all" }).ok)
	h.sandbox.getPlayer = nil
	check("older IY without a resolver fails clearly", has(run("iy_players", { selector = "all" }).text, "does not expose getPlayer"))
end)

scenario("alias management updates native tables, persists and clears in place", function()
	local h, env, registry, run = fixture()
	local aliases, custom = h.sandbox.aliases, h.sandbox.customAlias
	local first = run("iy_control", { action = "alias_add", alias = " Quick ", command = "WS 80" })
	check("command aliases resolve to the native entry", first.ok and custom.quick == h.sandbox.cmds[2] and aliases[1].CMD == "ws" and aliases[1].ALIAS == "quick")
	check("edit refreshes and requests a native save", h.sandbox.refreshCalls == 1 and h.sandbox.saveCalls == 1 and h.json.decode(h.files["IY_FE.iy"]).aliases[1].ALIAS == "quick")
	for _, args in ipairs({
		{ action = "alias_add", alias = "unknown", command = "missing" },
		{ action = "alias_add", alias = "QUICK", command = "example" },
		{ action = "alias_add", alias = "speed", command = "example" },
		{ action = "alias_add", alias = "two words", command = "speed" },
		{ action = "alias_add", alias = "a\\speed", command = "speed" },
		{ action = "alias_add", alias = "2^speed", command = "speed" },
		{ action = "alias_add", alias = "!quick", command = "speed" },
		{ action = "alias_remove", alias = "missing" },
	}) do
		check("invalid alias operation is rejected", not run("iy_control", args).ok)
		check("invalid alias operation has no side effects", #aliases == 1 and custom.quick == h.sandbox.cmds[2] and h.sandbox.refreshCalls == 1 and h.sandbox.saveCalls == 1)
	end
	check("session-only alias works", run("iy_control", { action = "alias_add", alias = "slow", command = "speed", persist = false }).ok and h.sandbox.saveCalls == 1)
	local page = run("iy_control", { action = "inspect", section = "aliases", limit = 1 })
	check("alias inspection is paginated", page.ok and page.data.aliases.total == 2 and page.data.aliases.nextOffset == 2 and page.data.aliases.items[1].alias == "quick")
	page = run("iy_control", { action = "inspect", section = "aliases", limit = 1, offset = page.data.aliases.nextOffset })
	check("alias continuation preserves indexes", page.ok and page.data.aliases.items[1].index == 2 and page.data.aliases.items[1].command == "speed" and page.data.aliases.nextOffset == nil)
	check("remove is case insensitive", run("iy_control", { action = "alias_remove", alias = "QUICK" }).ok and custom.quick == nil and #aliases == 1)
	check("clear empties both tables in place", run("iy_control", { action = "alias_clear" }).ok and h.sandbox.aliases == aliases and h.sandbox.customAlias == custom and next(aliases) == nil and next(custom) == nil)
	h.sandbox.aliases, h.sandbox.customAlias = { false }, {}
	check("malformed aliases do not crash inspection", run("iy_control", { action = "inspect", section = "aliases" }).data.aliases.items[1].malformed ~= nil)
	h.sandbox.aliases = nil
	check("missing alias tables are reported", run("iy_control", { action = "inspect", section = "aliases" }).data.aliases.unavailable ~= nil and not run("iy_control", { action = "alias_clear" }).ok)
end)

scenario("waypoints use validated coordinates and preserve other places unless explicitly cleared", function()
	local h, env, registry, run = fixture()
	local waypoints, all = h.sandbox.WayPoints, h.sandbox.AllWaypoints
	local first = run("iy_control", { action = "waypoint_add", name = " Home ", position = { x = 1.9, y = -2.1, z = 3.8 } })
	check("explicit coordinates are floored and scoped", first.ok and waypoints[1].NAME == "Home" and waypoints[1].COORD[1] == 1 and waypoints[1].COORD[2] == -3 and waypoints[1].COORD[3] == 3 and waypoints[1].GAME == 123)
	check("saved coordinates are equivalent independent entries", #all == 1 and all[1] ~= waypoints[1] and all[1].COORD ~= waypoints[1].COORD and all[1].COORD[2] == -3 and h.json.decode(h.files["IY_FE.iy"]).WayPoints[1].GAME == 123)
	h.sandbox.getRoot = function(character)
		check("current-position lookup receives the character", character == h.localPlayer.Character)
		return { Position = { X = 10.9, Y = 20.3, Z = -30.1 } }
	end
	check("implicit coordinates use the root", run("iy_control", { action = "waypoint_add", name = "Spawn" }).ok and waypoints[2].COORD[1] == 10 and waypoints[2].COORD[3] == -31)
	local page = run("iy_control", { action = "inspect", section = "waypoints", limit = 1 })
	check("waypoint inspection includes coordinates and continuation", page.ok and page.data.waypoints.items[1].x == 1 and page.data.waypoints.total == 2 and page.data.waypoints.allPlacesTotal == 2 and page.data.waypoints.nextOffset == 2)
	page = run("iy_control", { action = "inspect", section = "waypoints", limit = 1, offset = 2 })
	check("waypoint continuation is stable", page.data.waypoints.items[1].index == 2 and page.data.waypoints.items[1].name == "Spawn" and page.data.waypoints.nextOffset == nil)
	local other = { NAME = "Home", COORD = { 9, 9, 9 }, GAME = 456 }
	all[#all + 1] = other
	check("removing by name preserves another place's namesake", run("iy_control", { action = "waypoint_remove", name = "HOME" }).ok and #waypoints == 1 and #all == 2 and all[2] == other)
	local saveCalls, refreshCalls = h.sandbox.saveCalls, h.sandbox.refreshCalls
	for _, args in ipairs({
		{ action = "waypoint_add", name = " " },
		{ action = "waypoint_add", name = "Home\\speed 100", position = { x = 1, y = 2, z = 3 } },
		{ action = "waypoint_add", name = "Bad", position = { x = 1, y = 2 } },
		{ action = "waypoint_add", name = "Bad", position = { x = "x", y = 2, z = 3 } },
		{ action = "waypoint_remove", name = "unknown" },
	}) do check("malformed waypoints fail without mutation", not run("iy_control", args).ok and #waypoints == 1 and #all == 2) end
	local control = env.require("runtime/iy_control")
	for _, value in ipairs({ math.huge, -math.huge, 0 / 0 }) do
		check("nonfinite coordinates are rejected before mutation", control.run({ action = "waypoint_add", name = "Bad", position = { x = value, y = 0, z = 0 } }) == nil and #waypoints == 1)
	end
	h.sandbox.getRoot = function() error("no character") end
	check("missing root is reported", has(run("iy_control", { action = "waypoint_add", name = "Bad" }).text, "no root part"))
	check("failed operations did not save or refresh", h.sandbox.saveCalls == saveCalls and h.sandbox.refreshCalls == refreshCalls)
	check("default clear is scoped and in place", run("iy_control", { action = "waypoint_clear" }).ok and h.sandbox.WayPoints == waypoints and #waypoints == 0 and h.sandbox.AllWaypoints == all and #all == 1 and all[1] == other)
	check("explicit all-place clear empties in place", run("iy_control", { action = "waypoint_clear", all_places = true }).ok and h.sandbox.AllWaypoints == all and next(all) == nil)
	h.sandbox.WayPoints, h.sandbox.AllWaypoints = { false, { NAME = "Broken", COORD = {} } }, nil
	page = run("iy_control", { action = "inspect", limit = 1 })
	check("all includes aliases and malformed waypoints without stalling pagination", page.ok and page.data.aliases and page.data.waypoints.items[1].malformed and page.data.waypoints.nextOffset == 2)
	h.sandbox.WayPoints = nil
	check("missing waypoints are reported", run("iy_control", { action = "inspect", section = "waypoints" }).data.waypoints.unavailable ~= nil)
end)

scenario("command-backed settings validate before mutation and report asynchronous dispatch", function()
	local h, env, registry, run = fixture()
	local set = run("iy_control", { action = "configure", settings = { gui_scale = 1.5, logs_webhook = "https://example.com/logs" } })
	check("settings dispatch the native commands", set.ok and h.sandbox.dispatches[1].command == "guiscale 1.5" and h.sandbox.dispatches[2].command == "chatlogswebhook https://example.com/logs")
	check("async dispatch is explicit", has(set.data.warning, "asynchronously") and #set.data.dispatched == 2)
	check("an empty webhook disables it without another argument", run("iy_control", { action = "configure", settings = { logs_webhook = "" } }).ok and h.sandbox.dispatches[3].command == "chatlogswebhook")
	for _, settings in ipairs({ { gui_scale = 3 }, { logs_webhook = "file:///tmp/logs" }, { logs_webhook = "https://" }, { logs_webhook = "https://example.com\\speed 100" }, { logs_webhook = "https://example.com\n" } }) do
		settings.prefix = "!"
		check("invalid mixed settings never partially apply", not run("iy_control", { action = "configure", settings = settings }).ok and h.sandbox.prefix == ";" and #h.sandbox.dispatches == 3)
	end
	check("native saving is not mislabeled as session-only", not run("iy_control", { action = "configure", settings = { gui_scale = 1 }, persist = false }).ok)
	h.sandbox.guiScale, h.sandbox.logsWebhook = 1.5, "https://example.com/logs"
	local inspect = run("iy_control", { action = "inspect", section = "settings" })
	check("inspection reads the eventual live settings", inspect.ok and inspect.data.settings.gui_scale == 1.5 and inspect.data.settings.logs_webhook == "https://example.com/logs")
	h.sandbox.execCmd = function() error("dispatcher failed") end
	local failedSet = run("iy_control", { action = "configure", settings = { prefix = "!", gui_scale = 1 } })
	check("immediate dispatch failures are not reported as success", not failedSet.ok and has(failedSet.text, "dispatcher failed") and h.sandbox.prefix == ";")
end)

scenario("native event bindings preserve other events, serialize, update, fire and remove", function()
	local h, env, registry, run = fixture()
	local first = run("iy_control", { action = "event_add", event = "OnSpawn", command = ";speed 80", delay = 0.5 })
	check("binding was added", first.ok and first.data.result.index == 1)
	local saved = h.json.decode(h.files["IY_FE.iy"])
	local events = h.json.decode(saved.eventBinds)
	check("uses native tuple and self filter", events.OnSpawn[1][1] == "speed 80" and events.OnSpawn[1][2][1] == 0 and events.OnSpawn[1][3] == 0.5)
	check("unrelated native data is preserved", saved.untouched == "keep" and events.CustomPluginEvent ~= nil)
	check("save request is reported honestly", has(first.data.persistence, "requested"))
	local chat = run("iy_control", { action = "event_add", event = "OnChatted", command = "record $1 $2", conditions = { player = "all", message = "^hello" } })
	check("chat event configured", chat.ok)
	local update = run("iy_control", { action = "event_update", event = "OnSpawn", index = 1, command = "speed 90" })
	events = h.json.decode(h.sandbox.eventEditor.SaveData())
	check("update preserves omitted delay and filters", update.ok and events.OnSpawn[1][1] == "speed 90" and events.OnSpawn[1][3] == 0.5 and events.OnSpawn[1][2][1] == 0)
	check("updating spawn preserves chat events", events.OnChatted[1][1] == "record $1 $2")
	local fired = run("iy_control", { action = "event_fire", event = "OnChatted", arguments = { "Guest", "Hello world" } })
	check("native event executes with substituted arguments", fired.ok and h.sandbox.dispatches[1].command == "record Guest Hello world")
	run("iy_control", { action = "event_fire", event = "OnChatted", arguments = { "Guest", "Bye" } })
	check("message filter remains effective", #h.sandbox.dispatches == 1)
	local inspect = run("iy_control", { action = "inspect", section = "events", event = "OnSpawn", limit = 1 })
	check("inspect returns usable indexes and fields", inspect.ok and inspect.data.events.bindings[1].index == 1 and inspect.data.events.bindings[1].delay == 0.5)
	check("remove works", run("iy_control", { action = "event_remove", event = "OnSpawn", index = 1 }).ok)
	check("clear is scoped to one event", run("iy_control", { action = "event_clear", event = "OnChatted" }).ok and #h.json.decode(h.sandbox.eventEditor.SaveData()).OnChatted == 0)
	check("no asynchronous errors", #h.errors() == 0)
end)

scenario("invalid events never mutate the live editor", function()
	local h, env, registry, run = fixture()
	local before = h.sandbox.eventEditor.SaveData()
	for _, args in ipairs({
		{ action = "event_add", event = "OnSpawn", command = "speed 100", conditions = { message = "hello" } },
		{ action = "event_add", event = "OnChatted", command = "record", conditions = { message = "[" } },
		{ action = "event_add", event = "OnSpawn", command = "plugin mine" },
		{ action = "event_update", event = "OnSpawn", index = 7, command = "speed 100" },
		{ action = "event_remove", event = "OnSpawn", index = 0 },
		{ action = "event_add", event = "Typo", command = "speed 100" },
		{ action = "event_fire", event = "OnDamage", arguments = { "Guest", "not a number" } },
	}) do
		local result = run("iy_control", args)
		check("invalid operation fails", not result.ok)
		check("live events unchanged", h.sandbox.eventEditor.SaveData() == before and h.sandbox.saveCalls == 0)
	end
	check("health and killer filters map to native slots", run("iy_control", { action = "event_add", event = "OnDamage", command = "record", conditions = { player = "all", health_below = 25 } }).ok)
	local data = h.json.decode(h.sandbox.eventEditor.SaveData())
	check("numeric filter preserved", data.OnDamage[1][2][1] == 1 and data.OnDamage[1][2][2] == 25)
	h.sandbox.nosaves = true
	local volatile = run("iy_control", { action = "event_add", event = "OnKilled", command = "record", conditions = { player = "me", killer = "others" } })
	check("unavailable persistence is explicit", volatile.ok and has(volatile.data.persistence, "session only"))
end)

scenario("settings and keybinds use live tables and respect the integration mode", function()
	local h, env, registry, run = fixture()
	local bind = run("iy_control", { action = "keybind_add", key = "F", command = "fly", toggle = "unfly" })
	check("keybind added in native format", bind.ok and h.sandbox.binds[1].KEY == "Enum.KeyCode.F" and h.sandbox.binds[1].TOGGLE == "unfly")
	check("duplicate binding is idempotent", run("iy_control", { action = "keybind_add", key = "F", command = "fly", toggle = "unfly" }).ok and #h.sandbox.binds == 1)
	h.sandbox.toggleOn[h.sandbox.binds[1]] = true
	check("remove clears toggle state", run("iy_control", { action = "keybind_remove", index = 1 }).ok and next(h.sandbox.toggleOn) == nil)
	h.sandbox.binds = { { COMMAND = "speed 10", KEY = "LeftClick" } }
	local inspect = run("iy_control", { action = "inspect", section = "keybinds" })
	check("replacement tables are read live", inspect.ok and inspect.data.keybinds.items[1].key == "LeftClick")
	local set = run("iy_control", { action = "configure", settings = { prefix = "!", chat_logs = true, esp_transparency = 0.7 } })
	check("settings applied", set.ok and h.sandbox.prefix == "!" and h.sandbox.logsEnabled == true and h.sandbox.espTransparency == 0.7)
	check("custom command prefix stripped once", run("iy_cmd", { command = "!speed 20" }).ok and h.sandbox.dispatches[1].command == "speed 20" and h.sandbox.dispatches[1].history == false)
	check("bad mixed settings do not partially commit", not run("iy_control", { action = "configure", settings = { prefix = "?", typo = true } }).ok and h.sandbox.prefix == "!")
	check("integration can be switched off", run("iy_control", { action = "configure", settings = { mode = "off" } }).ok)
	check("loaded engine still honours off", not run("iy_cmd", { command = "speed 100" }).ok and not run("iy_control", { action = "event_clear", event = "OnSpawn" }).ok)
	check("status remains available while off", run("iy_status", {}).ok)
	check("integration can be enabled again", run("iy_control", { action = "configure", settings = { mode = "hidden" } }).ok)
	check("stop loops reaches IY", run("iy_control", { action = "stop_loops" }).ok and h.sandbox.dispatches[#h.sandbox.dispatches].command == "breakloops")
	check("dangerous plugin execution uses code permission", registry.get("iy_plugin_write").risk == "danger")
end)

local PLUGIN = [=[
SharedPluginRuns = (SharedPluginRuns or 0) + 1
local sharedCount = 0
local Plugin = {
	PluginName = "ExamplePlugin", PluginDescription = "Shared state and two commands",
	Commands = {
		example = { ListName = "example / ex", Description = "Increment", Aliases = {"ex"},
			Function = function(args, speaker) sharedCount = sharedCount + 1; PluginOutput = sharedCount end },
		cmd = { ListName = "cmd", Description = "Read shared state", Aliases = {},
			Function = function(args, speaker) PluginOutput = sharedCount end },
	}
}
return Plugin
]=]

scenario("plugin creation supports globals, multiple commands, aliases and live reload", function()
	local h, env, registry, run = fixture()
	local loader = h.sandbox.loadfile
	local result = run("iy_plugin_write", { plugin = "demo", source = PLUGIN })
	check("plugin saved and loaded", result.ok and result.data.loaded and h.files["demo.iy"] == PLUGIN)
	check("top-level code runs exactly once", h.sandbox.SharedPluginRuns == 1)
	check("native loader is restored", h.sandbox.loadfile == loader)
	check("actual collision suffix returned", has(table.concat(result.data.commands, ","), "example1") and #result.data.commands == 2)
	h.sandbox.findCmd("ex").FUNC({}, h.localPlayer)
	h.sandbox.findCmd("cmd").FUNC({}, h.localPlayer)
	check("commands and aliases share closure state", h.sandbox.PluginOutput == 1)
	local duplicate = run("iy_plugin_write", { plugin = "demo", source = PLUGIN })
	check("overwriting requires explicit intent", not duplicate.ok and h.sandbox.SharedPluginRuns == 1)
	local read = run("iy_plugin_read", { plugin = "demo", limit = 100 })
	check("source reading paginates", read.ok and read.data.nextOffset == 101 and has(read.text, "SharedPluginRuns"))
	check("template uses the requested multi-command format", has(run("iy_plugin_read", {}).text, "return Plugin"))
	local update = run("iy_plugin_write", { plugin = "demo.iy", source = PLUGIN:gsub("Increment", "Increment again"), overwrite = true })
	check("reload replaces rather than duplicates commands", update.ok and #h.sandbox.cmds == 6 and #h.sandbox.PluginsTable == 1 and h.sandbox.SharedPluginRuns == 2)
	check("loadfile override never leaks", h.sandbox.loadfile == loader)
	check("saved source still loads as a normal IY plugin", h.sandbox.loadfile("demo.iy")().PluginName == "ExamplePlugin")
	check("no asynchronous plugin errors", #h.errors() == 0)
end)

scenario("plugin validation preserves existing files and rejects invalid destinations", function()
	local h, env, registry, run, ctx = fixture()
	check("save-only never executes setup", run("iy_plugin_write", { plugin = "draft", source = PLUGIN, load = false }).ok and h.sandbox.SharedPluginRuns == nil)
	local invalid = run("iy_plugin_write", { plugin = "draft", source = "local Plugin = {", overwrite = true, load = false })
	check("syntax errors do not overwrite source", not invalid.ok and h.files["draft.iy"] == PLUGIN)
	check("load initial valid plugin", run("iy_plugin_write", { plugin = "draft", source = PLUGIN, overwrite = true }).ok)
	local command = h.sandbox.findCmd("cmd")
	local malformed = run("iy_plugin_write", { plugin = "draft", source = "return {}", overwrite = true })
	check("invalid returned tables restore file and retain live commands", not malformed.ok and h.files["draft.iy"] == PLUGIN and h.sandbox.findCmd("cmd") == command)
	check("runtime errors restore file", not run("iy_plugin_write", { plugin = "draft", source = "error('broken setup')", overwrite = true }).ok and h.files["draft.iy"] == PLUGIN)
	for _, name in ipairs({ "../escape", "nested/plugin.iy", "C:\\escape", "IY_FE.iy", "iy_fe", "CON", "NUL.iy", "demo.iy:stream" }) do
		check("unsafe filename rejected: " .. name, not run("iy_plugin_write", { plugin = name, source = PLUGIN, load = false }).ok)
	end
	ctx.aborted = function() return true end
	check("cancelled request does not write", not run("iy_plugin_write", { plugin = "cancelled", source = PLUGIN }).ok and h.files["cancelled.iy"] == nil)
	ctx.aborted = function() return false end
	h.sandbox.addPlugin = function() end
	local silent = run("iy_plugin_write", { plugin = "silent", source = PLUGIN })
	check("silent native failures are not reported as loaded", not silent.ok and has(silent.text, "did not register"))
end)

scenario("parallel writes cannot replace a plugin while its setup is yielding", function()
	local h, env, registry, run, ctx = fixture()
	local first
	local source = "wait(1)\n" .. PLUGIN
	h.sched.spawn(function()
		first = registry.dispatch({ id = "first", name = "iy_plugin_write", arguments = h.json.encode({ plugin = "parallel", source = source }) }, ctx)
	end)
	h.sched.advance(0.1)
	local second = run("iy_plugin_write", { plugin = "parallel", source = PLUGIN, overwrite = true })
	check("conflicting write is rejected", not second.ok and has(second.text, "already being updated"))
	h.sched.advance(1.2)
	check("original write completes with its own source", first and first.ok and h.files["parallel.iy"] == source and h.sandbox.SharedPluginRuns == 1)
	check("lock is released after completion", run("iy_plugin_write", { plugin = "parallel", source = PLUGIN, overwrite = true }).ok)
end)

scenario("internal loading is shared and plugins inherit the captured IY environment", function()
	local h, env = fixture()
	h.sandbox.execCmd = nil
	local requests = 0
	local source = [[
execCmd = function() end
cmds = {}
CMDs = { { NAME = "speed [num]", DESC = "Internal description" } }
getPlayer = function(selector, speaker) return { speaker.Name } end
prefix = ";"
PARENT = Instance.new("ScreenGui")
privateHelper = 42
wait(0.4)
]] .. string.rep("-- upstream-sized fixture\n", 500)
	env.require("net/http").send = function() requests = requests + 1; return { status = 200, body = source } end
	local iy = env.require("runtime/iy")
	local first, second
	h.sched.spawn(function() first = iy.ensure() end)
	h.sched.advance(0.1)
	h.sched.spawn(function() second = iy.ensure() end)
	h.sched.advance(1.2)
	check("parallel callers share a completed load", requests == 1 and first == true and second == true and iy.source == "internal")
	check("captured globals remain private", iy.value("privateHelper") == 42 and h.sandbox.privateHelper == nil)
	check("descriptions and selectors work inside the captured environment", iy.descriptions()[1].DESC == "Internal description" and iy.resolvePlayers("me")[1] == h.localPlayer.Name)
	iy.environment().CMDs = nil
	h.sandbox.CMDs = nil
	check("removed internal descriptions do not use a stale capture", iy.descriptions() == nil)
	h.files["scoped.iy"] = "pluginGlobal = privateHelper + 1; return { value = pluginGlobal }"
	local plugin = iy.environment().loadfile("scoped.iy")()
	check("plugin top-level globals share IY helpers", plugin.value == 43 and iy.value("pluginGlobal") == 43 and h.sandbox.pluginGlobal == nil)
	local gui = iy.value("PARENT")
	gui.Enabled = true
	check("hidden mode survives IY showing its GUI", gui.Enabled == false)
end)

scenario("switching integration off during startup prevents the pending command", function()
	local h, env = fixture()
	h.sandbox.execCmd = nil
	env.require("net/http").send = function()
		return { status = 200, body = "wait(0.4)\nexecCmd = function() end\ncmds = {}\nPARENT = Instance.new('ScreenGui')\n" .. string.rep("-- startup fixture\n", 700) }
	end
	local iy, ready = env.require("runtime/iy")
	h.sched.spawn(function() ready = iy.ensure() end)
	h.sched.advance(0.1)
	iy.setMode("off")
	h.sched.advance(1.2)
	check("waiting caller observes the latest mode", ready == false and iy.value("PARENT").Enabled == false)
	check("dispatcher refuses commands while off", iy.exec("speed 100") == false)
end)

-- A dispatcher that behaves like upstream's: it runs in its own thread, skips unknown
-- names, swallows errors and shows a returned string as a notice.
local function engine()
	local h, env, registry, run, ctx = fixture()
	local native = assert(loadstring([=[
notices = {}
function notify(title, text) notices[#notices + 1] = title .. (text and ": " .. text or "") end
function execCmd(command, speaker, store)
	task.spawn(function()
		for piece in command:gmatch("[^\\]+") do
			local count = piece:match("^(%d+)%^")
			if count then piece = piece:gsub("^%d+%^", "") end
			local args = {}
			for word in piece:gmatch("%S+") do args[#args + 1] = word end
			local cmd = findCmd(table.remove(args, 1))
			if cmd then for _ = 1, tonumber(count or 1) do
				local ok, reply = pcall(cmd.FUNC, args, speaker)
				if ok and type(reply) == "string" then notify("Command: " .. cmd.NAME, reply) end
			end end
		end
	end)
end
function getPlayer(selector, speaker)
	local found = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if selector == "all" or selector == "me" and player == speaker or player.Name:lower() == tostring(selector):lower() then found[#found + 1] = player.Name end
	end
	return found
end
]=]))
	setfenv(native, h.sandbox); native()
	local calls = {}
	local function command(name, fn) table.insert(h.sandbox.cmds, { NAME = name, ALIAS = {}, FUNC = fn }) end
	local function cmd(text) return run("iy_cmd", { command = text }) end
	return h, env, run, command, cmd, calls
end

scenario("commands report what happened and IY is left as it was", function()
	local h, env, run, command, cmd = engine()
	local finished = function() end
	command("quiet", finished)
	command("says", function() return "All done" end)
	command("tells", function() h.sandbox.notify("Speed", "set to 50") end)
	command("breaks", function() error("no character") end)
	command("slow", function() h.sandbox.task.wait(60) end)
	local before = h.sandbox.notify
	local result = cmd("quiet")
	check("a finished command says so", result.ok and result.data.status == "finished" and has(result.text, "Finished: quiet"))
	check("the command keeps its own function", h.sandbox.cmds[#h.sandbox.cmds - 4].FUNC == finished)
	check("a returned string is reported", cmd("says").data.reply == "All done")
	check("a notice is reported", cmd("tells").data.notices[1] == "Speed: set to 50" and h.sandbox.notices[#h.sandbox.notices] == "Speed: set to 50")
	result = cmd("breaks")
	check("an error IY would drop is reported", not result.ok and has(result.text, "no character"))
	result = cmd("quiet\\breaks")
	check("one failure in a line is reported", not result.ok and has(result.text, "breaks:"))
	result = cmd("nothere")
	check("an unknown command is refused", not result.ok and has(result.text, "no command 'nothere'"))
	check("a near miss is suggested", has(cmd("spee").text, "Similar: speed"))
	check("repeats run every time", (function()
		local runs = 0
		command("count", function() runs = runs + 1 end)
		return cmd("3^count").ok and runs == 3
	end)())
	local long
	h.sched.spawn(function() long = env.require("runtime/iy_native").run("slow") end)
	h.sched.advance(1)
	check("a slow command is still being watched", long == nil and h.sandbox.notify ~= before)
	h.sched.advance(1)
	check("a slow command is reported as running", long.status == "running")
	check("IY's notify is put back", h.sandbox.notify == before)
	check("recent commands are kept, newest first", env.require("runtime/iy_native").history[1].command == "slow")
end)

scenario("live globals can be read, called and changed", function()
	local h, env, run, command = engine()
	h.sandbox.binds = { { COMMAND = "fly", KEY = "F" } }
	check("a field is read by path", has(run("iy_value", { path = "binds.1.COMMAND" }).text, "fly"))
	check("a missing field names where it stopped", has(run("iy_value", { path = "binds.4.KEY" }).text, "binds.4"))
	check("a value that is not a table is named", has(run("iy_value", { path = "prefix.x" }).text, "prefix is not a table"))
	check("globals are listed by name", has(run("iy_value", { filter = "getplay" }).text, "getPlayer (function)"))
	local result = run("iy_script", { source = "print('hi', speaker.Name)\nprefix = '!'\nreturn #cmds, getPlayer('me', speaker)" })
	check("a script sees IY's globals and its output returns", result.ok and has(result.text, "hi " .. h.localPlayer.Name) and has(result.text, "=> 1: 4"))
	check("assigning a global changes IY's own", h.sandbox.prefix == "!")
	check("tables keep their lines", has(run("iy_script", { source = "{ a = 1, b = 2 }" }).text, "\n  a = 1\n  b = 2\n"))
	check("an expression is enough", has(run("iy_script", { source = "prefix" }).text, "=> !"))
	result = run("iy_script", { source = "print('before')\nerror('stopped')" })
	check("an error keeps what was printed", not result.ok and has(result.text, "before") and has(result.text, "stopped"))
	check("a syntax error is named", has(run("iy_script", { source = "local = 1" }).text, "syntax error"))
	check("a script can add a command", run("iy_script", { source = "cmds[#cmds + 1] = { NAME = 'fresh', ALIAS = {}, FUNC = function() return 'new' end }" }).ok
		and run("iy_cmd", { command = "fresh" }).data.reply == "new")
end)

local function kit()
	return { name = "Test kit", description = "For tests", setup = "state.loads = (state.loads or 0) + 1\ntrack(function() log[#log + 1] = 'unloaded' end)",
		commands = {
			{ name = "greet", aliases = { "hey" }, description = "Greets", arguments = {
				{ name = "target", type = "player" }, { name = "times", type = "number", default = "2", min = 1, max = 5 }, { name = "note", type = "text", optional = true } },
				code = "log[#log + 1] = target.Name .. ' ' .. times .. ' ' .. tostring(note)\nreturn 'greeted' -- comment" },
			{ name = "glow", kind = "toggle", code = "state.glow = true\ntrack(function() log[#log + 1] = 'tracked' end)", off = "state.glow = false\nlog[#log + 1] = 'off'" },
			{ name = "tickle", kind = "repeat", interval = 0.5, code = "ticks = (ticks or 0) + 1" },
			{ name = "listen", kind = "event", signal = "signal", code = "log[#log + 1] = 'heard ' .. event[1]" },
			{ name = "wrong", code = "error('broken on purpose')" },
		} }
end
local function kitted()
	local h, env, run, command, cmd = engine()
	h.sandbox.log = {}
	local listeners = {}
	h.sandbox.signal = { Connect = function(_, fn)
		listeners[fn] = true
		return { Disconnect = function() listeners[fn] = nil end }
	end }
	local function fire(value) for fn in pairs(listeners) do fn(value) end end
	return h, env, run, cmd, fire, listeners
end

scenario("a described plugin is built, loaded and cleans up after itself", function()
	local h, env, run, cmd, fire, listeners = kitted()
	local log = h.sandbox.log
	local preview = run("iy_plugin_build", (function() local spec = kit(); spec.preview = true; return spec end)())
	check("a preview neither saves nor runs", preview.ok and has(preview.text, "UAI-PLUGIN") and h.files["testkit.iy"] == nil and h.sandbox.UAIPluginCleanup == nil)
	local built = run("iy_plugin_build", kit())
	assert(built.ok, built.text)
	check("every command and its off switch is registered", table.concat(built.data.commands, " ") == "glow greet listen tickle unglow unlisten untickle wrong")
	local result = cmd("hey " .. h.localPlayer.Name .. " 9 two words")
	assert(result.ok, result.text)
	check("arguments are typed, limited and joined", result.data.reply == "greeted" and log[1] == h.localPlayer.Name .. " 5 two words")
	cmd("greet")
	check("defaults fill what is left out", log[2] == h.localPlayer.Name .. " 2 nil")
	check("a bad argument is explained", has(cmd("greet nobody").text, "No player matches nobody") and has(cmd("greet me lots").text, "times must be a number"))
	cmd("wrong")
	check("an error in a command is shown", has(h.sandbox.notices[#h.sandbox.notices], "broken on purpose"))
	cmd("glow"); cmd("unglow")
	check("a toggle runs its off code and releases what it tracked", log[3] == "off" and log[4] == "tracked")
	check("an idle switch says so", has(cmd("unglow").text, "glow is not running"))
	cmd("tickle"); h.sched.advance(2)
	local ticks = h.sandbox.ticks
	check("a repeat keeps going", ticks >= 4)
	cmd("untickle"); ticks = h.sandbox.ticks; h.sched.advance(2)
	check("and stops", h.sandbox.ticks == ticks)
	cmd("listen"); fire("bang")
	check("an event hands over its values", log[#log] == "heard bang")
	cmd("listen")
	local count = 0
	for _ in pairs(listeners) do count = count + 1 end
	check("starting twice does not connect twice", count == 1)
	cmd("tickle")
	-- IY's own window removes a plugin without telling it.
	h.sandbox.deletePlugin("testkit.iy"); h.sched.advance(4)
	ticks = h.sandbox.ticks; h.sched.advance(3)
	check("removal in IY stops loops and events", h.sandbox.ticks == ticks and next(listeners) == nil and log[#log] == "unloaded")
end)

scenario("a built plugin can be changed in parts and reloaded without leftovers", function()
	local h, env, run, cmd, fire, listeners = kitted()
	local builder, plugins = env.require("runtime/iy_builder"), env.require("runtime/iy_plugins")
	assert(run("iy_plugin_build", kit()).ok)
	cmd("listen")
	check("an existing plugin is not replaced by accident", has(run("iy_plugin_build", kit()).text, "exists"))
	local result = run("iy_plugin_build", { name = "Test kit", update = true, remove = { "wrong", "tickle" }, commands = {
		{ name = "greet", code = "return 'changed'" }, { name = "extra", code = "return 'extra'" } } })
	assert(result.ok, result.text)
	check("only what was named changes", table.concat(result.data.commands, " ") == "extra glow greet listen unglow unlisten")
	check("a reload stops the copy it replaces", next(listeners) == nil and h.sandbox.log[#h.sandbox.log] == "unloaded")
	check("the replacement is live", cmd("greet").data.reply == "changed" and cmd("extra").data.reply == "extra")
	local spec = builder.open(h.files["testkit.iy"])
	check("the description is read back", spec and spec.name == "Test kit" and #spec.commands == 4 and spec.setup ~= nil)
	h.files["testkit.iy"] = h.files["testkit.iy"] .. "-- mine\n"
	check("a file edited by hand is not rebuilt over", builder.open(h.files["testkit.iy"]) == nil
		and has(run("iy_plugin_build", { file = "testkit", update = true, remove = { "extra" } }).text, "edited by hand"))
	check("nor is one written by hand", builder.open(plugins.template) == nil)
	local taken = kit(); taken.name, taken.setup, taken.commands = "Taken", nil, { { name = "speed", code = "return 'mine'" } }
	result = run("iy_plugin_build", taken)
	check("a name IY already has is pointed out", result.ok and result.data.renamed[1] == "speed" and has(result.text, "already had speed"))
	cmd("listen")
	check("uninstall stops a running command", run("iy_plugin_uninstall", { plugin = "testkit" }).ok and next(listeners) == nil and h.files["testkit.iy"] == nil)
	local failing = kit(); failing.name, failing.setup = "Failing", "track(function() log[#log + 1] = 'undone' end)\nerror('setup stopped')"
	result = run("iy_plugin_build", failing)
	check("a failed setup is undone and nothing is left on disk", not result.ok and has(result.text, "setup stopped") and h.sandbox.log[#h.sandbox.log] == "undone" and h.files["failing.iy"] == nil)
end)

scenario("plugin descriptions are checked before anything is written", function()
	local h, env, run = kitted()
	local builder = env.require("runtime/iy_builder")
	local function refused(change, expected)
		local spec = kit(); change(spec)
		local result, why = builder.normalize(spec)
		check("refused: " .. expected, result == nil and has(why, expected))
	end
	local lines = "return 'one\\\ntwo'"
	local spec = assert(builder.normalize({ name = "Lines", commands = { { name = "lines", code = lines } } }))
	check("text that runs over several lines gains no tabs", has(builder.source(spec), "\n" .. lines .. "\n") and builder.open(builder.source(spec)) ~= nil)
	refused(function(s) s.name = "" end, "needs a name")
	refused(function(s) s.commands = {} end, "at least one command")
	refused(function(s) s.commands[1].name = "two words" end, "one word")
	refused(function(s) s.commands[1].aliases = { "unglow" } end, "used by both")
	refused(function(s) s.commands[1].code = "end error('escaped') do" end, "syntax error")
	refused(function(s) s.commands[1].arguments[1].name = "speaker" end, "cannot be an argument name")
	refused(function(s) s.commands[1].arguments[1].type = "text" end, "must be last")
	refused(function(s) s.commands[1].arguments[2].default = "x" end, "must be a number")
	refused(function(s) s.commands[4].signal = "" end, "needs a signal")
	refused(function(s) s.commands[3].interval = -1 end, "between 0 and 3600")
	refused(function(s) s.file = "../escape" end, "no paths")
	local odd = kit()
	odd.description = "Quotes \" ]] and ]=] \\ here"
	odd.commands[1].code = "return [==[ ]] ]=]\nline ]==]"
	local clean = assert(builder.normalize(odd))
	local source = builder.source(clean)
	check("quotes and long brackets survive", loadstring(source) ~= nil and builder.open(source).commands[1].code == odd.commands[1].code)
	check("the short argument form round trips", builder.formatArguments(builder.parseArguments("target:player, speed:number=16, reason:text?")) == "target:player, speed:number=16, reason:text?")
	for _, starter in ipairs(builder.starters) do
		check("the starter compiles: " .. starter.id, loadstring(builder.source(assert(builder.normalize(starter.spec)))) ~= nil)
	end
end)

scenario("the store uses the whole submission, not only its name", function()
	local h, env, run, command, cmd = engine()
	local store, base = env.require("runtime/iy_store"), "https://iyplugins.pages.dev/"
	local requests, rich = {}, true
	local bodies = { ["plugins/3/Fling%20Kit.iy"] = "return { PluginName = 'Fling', PluginDescription = '', Commands = { flingall = { ListName = 'flingall', Description = '', Aliases = {}, Function = function() end } } }",
		["plugins/4/V1.1_Tool.iy"] = "return { PluginName = 'Tool', PluginDescription = '', Commands = { tool = { ListName = 'tool', Description = '', Aliases = {}, Function = function() end } } }",
		["plugins/5/bad.iy"] = "error('will not start')" }
	local index = { plugins = {
		{ id = "1", name = "Dex", author = { name = "Old Owner", username = "old" }, date = "2024-01-01T00:00:00", files = { { filename = "dex.iy", url = "plugins/1/dex.iy", size = 10, is_plugin = true } } },
		{ id = "2", name = "dex", author = { name = "New Owner", username = "fresh" }, date = "2026-01-01T00:00:00", files = { { filename = "dex.iy", url = "plugins/2/dex.iy", size = 10, is_plugin = true } } },
		{ id = "3", name = "Chaos", author = { name = "Someone", username = "some" }, date = "2025-06-01T00:00:00", description = "**Throws** every player around", message_url = "https://discord.test/post",
			code_blocks = { "flingall - throws everyone" }, links = { "https://help.test" }, loadstring_urls = { "https://raw.test/code.lua" },
			files = { { filename = "shot.png", url = "plugins/3/shot.png", size = 9, is_plugin = false }, { filename = "Fling Kit.iy", url = "plugins/3/Fling Kit.iy", size = 2048, is_plugin = true },
				{ filename = "extra.iy", url = "plugins/3/extra.iy", size = 5, is_plugin = true } } },
		{ id = "4", name = "Dotted", author = "Plain", date = "2025-01-01T00:00:00", files = { { filename = "V1.1_Tool.iy", url = "plugins/4/V1.1_Tool.iy", is_plugin = true } } },
		{ id = "5", name = "Broken", author = "Plain", date = "2025-01-01T00:00:00", files = { { filename = "bad.iy", url = "plugins/5/bad.iy", is_plugin = true } } } } }
	env.require("net/http").send = function(request)
		local path = request.url:sub(#base + 1); requests[#requests + 1] = path
		if path == "data/plugins.json" then return rich and { status = 200, body = h.json.encode(index) } or { status = 500, body = "" } end
		if path == "data/api.json" then return { status = 200, body = h.json.encode({ plugins = { index.plugins[4] } }) } end
		return bodies[path] and { status = 200, body = bodies[path] } or { status = 404, body = "" }
	end
	local result = run("iy_plugin_search", { query = "player throws" })
	check("the description is searched", result.ok and has(result.text, "Chaos by Someone") and has(result.text, "2 KB") and has(result.text, "fetches a remote script"))
	check("an author's nickname filters", has(run("iy_plugin_search", { author = "fresh" }).text, "1 plugin matched"))
	result = run("iy_plugin_search", {})
	check("browsing starts with the newest", result.text:find("New Owner", 1, true) < result.text:find("Someone", 1, true))
	result = run("iy_plugin_search", { sort = "oldest" })
	check("the order can be chosen", result.text:find("Old Owner", 1, true) < result.text:find("Someone", 1, true))
	result = run("iy_plugin_info", { plugin = "chaos" })
	for _, part in ipairs({ "@some", "2025-06-01", "Fling Kit.iy", "extra.iy", "Pictures and videos: 1", "https://discord.test/post", "https://raw.test/code.lua", "https://help.test", "flingall - throws everyone", "Throws" }) do
		check("details include " .. part, has(result.text, part))
	end
	check("the newest upload of a name is meant, and the other is named", has(run("iy_plugin_info", { plugin = "Dex" }).text, "Another upload with this name: id 1"))
	result = run("iy_plugin_info", { plugin = "3", source = true })
	check("source is read without saving it", has(result.text, "PluginName") and next(h.files, nil) ~= "FlingKit.iy" and h.files["Fling_Kit.iy"] == nil)
	local before = #requests
	result = run("iy_plugin_install", { plugin = "3" })
	check("what was read is what is installed, with its commands", result.ok and #requests == before and has(result.text, "Commands: flingall") and has(result.text, "remote script") and result.data.loaded)
	check("a missing file is explained", has(run("iy_plugin_install", { plugin = "3", file = "nope.iy" }).text, "it has Fling Kit.iy, extra.iy"))
	check("an installed plugin is left alone", has(run("iy_plugin_install", { plugin = "3" }).text, "already installed"))
	h.sandbox.deletePlugin("Fling_Kit.iy")
	check("a saved plugin that is not loaded is loaded", has(run("iy_plugin_install", { plugin = "3" }).text, "now loaded") and h.sandbox.findCmd("flingall") ~= nil)
	h.files["Fling_Kit.iy"] = "return {} -- mine"
	check("overwrite brings back the store's copy", run("iy_plugin_install", { plugin = "3", overwrite = true }).data.updated and h.files["Fling_Kit.iy"] == bodies["plugins/3/Fling%20Kit.iy"])
	result = run("iy_plugin_install", { plugin = "Dotted", load = false })
	check("a filename IY cannot address is made plain", result.ok and h.files["V1_1_Tool.iy"] ~= nil and h.sandbox.findCmd("tool") == nil)
	check("and can be removed by its store name", run("iy_plugin_uninstall", { plugin = "V1.1_Tool.iy" }).ok and h.files["V1_1_Tool.iy"] == nil)
	result = run("iy_plugin_install", { plugin = "Broken" })
	check("a plugin that fails to start is not reported as installed", not result.ok and has(result.text, "could not load") and h.files["bad.iy"] == nil)
	rich = false; store.catalog = nil
	check("the short index stands in", has(run("iy_plugin_search", { query = "dotted" }).text, "Dotted by Plain"))
end)

print(string.format("IY control: %d checks passed, %d scenarios failed", passed, failed))
if failed > 0 then os.exit(1) end
