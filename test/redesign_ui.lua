-- Home's two lists, the two-row composer and brief row notes.
-- luajit test/redesign_ui.lua [bundle]
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local passed = 0
local function check(name, value)
	assert(value, name)
	passed = passed + 1
end
local function boot(width, height, touch)
	local h = envMock.new()
	h.services.UserInputService.TouchEnabled, h.services.UserInputService.MouseEnabled = touch, not touch
	h.setViewport(width, height)
	local app = assert(h.boot(arg[1] or "dist/uai.lua"))
	require("password_fixture")(h, app)
	local record = app.providers.blank("custom")
	record.label, record.model, record.models = "Fixture", "fixture-model", { "fixture-model" }
	record.baseUrl, record.apiKey = "https://redesign.fixture/v1", "fixture-key"
	assert(app.providers.save(record)); assert(app.providers.setActive(record.id))
	h.settle(1); app.app.show("chat"); h.settle(1)
	return h, app
end
for _, spec in ipairs({ { 1280, 800, false }, { 390, 844, true } }) do
	local h, app = boot(spec[1], spec[2], spec[3])
	local theme, root = app.env.require("ui/theme"), app.app.window.root
	-- Home -------------------------------------------------------------------
	local starters = {}
	for _, id in ipairs({ "explore", "build", "diagnose", "character" }) do
		starters[#starters + 1] = assert(h.byName("Starter_" .. id, root), id)
	end
	for _, starter in ipairs(starters) do
		check("starter keeps its name in view", h.byName("Label", starter).Visible)
	end
	local lists = h.byName("HomeLists", root)
	local layout, start = lists:FindFirstChildOfClass("UIListLayout"), h.byName("PromptStarters", lists)
	local recents = h.byName("ContinueConversations", lists)
	check("starters stand alone without recent conversations", not recents.Visible and start.Size.X.Scale == 1)
	recents.Visible = true
	lists.AbsoluteSize = h.dt.Vector2.new(760, 300)
	check("both lists stand side by side where there is room", tostring(layout.FillDirection):match("Horizontal$")
		and start.Size.X.Scale == 0.5 and recents.Size.X.Scale == 0.5 and not h.byName("Detail", starters[1]).Visible)
	lists.AbsoluteSize = h.dt.Vector2.new(200, 300)
	check("and stack where there is not", tostring(layout.FillDirection):match("Vertical$") and start.Size.X.Scale == 1)
	local composer = app.app.chatPanel.composer
	check("the toolbar stands under the prompt", h.byName("Meta", composer.shell).Position.Y.Offset > 0)
	local metadata = app.env.require("runtime/conversation_metadata")
	check("a narrow row names the failure alone", metadata.waiting({ unread = 2, failures = 1 }, true) == "1 failed"
		and metadata.waiting({ unread = 2, failures = 1 }) == "2 new / 1 failed")
	local clock = app.env.require("runtime/clock")
	local overlay, primitives = app.env.require("ui/overlay"), app.env.require("ui/primitives")
	local modal = overlay.modal({ title = "One way out" })
	primitives.text(modal.content, { text = "Body" })
	local only = primitives.button(modal.footer, { text = "Close", onClick = modal.close })
	h.settle(0.3)
	check("a lone Close leaves its row to the body", not modal.footer.Visible)
	primitives.button(modal.footer, { text = "Refresh" })
	h.settle(0.3)
	check("and comes back beside another action", modal.footer.Visible and only.instance.Visible)
	modal.close(); h.settle(0.5)
	app.app.show("mods"); h.settle(0.5)
	check("the mod page says when nothing runs", h.byName("UiModsIdle", root).Visible and h.byName("ManageUiMods", root) ~= nil)
	app.app.showSettingsDialog("cowork"); h.settle(0.5)
	for _, item in ipairs(app.app.screen:GetDescendants()) do
		if item.Name == "Rows" then
			local filled
			for _, child in ipairs(item:GetChildren()) do filled = filled or child:IsA("GuiObject") end
			check("no empty settings card", filled)
		end
	end
	check("ages are given in words", type(clock.describeAge(clock.now and clock.now() or 0)) == "string")
	check("no asynchronous errors", #h.errors() == 0)
	check("valid property assignments", #h.instanceState.typeErrors == 0)
	app.unload()
end
-- A phone held sideways: all the height, room for the model's name, nothing under Home's box.
for _, size in ipairs({ { 844, 390 }, { 667, 375 } }) do
	local h, app = boot(size[1], size[2], true)
	local window, responsive = app.app.window.root, app.env.require("ui/responsive")
	check("the window clears Roblox's own buttons", window.Position.X.Offset >= responsive.TOPBAR_BUTTONS - app.env.require("ui/theme").space.sm * 2)
	check("and takes the height beside them", window.Size.Y.Offset >= size[2] - 24)
	check("the model stays in reach", h.byName("ModelChip", window).Visible)
	check("the greeting drops the repeated mark", not h.byName("HomeHero", window).Visible)
	app.config.set("ui.squareWindow", true); h.settle(1)
	-- The sidebar and conversation need a few pixels more than the smallest phones are tall.
	check("the square window is as wide as it is tall", math.abs(window.Size.X.Offset - window.Size.Y.Offset) <= 24 and window.Size.X.Offset < size[1] * 0.6)
	check("and stays on screen", window.Position.X.Offset + window.Size.X.Offset <= size[1])
	app.config.set("ui.squareWindow", false); h.settle(1)
	check("the large window returns", window.Size.X.Offset > size[1] * 0.6)
	app.app.show("vault"); h.settle(1)
	check("vault filters stay on one row", h.byName("VaultBrowseFilters", window):IsA("ScrollingFrame"))
	check("no asynchronous errors", #h.errors() == 0)
	app.unload()
end
-- Many phones report about this much room; they get the desktop arrangement.
do
	local h, app = boot(1163, 523, true)
	local window, responsive = app.app.window.root, app.env.require("ui/responsive")
	local width, height = window.Size.X.Offset, window.Size.Y.Offset
	check("a phone with room uses all its height", height >= 523 - 24)
	local theme = app.env.require("ui/theme")
	check("with text sized for the denser screen", theme.text.body.size == 11 and theme.text.sidebar.size == 9)
	check("in the shape of a desktop window", width / height > 1.25 and width / height < 1.45)
	check("in the middle, clear of Roblox's buttons", window.Position.X.Offset >= responsive.TOPBAR_BUTTONS - 16
		and math.abs(window.Position.X.Offset + width / 2 - 1163 / 2) <= 16)
	h.services.GuiService.TopbarInset = { Min = h.sandbox.Vector2.new(256, 0), Width = 1163 - 256 }
	responsive.refresh("test"); app.app.window.layout("test"); h.settle(0.5)
	check("and clear of the voice button when there is one", window.Position.X.Offset >= 256 and window.Position.X.Offset + window.Size.X.Offset < 1010)
	local tool = h.byName("MasterVault", window)
	check("the four places are named", h.byName("Label", tool) and h.byName("Label", tool).Text == "Vault")
	check("the message box is in the middle of Home", h.byName("HomeDock", window).Visible)
	app.config.set("ui.layout", "panel"); h.settle(1.5)
	window = app.app.window.root
	check("a chosen Panel leaves the conversation wider than the sidebar",
		window.Size.X.Offset >= app.env.require("ui/theme").size.sidebar * 2.8)
	check("and still uses the height", window.Size.Y.Offset >= 523 - 24)
	app.config.set("ui.layout", "auto"); h.settle(1.5)
	h.setViewport(568, 320); responsive.refresh("test"); h.settle(1.5)
	check("a tiny screen folds back", h.byName("Label", h.byName("MasterVault", app.app.window.root)) == nil)
	check("no asynchronous errors", #h.errors() == 0)
	app.unload()
end
print("redesign UI: " .. passed .. " checks passed")
