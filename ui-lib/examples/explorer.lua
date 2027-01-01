-- An instance browser: a tree that reads children when a branch opens, details for
-- the chosen instance, commands in the finder and settings that can be undone.
local UI = loadstring(game:HttpGet("https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"))()
local window = UI:CreateWindow({ Id = "uai-library-explorer", Title = "Explorer", Finder = true, History = true })
local browse = window:Tab({ Id = "browse", Title = "Browse" })
local settings = window:Tab({ Id = "settings", Title = "Settings" })

-- Instances have no stable text Id, so each one gets a number the first time it is seen.
local byId, ids, last = {}, setmetatable({}, { __mode = "k" }), 0
local function item(instance)
	local id = ids[instance]
	if not id then last = last + 1; id = tostring(last); ids[instance] = id end
	byId[id] = instance
	local count = #instance:GetChildren()
	return { Id = id, Text = instance.Name, Detail = instance.ClassName, Children = count > 0 }
end
local function children(id)
	local result, limit = {}, window:Get("limit"):Get()
	for index, child in ipairs(byId[id]:GetChildren()) do
		if index > limit then break end
		result[index] = item(child)
	end
	if window:Get("sorted"):Get() then table.sort(result, function(a, b) return a.Text:lower() < b.Text:lower() end) end
	return result
end

local options = settings:Section({ Title = "Reading" })
options:Toggle({ Id = "sorted", Text = "Sort by name", Default = false })
options:Slider({ Id = "limit", Text = "Children to read", Description = "Applies to the next branch you open.", Min = 50, Max = 500, Step = 50, Default = 200 })

local roots = {}
for index, name in ipairs({ "Workspace", "Players", "ReplicatedStorage", "Lighting" }) do roots[index] = item(game:GetService(name)) end

local details, tree
local function show(id)
	local instance = byId[id]
	details:SetValue("Name", instance and instance.Name or "Nothing chosen", true)
	details:SetValue("Class", instance and instance.ClassName or "", true)
	details:SetValue("Children", instance and #instance:GetChildren() or 0, true)
	details:SetValue("Path", instance and instance:GetFullName() or "", true)
end
local function reload()
	local id = tree:Get()
	if id ~= "" then tree:Reload(id); show(tree:Get()) end
end
local function copyPath()
	local instance = byId[tree:Get()]
	if not instance then window:Notify({ Title = "Choose an instance first", Kind = "Warning" }); return end
	if setclipboard then setclipboard(instance:GetFullName()); window:Notify({ Title = "Path copied", Kind = "Success" })
	else window:Notify({ Title = "Path", Content = instance:GetFullName(), Duration = 0 }) end
end

tree = browse:Section({ Title = "Instances", Column = "Left" }):Tree({
	Id = "tree", Text = "", Lines = 10, Searchable = true, Items = roots, Load = children, Callback = show,
})
local chosen = browse:Section({ Title = "Chosen", Column = "Right" })
details = chosen:KeyValue({ Id = "details", Text = "", Items = {
	{ Key = "Name", Value = "Nothing chosen" }, { Key = "Class", Value = "" }, { Key = "Children", Value = 0 }, { Key = "Path", Value = "" },
} })
chosen:ActionGroup({ Id = "actions", Text = "", Actions = {
	{ Id = "copy", Text = "Copy path", Callback = copyPath },
	{ Id = "reload", Text = "Read again", Callback = reload },
} })

window:Command({ Text = "Copy path", Callback = copyPath })
window:Command({ Text = "Read the chosen branch again", Callback = reload })
window:Command({ Text = "Close every branch", Callback = function() tree:CollapseAll() end })
window:Command({ Text = "Undo the last setting", Callback = function() window:Undo() end })
window:AutoSave("default")
return window
