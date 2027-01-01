-- Player choices, the profile manager, confirmations, row menus and live notices.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h, UI, window, section, check, done = require("ui_library_support").new("workflows")
local players = h.services.Players
local function refused(fn) return not pcall(fn) end
local function press(name, root) local node = assert(h.byName(name, root), name); node.Activated:Fire(); h.settle(0.1) end
local function dialog(index) press("DialogAction_" .. index, window._overlay.Root) end

-- PlayerDropdown --------------------------------------------------------------
local list = {
	{ Name = "me", DisplayName = "Me", UserId = 1 }, { Name = "zed", DisplayName = "Zed", UserId = 2 },
	{ Name = "anna_1", DisplayName = "Anna", UserId = 3 }, { Name = "anna_2", DisplayName = "Anna", UserId = 4 },
}
players.__props.LocalPlayer = list[1]
players.GetPlayers = function() local copy = {}; for index, player in ipairs(list) do copy[index] = player end; return copy end
local allowed = { [2] = true, [3] = true, [4] = true, [5] = true }
local changes = 0
local target = section:PlayerDropdown({ Id = "target", Text = "Target", Filter = function(player) return allowed[player.UserId] == true end, Callback = function() changes = changes + 1 end })
local function labels() local out = {}; for index, option in ipairs(target:GetOptions()) do out[index] = option.Label end; return table.concat(out, ",") end
check("players are sorted, told apart and exclude yourself", labels() == "Anna (@anna_1),Anna (@anna_2),Zed (@zed)")
target:Set(4)
check("the value is a UserId that finds its player", target:Get() == 4 and target:GetPlayer() == list[4] and #target:GetPlayers() == 1)
local panel = target:Open()
list[#list + 1] = { Name = "bo", DisplayName = "bo", UserId = 5 }
players.PlayerAdded:Fire(list[5]); h.settle(0.3)
check("someone joining does not close an open menu", not panel.Closed and not labels():find("bo", 1, true))
panel:Close(); h.settle(0.1)
check("the list catches up once it closes", labels():find("bo", 1, true) ~= nil and target:Get() == 4)
table.remove(list, 4); players.PlayerRemoving:Fire({}); h.settle(0.3)
check("a player who leaves is no longer chosen", target:Get() == nil and target:GetPlayer() == nil and changes == 2)
allowed[2] = nil; target:Refresh()
check("a changed filter applies on Refresh", not labels():find("zed", 1, true))
check("scripts cannot replace the list", refused(function() target:SetOptions({}) end) and refused(function() section:PlayerDropdown({ Filter = 1 }) end))
check("a player choice is transient", not window:ExportConfig():find("target", 1, true))
local many = section:PlayerDropdown({ Text = "Everyone", Multi = true, IncludeSelf = true })
many:Set({ 1, 2 })
check("several players can be chosen", #many:GetPlayers() == 2)

-- ProfileManager --------------------------------------------------------------
local speed = section:Slider({ Id = "speed", Text = "Speed", Default = 10 })
local loaded
local manager = section:ProfileManager({ OnLoad = function(name) loaded = name end })
local actions = manager.Actions
check("load and delete wait for a choice", not actions:Press("load") and not actions:Press("delete"))
actions:Press("save"); h.settle(0.1)
window._overlay.Input.Text = "no spaces here"; dialog(2)
check("a bad name is explained", window._overlay and h.byName("Validation", window._overlay.Root).Text:find("letters", 1, true) ~= nil)
window._overlay.Input.Text = "fast"; dialog(2)
check("saving selects the new profile", window._overlay == nil and manager.Picker:Get() == "fast" and #select(2, window:ListConfigs()) == 1)
speed:Set(50)
actions:Press("save"); h.settle(0.1); dialog(2)
check("replacing a profile asks first", window._overlay ~= nil and h.byName("DialogAction_2", window._overlay.Root) ~= nil)
dialog(1)
speed:Set(70); actions:Press("load"); h.settle(0.1)
check("a kept profile loads its old values", speed:Get() == 10 and loaded == "fast")
actions:Press("delete"); h.settle(0.1); dialog(2)
check("deleting clears the choice", manager.Picker:Get() == nil and #select(2, window:ListConfigs()) == 0 and not actions:Press("load"))
assert(window:AutoSave("auto", { Delay = 0 })); speed:Set(12); h.settle(0.2); manager:Refresh()
check("the automatic profile is not offered", #select(2, window:ListConfigs()) == 1 and #manager.Picker:GetOptions() == 0)
check("a taken Id leaves nothing behind", refused(function() section:ProfileManager() end))
manager:Destroy()
check("it can be removed and added again", window:Get("profiles-actions") == nil and pcall(section.ProfileManager, section, {}))

-- Confirm ---------------------------------------------------------------------
local runs = 0
local wipe = section:Button({ Text = "Wipe data", Style = "Danger", Confirm = "This cannot be undone.", Callback = function() runs = runs + 1 end })
press("Action", wipe.Frame)
check("a confirmed button asks with its own name", runs == 0 and h.byName("Message", window._overlay.Root).Text == "This cannot be undone.")
dialog(1)
check("declining does nothing", runs == 0)
press("Action", wipe.Frame); dialog(2)
check("agreeing runs it once", runs == 1)
wipe:Press(); h.settle(0.1)
check("Press from a script does not ask", runs == 2)
local group = section:ActionGroup({ Text = "Group", Actions = { { Id = "go", Text = "Go", Confirm = { Title = "Really go?", ConfirmText = "Go" }, Callback = function() runs = runs + 1 end } } })
press("Action_go", group.Frame); dialog(2)
check("group actions ask too", runs == 3)
check("a bad Confirm is refused", refused(function() section:Button({ Text = "x", Confirm = 5 }) end))

-- Table row actions -----------------------------------------------------------
local picked
local grid = section:Table({ Text = "Rows", Columns = { "name", "team" }, Rows = { { Id = "a", name = "Ann", team = "Red" }, { Id = "b", name = "Bo" } },
	Actions = { { Text = "Visit", Callback = function(id, row) picked = id .. row.name end },
		{ Text = "Praise", Visible = function(_, row) return row.team == "Red" end, Callback = function() end } } })
press("RowActions", h.byName("Row_2", grid.Frame))
check("a row menu lists only what applies and leaves the selection", h.byName("MenuItem_1", window._overlay.Root) ~= nil and h.byName("MenuItem_2", window._overlay.Root) == nil and grid:Get() == "")
press("MenuItem_1", window._overlay.Root)
check("a menu action gets its row", picked == "bBo" and window._overlay == nil)
press("RowActions", h.byName("Row_1", grid.Frame)); picked = nil
grid:SetRows({ { Id = "b", name = "Bo" } })
press("MenuItem_1", window._overlay.Root)
check("an action for a row that left does nothing", picked == nil)
local more, team = h.byName("RowActions", grid.Frame), h.byName("Column_team", grid.Frame)
check("columns leave room for the menu button", team.Position.X.Offset + team.Size.X.Offset <= grid.Frame.AbsoluteSize.X - more.Size.X.Offset)
check("bad actions are refused", refused(function() section:Table({ Columns = { "a" }, Actions = { { Text = "x" } } }) end))

-- Notifications that change ---------------------------------------------------
local notice = window:Notify({ Title = "Copying", Progress = 0 })
h.settle(10)
check("a notice with progress stays", not notice.Closed and h.byName("Progress", notice.Frame).Visible)
local height = notice.Frame.Size.Y.Offset
notice:Update({ Progress = 0.5, Content = "12 of 24" })
check("progress and text change in place", h.byName("Fill", notice.Frame).Size.X.Scale == 0.5 and h.byName("Message", notice.Frame).Text == "12 of 24" and notice.Frame.Size.Y.Offset > height)
notice:Update({ Title = "Copied", Kind = "Success", Progress = false, Duration = 2 })
check("the finished notice drops its bar", not h.byName("Progress", notice.Frame).Visible and h.byName("Status", notice.Frame).BackgroundColor3 == window.Theme.Success)
h.settle(3)
check("and then leaves", notice.Closed and notice:Update({ Title = "late" }) == false)

-- Stats -----------------------------------------------------------------------
local stats = section:Stats({ Id = "stats", Items = { { Id = "a", Text = "Alpha", Value = 3 }, { Id = "b" }, { Id = "c", Value = "x" }, { Id = "d", Value = 1 } } })
local function tile(id) return h.byName("Stat_" .. id, stats.Frame) end
check("tiles share a row and show a dash without a value", tile("a").Position.Y.Offset == tile("b").Position.Y.Offset and tile("b").StatValue.Text == "–" and not tile("a").StatDetail.Visible)
local before = tile("a").Size.Y.Offset
stats:SetStat("a", 1200, "up", "Success")
check("a detail line makes room and takes its tone", tile("a").StatValue.Text == "1200" and tile("a").Size.Y.Offset > before and tile("a").StatDetail.TextColor3 == window.Theme.Success)
stats:SetStat("a", 5)
check("a new value keeps its detail", tile("a").StatDetail.Text == "up" and stats:Get()[1].Value == "5")
check("bad tiles are refused", refused(function() stats:SetStat("zz", 1) end) and refused(function() stats:SetStat("a", 0 / 0) end) and refused(function() section:Stats({ Items = {} }) end))
window:SetSize(300, 400)
check("a narrow page wraps them two by two", tile("c").Position.Y.Offset > tile("b").Position.Y.Offset and tile("b").Position.Y.Offset == tile("a").Position.Y.Offset)
window:ResetSize()

-- Section action ---------------------------------------------------------------
local resets = 0
local headed = window:GetActiveTab():Section({ Title = "Headed", Collapsible = true, Action = { Text = "Reset", Callback = function() resets = resets + 1 end } })
press("SectionAction", headed.Frame)
check("a heading action runs without folding the section", resets == 1 and not headed.Collapsed)
local sectionsBefore = #window:GetActiveTab().Frame:GetChildren()
check("a bad heading action is refused", refused(function() window:GetActiveTab():Section({ Title = "x", Action = { Text = "x" } }) end))
check("and leaves no section behind", #window:GetActiveTab().Frame:GetChildren() == sectionsBefore)

-- Keybind list -----------------------------------------------------------------
local K = h.sandbox.Enum
local uis = h.services.UserInputService
local function key(code, ended) local input = { KeyCode = code, UserInputType = K.UserInputType.Keyboard }; if ended then uis.InputEnded:Fire(input) else uis.InputBegan:Fire(input, false) end; h.settle(0.1) end
local keys = window:KeybindList()
check("an empty list stays away", not keys.Frame.Visible)
local lamp = section:Toggle({ Id = "lamp", Text = "Lamp" })
local lampKey = section:Keybind({ Text = "Lamp", Default = K.KeyCode.L, Toggles = "lamp" })
section:Keybind({ Text = "Sprint", Default = K.KeyCode.G, Mode = "Hold", ActiveWhenHidden = true })
section:Keybind({ Text = "Secret", Default = K.KeyCode.P, Listed = false })
section:Keybind({ Text = "Unset" })
h.settle(0.1)
local function row(index) local name = h.byName("KeyAction_" .. index, keys.Frame); return name and name.Visible and name.Text .. ":" .. h.byName("KeyName_" .. index, keys.Frame).Text or "" end
local function lit(index) return h.byName("KeyName_" .. index, keys.Frame).TextColor3 == window.Theme.Accent end
check("bound keys are listed by name", keys.Frame.Visible and row(1) == "Lamp:L" and row(2) == "Sprint:G" and row(3) == "")
lamp:Set(true, true); key(K.KeyCode.G)
check("keys that are on stand out", lit(1) and lit(2))
key(K.KeyCode.G, true)
check("and fade when released", lit(1) and not lit(2))
lampKey:Set(K.KeyCode.M); h.settle(0.1)
check("rebinding shows at once", row(1) == "Lamp:M")
window:Minimize(); h.settle(0.1)
check("a minimized window lists only keys that still work", row(1) == "Sprint:G" and row(2) == "")
window:Show(); lampKey:SetVisible(false); h.settle(0.1)
check("a hidden keybind leaves the list", row(1) == "Sprint:G")
window:SetSize(1200, 500); h.settle(0.1)
check("it steps aside for a window that covers it", not keys.Frame.Visible)
window:ResetSize(); h.settle(0.1)
check("and returns with the space", keys.Frame.Visible)
uis.KeyboardEnabled = false; keys:SetPlace("TopRight")
check("no keyboard, no list", not keys.Frame.Visible)
uis.KeyboardEnabled = true; keys:SetPlace("Right")
check("a second list replaces the first", window:KeybindList({ Place = "Left" }).Alive and not keys.Alive and refused(function() window:KeybindList({ Place = "Middle" }) end))
done()
