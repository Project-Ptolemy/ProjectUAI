-- The launcher always opens the window: after a rebuild that failed, a page that
-- fails, a failed layout, and on a day with a seasonal theme.
-- Run: luajit test/window_recovery.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local newHost = require("env").new
local passed, failed = 0, 0
local function check(name, value) if value then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name) end end
local function start(month, day)
	local h = newHost()
	if month then
		local original = h.sandbox.DateTime.now
		h.sandbox.DateTime.now = function()
			local value = original()
			value.ToLocalTime = function() return { Year = 2026, Month = month, Day = day } end
			return value
		end
	end
	local c = assert(h.boot("dist/uai.lua")); h.settle(1)
	local function find(name) for _, node in ipairs(c.app.screen:GetDescendants()) do if node.Name == name then return node end end end
	local skip = find("VaultContinueUnprotected")
	if skip then skip.Activated:Fire(); h.settle(1) end
	local function click() c.app.launcher.Activated:Fire(); h.settle(1) end
	local function open() local w = c.app.window; return w and w.visible and w.root.Visible and w.root.Parent ~= nil end
	return h, c, click, open, find
end
-- Fails `object[key]` for the next `times` calls.
local function breakIt(object, key, times)
	local original, calls = object[key], 0
	object[key] = function(...)
		calls = calls + 1
		if calls <= times then error("broken " .. key, 0) end
		return original(...)
	end
end
local function toastText(c)
	for _, node in ipairs(c.app.screen:GetDescendants()) do
		if node:IsA("TextLabel") and tostring(node.Text):find("could not open properly", 1, true) then return node.Text end
	end
end

local h, c, click, open = start(12, 31)
check("New Year colours", c.env.require("ui/theme").themeName == "newyear")
for round = 1, 3 do
	check("open " .. round, open()); click(); check("hidden " .. round, not open()); click()
end
c.destroy()

-- One failure while it is open: it comes back by itself.
h, c, click, open = start()
breakIt(c.env.require("ui/window"), "new", 1)
c.app.rebuild("test"); h.settle(1)
check("one failed rebuild is tried again", open())
breakIt(c.env.require("ui/sidebar"), "new", 1)
c.app.rebuild("test"); h.settle(1)
check("half a window is not kept", open() and c.app.sidebar ~= nil)
-- Failing twice leaves nothing to open, so the next click builds it.
breakIt(c.env.require("ui/window"), "new", 2)
c.app.rebuild("test"); h.settle(1)
check("two failures close it", not open())
click(); check("the launcher brings it back", open() and not toastText(c))
click(); check("and still hides it", not open())
c.destroy()

h, c, click, open = start()
click(); breakIt(c.app, "showPanel", 1)
click(); check("a page that fails once", open())
click(); breakIt(c.app, "showPanel", math.huge)
click(); check("a page that always fails does not keep the window closed", open())
check("and the reason is shown", (toastText(c) or ""):find("broken showPanel", 1, true) ~= nil)
c.destroy()

h, c, click, open = start()
click(); breakIt(c.env.require("ui/responsive"), "geometry", math.huge)
click(); check("without a layout it is not counted as open", not c.app.window.visible and toastText(c) ~= nil)
c.destroy()

-- A click while the window is being replaced is answered when the new one is ready.
h, c, click, open = start()
click()
local windows = c.env.require("ui/window")
local new = windows.new
windows.new = function(...) windows.new = new; c.app.show(); return new(...) end
c.app.rebuild("test"); h.settle(1)
check("a click during a rebuild counts", open())
c.destroy()

-- A failure in the access check does not switch the check off or let anyone past it.
h, c, click, open = start()
click()
c.config.data.ui.languageAsked = false
breakIt(c.env.require("ui/language_picker"), "open", 2)
click(); check("the question still guards the window", not open())
click()
local asked = false
for _, node in ipairs(c.app.screen:GetDescendants()) do asked = asked or node.Name == "LanguagePicker" end
check("and is asked at the next try", asked and not open())
c.destroy()

print(string.format("Window recovery: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
