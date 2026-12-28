-- Menus, result lists, the window header and the conversation list, by hand and by key.
-- Run: luajit test/interface_navigation.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local envMock = require("env")
local authenticate = require("password_fixture")
local suite = F.suite("Interface navigation")
local check, case = suite.check, suite.case

local function menu(f, props)
	local anchor = f.env.require("ui/primitives").button(f.host, { name = "Anchor", text = "Open" })
	f.h.settle(0.1)
	props.target = anchor.instance
	local handle = f.env.require("ui/overlay").menu(props)
	f.h.settle(0.3)
	return handle
end

case("arrow keys walk a menu, skip what is disabled and wrap", function()
	local f = F.ui(900, 650); local chosen
	local handle = menu(f, { options = {
		{ label = "First", value = "first" }, { divider = true },
		{ label = "Unavailable", value = "off", disabled = true },
		{ label = "Second", value = "second" }, { label = "Third", value = "third" },
	}, onSelect = function(value) chosen = value end })
	f.h.press("Return")
	check("Enter before a choice does nothing", not handle.closed and chosen == nil)
	f.h.press("Down"); f.h.press("Down")
	f.h.press("Down"); f.h.press("Down"); f.h.press("Down")
	f.h.press("Return")
	check("selection wraps past the disabled option", handle.closed and chosen == "second")
	f.h.press("Down"); f.h.press("Return")
	check("a closed menu no longer listens", chosen == "second")
	f.healthy(); f.close()
end)

case("a disabled option cannot be clicked", function()
	local f = F.ui(900, 650); local chosen
	local handle = menu(f, { options = { { label = "Unavailable", value = "off", disabled = true }, { label = "Other", value = "other" } },
		onSelect = function(value) chosen = value end })
	f.h.click(assert(f.h.byName("Option_off")))
	check("the menu stays open", not handle.closed and chosen == nil)
	handle.close(); f.healthy(); f.close()
end)

case("the first arrow press starts from the current choice", function()
	local f = F.ui(900, 650); local chosen
	menu(f, { options = { { label = "One", value = 1 }, { label = "Two", value = 2, selected = true }, { label = "Three", value = 3 } },
		onSelect = function(value) chosen = value end })
	f.h.press("Down"); f.h.press("Return")
	check("the option after the current one is chosen", chosen == 3)
	f.healthy(); f.close()
end)

case("Enter takes the best match while searching", function()
	local f = F.ui(900, 650); local chosen
	menu(f, { searchable = true, options = { { label = "Apple", value = "apple" }, { label = "Banana", value = "banana" } },
		onSelect = function(value) chosen = value end })
	f.h.byName("MenuSearch"):FindFirstChildOfClass("TextBox").Text = "ban"
	f.h.settle(0.1); f.h.press("Return")
	check("the only match is chosen", chosen == "banana")
	f.healthy(); f.close()
end)

case("one icon gives every label the same edge", function()
	local f = F.ui(900, 650)
	local handle = menu(f, { options = { { label = "Plain", value = "plain" }, { label = "Pinned", value = "pinned", icon = "pin" } } })
	local function edge(name, text)
		for _, node in ipairs(f.h.byName(name):GetDescendants()) do
			if node:IsA("TextLabel") and node.Text == text then return node.AbsolutePosition.X end
		end
	end
	check("labels align", edge("Option_plain", "Plain") ~= nil and edge("Option_plain", "Plain") == edge("Option_pinned", "Pinned"))
	handle.close(); f.healthy(); f.close()
end)

case("a prompt selects the value it opens with", function()
	local f = F.ui(900, 650)
	f.env.require("ui/overlay").prompt({ title = "Rename", value = "Old name", onConfirm = function() end })
	f.h.settle(0.5)
	local box = f.env.uis:GetFocusedTextBox()
	check("typing replaces the old value", box ~= nil and box.Text == "Old name" and box.SelectionStart == 1
		and box.CursorPosition == #box.Text + 1)
	f.healthy(); f.close()
end)

case("the conversation browser opens a result from the keyboard", function()
	local f = F.ui(900, 750); local sessions = f.env.require("agent/session")
	local first = assert(sessions.newThread({ id = "keys-first" })); first.rename("Alpha task"); first.setPinned(true)
	local second = assert(sessions.newThread({ id = "keys-second" })); second.rename("Beta task")
	local opened
	local modal = assert(f.env.require("ui/conversation_browser").open({ openSession = function(id) opened = id end }))
	f.h.settle(0.4)
	local box = f.h.byName("ConversationSearch", modal.content):FindFirstChildOfClass("TextBox")
	box:CaptureFocus(); f.h.press("Down"); box:ReleaseFocus(true); f.h.settle(0.4)
	check("the second conversation opens", modal.closed and opened == second.id)
	f.healthy(); f.close()
end)

case("a conversation menu offers Mark read only when something waits", function()
	local f = F.ui(900, 750); local session = assert(f.env.require("agent/session").newThread({ id = "waiting" }))
	local anchor = f.env.require("ui/primitives").button(f.host, { text = "More" }); f.h.settle(0.1)
	local conversations = f.env.require("ui/conversations")
	local handle = conversations.menu({}, session, anchor.instance); f.h.settle(0.2)
	check("nothing waits", f.h.byName("Option_read") == nil and f.h.byName("Option_delete") ~= nil)
	handle.close(); f.h.settle(0.4)
	session.metadata.unread = 3
	handle = conversations.menu({}, session, anchor.instance); f.h.settle(0.2)
	f.h.click(assert(f.h.byName("Option_read"))); f.h.settle(0.2)
	check("reading clears the count", session.metadata.unread == 0)
	check("waiting text is short", f.env.require("runtime/conversation_metadata").waiting({ unread = 2, failures = 1 }) == "2 new / 1 failed")
	f.healthy(); f.close()
end)

case("effort names never call the provider default off", function()
	local f = F.new(); local traits = f.env.require("provider/traits")
	check("long and short names", traits.effortLabel("off") == "Provider default" and traits.effortLabel("off", true) == "Default"
		and traits.effortLabel("xhigh") == "Very high" and traits.effortLabel("low") == "Low")
	f.close()
end)

local function boot(width, height)
	local h = envMock.new(); h.setViewport(width, height)
	local app = assert(h.boot("dist/uai.lua"))
	if app.config.vaultStatus and app.config.vaultStatus().required then authenticate(h, app) end
	h.settle(1)
	return h, app
end

case("two quick clicks on the header maximise and restore the window", function()
	local h, app = boot(1280, 720); local window = app.app.window
	check("the default window leaves room to read", window.root.Size.X.Offset >= 700)
	local function click(x, kind)
		h.drag(window.header, x, 90, x, 90, kind)
	end
	-- drag() settles most of a second, so slow clicks are the default here.
	click(700); click(700)
	check("slow clicks do nothing", not window.maximised)
	local point = h.dt.Vector3.new(700, 90, 0)
	local function quick()
		for _ = 1, 2 do
			local input = { UserInputType = h.sandbox.Enum.UserInputType.MouseButton1, Position = point,
				UserInputState = h.sandbox.Enum.UserInputState.Begin, KeyCode = h.sandbox.Enum.KeyCode.Unknown,
				Changed = require("instance").newSignal("Changed") }
			window.header.InputBegan:Fire(input)
			input.UserInputState = h.sandbox.Enum.UserInputState.End
			input.Changed:Fire()
		end
		h.settle(0.6)
	end
	quick(); check("a double click maximises", window.maximised)
	quick(); check("and another restores", not window.maximised)
	check("no errors", #h.errors() == 0)
end)

suite.finish()
