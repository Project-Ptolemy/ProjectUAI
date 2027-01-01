-- A script pad: a code editor with a syntax check, output in a log, an order that
-- drags into place and an offset with one field per axis.
local UI = loadstring(game:HttpGet("https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"))()
local window = UI:CreateWindow({ Id = "uai-library-editor", Title = "Script pad", Finder = true })

local write = window:Tab({ Id = "write", Title = "Write" })
local aim = window:Tab({ Id = "aim", Title = "Aim" })

local code, output
local editor = write:Section({ Title = "Script", Action = { Text = "Copy", Callback = function()
	local ok, why = code:Copy()
	window:Notify({ Title = ok and "Script copied" or "Could not copy", Content = why or "", Kind = ok and "Success" or "Warning" })
end } })
code = editor:CodeInput({ Id = "code", Text = "", Lines = 9, Default = [[
-- Counts what each player is holding.
local Players = game:GetService("Players")
local total = 0

for _, player in ipairs(Players:GetPlayers()) do
    local backpack = player:FindFirstChild("Backpack")
    local count = backpack and #backpack:GetChildren() or 0
    print(player.Name .. " carries " .. count)
    total = total + count
end

print("Together: " .. total)]] })

local function run()
	-- Runs the text on screen, even if the editor still has focus.
	local valid, source = code:Commit(true)
	if not valid then return end
	local chunk, why = loadstring(source, "=pad")
	if not chunk then output:Write(why, "Danger"); return end
	-- print goes to the log below; everything else is the usual environment.
	setfenv(chunk, setmetatable({ print = function(...)
		local parts = { ... }
		for index = 1, select("#", ...) do parts[index] = tostring(parts[index]) end
		output:Write(table.concat(parts, " "))
	end }, { __index = getfenv(), __newindex = getfenv() }))
	local ok, problem = pcall(chunk)
	if ok then output:Write("Finished", "Success"); return end
	output:Write(tostring(problem), "Danger")
	local line, message = tostring(problem):match(":(%d+):%s*(.*)$")
	if line then code:MarkLine(tonumber(line), message) end
end
editor:ActionGroup({ Id = "actions", Text = "", Actions = {
	{ Id = "run", Text = "Run", Style = "Primary", Callback = run },
	{ Id = "reset", Text = "Start over", Confirm = { Content = "Your script is replaced with the sample.", ConfirmText = "Start over" }, Callback = function() code:Reset() end },
} })
output = write:Section({ Title = "Output" }):Log({ Id = "output", Text = "", Lines = 4, EmptyText = "Run the script to see what it prints" })

local priority = aim:Section({ Title = "Who comes first", Column = "Left" })
priority:SortList({ Id = "priority", Text = "Priority", Description = "Drag a row to change its place.",
	Items = { "Closest to me", "Lowest health", "Closest to the pointer", "Highest level" } })
local offset = aim:Section({ Title = "Camera", Column = "Right" })
offset:VectorInput({ Id = "offset", Text = "Offset", Default = Vector3.new(0, 2.5, 8), Min = -50, Max = 50, Step = 0.1 })
offset:VectorInput({ Id = "anchor", Text = "Screen anchor", Default = Vector2.new(0.5, 0.5), Min = 0, Max = 1 })
offset:Slider({ Id = "smoothing", Text = "Smoothing", Min = 0, Max = 100, Default = 35, Suffix = "%" })

window:AutoSave("default")
return window
