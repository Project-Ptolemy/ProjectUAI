-- Tree, finder commands and undo history.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h, UI, plainWindow, _, check, done = require("ui_library_support").new("explore")
local window = UI:CreateWindow({ Id = "history", ReducedMotion = true, History = true, Finder = true })
local main = window:Tab({ Id = "main", Title = "Main" })
local other = window:Tab({ Id = "other", Title = "Other" })
local section = main:Section({ Title = "Form" })
local E = h.sandbox.Enum
local uis = h.services.UserInputService
local function refused(fn) return not pcall(fn) end
local function join(list) return table.concat(list, ",") end

-- Tree -----------------------------------------------------------------------
local picked, loads, waiting = nil, 0, true
local tree = section:Tree({ Id = "tree", Text = "Tree", Searchable = true, Lines = 5, Callback = function(id) picked = id end,
	Items = { { Id = "fruit", Text = "Fruit", Children = { { Id = "apple", Text = "Apple", Detail = "12" }, { Id = "citrus", Text = "Citrus", Children = { "lemon", "lime" } } } },
		{ Id = "far", Text = "Far away", Children = true }, "loose" },
	Load = function(id)
		loads = loads + 1
		if waiting then h.sandbox.task.wait(0.2) end
		if loads == 2 then error("offline") end
		return { { Id = id .. "-a", Text = "A" }, { Id = id .. "-b", Text = "B", Children = true } }
	end })
local function shown()
	local result = {}
	for slot = 1, 40 do
		local row = h.byName("Row_" .. slot, tree.Frame)
		if row and row.Visible then result[#result + 1] = h.byName("Text", row).Text end
	end
	return join(result)
end
local function row(text)
	for slot = 1, 40 do local node = h.byName("Row_" .. slot, tree.Frame); if node and node.Visible and h.byName("Text", node).Text == text then return node end end
end
check("branches start closed", shown() == "Fruit,Far away,loose" and not h.byName("Fold", row("loose")).Visible)
h.byName("Fold", row("Fruit")).Activated:Fire()
check("the arrow opens a branch without choosing it", shown() == "Fruit,Apple,Citrus,Far away,loose" and tree:Get() == "")
row("Citrus").Activated:Fire()
check("a press chooses", picked == "citrus" and tree:Get() == "citrus")
row("Citrus").Activated:Fire()
check("a second press opens", shown():find("lemon,lime", 1, true) ~= nil and join(tree:GetPath("lime")) == "fruit,citrus,lime" and tree:GetItem("lime").Parent == "citrus")
row("Citrus").InputBegan:Fire({ KeyCode = E.KeyCode.Left, UserInputType = E.UserInputType.Keyboard })
check("the left key closes", not shown():find("lemon", 1, true) and join(tree:GetExpanded()) == "fruit")
tree:Collapse("fruit"):Expand("far")
check("a loading branch says so and is not pressable", shown():find("Loading", 1, true) ~= nil and row("Loading…").Active == false)
h.settle(0.5)
check("loaded children appear", shown() == "Fruit,Far away,A,B,loose" and loads == 1)
tree:Collapse("far"):Expand("far")
check("they are kept", loads == 1 and shown() == "Fruit,Far away,A,B,loose")
tree:Expand("far-b"); h.settle(0.5)
check("a failed load is explained and can be tried again", shown():find("Could not load", 1, true) ~= nil)
tree:Collapse("far-b"):Expand("far-b"); h.settle(0.5)
check("trying again works", loads == 3 and tree:GetItem("far-b-a") ~= nil)
tree:Set("far-b-a"); tree:Reload("far"):Collapse("far"); h.settle(0.5)
check("reloading drops what is gone and the choice with it", tree:GetItem("far-b-a") == nil and tree:Get() == "" and tree:GetItem("far-a") ~= nil)
tree:CollapseAll(); h.byName("TreeSearch", tree.Frame).Text = "LEM"
check("search shows matches with the path to them", shown() == "Fruit,Citrus,lemon")
tree:SetQuery("zzz")
check("and says when there are none", h.byName("EmptyTree", tree.Frame).Visible and h.byName("EmptyTree", tree.Frame).Text == "No matching items")
tree:SetQuery(""); tree:Expand("fruit"):SetItems({ { Id = "fruit", Children = { "kiwi" } } })
check("new items keep open branches", shown() == "fruit,kiwi")
check("bad items change nothing", refused(function() tree:SetItems({ "a", { Id = "b", Children = { "a" } } }) end) and refused(function() tree:SetChildren("fruit", { "fruit" }) end)
	and refused(function() tree:Expand("nope") end) and shown() == "fruit,kiwi")
tree:SetChildren("fruit", { "kiwi", "pear" })
check("children can be replaced with the same Ids", shown() == "fruit,kiwi,pear")
local many = {}
for index = 1, 2400 do many[index] = { Id = "n" .. index, Children = { "c" .. index } } end
tree:SetItems(many):ExpandAll():RevealItem("c2000")
local drawn = 0
for _, node in ipairs(tree.Frame:GetDescendants()) do if node.Name:find("^Row_") then drawn = drawn + 1 end end
check("thousands of items draw only what is in view", row("c2000") ~= nil and drawn <= 8)
waiting = false
tree:SetDisabled(true); row("c2000").Activated:Fire()
check("a disabled tree ignores presses", tree:Get() == "")
tree:SetDisabled(false)

-- History --------------------------------------------------------------------
local seen
local toggle = section:Toggle({ Id = "toggle", Text = "Toggle" })
local slider = other:Section({ Title = "More" }):Slider({ Id = "slider", Text = "Slider", Callback = function(value) seen = value end })
local follower = section:Slider({ Id = "follower", Text = "Follower" })
local choice = section:Dropdown({ Id = "choice", Text = "Choice", Options = { "a", "b" } })
toggle:OnChanged(function(value) if value then follower:Set(50) end end)
check("there is nothing to undo at first", window:Undo() == false and select("#", window:GetHistory()) == 2)
toggle:Set(true); h.settle(0.1)
slider:Set(10); slider:Set(20); slider:Set(30); h.settle(0.1)
check("a drag is one step, and so is a change that moves another", window:GetHistory() == 2)
slider:Set(70, true)
check("silent changes are not steps", window:GetHistory() == 2)
check("undo returns to the value before the drag and tells the script", window:Undo() == true and slider:Get() == 0 and seen == 0)
local _, ids = window:Undo()
check("undo returns both values of one step", toggle:Get() == false and follower:Get() == 0 and join(ids) == "follower,toggle")
check("redo applies them again", window:Redo() and toggle:Get() and follower:Get() == 50 and window:Redo() and slider:Get() == 30 and window:Redo() == false)
window:Undo(); choice:Set("b"); h.settle(0.1)
check("a new change ends redo", select(2, window:GetHistory()) == 0)
window:Undo()
check("an empty choice comes back", choice:Get() == nil)
window:Redo(); choice:SetOptions({ "b", "c" }); choice:Set("c"); h.settle(0.1)
choice:SetOptions({ "c" }); toggle:Set(false); h.settle(0.1); window:Undo()
check("values that no longer exist are passed over", window:Undo() == true and choice:Get() ~= "b")
slider:Set(90); h.settle(0.1); window:SelectTab("main")
local held = { [E.KeyCode.LeftControl] = true }
uis.IsKeyDown = function(_, key) return held[key] == true end
uis.InputBegan:Fire({ KeyCode = E.KeyCode.Z, UserInputType = E.UserInputType.Keyboard }, false); h.settle(0.1)
check("Ctrl+Z undoes and shows where", slider:Get() ~= 90 and window:GetActiveTab().Id == "other")
held[E.KeyCode.LeftShift] = true
uis.InputBegan:Fire({ KeyCode = E.KeyCode.Z, UserInputType = E.UserInputType.Keyboard }, false)
check("Ctrl+Shift+Z redoes", slider:Get() == 90)
check("a window without History says so", refused(function() plainWindow:Undo() end) and plainWindow:GetHistory() == 0)

-- Commands -------------------------------------------------------------------
local ran = 0
local command = window:Command({ Text = "Rebuild the map", Description = "Terrain", Callback = function() ran = ran + 1 end })
local careful = window:Command({ Text = "Remove everything", Confirm = true, Callback = function() ran = ran + 10 end })
local function find(text)
	local panel = window:OpenFinder()
	h.byName("FinderInput", panel.Root).Text = text
	local first = h.byName("Result_1", panel.Root)
	return first and first.Visible and h.byName("ResultName", first).Text, panel
end
local name, panel = find("rebuild")
check("the finder lists commands", name == "Rebuild the map")
h.byName("FinderInput", panel.Root).FocusLost:Fire(true); h.settle(0.1)
check("choosing one runs it", ran == 1 and window._overlay == nil)
careful:Run(); h.settle(0.1)
check("a command can ask first", ran == 1 and window._overlay ~= nil)
window:_CloseOverlay()
command:SetDisabled(true); name = find("rebuild"); window:_CloseOverlay()
check("disabled commands are left out", name ~= "Rebuild the map" and command:Run() == false)
careful:Destroy(); name = find("remove every"); window:_CloseOverlay()
check("destroyed ones too", name ~= "Remove everything")
check("commands need a name and a callback", refused(function() window:Command({ Text = "x" }) end) and refused(function() window:Command({ Callback = function() end }) end))
done()
