-- A weak host is named once, with what it costs, and never interrupts anything.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = require("workspace_fixture").suite("weak host notice")
local case, check = suite.case, suite.check
local function clear(f)
	while #f.env.require("ui/overlay").open > 0 do f.env.require("ui/overlay").open[1].close(); f.h.settle(0.4) end
end
case("missing functions are described and remembered per host", function()
	local f = F.ui(900, 650)
	local host, notice = f.env.require("runtime/host_check"), f.env.require("ui/host_notice")
	local result = host.assess()
	local found
	for _, item in ipairs(result.missing) do if item.name == "hookfunction" then found = item end end
	check("a missing hookfunction makes the host weak", result.weak and found and found.effect:find("Remote spy", 1, true))
	check("the agent is told as well", host.describe():find("hookfunction", 1, true) and
		f.env.require("agent/prompt").build():find("Host lacks:", 1, true))
	check("the first launch gets the full notice", host.pending() == "full")
	local modal = assert(notice.open()); f.h.settle(0.4)
	local shown = f.h.textOf(modal.card)
	check("the notice names the gap and the remedy", shown:find("hookfunction", 1, true) and shown:find("Switch to a host", 1, true))
	check("later launches get the short reminder", host.pending() == "brief")
	f.h.click(f.h.byName("MuteHostNotice")); f.h.settle(0.4)
	check("the reminder can be turned off", host.pending() == nil and modal.closed)
	f.healthy(); clear(f); f.close()
end)
case("the notice waits for the tutorial and an idle window", function()
	local f = F.ui(900, 650)
	local config, notice, overlay = f.env.require("runtime/config"), f.env.require("ui/host_notice"), f.env.require("ui/overlay")
	config.set("ui.tutorial.seen", false)
	local cancel = notice.watch({ screen = f.env.root, window = { visible = true } })
	f.h.settle(4)
	check("nothing appears before the tutorial was seen", #overlay.open == 0)
	config.set("ui.tutorial.seen", true); f.h.sched.advance(4)
	check("it appears once the client is free", #overlay.open == 1)
	cancel(); clear(f); f.healthy(); f.close()
end)
suite.finish()
