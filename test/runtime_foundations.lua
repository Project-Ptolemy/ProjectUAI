-- Small rules the rest of the client is built on.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F, envMock = require("workspace_fixture"), require("env")
local suite = F.suite("Runtime foundations")
local case, check = suite.case, suite.check

case("an empty saved section keeps its defaults", function()
	local f = F.new(); local util = f.env.require("runtime/util")
	local merged = util.merge({ agent = { turns = 60, nested = { on = true } }, list = { 1, 2 } }, { agent = {}, list = {} })
	check("an empty object does not erase the settings under it", merged.agent.turns == 60 and merged.agent.nested.on == true)
	check("an empty list still replaces a list", #merged.list == 0)
	merged = util.merge({ agent = { turns = 60, stream = true }, list = { 1, 2 } }, { agent = { turns = 5 }, list = { 9 }, extra = {} })
	check("values still win over defaults", merged.agent.turns == 5 and merged.agent.stream == true and #merged.list == 1 and merged.list[1] == 9)
	check("a new empty section is kept", type(merged.extra) == "table")
	f.close()
end)

case("cancelling one cleanup leaves the others in order", function()
	local f = F.new(); local dispose = f.env.require("runtime/dispose")
	local before, ran = dispose.count(), {}
	local cancels = {}
	for index = 1, 5 do cancels[index] = dispose.add(function() ran[#ran + 1] = index end, "fixture") end
	cancels[5](); cancels[2](); cancels[2]()
	check("each cancelled entry runs once and is released", #ran == 2 and ran[1] == 5 and ran[2] == 2 and dispose.count() == before + 3)
	f.close()
	check("the rest run newest first", ran[3] == 4 and ran[4] == 3 and ran[5] == 1)
end)

case("downloaded media stays where the client keeps it", function()
	local f = F.new(); local fs = f.env.require("runtime/fsx")
	fs.write("media/report-guide-1.webm", "fixture"); fs.write("notes.txt", "mine")
	fs.migrate()
	check("the client's own folder is not filed under files/", fs.read("media/report-guide-1.webm") == "fixture"
		and not fs.exists("media/report-guide-1.webm", { scope = "files" }) and fs.isClientState("Media"))
	check("a person's file still is", fs.read("notes.txt", { scope = "files" }) == "mine" and not fs.isClientState("notes.txt"))
	f.close()
end)

case("the saved log level applies from the first start", function()
	local h = envMock.new(); local handle = assert(h.boot()); h.settle(1)
	local log, config = handle.env.require("runtime/log"), handle.env.require("runtime/config")
	check("a new install keeps information and above", log.minLevel == log.LEVELS.info)
	h.sched.spawn(function() assert(config.continueWithoutEncryption()); config.set("logs.level", "error") end); h.settle(5)
	check("the choice reached the disk", tostring(h.files["UAI/config.json"]):find('"level":"error"', 1, true) ~= nil)
	local restarted = envMock.new()
	for path, body in pairs(h.files) do restarted.files[path] = body end
	for path in pairs(h.folders) do restarted.folders[path] = true end
	handle = assert(restarted.boot()); restarted.settle(1)
	check("a restart restores the chosen level", handle.env.require("runtime/log").minLevel == log.LEVELS.error)
end)
suite.finish()
