-- Sort list, vector field and code editor.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h, UI, window, section, check, done = require("ui_library_support").new("editing")
local E, V, V2 = h.sandbox.Enum, h.dt.Vector3, h.dt.Vector2
local uis = h.services.UserInputService
local function refused(fn) return not pcall(fn) end
local function join(list) return table.concat(list, ",") end

-- SortList -------------------------------------------------------------------
local changed, commits = nil, 0
local list = section:SortList({ Id = "order", Text = "Order", Items = { "a", "b", { Id = "c", Text = "Third" }, "d" },
	Callback = function(order) changed = join(order) end, OnCommit = function() commits = commits + 1 end })
local function row(id) return h.byName("Item_" .. id, list.Frame) end
local function grab(id, steps, kind, target, state)
	local node, pitch = row(id), window.Target + 2
	local top = list._slot.AbsolutePosition.Y + node.Position.Y.Offset
	node.__props.AbsolutePosition = V2.new(0, top)
	local input = { UserInputType = kind or E.UserInputType.MouseButton1, UserInputState = E.UserInputState.Begin, Position = V.new(5, top + 4, 0) };
	(target or node).InputBegan:Fire(input)
	local goal = V.new(5, top + 4 + steps * pitch, 0)
	if kind then input.Position = goal; uis.InputChanged:Fire(input)
	else uis.InputChanged:Fire({ UserInputType = E.UserInputType.MouseMovement, Position = goal }) end
	local function drop() input.UserInputState = state or E.UserInputState.End; uis.InputEnded:Fire(input); node.__props.AbsolutePosition = nil end
	return drop
end
check("items start in their own order", join(list:Get()) == "a,b,c,d" and h.byName("Text", row("c")).Text == "Third")
local drop = grab("a", 2)
check("rows make room while one is held, without a change yet", h.byName("Order", row("b")).Text == "1" and changed == nil and join(list:Get()) == "a,b,c,d")
drop(); h.settle(0.3)
check("dropping commits the order once", join(list:Get()) == "b,c,a,d" and changed == "b,c,a,d" and commits == 1)
check("the row rests in its place", row("a").Position.Y.Offset == 2 * (window.Target + 2))
grab("d", -9)()
check("a drag past the end stops at the end", join(list:Get()) == "d,b,c,a")
grab("d", 2, nil, nil, E.UserInputState.Cancel)()
check("a cancelled drag puts the row back", join(list:Get()) == "d,b,c,a" and h.byName("Order", row("d")).Text == "1" and commits == 2)
drop = grab("d", 1); list:SetDisabled(true); drop()
check("disabling ends a drag", join(list:Get()) == "d,b,c,a" and window._gesture == nil)
list:SetDisabled(false)
grab("d", 1, E.UserInputType.Touch)()
check("a swipe over a row leaves it alone", join(list:Get()) == "d,b,c,a")
local page = window:GetActiveTab().Frame
drop = grab("d", 1, E.UserInputType.Touch, h.byName("Grip", row("d")))
check("the grip holds the page still on touch", page.ScrollingEnabled == false)
drop()
check("and moves the row", join(list:Get()) == "b,d,c,a" and page.ScrollingEnabled == true)
row("a").InputBegan:Fire({ KeyCode = E.KeyCode.Left, UserInputType = E.UserInputType.Keyboard })
row("b").InputBegan:Fire({ KeyCode = E.KeyCode.End, UserInputType = E.UserInputType.Keyboard })
check("arrow keys move the focused row", join(list:Get()) == "d,a,c,b")
list:Move("c", 1)
check("scripts can move one row or name only the first few", join(list:Get()) == "c,d,a,b" and join(list:Set({ "b" }):Get()) == "b,a,c,d")
check("unknown, repeated and misplaced rows are refused", refused(function() list:Set({ "x" }) end) and refused(function() list:Set({ "a", "a" }) end)
	and refused(function() list:Move("a", 9) end) and refused(function() list:SetItems({ "a", "a" }) end) and join(list:Get()) == "b,a,c,d")
local saved = window:ExportConfig()
list:SetItems({ "a", "b", "e" })
check("new items join at the end and old ones leave", join(list:Get()) == "b,a,e" and row("c") == nil)
list:Set({ "e" })
check("a saved order still applies after the items changed", window:ImportConfig(saved) == true and join(list:Get()) == "b,a,e")
list:SetItems({})
check("an empty list says so", h.byName("EmptyList", list.Frame).Visible)

-- VectorInput ----------------------------------------------------------------
local vector, done3, submitted = nil, 0, 0
local offset = section:VectorInput({ Id = "offset", Text = "Offset", Default = V.new(1.23456, 2, 3), Min = -10, Max = 10,
	Callback = function(value) vector = value end, OnCommit = function() done3 = done3 + 1 end, OnSubmit = function() submitted = submitted + 1 end })
local function axis(name) return h.byName("Axis" .. name, offset.Frame) end
local function enter(name, text, pressed) axis(name).Focused:Fire(); axis(name).Text = text; axis(name).FocusLost:Fire(pressed == true) end
check("each axis shows its number", axis("X").Text == "1.235" and axis("Z").Text == "3")
enter("X", "1.235")
check("looking at a long number does not round it", offset:Get().X == 1.23456 and done3 == 0)
enter("Y", "5", true)
check("one axis changes alone", offset:Get() == V.new(1.23456, 5, 3) and vector.Y == 5 and done3 == 1 and submitted == 1)
enter("Z", "4, -5; 99")
check("a pasted triple fills every axis within the limits", offset:Get() == V.new(4, -5, 10) and axis("X").Text == "4")
enter("X", "abc"); enter("X", "1 2"); enter("X", "nan")
check("text that is not a number returns to the last value", offset:Get() == V.new(4, -5, 10) and axis("X").Text == "4")
saved = window:ExportConfig(); offset:Reset()
check("profiles keep the vector", offset:Get().X == 1.23456 and window:ImportConfig(saved) and offset:Get() == V.new(4, -5, 10))
local flat = section:VectorInput({ Text = "Flat", Default = V2.new(0.5, 0.52), Step = 0.25 })
check("a Vector2 has two axes and follows the step", flat:Get() == V2.new(0.5, 0.5) and h.byName("AxisZ", flat.Frame) == nil)
check("the wrong kind is refused", refused(function() flat:Set(V.new(1, 2, 3)) end) and refused(function() flat:Set({ 1 }) end) and refused(function() flat:Set({ 1, 0 / 0 }) end))

-- CodeInput ------------------------------------------------------------------
local source = 'local a = 0x1F -- note\nlocal s = "x < \\"y\\"" .. [[long\nstill]] .. 1.5e3\n--[==[ open\nlocal hidden\n]==] return a'
local committed
local code = section:CodeInput({ Id = "code", Text = "Code", Default = source, Lines = 6, Callback = function(value) committed = value end })
local field = code._inputs[1]
local function line(index) return h.byName("Line_" .. index, code.Frame) end
local function strip(text) return (text:gsub("<[^>]+>", ""):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&")) end
local function colored(index, text, name)
	local value = window.Theme[name]
	return line(index).Text:find(string.format('<font color="#%02x%02x%02x">%s</font>', math.floor(value.R * 255 + .5), math.floor(value.G * 255 + .5), math.floor(value.B * 255 + .5), text), 1, true) ~= nil
end
local shown = {}
for index = 1, code:GetLineCount() do shown[index] = strip(line(index).Text) end
check("coloring keeps every character", table.concat(shown, "\n") == source)
check("keywords, numbers and comments are told apart", colored(1, "local", "Accent") and colored(1, "0x1F", "Warning") and colored(1, "-- note", "Muted") and colored(3, "1.5e3", "Warning"))
check("long strings and comments carry over lines", colored(2, "[[long", "Success") and colored(3, "still]]", "Success") and colored(5, "local hidden", "Muted") and colored(6, "return", "Accent"))
window:SetTheme("Light")
check("colors follow the theme", colored(1, "local", "Accent")); window:SetTheme("Dark")
check("a resting field hides the text under its colors", field.TextTransparency == 1)
field.Focused:Fire()
check("the caret's own text returns while editing", field.TextTransparency == 0)
field.Text = "local x = = 1\nprint(x)"
check("typing recolors without committing", code:GetLineCount() == 2 and code:Get() == source and not line(3).Visible)
field.FocusLost:Fire(false)
check("a syntax error is shown with its line and does not block the value", committed == field.Text and code:GetMarkedLine() == 1
	and code:GetError():find("^Line 1: ") and h.byName("Number_1", code.Frame).TextColor3 == window.Theme.Danger)
field.Text = "local x = 1\nprint(x)"
check("editing clears the mark", code:GetMarkedLine() == nil and code:GetError() == nil)
field.FocusLost:Fire(false)
check("valid code has no mark", code:GetMarkedLine() == nil and h.byName("Validation", code.Frame).Visible == false)
code:MarkLine(2, "x is nil")
check("scripts can mark a line", code:GetError() == "Line 2: x is nil" and select(2, code:GetMarkedLine()) == "Line 2: x is nil")
code:MarkLine(nil)
check("and clear it", code:GetError() == nil)
local long = {}
for index = 1, 900 do long[index] = "local value" .. index .. " = " .. index end
code:Set(table.concat(long, "\r\n"))
local labels = 0
for _, node in ipairs(code.Frame:GetDescendants()) do if node.Name:find("^Line_") then labels = labels + 1 end end
check("a long script draws only the lines in view", code:GetLineCount() == 900 and not code:Get():find("\r") and labels <= 12)
code:GoToLine(500)
local seen
for _, node in ipairs(code.Frame:GetDescendants()) do if node.Name:find("^Number_") and node.Visible and node.Text == "500" then seen = true end end
check("going to a line brings it into view", seen)
field.Focused:Fire(); field.CursorPosition = #field.Text + 1
local viewport = h.byName("CodeViewport", code.Frame)
check("the view follows the caret", viewport.CanvasPosition.Y > 880 * 14)
field.FocusLost:Fire(false)
code:SetDisabled(true)
check("disabled code is plain and quiet", line(1).RichText == false and line(1).TextColor3 == window.Theme.Disabled)
code:SetDisabled(false)
local plain = section:CodeInput({ Text = "Plain", Language = "Text", Default = "not = lua <b>", Validate = function(value) return #value < 20, "Too long" end })
check("plain text is neither colored nor checked", h.byName("Line_1", plain.Frame).Text == "not = lua <b>" and plain:GetError() == nil)
plain._inputs[1].Text = ("x"):rep(40); plain._inputs[1].FocusLost:Fire(false)
check("validation still blocks a value", plain:Get() == "not = lua <b>" and plain:GetError() == "Too long")
check("bad options are refused", refused(function() section:CodeInput({ Language = "C" }) end) and refused(function() code:Set(5) end))
done()
