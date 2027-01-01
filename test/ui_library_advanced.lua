-- Dependencies, columns, tab groups, automatic saving, prompts and the finder.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h, UI, window, section, check, done = require("ui_library_support").new("advanced")
local E = h.sandbox.Enum
local uis = h.services.UserInputService
local function refused(fn) return not pcall(fn) end
local function press(key) uis.InputBegan:Fire({ KeyCode = key, UserInputType = E.UserInputType.Keyboard }, false); uis.InputEnded:Fire({ KeyCode = key, UserInputType = E.UserInputType.Keyboard }) end
local tab = window:GetActiveTab()

-- DependsOn -----------------------------------------------------------------
local on = section:Toggle({ Id = "on", Text = "On" })
local mode = section:Dropdown({ Id = "mode", Text = "Mode", Options = { "A", "B" }, Default = "A", DependsOn = "on" })
local note = section:Input({ Id = "note", Text = "Note", Required = true, DependsOn = { Id = "mode", Value = "B" } })
local many = section:Dropdown({ Id = "many", Text = "Many", Multi = true, Options = { "x", "y" } })
local both = section:Button({ Id = "both", Text = "Both", DependsOn = { "on", { Id = "many", Value = "y" } }, DependsMode = "Disable" })
check("unmet rules hide or disable at creation", not mode.Visible and not mode.Frame.Visible and not note.Visible and both.Visible and both.Disabled)
on:Set(true, true)
check("a silent change updates dependents", mode.Visible and mode.Frame.Visible and not note.Visible and both.Disabled)
mode:Set("B"); many:Set({ "x", "y" })
check("rules chain, and lists need every rule", note.Visible and not both.Disabled)
on:Set(false)
check("a control that does not apply cannot make another apply", not mode.Visible and not note.Visible and both.Disabled and mode:Get() == "B")
check("fields that do not apply never block a form or an export", window:CommitInputs() == true and pcall(window.ExportConfig, window))
check("naming such a field still checks it", window:CommitInputs({ Ids = { "note" } }) == false)
on:Set(true)
check("applicable required fields block the form again", window:CommitInputs() == false and refused(function() window:ExportConfig() end))
note:Set("filled")
mode:SetVisible(false); on:Set(false); on:Set(true)
check("the script's own visibility survives its rules", not mode.Visible and mode:SetVisible(true).Visible)
both:SetDisabled(true); on:Set(false); on:Set(true)
check("the script's own disabled state survives its rules", both.Disabled and not both:SetDisabled(false).Disabled)
local before = #section.Controls
check("rule mistakes are refused without leaving a row", refused(function() section:Toggle({ Text = "x", DependsOn = "missing" }) end)
	and refused(function() section:Toggle({ Text = "x", DependsOn = { Id = "on", Valeu = 1 } }) end)
	and refused(function() section:Toggle({ Text = "x", DependsOn = "on", DependsMode = "Fade" }) end) and #section.Controls == before)
local group = tab:Section({ Title = "Group", DependsOn = { Id = "mode", Not = "A" } })
local inside = group:Toggle({ Id = "inside", Text = "Inside" })
local locked = tab:Section({ Title = "Locked", DependsOn = { Id = "mode", Check = function(value) return value == "A" end }, DependsMode = "Disable" })
local lockedToggle = locked:Toggle({ Id = "locked", Text = "Locked" })
local outer = section:Toggle({ Id = "outer", Text = "Outer", DependsOn = "inside" })
inside:Set(true)
check("sections follow rules", group.Visible and outer.Visible and lockedToggle.Disabled)
mode:Set("A")
check("a hidden section stops its controls from applying", not group.Visible and not group.Frame.Visible and not outer.Visible and not lockedToggle.Disabled)
check("resetting values updates rules", window:ResetValues({ Ids = { "on" } }) == true and not mode.Visible)
on:Set(true); on:Destroy()
check("a removed source leaves its dependents alone", mode.Alive and mode.Visible)
section:Toggle({ Id = "on", Text = "On again" })
check("a source that returns is followed again", not mode.Visible)

-- Keybind that flips a toggle ------------------------------------------------
local flips = 0
local lamp = section:Toggle({ Id = "lamp", Text = "Lamp", Callback = function() flips = flips + 1 end })
section:Keybind({ Id = "lamp-key", Text = "Lamp key", Default = E.KeyCode.L, Toggles = "lamp" })
press(E.KeyCode.L)
check("a keybind flips its toggle and runs its callback", lamp:Get() and flips == 1)
lamp:SetDisabled(true); press(E.KeyCode.L)
check("a disabled toggle ignores its key", lamp:Get() and flips == 1)

-- View signals and tabs ------------------------------------------------------
local seen, tabs = {}, {}
local stop = window:OnVisibilityChanged(function(visible) seen[#seen + 1] = tostring(visible) end)
window:OnTabChanged(function(current) tabs[#tabs + 1] = current.Id end)
window:Minimize()
check("minimized is a state of its own", window:GetState() == "Minimized")
window:Hide(); window:Show(); stop(); window:Hide(); window:Show()
check("visibility is reported once per change", table.concat(seen, ",") == "false,true" and window:GetState() == "Open")
local a = window:Tab({ Id = "a", Title = "Alpha", Group = "Tools" })
local b = window:Tab({ Id = "b", Title = "Beta", Group = "Info" })
local c = window:Tab({ Id = "c", Title = "Gamma", Group = "Tools" })
check("tabs gather under their group", a._button.LayoutOrder < c._button.LayoutOrder and c._button.LayoutOrder < b._button.LayoutOrder
	and window._navGroups.Tools.Visible and window._navGroups.Tools.LayoutOrder < a._button.LayoutOrder)
b:SetVisible(false)
check("a group without tabs shows no heading", not window._navGroups.Info.Visible)
a:Select()
check("tab changes are reported", table.concat(tabs, ",") == "a")
c:SetBadge(12, "Warning")
check("a badge shows beside the name and clears", c._badge.Visible and c._badge.Text == "12" and not c:SetBadge(nil)._badge.Visible)
local single = UI:CreateWindow({ Id = "single" })
local only = single:Tab("Only")
only:SetVisible(false); only:SetVisible(true)
check("a lone tab that returns opens again", only.Frame.Visible and single:GetActiveTab() == only)

-- Columns --------------------------------------------------------------------
local page = UI:CreateWindow({ Id = "columns" })
page:Tab("Other")
local split = page:Tab("Split")
split:Select()
local left = split:Section({ Title = "Left", Column = "Left" })
local right = split:Section({ Title = "Right", Column = "Right" })
local full = split:Section({ Title = "Full" })
local leftField = left:Input({ Text = "Name" })
right:Toggle({ Text = "One" }); full:Toggle({ Text = "Two" })
h.settle(0.1)
check("columns share a row on a wide page", page:GetSize() == 780 and left.Frame.Parent.Name == "Left" and right.Frame.Parent.Name == "Right"
	and left.Frame.Parent.Parent == right.Frame.Parent.Parent and full.Frame.Parent == split.Frame)
check("controls measure their own column", leftField._slot.Size.X.Offset <= left:_Width() and left:_Width() * 2 < split:_PageWidth())
left:SetVisible(false); right:SetVisible(false)
check("an empty row takes no space", not split._rows[1].Frame.Visible)
left:SetVisible(true); right:SetVisible(true)
page:SetSize(400, 400)
check("a narrow page stacks columns in declared order", left.Frame.Parent == split.Frame and left.Frame.LayoutOrder < right.Frame.LayoutOrder
	and right.Frame.LayoutOrder < full.Frame.LayoutOrder and not split._rows[1].Frame.Visible)
page:ResetSize(); left:Destroy()
check("columns survive a removed neighbour", right.Frame.Parent.Name == "Right" and split._rows[1].Frame.Visible)

-- Dialogs --------------------------------------------------------------------
local answers = {}
local function ask(action)
	h.sandbox.task.spawn(function() answers[#answers + 1] = tostring(window:Ask({ Title = "Sure?" })) end)
	action(window._overlay); h.settle(0.1)
end
ask(function(panel) h.byName("DialogAction_2", panel.Root).Activated:Fire() end)
ask(function(panel) h.byName("DialogAction_1", panel.Root).Activated:Fire() end)
ask(function(panel) panel:Close() end)
check("Ask waits and returns the answer", table.concat(answers, ",") == "true,false,false")
local given, cancelled
local function prompt() return window:Prompt({ Title = "Limit", Numeric = true, Required = true, Min = 1, Max = 10, Default = 50,
	Callback = function(value) given = value end, OnCancel = function() cancelled = true end }) end
local panel = prompt()
h.byName("DialogAction_2", panel.Root).Activated:Fire()
check("an invalid answer stays open with its reason", not panel.Closed and h.byName("Validation", panel.Root).Text == "Enter a number from 1 to 10." and given == nil)
panel.Input.Text = "7"
check("typing clears the reason", not h.byName("Validation", panel.Root).Visible)
panel.Input.FocusLost:Fire(true); h.settle(0.1)
check("Enter submits a valid answer", panel.Closed and given == 7 and not cancelled)
prompt():Close()
check("closing a prompt cancels it", cancelled and given == 7)

-- Finder ---------------------------------------------------------------------
c:Section({ Title = "Movement" }):Slider({ Id = "speed", Text = "Walk speed", Description = "How fast you move" })
b:SetVisible(true); b:Section({ Title = "Notes" }):Label({ Text = "Speedy label" })
local finder = window:OpenFinder()
local field = h.byName("FinderInput", finder.Root)
field.Text = "speed"
check("the finder ranks names across tabs", h.byName("Result_1", finder.Root).ResultName.Text == "Speedy label"
	and h.byName("Result_2", finder.Root).ResultName.Text == "Walk speed" and h.byName("Result_2", finder.Root).ResultPath.Text == "Gamma / Movement")
field.Text = "move"
field.FocusLost:Fire(true)
check("Enter jumps to the first match and marks its row", finder.Closed and window:GetActiveTab() == c and h.byName("Highlight", window:Get("speed").Frame) ~= nil)
h.settle(2)
check("the mark goes away", h.byName("Highlight", window:Get("speed").Frame) == nil)
field = h.byName("FinderInput", window:OpenFinder().Root); field.Text = "zzz"
check("no match says so", h.byName("EmptyFinder", window._overlay.Root).Visible)
window._overlay:Close()
local shortcut = UI:CreateWindow({ Id = "shortcut", Finder = true })
shortcut:Tab("One"):Section("S"):Toggle({ Text = "T" })
uis.IsKeyDown = function(_, key) return key == E.KeyCode.LeftControl end
press(E.KeyCode.F)
check("Ctrl+F opens it where the window offers it", shortcut._overlay ~= nil and h.byName("Finder", shortcut.Frame) ~= nil and window._overlay == nil)
shortcut:Destroy()

-- Automatic saving -----------------------------------------------------------
local function tool()
	local w = UI:CreateWindow({ Id = "saver" })
	local s = w:Tab("Main"):Section("Main")
	s:Slider({ Id = "reach", Text = "Reach", Default = 5 })
	s:Input({ Id = "secret", Text = "Secret", Persist = false })
	s:RangeSlider({ Id = "span", Text = "Span", Default = { 10, 20 } })
	return w, s:Dropdown({ Id = "who", Text = "Who", Options = { "Ann", "Bo" }, Default = "Ann" })
end
local first = tool()
check("the first run has nothing to restore", select(2, assert(first:AutoSave("auto", { Delay = 0.2 }))) == 0)
first:Get("reach"):Set(40, true); first:Get("span"):SetRange(30, 60); first:Get("who"):Set("Bo")
check("changes wait for a pause", #select(2, first:ListConfigs()) == 0)
h.settle(0.5)
check("changes are saved", #select(2, first:ListConfigs()) == 1)
first:Get("reach"):Set(41)
local second, who = tool()
check("closing writes the last change", not first.Alive)
who:SetOptions({ "Ann" })
local ok, count, skipped = second:AutoSave("auto")
check("a choice that is gone costs nothing else", ok and count == 2 and skipped.who ~= nil and second:Get("reach"):Get() == 41
	and select(1, second:Get("span"):Get()) == 30 and who:Get() == "Ann")
check("a normal load still refuses it whole", second:LoadConfig("auto") == false)
check("automatic saving can stop", second:StopAutoSave() == true and second:StopAutoSave() == false)
check("bad names are refused", second:AutoSave("../x") == false)
done()
