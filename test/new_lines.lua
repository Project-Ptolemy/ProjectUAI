-- New lines in every text box, on phones whose Return key only closes the keyboard
-- and with a physical keyboard.
-- Run: luajit test/new_lines.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("New lines")
local check, case = suite.check, suite.case

local function boot(touch, width, height)
	local f = F.ui(width, height)
	local uis = f.h.services.UserInputService
	uis.TouchEnabled, uis.MouseEnabled, uis.KeyboardEnabled = touch, not touch, not touch
	f.env.require("ui/responsive").init(f.env.root)
	f.P = f.env.require("ui/primitives")
	return f
end
local function provider(f)
	local providers = f.env.require("provider/registry")
	local entry = providers.blank("custom")
	entry.id, entry.label, entry.model = "lines-fixture", "Lines fixture", "fixture-model"
	entry.baseUrl, entry.apiKey = "https://lines.fixture/v1", "fixture-key"
	assert(providers.save(entry, { force = true }))
end
local function composer(f)
	provider(f)
	local sent = {}
	local view = f.env.require("ui/chat/composer").new(f.host, { onSend = function(text) sent[#sent + 1] = text; return true end })
	f.h.settle(0.2)
	return view, sent
end
-- What a phone does: the keyboard goes away and the text stays as it was.
local function phoneReturn(f, box, reported)
	if reported then box.ReturnPressedFromOnScreenKeyboard:Fire() end
	box:ReleaseFocus(not reported)
	f.h.settle(0.3)
end

for _, reported in ipairs({ false, true }) do
	case("Return on a phone adds a line where the caret was" .. (reported and ", when only the key press is reported" or ""), function()
		local f = boot(true, 390, 844)
		local field = f.P.field(f.host, { multiline = true, text = "one two" })
		local box = field.instance
		field.focus(); box.CursorPosition = 4
		phoneReturn(f, box, reported)
		check("the line is added at the caret", box.Text == "one\n two")
		check("typing goes on after it", box:IsFocused() and box.CursorPosition == 5)
		phoneReturn(f, box, reported); f.h.settle(0.4)
		check("a second Return adds another", box.Text == "one\n\n two" and box:IsFocused())
		f.healthy(); f.close()
	end)
end

case("leaving a field without Return changes nothing", function()
	local f = boot(true, 390, 844)
	local field = f.P.field(f.host, { multiline = true, text = "keep" })
	field.focus(); field.instance:ReleaseFocus(false); f.h.settle(0.4)
	check("the text is kept and the keyboard stays closed", field.get() == "keep" and not field.instance:IsFocused())
	field.setReadOnly(true); field.focus(); field.instance:ReleaseFocus(true); f.h.settle(0.4)
	check("a read-only field never changes", field.get() == "keep" and field.newline() == false and not field.lineButton.instance.Visible)
	f.healthy(); f.close()
end)

case("a host that drops focus again cannot start a loop", function()
	local f = boot(true, 390, 844)
	local field = f.P.field(f.host, { multiline = true, text = "a" })
	local box, taken = field.instance, 0
	local capture = box.CaptureFocus
	box.CaptureFocus = function() taken = taken + 1; capture(); box:ReleaseFocus(true) end
	capture(); box:ReleaseFocus(true); f.h.settle(2)
	check("one line and one attempt", box.Text == "a\n" and taken == 1)
	f.healthy(); f.close()
end)

case("another field chosen after Return keeps the focus", function()
	local f = boot(true, 390, 844)
	local first, second = f.P.field(f.host, { multiline = true, text = "a" }), f.P.field(f.host, { text = "b" })
	first.focus(); first.instance:ReleaseFocus(true); second.focus(); f.h.settle(0.4)
	check("focus stays where the person went", second.instance:IsFocused() and first.get() == "a\n")
	f.healthy(); f.close()
end)

case("touch fields have a button, and code keeps its indentation", function()
	local f = boot(true, 390, 844)
	local field = f.P.field(f.host, { multiline = true, role = "mono", syntax = false, text = "if ready then\n\tgo()" })
	field.focus(); field.instance:ReleaseFocus(false)
	f.h.click(field.lineButton.instance)
	check("the new line starts below the code above", field.get() == "if ready then\n\tgo()\n\t" and field.instance:IsFocused())
	field.instance.CursorPosition, field.instance.SelectionStart = 14, 3
	field.newline()
	check("a selection is replaced", field.get() == "if\n\n\tgo()\n\t")
	check("one line needs no button", f.P.field(f.host, {}).lineButton == nil)
	f.healthy(); f.close()
	local desktop = boot(false, 900, 650)
	check("a keyboard needs no button either", desktop.P.field(desktop.host, { multiline = true }).lineButton == nil)
	desktop.healthy(); desktop.close()
end)

case("a phone keyboard that hides the caret still gets its line at the caret", function()
	local f = boot(true, 390, 844)
	local field = f.P.field(f.host, { multiline = true, text = "path end" })
	local box = field.instance
	field.focus(); box.CursorPosition = 5; f.h.settle(0.2)
	-- The text arrives without any caret report.
	box.Text = "path to end"
	phoneReturn(f, box)
	check("the caret is worked out from what was typed", box.Text == "path to\n end")
	f.healthy(); f.close()
end)

case("the phone message box grows with its lines and never sends on Return", function()
	local f = boot(true, 390, 844)
	local view, sent = composer(f)
	local box, resting = view.field.instance, view.shell.Size.Y.Offset
	check("the button is in view", f.h.byName("NewLine", view.shell).Visible)
	view.field.focus(); box.Text = "First"; box.CursorPosition = 6
	check("one line keeps the resting size", view.shell.Size.Y.Offset == resting)
	phoneReturn(f, box)
	check("Return adds a line and sends nothing", box.Text == "First\n" and #sent == 0)
	local two = view.shell.Size.Y.Offset
	check("two lines are both in view", two > resting and view.field.shell.Size.Y.Offset >= f.env.require("ui/theme").text.body.height * 2)
	box:ReleaseFocus(false); f.h.click(f.h.byName("NewLine", view.shell))
	check("the button adds one and returns to typing", box.Text == "First\n\n" and box:IsFocused() and view.shell.Size.Y.Offset > two)
	box.Text = string.rep("line\n", 60)
	check("a long message stops growing", view.field.shell.Size.Y.Offset <= 844 * 0.25)
	box.Text = "First\nSecond"
	f.h.click(f.h.byName("Send", view.shell))
	check("Send delivers the lines and the box rests again", sent[1] == "First\nSecond" and view.shell.Size.Y.Offset == resting)
	f.healthy(); f.close()
end)

case("with a keyboard Enter sends and Shift+Enter starts a line", function()
	local f = boot(false, 1100, 800)
	local view, sent = composer(f)
	view.field.focus(); view.field.instance.Text = "one two"; view.field.instance.CursorPosition = 4
	f.h.hold("LeftShift"); view.field.instance:ReleaseFocus(true); f.h.hold("LeftShift", false); f.h.settle(0.2)
	check("Shift+Enter keeps the message", #sent == 0 and view.field.get() == "one\n two")
	check("the caret is after the line", not view.expanded and view.field.instance.MultiLine
		and view.field.instance:IsFocused() and view.field.instance.CursorPosition == 5)
	f.h.press("Return"); check("Enter alone does not send from it", #sent == 0)
	f.h.hold("LeftControl")
	-- Some hosts type a line for this key press too.
	f.h.services.UserInputService.InputBegan:Fire({ KeyCode = f.h.sandbox.Enum.KeyCode.Return, UserInputType = f.h.sandbox.Enum.UserInputType.Keyboard })
	view.field.instance.Text = "one\n\n two"
	f.h.settle(0.2); f.h.hold("LeftControl", false)
	check("Ctrl+Enter sends exactly what was written", #sent == 1 and sent[1] == "one\n two")
	check("the box returns to one line", not view.field.instance.MultiLine and view.field.get() == "")
	view.field.focus(); view.field.instance.Text = "plain"
	f.h.hold("LeftControl"); f.h.press("Return"); f.h.hold("LeftControl", false)
	check("one line leaves Ctrl+Enter to Enter", #sent == 1)
	view.field.instance:ReleaseFocus(true); f.h.settle(0.2)
	check("Enter still sends one line", #sent == 2 and sent[2] == "plain")
	view.field.instance.Text = "button"; f.h.click(f.h.byName("NewLine", view.shell))
	check("the button works with a mouse too", view.field.get() == "button\n" and view.field.instance.MultiLine)
	f.healthy(); f.close()
end)

-- Scenarios of the box growing from its one-line state.
local function shiftEnter(f, view)
	f.h.hold("LeftShift"); view.field.instance:ReleaseFocus(true); f.h.hold("LeftShift", false); f.h.settle(0.1)
end
-- Measured lines are rounded up to a pixel together, not one by one.
local function near(a, b) return math.abs(a - b) <= 2 end
local function top(field)
	return field.instance:FindFirstChildOfClass("UIPadding").PaddingTop.Offset
end
for _, size in ipairs({ { 1100, 1000 }, { 1100, 800 }, { 900, 620 }, { 700, 420 }, { 500, 330 } }) do
	case("the box grows one line at a time at " .. size[1] .. "x" .. size[2], function()
		local f = boot(false, size[1], size[2])
		local view = composer(f)
		local line = f.P.measureText("A", { role = "body" }).Y
		local exact = f.P.measureText("A" .. string.rep("\nA", 9), { role = "body" }).Y / 10
		local resting = view.field.shell.Size.Y.Offset
		view.field.focus(); view.field.instance.Text = "W"; view.field.instance.CursorPosition = 2
		f.h.settle(0.1)
		check("one line rests", view.field.shell.Size.Y.Offset == resting and not view.field.instance.MultiLine)
		shiftEnter(f, view)
		check("the first new line adds one line", near(view.field.shell.Size.Y.Offset, resting + line))
		check("the first line keeps its place", top(view.field) == math.floor((resting - line) / 2))
		local before, capped, whole, shown = resting + line, nil, true, 2
		for _ = 1, 30 do
			view.field.instance.Text = view.field.get() .. "W\n"
			local height = view.field.shell.Size.Y.Offset
			whole = whole and (height == before or near(height, before + line))
			if height == before then capped = true else shown = shown + 1; check("growth never resumes past the limit", not capped) end
			before = height
		end
		check("only whole lines are ever in view", whole and capped and near((before - top(view.field) * 2 + 1) % exact, 1))
		check("a tall window shows many lines", size[2] < 1000 or shown >= 10)
		check("the message box stays inside its page", view.shell.Size.Y.Offset <= f.host.AbsoluteSize.Y)
		f.healthy(); f.close()
	end)
end

case("lines come and go without losing the text or the caret", function()
	local f = boot(false, 1100, 800)
	local view, sent = composer(f)
	local line, resting = f.P.measureText("A", { role = "body" }).Y, view.shell.Size.Y.Offset
	view.field.focus(); shiftEnter(f, view)
	check("an empty message can start with a line", view.field.get() == "\n" and near(view.shell.Size.Y.Offset, resting + line))
	view.field.instance.Text = "ab"; view.field.instance.CursorPosition = 2; f.h.settle(0.1)
	check("one line left goes back to Enter to send", not view.field.instance.MultiLine and view.shell.Size.Y.Offset == resting)
	check("typing goes on at the same place", view.field.instance:IsFocused() and view.field.instance.CursorPosition == 2)
	view.field.instance.Text = "a\nb\nc"; f.h.settle(0.1)
	check("pasted lines open the box", view.field.instance.MultiLine and view.field.instance:IsFocused()
		and near(view.shell.Size.Y.Offset, resting + line * 2))
	view.setExpanded(true)
	local expanded = view.shell.Size.Y.Offset
	check("Expand input gives more room", expanded > resting + line * 2)
	view.field.instance.Text = string.rep("x\n", 9)
	check("an expanded box grows as well", view.shell.Size.Y.Offset > expanded)
	view.field.instance.Text = "a\nb"; view.setExpanded(false)
	check("Compact input fits the lines", near(view.shell.Size.Y.Offset, resting + line))
	view.field.instance.Text = "one"; view.field.instance.CursorPosition = 4; f.h.settle(0.1); shiftEnter(f, view)
	view.field.instance.CursorPosition, view.field.instance.SelectionStart = 1, 4
	view.addLine()
	check("a selection is replaced", view.field.get() == "\n\n")
	local sessions = f.env.require("agent/session")
	local first = sessions.current()
	view.field.instance.Text = "kept\ndraft"
	view.attach(sessions.newThread())
	check("another chat starts on one line", view.field.get() == "" and not view.field.instance.MultiLine and view.shell.Size.Y.Offset == resting)
	view.attach(first)
	check("the draft returns with its lines", view.field.get() == "kept\ndraft" and view.field.instance.MultiLine and near(view.shell.Size.Y.Offset, resting + line))
	check("nothing was sent on the way", #sent == 0)
	f.healthy(); f.close()
end)

case("Quick chat takes lines on every device", function()
	for _, touch in ipairs({ true, false }) do
		local f = boot(touch, touch and 390 or 1100, 800); provider(f)
		local quick, sent = f.env.require("ui/quickchat"), nil
		f.env.require("agent/session").current().send = function(text) sent = text; return true end
		quick.mount(f.env.root); quick.show(); f.h.settle(0.4)
		local height = quick.field.shell.Size.Y.Offset
		quick.field.instance.Text = "one"
		if touch then quick.field.focus(); phoneReturn(f, quick.field.instance)
		else f.h.hold("LeftShift"); quick.field.focus(); quick.field.instance:ReleaseFocus(true); f.h.hold("LeftShift", false); f.h.settle(0.2) end
		check("a line is added and nothing is sent", quick.field.get() == "one\n" and sent == nil and quick.visible)
		check("the field shows both lines", quick.field.shell.Size.Y.Offset > height and quick.field.instance:IsFocused())
		f.h.click(f.h.byName("NewLine", quick.card))
		quick.field.instance.Text = quick.field.get() .. "two"
		f.h.click(f.h.byName("SendQuickChat", quick.card))
		check("Send delivers the lines", sent == "one\n\ntwo" and not quick.visible)
		quick.show(); f.h.settle(0.3)
		check("the next message starts on one line", quick.field.shell.Size.Y.Offset == height and quick.field.instance.MultiLine == touch)
		f.healthy(); f.close()
	end
end)

case("the code editor takes lines on a phone", function()
	local f = boot(true, 390, 844)
	local store = f.env.require("runtime/code_store")
	local doc = assert(store.create("Lines.lua", "do\n\tprint(1)\nend", { select = true }))
	local editor = f.env.require("ui/code/editor").new(f.host)
	f.h.settle(0.2)
	editor.box:CaptureFocus(); editor.box.CursorPosition = 13
	phoneReturn(f, editor.box)
	check("the script gains an indented line", store.resolve(doc.id).source == "do\n\tprint(1)\n\t\nend" and editor.box.CursorPosition == 15)
	editor.newline()
	check("the toolbar action does the same", store.resolve(doc.id).source == "do\n\tprint(1)\n\t\n\t\nend")
	editor.destroy(); f.healthy(); f.close()
end)

suite.finish()
