-- Message actions, suggested replies, the / list and interrupted window motion.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h = require("env").new()
h.setViewport(1280, 720)
local passed = 0
local function check(label, value)
	assert(value, label)
	passed = passed + 1
end
local app = assert(h.boot(arg[1] or "dist/uai.lua"))
app.config.set("ui.tutorial.seen", true, { quiet = true })
require("password_fixture")(h, app)
h.settle(1)
app.app.show("chat")
h.settle(0.5)

local session, root = app.sessions.current(), app.app.window.root
check("the sidebar keeps one list of conversations", h.byName("RecentList", root) == nil)
local function turn(ask, reply)
	session.ctx.pushUser(ask); session.emit("user", { text = ask })
	session.ctx.pushAssistant({ text = reply }); session.emit("assistant:text", { text = reply })
end
turn("First question", "First answer")
turn("Second question", "Which style do you prefer?\n1. Use tweens\n2. Use springs")
session.emit("turn:end", {})
h.settle(1)

-- Suggested replies --------------------------------------------------------
local offered = {}
for _, node in ipairs(root:GetDescendants()) do if node.Name == "SuggestedReply" then offered[#offered + 1] = node end end
check("a choice in the reply is offered as buttons", #offered == 2)
local parse = app.env.require("runtime/reply_options").parse
check("a plain numbered list is not a choice", #parse("Steps taken:\n1. Added a part\n2. Saved the script") == 0)
check("an offer can be accepted", #parse("Done. Want me to add sounds?") == 1)

-- Branch, then retry and edit ----------------------------------------------
local first
for _, event in ipairs(session.log) do if event.kind == "user" then first = event; break end end
app.env.require("provider/registry").admissionProblem = function() return nil end
local copy = assert(app.sessions.branch(session, nil))
check("a branch carries the history", #copy.ctx.messages == #session.ctx.messages and copy.id ~= session.id)

local sent = {}
session.send = function(text)
	sent[#sent + 1] = text
	session.ctx.pushUser(text); session.emit("user", { text = text })
	return true
end
local ok, why = session.resend(nil, "Second question, changed")
check("an edited prompt is sent: " .. tostring(why), ok and sent[1] == "Second question, changed")
check("only the replaced turn leaves the context", #session.ctx.messages == 3)
ok, why = session.resend(first.transcriptId)
check("an earlier prompt keeps its text: " .. tostring(why), ok and sent[2] == "First question")
check("everything after it is gone", #session.ctx.messages == 1 and #session.log == 1)
check("the branch is untouched", #copy.ctx.messages == 4)
session.busy = true
check("a running turn cannot be rewritten", session.resend(nil) == false)
session.busy = false

-- Commands -----------------------------------------------------------------
local composer = app.app.chatPanel.composer
h.settle(0.5)
composer.field.set("/ren")
composer.suggest.update("/ren")
check("a command is suggested", composer.suggest.isOpen() and h.byName("ComposerSuggestions", root) ~= nil)
composer.field.set("/"); composer.suggest.update("/"); h.settle(0.5)
local list = h.byName("SuggestionList", root)
local names = 0
for _, child in ipairs(list:GetChildren()) do if child.Name == "Suggestion" then names = names + 1 end end
check("every command is in the list", names >= 13)
check("the list is shorter than its rows", names * list:FindFirstChild("Suggestion").Size.Y.Offset > list.AbsoluteSize.Y)
composer.focus()
local input = app.env.uis
local focusedBox = input.GetFocusedTextBox
input.GetFocusedTextBox = function() return composer.field.instance end
for _ = 1, names - 1 do input.InputBegan:Fire({ KeyCode = h.sandbox.Enum.KeyCode.Down }, true) end
check("the arrow keys scroll to the last command", list.CanvasPosition.Y > 0)
input.InputBegan:Fire({ KeyCode = h.sandbox.Enum.KeyCode.Down }, true)
check("wrapping returns to the first command", list.CanvasPosition.Y == 0)
input.GetFocusedTextBox = focusedBox
for _, name in ipairs({ "Crate", "Crate", "Crate", "Ящик" }) do local part = h.sandbox.Instance.new("Part"); part.Name = name; part.Parent = h.sandbox.workspace end
composer.field.set("@cra"); composer.suggest.update("@cra")
local crates = 0
for _, row in ipairs(h.byName("SuggestionList", root):GetChildren()) do if row.Name == "Suggestion" then crates = crates + 1 end end
check("objects with one name share a row", crates == 1)
composer.field.set("@ящ"); composer.suggest.update("@ящ")
check("a name in another alphabet is suggested", composer.suggest.isOpen())
composer.suggest.update("plain text")
check("ordinary text closes the list", not composer.suggest.isOpen())

-- Motion -------------------------------------------------------------------
local window = app.app.window
local home, size = root.Position, root.Size
window.hide()
check("a hidden window reports so at once", not window.visible)
window.show()
h.settle(1)
check("reopening during the exit keeps the window", window.visible and root.Visible and root.Position == home and root.Size == size)
window.hide(); h.settle(1)
check("the window is gone after its exit", not root.Visible)
window.hide(); window.show(); window.setMaximised(true); window.hide(); window.show(); window.setMaximised(false)
h.settle(1)
check("interrupted moves end at the real geometry", root.Position == home and root.Size == size)
app.app.toggleSidebar(); app.app.toggleSidebar(); app.app.toggleSidebar()
h.settle(1)
check("a closed sidebar is hidden and back in place", not app.app.sideHolder.Visible and app.app.sideHolder.Position.X.Offset == 0)
check("the conversation takes its room", app.app.mainHolder.Position.X.Offset == app.app.pageEdge())
print("chat actions: " .. passed .. " checks passed")
