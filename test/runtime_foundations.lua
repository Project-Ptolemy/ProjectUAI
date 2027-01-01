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

case("unloading cancels pending settings writes and saves the latest edit once", function()
	local h = envMock.new({ context = { ui = false } })
	local client = assert(h.boot())
	assert(client.config.continueWithoutEncryption())
	client.config.set("logs.level", "error")
	check("the final save runs even before the debounce", client.destroy() ~= false
		and h.json.decode(h.files["UAI/config.json"]).logs.level == "error")
	-- Simulate a replacement taking over both filenames immediately.
	h.files["UAI/config.json"], h.files["UAI/config.backup.json"] = "next primary", "next backup"
	h.sched.advance(5)
	check("neither old timer can overwrite its successor", h.files["UAI/config.json"] == "next primary"
		and h.files["UAI/config.backup.json"] == "next backup" and #h.errors() == 0)
end)

case("a delayed backup holds ownership until the native write returns", function()
	local h = envMock.new({ context = { ui = false } })
	local client = assert(h.boot())
	local config, caps = client.config, client.env.require("runtime/caps")
	assert(config.continueWithoutEncryption())
	h.settle(5)
	local original, entered = caps.fn.writefile, false
	caps.fn.writefile = function(path, body)
		if path == "UAI/config.backup.json" and not entered then entered = true; h.sched.wait(1) end
		return original(path, body)
	end
	assert(config.saveNow())
	h.sched.advance(3.1)
	check("unload waits for the backup", entered and config.vaultStatus().busy and client.destroy() == false and client.alive)
	config.set("logs.level", "error")
	h.sched.advance(2)
	caps.fn.writefile = original
	check("a delayed preference flush still reaches the primary", not config.vaultStatus().busy
		and h.json.decode(h.files["UAI/config.json"]).logs.level == "error")
	check("the client can unload after the write", client.destroy() ~= false and not client.alive and #h.errors() == 0)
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
