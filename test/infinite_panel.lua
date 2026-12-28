-- The Infinite Yield panel and plugin maker on a real mount, over a small engine.
-- Run: luajit test/infinite_panel.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local authenticate = require("password_fixture")
local passed, failed = 0, 0
local function check(label, value) assert(value, label); passed = passed + 1 end
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local function scenario(label, run)
	local ok, why = xpcall(run, debug.traceback)
	if ok then print("ok " .. label) else failed = failed + 1; print("FAIL " .. label .. ": " .. tostring(why)) end
end

-- Upstream's shape: chunk globals, a dispatcher that swallows errors, and a plugin
-- loader that runs the file and registers what it returns.
local ENGINE = [=[
notices, prefix, PluginsTable, binds = {}, ";", {}, {}
cmds = { { NAME = "speed", ALIAS = { "ws" }, FUNC = function(args) return "Speed " .. tostring(args[1]) end },
	{ NAME = "broken", ALIAS = {}, FUNC = function() error("no character") end } }
CMDs = { { NAME = "speed / ws [num]", DESC = "Changes your walk speed" } }
for index = 1, 60 do cmds[#cmds + 1] = { NAME = "filler" .. index, ALIAS = {}, FUNC = function() end } end
function notify(title, text) notices[#notices + 1] = title .. ": " .. tostring(text) end
function findCmd(name)
	for _, cmd in ipairs(cmds) do
		if cmd.NAME == name then return cmd end
		for _, alias in ipairs(cmd.ALIAS) do if alias == name then return cmd end end
	end
end
function execCmd(line)
	task.spawn(function()
		local args = {}
		for word in line:gmatch("%S+") do args[#args + 1] = word end
		local cmd = findCmd(table.remove(args, 1))
		if cmd then pcall(cmd.FUNC, args, game:GetService("Players").LocalPlayer) end
	end)
end
function getPlayer() return {} end
function loadfile(name) return loadstring(readfile(name)) end
function deletePlugin(name)
	for index = #cmds, 1, -1 do if cmds[index].PLUGIN == name then table.remove(cmds, index) end end
	for index = #PluginsTable, 1, -1 do if PluginsTable[index] == name then table.remove(PluginsTable, index) end end
end
function addPlugin(name)
	table.insert(PluginsTable, name)
	for base, command in pairs(loadfile(name)().Commands) do
		cmds[#cmds + 1] = { NAME = base, ALIAS = command.Aliases, FUNC = command.Function, PLUGIN = name }
	end
end
]=]

local function boot(mobile)
	local h = envMock.new()
	if mobile then h.services.UserInputService.TouchEnabled = true; h.setViewport(390, 844) else h.setViewport(1400, 900) end
	local handle = assert(h.boot(arg[1] or "dist/uai.lua"))
	handle.env.require("ui/tutorial").markSeen()
	authenticate(h, handle); h.settle(1)
	handle.env.require("ui/overlay").closeAll(); h.settle(0.3)
	local caps = handle.env.require("runtime/caps")
	-- Engine and plugin source is not client source, so it skips the client's lint.
	caps.fn.loadstring = function(source, name)
		local fn, why = loadstring(source, name)
		if fn then setfenv(fn, h.sandbox) end
		return fn, why
	end
	local function start()
		local engine = assert(loadstring(ENGINE)); setfenv(engine, h.sandbox)
		h.sandbox.loadstring = caps.fn.loadstring
		engine()
	end
	handle.app.show("infinite"); h.settle(0.5)
	local panel = handle.app.panels.infinite
	local function node(name) return assert(h.byName(name), "missing " .. name) end
	local function fill(name, text) node(name):FindFirstChildOfClass("TextBox").Text = text; h.settle(0.4) end
	local function click(name) h.click(node(name)); h.settle(0.5) end
	local function close()
		check("no asynchronous errors: " .. tostring(h.errors()[1]), #h.errors() == 0)
		check("valid property assignments", #h.instanceState.typeErrors == 0)
		handle.unload()
	end
	return { h = h, env = handle.env, app = handle.app, panel = panel, start = start, node = node, fill = fill, click = click, close = close }
end

scenario("the panel is reachable and explains an engine that is not there", function()
	local f = boot()
	check("the panel is showing", f.app.panel == "infinite" and f.panel ~= nil)
	check("it says nothing is loaded", f.node("IyState").Text == "Not loaded" and f.node("LoadInfiniteYield").Visible)
	f.env.require("runtime/iy").setMode("off"); f.h.settle(0.3)
	check("off hides the command bar", f.node("IyState").Text == "Off" and not f.node("IyBar").Visible and not f.node("LoadInfiniteYield").Visible)
	f.close()
end)

scenario("commands are searched and run, and each outcome is shown", function()
	local f = boot(); f.start(); f.panel.refresh(); f.h.settle(0.3)
	check("the engine is counted", has(f.node("IyState").Text, "62 commands"))
	check("a long list is paged", f.h.byName("MoreCommands") ~= nil)
	f.click("MoreCommands"); check("and continues", f.h.byName("MoreCommands") == nil)
	f.fill("IyCommandSearch", "walk speed")
	check("search reads descriptions", f.node("IyCommandCount").Text == "1 command")
	f.click("Main"); check("choosing one fills the bar", f.node("IyCommand"):FindFirstChildOfClass("TextBox").Text == "speed ")
	f.fill("IyCommand", ";speed 50"); f.click("RunIyCommand")
	check("the reply is shown", has(f.node("IyOutcome").Text, "Finished: speed 50") and has(f.node("IyOutcome").Text, "Speed 50"))
	check("it can be run again", f.h.byName("Recent") ~= nil)
	f.fill("IyCommand", "broken"); f.click("RunIyCommand")
	check("an error is shown", has(f.node("IyOutcome").Text, "no character"))
	f.fill("IyCommand", "spee"); f.click("RunIyCommand")
	check("a typo is explained", has(f.node("IyOutcome").Text, "Similar: speed"))
	f.close()
end)

scenario("a plugin is made, edited and removed without writing source", function()
	local f = boot(); f.start(); f.panel.open("plugins"); f.h.settle(0.3)
	check("an empty list says what to do", f.h.byName("NoPlugins") ~= nil)
	f.click("NewIyPlugin"); f.click("Option_blank")
	f.fill("PluginName", ""); f.click("SaveLoadPlugin")
	check("a refused save keeps the editor and says why", f.node("PluginProblem").Visible and has(f.node("PluginProblem").Text, "needs a name"))
	f.fill("PluginName", "Wave kit"); f.fill("CommandName", "wave"); f.fill("CommandArguments", "times:number=2")
	f.fill("CommandCode", "return 'waved ' .. times")
	f.env.require("ui/overlay").closeAll(); f.h.settle(0.5)
	f.click("NewIyPlugin"); f.click("Option_draft")
	check("closing the editor keeps the work", f.node("CommandName"):FindFirstChildOfClass("TextBox").Text == "wave")
	f.click("PreviewPlugin"); check("the source can be read first", f.h.byName("CodeText") ~= nil and f.h.files["wavekit.iy"] == nil)
	f.env.require("ui/overlay").open[#f.env.require("ui/overlay").open].close(); f.h.settle(0.5)
	f.click("SaveLoadPlugin"); f.h.settle(0.5)
	check("it is saved, loaded and listed", f.h.files["wavekit.iy"] ~= nil and f.h.sandbox.findCmd("wave") ~= nil and f.h.byName("Plugin") ~= nil and f.h.byName("PluginEditor") == nil)
	f.fill("IyCommand", "wave 3"); f.click("RunIyCommand")
	check("its command works", has(f.node("IyOutcome").Text, "waved 3"))
	f.click("PluginActions"); f.click("Option_edit")
	check("it opens again as a form", f.node("CommandArguments"):FindFirstChildOfClass("TextBox").Text == "times:number=2")
	f.click("AddPluginCommand"); f.h.settle(0.3)
	check("another command can be added", #f.node("PluginCommands"):GetChildren() >= 3)
	f.env.require("ui/overlay").closeAll(); f.h.settle(0.5)
	f.click("PluginActions"); f.click("Option_remove"); f.h.settle(0.3)
	check("deleting is confirmed first", f.h.files["wavekit.iy"] ~= nil)
	local confirm
	for _, item in ipairs(f.env.require("ui/overlay").layer:GetDescendants()) do
		if item:IsA("TextLabel") and item.Text == "Delete" then confirm = item end
	end
	while not confirm:IsA("TextButton") do confirm = confirm.Parent end
	f.h.click(confirm); f.h.settle(0.5)
	check("the file and its commands are gone", f.h.files["wavekit.iy"] == nil and f.h.sandbox.findCmd("wave") == nil and f.h.byName("NoPlugins") ~= nil)
	f.close()
end)

scenario("the script tab runs beside Infinite Yield's own names, on a phone too", function()
	local f = boot(true); f.start(); f.panel.open("script"); f.h.settle(0.3)
	f.fill("IyScript", "print('hello')\nreturn #cmds"); f.click("RunIyScript")
	check("printed and returned values are shown", has(f.node("Output").Text, "hello") and has(f.node("Output").Text, "=> 62"))
	f.fill("IyScript", "error('nope')"); f.click("RunIyScript")
	check("an error is shown", has(f.node("Output").Text, "nope"))
	f.close()
end)

scenario("a community plugin is installed only after it is confirmed", function()
	local f = boot(); f.start()
	local store, installed = f.env.require("runtime/iy_store"), nil
	store.search = function(query)
		if query == "none" then return {} end
		return { { id = "a1", name = "Radar", author = "Someone", date = "2026-01-02T00:00:00", description = "**Shows** players", usage = { "radar on" }, scripts = { "https://raw.test/x.lua" }, post = "https://post.test/1", links = { "https://post.test/1", "https://docs.test" }, file = { name = "radar.iy" } },
			{ id = "a2", name = "Bare", author = "", date = "", description = "", usage = {}, scripts = {}, post = "", links = {} } }
	end
	store.install = function(id) installed = id; return true, "Saved radar.iy" end
	f.panel.open("store"); f.h.settle(0.5)
	check("results are listed", f.h.byName("StorePlugin") ~= nil)
	f.click("Main")
	check("details show what the author wrote", f.node("StoreDescription").Text == "Shows players" and has(f.node("RemoteScript"):FindFirstChildWhichIsA("TextLabel").Text, "raw.test"))
	local links = 0
	for _, item in ipairs(f.app.screen:GetDescendants()) do if item.Name == "CopyLink" then links = links + 1 end end
	check("each link is offered once: " .. links, links == (f.env.require("runtime/caps").clipboard and 2 or 0))
	f.env.require("ui/overlay").closeAll(); f.h.settle(0.3)
	f.click("Install"); check("nothing is installed yet", installed == nil)
	f.env.require("ui/overlay").closeAll(); f.h.settle(0.3)
	f.fill("IyStoreSearch", "none"); f.h.settle(0.5)
	check("no match says so", f.h.byName("StorePlugin") == nil and f.h.byName("EmptyText") ~= nil)
	f.close()
end)

print(string.format("Infinite Yield panel: %d checks passed, %d scenarios failed", passed, failed))
if failed > 0 then os.exit(1) end
