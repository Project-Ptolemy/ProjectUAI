-- The skeleton the guide gives agents is a real script: run it against a small world.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local passed = 0
local function check(label, value) assert(value, label); passed = passed + 1; print("ok " .. label) end
local function read(path)
	local file = assert(io.open(path, "rb")); local value = file:read("*a"); file:close(); return value
end
local guide = read("docs/SCRIPT_DEVELOPMENT.md"):gsub("\r\n", "\n")
local section = assert(guide:match("\n## Reliable scripts\n(.-)\n## "))
local source = assert(section:match("```lua\n(.-)```"), "the section needs its skeleton")

local h = envMock.new()
h.sandbox.os = setmetatable({ clock = function() return h.sched.now end }, { __index = os })
h.sandbox.game.HttpGet = function(_, url)
	assert(url == "https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua", "unexpected download")
	return read("dist/uai-ui.lua")
end
local Instance, Vector3, CFrame = h.sandbox.Instance, h.sandbox.Vector3, h.sandbox.CFrame
local workspace = h.services.Workspace
local player = h.services.Players.LocalPlayer
local function being(name, parent, x)
	local model = Instance.new("Model"); model.Name = name
	local root = Instance.new("Part"); root.Name = "HumanoidRootPart"
	root.CFrame = CFrame.new(x, 0, 0); root.Position = Vector3.new(x, 0, 0); root.Parent = model
	local humanoid = Instance.new("Humanoid"); humanoid.Health = 100; humanoid.Parent = model
	model.Parent = parent
	return model, humanoid, root
end
local folder = Instance.new("Folder"); folder.Name = "Enemies"; folder.Parent = workspace
local character, _, root = being("Hero", workspace, 0)
player.Character = character
local tool = Instance.new("Tool"); tool.Name = "Blade"; tool.Parent = character
local swings, damage, victim = 0, 0, nil
tool.Activate = function() swings = swings + 1; if victim then victim.Health = math.max(0, victim.Health - damage) end end

local function beat(seconds)
	for _ = 1, math.ceil(seconds / 0.1) do h.services.RunService.Heartbeat:Fire(0.1); h.sched.advance(0.1) end
end
local function start() return assert(h.sandbox.loadstring(source, "@skeleton"))() end
local result = start()
check("setup returns at once with the farm off", result.ready and result.enemies == 0)
local UI = assert(h.sandbox.loadstring(read("dist/uai-ui.lua"), "@ui"))()
local function window() return assert(UI:GetWindow("enemy-farm")) end
local function shown(key)
	for _, item in ipairs(window():Get("status"):Get()) do if item.Key == key then return item.Value end end
end
local _, near = being("Bandit", folder, 20)
being("Far bandit", folder, 5000)
victim, damage = near, 10
beat(1)
check("nothing acts before the switch is on", swings == 0 and shown("Doing") == "Off")
window():Get("farm"):Set(true); beat(1.5)
check("the switch starts the fight with the enemy in range", swings > 0 and near.Health < 100 and shown("Target") == "Bandit")
beat(5)
check("a defeated enemy is counted once", near.Health == 0 and shown("Defeated") == "1" and shown("Target") == "None")
check("an enemy out of range is left alone", shown("Doing") == "Looking for an enemy")

damage = 0
being("Statue", folder, 30); beat(3)
check("an enemy that takes no damage becomes the target", shown("Target") == "Statue")
beat(12)
check("and is given up when nothing changes", shown("Target") == "None" and shown("Defeated") == "1")

folder:FindFirstChild("Statue"):Destroy()
tool.Parent = nil
_, victim = being("Thug", folder, 25); damage = 0.5; beat(3)
check("a failure is shown to the user", shown("Problem"):find("No tool to attack with", 1, true) ~= nil)
tool.Parent = character; beat(15)
check("and clears when the step works again", shown("Problem") == "None")

player.Character = nil; beat(2)
check("a missing character is waited for", shown("Doing") == "Waiting for your character")
local second = being("Hero", workspace, 0); player.Character = second; tool.Parent = second
local before = swings; beat(1)
check("the next character carries on", swings > before)
window():Get("farm"):Set(false); beat(2); before = swings; beat(1)
check("switching off stops it", swings == before and shown("Doing") == "Off")

local old = window(); start()
check("running it again replaces the window", not old.Alive and window().Alive and window() ~= old)
window():Get("farm"):Set(true); beat(0.5); window():Destroy(); before = swings; beat(1)
check("closing the window ends every job", swings == before)
check("no asynchronous errors", #h.errors() == 0)
print("Reliable script skeleton: " .. passed .. " checks passed")
