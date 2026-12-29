-- The window roll, HUD, anchored menus and typed slider values.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local passed = 0
local function check(label, value) assert(value, label); passed = passed + 1; print("ok " .. label) end
local h = require("env").new()
local UI = assert(h.boot("dist/uai-ui.lua"))
local E, uis = h.sandbox.Enum, h.services.UserInputService
h.setViewport(1280, 720)
local window = UI:CreateWindow({ Id = "shell", Title = "Shell", ReducedMotion = false })
local section = window:Tab("Main"):Section("Main")
local function same(a, b) return a.X.Offset == b.X.Offset and a.Y.Offset == b.Y.Offset end
h.settle(0.5)

-- The mock applies a tween's goal at once, so record where each one starts.
local starts, create = {}, h.services.TweenService.Create
h.services.TweenService.Create = function(service, target, ...)
	starts[target] = { Position = target.Position, Size = target.Size }
	return create(service, target, ...)
end
local openPosition, openSize = window.Frame.Position, window.Frame.Size
local bar = window._launcher
window:Minimize()
check("minimizing starts the title bar at the window's rectangle", bar.Visible and not window.Frame.Visible
	and same(starts[bar].Position, openPosition) and same(starts[bar].Size, openSize))
local goals = window._motions[bar].goals
check("the bar rolls up in place with its right edge fixed", goals.Position.Y.Offset == openPosition.Y.Offset
	and goals.Position.X.Offset + goals.Size.X.Offset == openPosition.X.Offset + openSize.X.Offset
	and goals.Size.Y.Offset < 80 and goals.Size.X.Offset < openSize.X.Offset)
h.settle(0.5)
check("the roll settles exactly", same(bar.Position, goals.Position) and same(bar.Size, goals.Size) and window._motions[bar] == nil)
window:Show()
check("restoring rolls the window out of its title bar", window.Frame.Visible and not bar.Visible and same(starts[window.Frame].Position, goals.Position) and same(starts[window.Frame].Size, goals.Size))
check("the public size is the settled one during the roll", select(1, window:GetSize()) == openSize.X.Offset and select(2, window:GetSize()) == openSize.Y.Offset)
window:Minimize(); window:Show(); window:Minimize(); window:Show()
h.settle(0.5)
check("rapid toggles settle on the original window", same(window.Frame.Position, openPosition) and same(window.Frame.Size, openSize) and next(window._motions) == nil)
window:Minimize(); window:SetTextScale(1.2); window:SetTextScale(1)
check("a layout during the roll settles it", window._motions[bar] == nil and same(bar.Size, goals.Size))
h.settle(0.5)
local start = bar.AbsolutePosition
local press = { UserInputType = E.UserInputType.MouseButton1, KeyCode = E.KeyCode.Unknown, Position = h.dt.Vector3.new(start.X + 20, start.Y + 10, 0) }
bar.InputBegan:Fire(press)
uis.InputChanged:Fire({ UserInputType = E.UserInputType.MouseMovement, KeyCode = E.KeyCode.Unknown, Position = h.dt.Vector3.new(start.X - 40, start.Y + 70, 0) })
uis.InputEnded:Fire(press)
bar.Activated:Fire()
check("a drag does not restore the window", not window.Visible)
bar.InputBegan:Fire(press); uis.InputEnded:Fire(press); bar.Activated:Fire()
h.settle(0.5)
check("a dragged title bar opens the window where it was left", window.Visible
	and window.Frame.Position.X.Offset == openPosition.X.Offset - 60 and window.Frame.Position.Y.Offset == openPosition.Y.Offset + 60)
window:SetReducedMotion(true)
window:Minimize()
check("reduced motion minimizes without a roll", window._motions[bar] == nil and same(bar.Size, goals.Size))
window:Show()

local small = UI:CreateWindow({ Id = "small", Title = "Small", ReducedMotion = true })
local only = small:Tab("Main"):Section("Main")
for index = 1, 3 do only:Toggle({ Text = "Option " .. index }) end
h.settle(0.1)
local soloWidth, soloHeight = small:GetSize()
check("one tab needs no navigation and the window hugs its rows", not small._rail.Visible and not small._nav.Visible
	and soloWidth == 480 and soloHeight >= 160 and soloHeight < 260)
only:SetCollapsed(true); h.settle(0.1)
check("folding a section keeps the window's size", select(2, small:GetSize()) == soloHeight)
only:SetCollapsed(false)
local extra = small:Tab("More")
h.settle(0.1)
check("a second tab brings navigation and its width back", small._rail.Visible and small._nav.Visible and small:GetSize() == 660)
extra:SetVisible(false)
check("hiding it returns to the small window", not small._nav.Visible and small:GetSize() == 480)
for index = 4, 30 do only:Toggle({ Text = "Option " .. index }) end
h.settle(0.1)
check("a long page stops at the default height and scrolls", select(2, small:GetSize()) == 460)
local mark = h.byName("Signature", small.Frame)
check("a page closes with the maker's mark", mark.Visible and h.byName("Maker", mark).Text == "Project UAI")
small:SetSearch("Option 1")
check("search results leave the mark out", not mark.Visible)
small:SetSearch("")
small:SetSize(500, 300); only:Toggle({ Text = "Late" }); h.settle(0.1)
check("a chosen size is never refitted", select(2, small:GetSize()) == 300)
small:Destroy()
local named = UI:CreateWindow({ Id = "named", Title = "Tools", Subtitle = "For this session", ReducedMotion = true })
named:Tab("One"):Section("One"); named:Tab("Two"); h.settle(0.1)
check("the title separator continues the sidebar's edge", named._divider.Visible and named._divider.Position.X.Offset == named._rail.Size.X.Offset
	and named._subtitle.Position.X.Offset == named._rail.Size.X.Offset + named._contentPad)
named:SetTitle("A much longer window title")
check("a long title moves the separator along", named._divider.Position.X.Offset > named._title.Position.X.Offset + named._title.Size.X.Offset
	and named._subtitle.Position.X.Offset > named._divider.Position.X.Offset)
named:SetTitle("Tools", "")
check("no description, no separator", not named._divider.Visible and not named._subtitle.Visible)
named:Destroy()
local declared = UI:CreateWindow({ Id = "declared", Signature = false, Width = 700, Height = 520 })
declared:Tab("Main"); h.settle(0.1)
check("declared dimensions are kept", declared:GetSize() == 700 and select(2, declared:GetSize()) == 520)
declared:Tab("Plain"):Section("Plain")
check("a script can leave the mark out", not h.byName("Signature", declared.Frame))
declared:Destroy()

for _, size in ipairs({ { 1280, 720 }, { 820, 1180 }, { 667, 375 }, { 390, 844 }, { 320, 568 }, { 240, 320 } }) do
	uis.TouchEnabled = size[1] < 1280
	h.setViewport(size[1], size[2])
	local viewport = window._viewport.AbsoluteSize
	for _, scale in ipairs({ 1, 1.5 }) do
		window:SetTextScale(scale)
		window:_Layout()
		local at, area = window.Frame.AbsolutePosition, window.Frame.AbsoluteSize
		local pane = window._content.AbsoluteSize
		check("the window fits " .. size[1] .. "x" .. size[2] .. " at text scale " .. scale, at.X >= 0 and at.Y >= 0
			and at.X + area.X <= viewport.X and at.Y + area.Y <= viewport.Y and pane.X >= 120 and pane.Y >= 60)
		window:Minimize()
		local barAt, barArea = bar.AbsolutePosition, bar.AbsoluteSize
		check("its title bar fits " .. size[1] .. "x" .. size[2] .. " at text scale " .. scale, barAt.X >= 0 and barAt.Y >= 0
			and barAt.X + barArea.X <= viewport.X and barAt.Y + barArea.Y <= viewport.Y and barArea.Y < 80)
		window:Show()
	end
end
window:SetTextScale(1); uis.TouchEnabled = false; h.setViewport(1280, 720); window:_Layout()

local hud = window:Hud({ Items = { { Key = "Target", Value = "5 players" }, { Key = "Status", Value = "Active", Kind = "Success" } }, Detail = "Follow" })
check("the HUD sits at the top of the screen, outside the window", hud.Frame.Parent == window._viewport and hud.Frame.Visible
	and hud.Frame.Position.X.Scale == 0.5 and hud.Frame.Size.Y.Offset < 60 and hud.Frame.Active == false)
local status = hud._items[2]
check("its values carry semantic tones", status.value.TextColor3 == window.Theme.Success)
hud:Set("Status", "Paused", "Warning"):Set("Parts", 214)
check("Set updates one value and adds new keys", status.value.Text == "Paused" and status.value.TextColor3 == window.Theme.Warning and #hud._items == 3 and hud._items[3].value.Text == "214")
window:SetTheme("Light")
check("HUD tones follow the theme", status.value.TextColor3 == window.Theme.Warning and hud.Frame.BackgroundColor3 == window.Theme.Chrome)
window:Minimize()
check("the HUD stays while the window is minimized", hud.Frame.Visible)
window:Show()
check("Remove reports whether a key existed", hud:Remove("Parts") and not hud:Remove("Parts") and #hud._items == 2)
h.setViewport(320, 568); window:_Layout()
for index = 1, 4 do hud:Set("Metric " .. index, "A longer value " .. index) end
check("many values wrap inside a phone", hud.Frame.Size.X.Offset <= 320 and hud.Frame.Size.Y.Offset > 60)
check("a seventh value is refused without changing the HUD", not pcall(hud.Set, hud, "Seventh", 1) and #hud._items == 6)
check("invalid values and kinds are refused", not pcall(hud.Set, hud, "Status", {}) and not pcall(hud.Set, hud, "Status", "x", "Loud") and status.value.Text == "Paused")
check("a rejected replacement keeps the current HUD", not pcall(window.Hud, window, { Items = { { Key = "" } } }) and hud.Alive)
local replacement = window:Hud({ Items = { { Key = "One", Value = 1 } } })
check("a new HUD replaces the old one", not hud.Alive and replacement.Alive and window._hud == replacement)
replacement:SetVisible(false)
check("a HUD can be hidden", not replacement.Frame.Visible and replacement.Alive)
h.setViewport(1280, 720); window:_Layout()

local choice = section:Dropdown({ Text = "Mode", Default = "a", Options = { "a", "b", "c" } })
local menu = choice:Open()
check("a short desktop menu opens as a plain popover", menu.Popover and menu.HeaderHeight == 0 and not h.byName("SearchOptions", menu.Root).Visible
	and menu.Frame.Size.Y.Offset < 120)
h.byName("Option_2", menu.Root).Activated:Fire()
check("choosing closes the popover", choice:Get() == "b" and menu.Closed)
local many = {}
for index = 1, 20 do many[index] = "Choice " .. index end
local long = section:Dropdown({ Text = "Many", Options = many })
menu = long:Open()
check("a long menu gains search and a bounded height", h.byName("SearchOptions", menu.Root).Visible and menu.Frame.Size.Y.Offset <= 320)
menu:Close()
uis.TouchEnabled = true; window:_Layout()
menu = choice:Open()
check("touch keeps the titled sheet with a close action", not menu.Popover and menu.HeaderHeight >= 44 and h.byName("Dismiss", menu.Root).Visible)
menu:Close()
uis.TouchEnabled = false; window:_Layout()

local commits = {}
local slider = section:Slider({ Text = "Radius", Min = 0, Max = 100, Step = 5, Default = 20, Suffix = " studs", OnCommit = function(value) commits[#commits + 1] = value end })
local readout = h.byName("Readout", slider.Frame)
readout.Focused:Fire()
check("editing a slider value drops the suffix", readout.Text == "20")
readout.Text = "63"; readout.FocusLost:Fire()
check("a typed value is stepped and committed once", slider:Get() == 65 and readout.Text == "65 studs" and #commits == 1 and commits[1] == 65)
readout.Focused:Fire(); readout.Text = "lots"; readout.FocusLost:Fire()
check("text that is not a number restores the value", slider:Get() == 65 and readout.Text == "65 studs" and #commits == 1)
slider:SetDisabled(true); readout.Focused:Fire(); readout.Text = "10"; readout.FocusLost:Fire()
check("a disabled slider refuses typing", slider:Get() == 65)

UI:DestroyAll(); h.settle(0.5)
check("everything is released without host errors", not replacement.Alive and #h.errors() == 0 and #h.instanceState.typeErrors == 0)
print("UI library shell: " .. passed .. " checks passed")
