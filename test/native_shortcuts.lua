-- Real app wiring, alongside the pure shortcut policy checks.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Native shortcuts")
local check, case = suite.check, suite.case

case("the mounted app owns shortcuts and never steals a draft", function()
	local f = F.new()
	local config = f.env.require("runtime/config")
	config.set("ui.tutorial.seen", true)
	local app = f.env.require("ui/app").mount()
	app.show("chat")
	f.h.settle(0.4)
	f.h.hold("LeftControl"); f.h.press("K")
	check("Ctrl+K opens commands through the app", f.h.byName("CommandResults") ~= nil)
	f.h.press("Escape"); f.h.settle(0.3)
	local draft = f.h.Instance.new("TextBox", app.screen)
	draft.Text = "Keep this draft"; draft:CaptureFocus(); f.h.press("K")
	check("focused fields keep their input", f.h.byName("CommandResults") == nil and draft.Text == "Keep this draft")
	draft:ReleaseFocus(false)
	app.hide(); f.h.press("K")
	check("hidden windows do not open command dialogs", f.h.byName("CommandResults") == nil)
	f.h.hold("LeftShift"); f.h.press("U")
	check("the window shortcut opens a hidden window", app.window.visible)
	f.h.press("U")
	check("and hides it again", not app.window.visible)
	f.h.press("U", true)
	check("it leaves input the game handled alone", not app.window.visible)
	local uis, E = f.h.services.UserInputService, f.h.sandbox.Enum
	local release = f.h.byName("MouseRelease", app.window.root)
	f.h.press("U"); check("an ordinary game keeps its mouse behavior", release.Modal == false); f.h.press("U")
	uis.MouseBehavior = E.MouseBehavior.LockCenter
	f.h.press("U"); check("opening over a locked mouse frees it", app.window.visible and release.Modal == true)
	-- The harness is a limited host, so its notice can open here and own the keys.
	if #f.env.require("ui/overlay").open > 0 then f.h.press("Escape"); f.h.settle(0.3) end
	f.h.press("U"); check("closing gives the mouse back at once", release.Modal == false)
	uis.MouseBehavior = E.MouseBehavior.Default
	app.suppressInitialShow = true; f.h.press("U")
	check("an embedding host keeps its interface hidden", not app.window.visible)
	app.suppressInitialShow = false; f.h.hold("LeftShift", false)
	app.show("chat"); f.h.press("K", true)
	check("processed input is respected", f.h.byName("CommandResults") == nil)
	f.h.hold("LeftShift"); f.h.press("P")
	check("search shortcut opens conversation search", f.h.byName("SearchResults") ~= nil)
	f.h.hold("LeftShift", false); f.h.press("Escape"); f.h.settle(0.3)
	app.screen:Destroy(); f.h.press("K")
	check("destroyed screens release shortcut work", app.disposed and f.h.byName("CommandResults", f.h.coreGui) == nil)
	f.healthy(); f.close()
end)

suite.finish()
