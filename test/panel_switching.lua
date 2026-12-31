-- Panels that build slowly, wide windows, and seasonal decoration on a real mount.
-- Run: luajit test/panel_switching.lua [bundle]
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local authenticate = require("password_fixture")
local passed, failed = 0, 0
local function check(label, value) assert(value, label); passed = passed + 1 end
local function scenario(label, run)
	local ok, why = pcall(run)
	if ok then print("ok " .. label) else failed = failed + 1; print("FAIL " .. label .. ": " .. tostring(why)) end
end
local function boot()
	local h = envMock.new()
	h.setViewport(1900, 1000)
	local handle = assert(h.boot(arg[1] or "dist/uai.lua"))
	handle.env.require("ui/tutorial").markSeen()
	authenticate(h, handle); h.settle(1); handle.app.show("chat"); h.settle(0.5)
	handle.env.require("ui/overlay").closeAll(); h.settle(0.3)
	return h, handle, handle.app
end
local function healthy(h)
	check("no asynchronous errors", #h.errors() == 0)
	check("valid property assignments", #h.instanceState.typeErrors == 0)
end
-- Every panel holder on screen, by name, and how many of them are showing.
local function holders(app)
	local count, showing, names = 0, 0, {}
	for _, child in ipairs(app.body:GetChildren()) do
		if child.Name:find("^Panel_") then
			count = count + 1
			if child.Visible then showing = showing + 1; names[#names + 1] = child.Name end
		end
	end
	return count, showing, table.concat(names, ",")
end
-- Makes the Code panel wait before it exists, as reading files does in a real host.
local function slowCode(h, handle, seconds)
	local code = handle.env.require("ui/panels/code")
	local real, built = code.new, 0
	code.new = function(parent)
		built = built + 1
		h.sandbox.task.wait(seconds)
		return real(parent)
	end
	return function() return built end
end
local function open(h, app, id) h.sandbox.task.spawn(app.showPanel, id) end

scenario("opening Code twice while it builds never strands a panel over Chat", function()
	local h, handle, app = boot()
	local built = slowCode(h, handle, 0.4)
	open(h, app, "code"); h.settle(0.1); open(h, app, "code"); h.settle(1.5)
	local count, showing, name = holders(app)
	check("one build serves both requests", built() == 1 and count == 2)
	check("Code is the only panel showing", showing == 1 and name == "Panel_code" and app.panel == "code")
	app.show("chat"); h.settle(0.5)
	local _, after, chat = holders(app)
	check("Chat is the only panel showing", after == 1 and chat == "Panel_chat" and app.panel == "chat")
	healthy(h); handle.unload()
end)

scenario("going back to Chat while Code builds stays on Chat", function()
	local h, handle, app = boot()
	slowCode(h, handle, 0.4)
	open(h, app, "code"); h.settle(0.1); app.show("chat"); h.settle(1.5)
	local _, showing, name = holders(app)
	check("the late panel does not take over", showing == 1 and name == "Panel_chat" and app.panel == "chat")
	app.show("code"); h.settle(0.5)
	local count, again, code = holders(app)
	check("the finished build is reused", count == 2 and again == 1 and code == "Panel_code")
	healthy(h); handle.unload()
end)

scenario("a theme rebuild during a build leaves one window and one panel", function()
	local h, handle, app = boot()
	slowCode(h, handle, 0.4)
	open(h, app, "code"); h.settle(0.1)
	h.sandbox.task.spawn(app.rebuild, "theme"); h.sandbox.task.spawn(app.rebuild, "theme"); h.settle(3)
	local windows = 0
	for _, child in ipairs(app.screen:GetChildren()) do if child.Name == "UAI_Window" then windows = windows + 1 end end
	check("one window remains", windows == 1)
	local _, showing, name = holders(app)
	check("the requested panel survives", showing == 1 and name == "Panel_code")
	app.show("chat"); h.settle(0.5)
	local _, after, chat = holders(app)
	check("Chat still opens", after == 1 and chat == "Panel_chat")
	healthy(h); handle.unload()
end)

scenario("Code fills a wide window while Chat keeps its reading width", function()
	local h, handle, app = boot()
	local theme = handle.env.require("ui/theme")
	app.window.root.Size = h.dt.UDim2.fromOffset(1800, 900)
	app.show("code"); h.settle(0.5)
	local body = app.body.AbsoluteSize.X
	check("the window is wider than a page of text", body > theme.size.reading)
	check("Code has no width limit", app.body:FindFirstChild("Panel_code"):FindFirstChildOfClass("UISizeConstraint") == nil)
	local limit = app.body:FindFirstChild("Panel_chat"):FindFirstChildOfClass("UISizeConstraint")
	check("Chat stops at the reading width", limit and limit.MaxSize.X == theme.size.reading)
	healthy(h); handle.unload()
end)

scenario("each season has its own effect, and settings can stop it", function()
	local h, handle, app = boot()
	local config, theme = handle.env.require("runtime/config"), handle.env.require("ui/theme")
	local responsive = handle.env.require("ui/responsive")
	local function weather()
		local found = {}
		for _, node in ipairs(app.window.root:GetDescendants()) do if node.Name == "SeasonWeather" then found[#found + 1] = node end end
		return found
	end
	check("Standard has no effect", #weather() == 0)
	for _, name in ipairs(theme.SEASONS) do
		config.set("ui.theme", name, { transient = true }); h.settle(1)
		local layers = weather()
		check(name .. " fills the sidebar and the page", #layers == 2)
		for _, layer in ipairs(layers) do
			local pieces = #layer:GetChildren()
			check(name .. " runs, stays bounded and takes no input", layer.Visible and pieces > 0 and pieces <= 40 and not layer.Active)
		end
		check(name .. " has its own signs", #theme.seasonIcons > 0 and h.byName("SeasonSign", app.window.root) ~= nil)
		local scene = h.byName("SeasonScene", app.window.root)
		local still = scene ~= nil and scene.ClipsDescendants and #scene:GetDescendants() < 160
		for _, node in ipairs(scene and scene:GetDescendants() or {}) do still = still and not node:IsA("GuiButton") and not node.Active end
		check(name .. " has a bounded landscape that takes no input", still)
		check(name .. " outlines the rounded window", app.window.outline:FindFirstChildOfClass("UIGradient") ~= nil)
	end
	app.hide(); h.settle(0.3)
	for _, layer in ipairs(weather()) do check("a hidden window stops its effect", not layer.Visible) end
	app.show(); h.settle(0.3)
	check("showing it starts the effect again", weather()[1].Visible)
	config.set("ui.seasonalEffects", false, { transient = true }); h.settle(1)
	check("Seasonal effects off removes it", #weather() == 0)
	config.set("ui.seasonalEffects", true, { transient = true }); h.settle(1)
	check("and on brings it back", #weather() == 2)
	responsive.reduceMotion = true
	app.rebuild("test"); h.settle(1)
	check("reduced motion removes it", #weather() == 0)
	healthy(h); handle.unload()
end)

scenario("a falling piece starts again at the top until its layer stops", function()
	local h, handle, app = boot()
	local config = handle.env.require("runtime/config")
	local tweens, made = handle.env.tween, {}
	local create = tweens.Create
	config.set("ui.theme", "christmas", { transient = true }); h.settle(1)
	app.hide(); h.settle(0.2)
	tweens.Create = function(self, node, ...)
		local tween = create(self, node, ...)
		if node.Name == "Dot" then made[#made + 1] = { tween = tween, node = node } end
		return tween
	end
	app.show(); h.settle(0.1)
	local first, count = made[1], #made
	check("every dot begins falling", count > 0 and first ~= nil)
	first.tween.Completed:Fire(h.sandbox.Enum.PlaybackState.Completed); h.settle(0.1)
	check("one that lands falls again", #made == count + 1 and made[#made].node == first.node)
	app.hide(); h.settle(0.1)
	made[#made].tween.Completed:Fire(h.sandbox.Enum.PlaybackState.Completed); h.settle(0.1)
	check("one that lands while hidden does not", #made == count + 1)
	tweens.Create = create
	healthy(h); handle.unload()
end)

scenario("menus and navigation give every destination its own icon", function()
	local h, handle, app = boot()
	local icons = handle.env.require("ui/icons")
	local seen = {}
	for _, panel in ipairs({ "message", "monitor", "code", "book", "palette", "bot", "plug", "wrench", "gear", "document" }) do
		check(panel .. " is drawn", icons.byName[panel] ~= nil and not seen[panel]); seen[panel] = true
	end
	local slot = h.Instance.new("Frame", app.screen)
	for name in pairs(icons.byName) do
		local ok = pcall(icons.draw, name, slot, 16, h.dt.Color3.new(1, 1, 1))
		check(name .. " draws without an error", ok)
	end
	slot:Destroy()
	healthy(h); handle.unload()
end)

print(string.format("panel switching: %d checks passed, %d scenarios failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
