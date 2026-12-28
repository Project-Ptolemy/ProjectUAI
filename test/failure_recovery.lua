-- A failed or stopped reply offers its next step in the transcript.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local passed = 0
local function check(label, value)
	assert(value, label)
	passed = passed + 1
end

local function boot(touch, width, height)
	local h = envMock.new()
	h.setViewport(width, height)
	local input = h.services.UserInputService
	input.TouchEnabled, input.MouseEnabled, input.KeyboardEnabled = touch, not touch, not touch
	h.services.GuiService.GetGuiInset = function() return h.dt.Vector2.new(0, 48), h.dt.Vector2.new(0, 0) end
	local app = assert(h.boot(arg[1] or "dist/uai.lua"))
	app.config.set("ui.tutorial.seen", true, { quiet = true })
	require("password_fixture")(h, app)
	h.settle(1)
	app.app.show("chat")
	h.settle(0.5)
	return h, app
end

local function count(h, name, root)
	local total = 0
	for _, node in ipairs(root:GetDescendants()) do if node.Name == name then total = total + 1 end end
	return total
end

for _, spec in ipairs({ { true, 844, 390 }, { true, 390, 844 }, { false, 1280, 720 } }) do
	local h, app = boot(spec[1], spec[2], spec[3])
	local name = spec[2] .. "x" .. spec[3] .. ": "
	local session, root = app.sessions.current(), app.app.window.root
	local composer = app.app.chatPanel.composer
	check(name .. "the phone layout is used only on phones", app.env.require("ui/responsive").isMobile() == spec[1])
	check(name .. "the launcher never covers an open phone window", not spec[1] or not app.app.launcher.Visible)
	local sent = {}
	session.send = function(text) sent[#sent + 1] = text; return true end

	session.emit("user", { text = "First request" })
	session.emit("error", { message = "Kilo Code: The provider closed the connection without replying. (599)" })
	h.settle(0.3)
	local resume = h.byName("ContinueTurn", root)
	check(name .. "a failure offers Continue", resume ~= nil)
	check(name .. "a failure can lead to another model", h.byName("RecoveryModel", root) ~= nil and h.byName("RecoveryHelp", root) ~= nil)
	local notice = resume.Parent.Parent
	local text = ""
	for _, node in ipairs(notice:GetDescendants()) do if node:IsA("TextLabel") then text = text .. node.Text .. "\n" end end
	check(name .. "the reason is shown without internal codes or a repeated invite",
		text:find("closed the connection without replying", 1, true) and not text:find("599", 1, true) and not text:find("discord", 1, true))
	check(name .. "the target is large enough to tap", resume.AbsoluteSize.Y >= app.env.require("ui/responsive").minTarget())

	composer.field.set("An unfinished draft")
	h.click(resume)
	check(name .. "Continue sends once and keeps the draft", #sent == 1 and sent[1] == "Continue" and composer.field.get() == "An unfinished draft")

	session.emit("error", { message = "Kilo Code: rate limited (429)" })
	h.settle(0.3)
	check(name .. "only the newest failure keeps its actions", count(h, "ContinueTurn", root) == 1)
	session.emit("user", { text = "Second request" })
	h.settle(0.3)
	check(name .. "the next message retires the actions", count(h, "ContinueTurn", root) == 0)
	session.emit("abort", {})
	h.settle(0.3)
	check(name .. "a stopped reply can continue without failure actions", count(h, "ContinueTurn", root) == 1 and count(h, "RecoveryModel", root) == 0)
	app.app.chatPanel.view.refresh()
	h.settle(0.5)
	check(name .. "redrawing the conversation keeps one set of actions", count(h, "ContinueTurn", root) == 1)
	check(name .. "the window opens clear of the platform's top buttons", root.AbsolutePosition.Y >= 48
		or root.AbsolutePosition.X >= app.env.require("ui/responsive").TOPBAR_BUTTONS - 16)
	check(name .. "no asynchronous or property errors", #h.errors() == 0 and #h.instanceState.typeErrors == 0)
	app.unload()
end
print(string.format("failure recovery: %d passed, 0 failed", passed))
