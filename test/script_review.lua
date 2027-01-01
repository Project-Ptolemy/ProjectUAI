-- The script review must be right whenever it speaks: every rule is shown one script it has
-- to catch and the correct spelling of the same thing, which it has to leave alone.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local luau = require("luau")
local envMock = require("env")
local passed = 0
local function check(label, value, why)
	assert(value, label .. (why and (": " .. tostring(why)) or ""))
	passed = passed + 1; print("ok " .. label)
end
local function read(path)
	local file = assert(io.open(path, "rb")); local value = file:read("*a"); file:close()
	return (value:gsub("\r\n", "\n"))
end
local h = envMock.new()
local loaded, client = {}, { fn = {} }
local world = setmetatable({ task = h.sched.api }, { __index = _G })
local env = {}
function env.require(id)
	if id == "runtime/caps" then return client end
	if not loaded[id] then loaded[id] = setfenv(assert(luau.load(read("src/" .. id .. ".lua"), id)), world)()(env) end
	return loaded[id]
end
local reader, review = env.require("runtime/luau_tree"), env.require("runtime/script_review")

local present = {}
for name in ([[game workspace script Instance Vector3 Vector2 CFrame Color3 UDim2 UDim TweenInfo Enum Ray Random RaycastParams OverlapParams BrickColor DateTime NumberRange
	task table string math coroutine os debug bit32 utf8 buffer typeof type tick time wait spawn delay print warn error pcall xpcall assert select next pairs ipairs tostring tonumber
	setmetatable getmetatable rawget rawset rawequal unpack require loadstring _G shared getfenv setfenv getgenv hookmetamethod hookfunction getnamecallmethod newcclosure checkcaller
	getrawmetatable setreadonly fireclickdetector fireproximityprompt readfile writefile isfile request
	task.wait task.spawn task.defer task.delay task.cancel table.insert table.remove table.find table.sort table.concat table.clear table.clone table.unpack table.create
	string.format string.gsub string.find string.split math.floor math.huge math.min math.max math.random math.clamp math.abs math.rad math.sin os.clock os.time coroutine.wrap coroutine.yield
	Instance.new Vector3.new Vector3.zero CFrame.new CFrame.lookAt CFrame.Angles Color3.new Color3.fromRGB UDim2.new UDim2.fromOffset RaycastParams.new Vector2.new TweenInfo.new]]):gmatch("%S+") do present[name] = true end
local function exists(names)
	local out = {}
	for _, name in ipairs(names) do out[name] = present[name] or false end
	return out
end
local function notes(source) return review.review(source, exists) end
local function lines(list)
	local out = {}
	for _, item in ipairs(list) do out[#out + 1] = table.concat(item.lines, ",") .. ": " .. item.text end
	return table.concat(out, " | ")
end

-- A window script, so the rules about lasting work apply.
local HEAD = [[
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UI = loadstring(game:HttpGet("https://example.com/ui.lua"))()
local player = Players.LocalPlayer
local window = UI:CreateWindow({ Id = "sample", Title = "Sample" })
local section = window:Tab({ Id = "main", Title = "Main" }):Section({ Id = "main", Title = "Main" })
local status = section:KeyValue({ Id = "status", Items = { { Key = "Doing", Value = "" } } })
local remote = game:GetService("ReplicatedStorage"):WaitForChild("Hit", 10)
local function say(text) status:SetValue("Doing", text) end
say("Ready"); assert(remote and player)
]]
local _, before = HEAD:gsub("\n", "")

-- { rule, faulty source, words of the note, line, correct source }
local cases = {
	{ "a name used inside its own declaration", 'local link = game.Changed:Connect(function() link:Disconnect() end)', "`link` is still nil inside the statement", 1,
		'local link\nlink = game.Changed:Connect(function() link:Disconnect() end)' },
	{ "a value built from itself", "local count = count + 1\nprint(count)", "`count` is still nil inside the statement", 1, "local count = 1\nprint(count)" },
	{ "a helper declared too late", "local function a() return b() end\nlocal function b() return 1 end\nreturn a()", "`b` is declared further down, on line 2", 1,
		"local b\nlocal function a() return b() end\nfunction b() return 1 end\nreturn a()" },
	{ "a name whose block has ended", "do local target = workspace.Part end\nprint(target.Name)", "`target` only exists inside the block or function on line 1", 2,
		"local target\ndo target = workspace.Part end\nprint(target.Name)" },
	{ "a name nothing defines", "missing(1)", "`missing` is not defined in this source", 1, "if missing then missing(1) end" },
	{ "a service that was never fetched", "RunService.Heartbeat:Wait()", 'local RunService = game:GetService("RunService")', 1, 'local RunService = game:GetService("RunService")\nRunService.Heartbeat:Wait()' },
	{ "null from another language", "local value = null\nreturn value", "Write `nil`", 1, "local value = nil\nreturn value" },
	{ "True from another language", "return True", "Write `true`", 1, "return true" },
	{ "a library function that does not exist", 'if table.contains({ 1 }, 1) then print("yes") end', "`table.contains` does not exist. Use `table.find(list, value)`", 1, 'if table.find({ 1 }, 1) then print("yes") end' },
	{ "a constructor spelled with a capital", "return Vector3.New(1, 2, 3)", "`Vector3.New` does not exist. Use `Vector3.new`", 1, "return Vector3.new(1, 2, 3)" },
	{ "a library called with a colon", "task:wait(1)", "`task` is called with a dot: `task.wait(...)`", 1, "task.wait(1)" },
	{ "a method called with a dot", 'return game.GetService("Players")', "`GetService` needs a colon", 1, 'return game.GetService(game, "Players")' },
	{ "a local that never gets a value", "local best\nfor _, part in ipairs(workspace:GetChildren()) do print(part, best) end", "`best` is declared but never given a value", 1,
		"local best\nfor _, part in ipairs(workspace:GetChildren()) do best = part end\nreturn best" },
	{ "or true", 'local mode = workspace.Name\nif mode == "Boss" or true then print(mode) end', "`or true` makes this condition always true", 2, 'local mode = workspace.Name\nif mode == "Boss" or mode == "Mob" then print(mode) end' },
	{ "and false", "local on = workspace.Active\nif on and false then print(on) end", "never true", 2, "local on = workspace.Active\nif on then print(on) end" },
	{ "or with a bare word", 'local name = workspace.Name\nif name == "a" or "b" then print(name) end', "always true here. Repeat the comparison", 2, 'local name = workspace.Name\nif name == "a" or name == "b" then print(name) end' },
	{ "a default that swallows false", "return function(options) local on = options.on or true; return on end", "turns a chosen false back into true", 1, "return function(options) local on = options.on ~= false; return on end" },
	{ "a choice that can never give false", "return function(a, b) return a and false or b end", "always gives b", 1, "return function(a, b) return a and b or false end" },
	{ "not before a comparison", "return function(a, b) if not a == b then return 1 end return 2 end", "compares `not a` with b", 1, "return function(a, b) if not (a == b) then return 1 end return 2 end" },
	{ "a key compared with text", 'return function(input) return input.KeyCode == "E" end', "Compare it with `Enum.KeyCode.E`", 1, "return function(input) return input.KeyCode == Enum.KeyCode.E end" },
	{ "a base class as ClassName", 'return function(item) return item.ClassName == "BasePart" end', ':IsA("BasePart")', 1, 'return function(item) return item.ClassName == "Part" end' },
	{ "a base class for FindFirstChildOfClass", 'return workspace:FindFirstChildOfClass("BasePart")', "Use FindFirstChildWhichIsA", 1, 'return workspace:FindFirstChildWhichIsA("BasePart")' },
	{ "text compared with a number", "return function(label) return label.Text > 5 end", "Text is a string", 1, "return function(label) return (tonumber(label.Text) or 0) > 5 end" },
	{ "a distance without Magnitude", "return function(a, b) return (a.Position - b.Position) < 10 end", "Add `.Magnitude`", 1, "return function(a, b) return (a.Position - b.Position).Magnitude < 10 end" },
	{ "a Vector3 given to CFrame", "return function(root, part) root.CFrame = part.Position end", "CFrame.new(position)", 1, "return function(root, part) root.CFrame = CFrame.new(part.Position) end" },
	{ "a CFrame given to Position", "return function(root, part) root.Position = part.CFrame end", "Use its `.Position`", 1, "return function(root, part) root.Position = part.CFrame.Position end" },
	{ "a number added to a CFrame", "return function(root) root.CFrame = root.CFrame + 5 end", "cannot be added to a plain number", 1, "return function(root) root.CFrame = root.CFrame + Vector3.new(0, 5, 0) end" },
	{ "Color3.new with 255", "return Color3.new(255, 0, 0)", "Use Color3.fromRGB", 1, "return Color3.fromRGB(255, 0, 0)" },
	{ "a key set twice", "return { Text = 1, Value = 2, Text = 3 }", "`Text` is set twice", 1, "return { Text = 1, Value = 2 }" },
	{ "tonumber around gsub", 'return function(text) return tonumber(text:gsub(",", "")) end', "tonumber takes both", 1, 'return function(text) return tonumber((text:gsub(",", ""))) end' },
	{ "table.insert around gsub", 'return function(list, text) table.insert(list, text:gsub(",", "")) end', "table.insert takes both", 1, 'return function(list, text) table.insert(list, (text:gsub(",", ""))) end' },
	{ "a function called instead of passed", "local function loop() print(1) end\ntask.spawn(loop())", "This calls `loop` right away", 2, "local function loop() print(1) end\ntask.spawn(loop)" },
	{ "the result of a function that returns nothing", "local function pick() print(1) end\nlocal target = pick()\nprint(target)", "`pick` returns nothing", 2, "local function pick() return 1 end\nlocal target = pick()\nprint(target)" },
	{ "pcall's first value used as the result", "local part = pcall(function() return workspace.Part end)\nprint(part.Name)", "`part` is pcall's true or false", 2, "local ok, part = pcall(function() return workspace.Part end)\nprint(ok and part.Name)" },
	{ "a field on a connection", "local link\nlink = game.Changed:Connect(function() link._last = os.clock() end)", "A connection cannot hold a field of your own (`_last`)", 2,
		"local link, last\nlink = game.Changed:Connect(function() last = os.clock(); if last > 5 and link.Connected then link:Disconnect() end end)" },
	{ "a field on an Instance", 'local part = Instance.new("Part")\npart._owner = "me"\npart.Parent = workspace', "An Instance cannot hold a field of your own (`_owner`)", 2, 'local part, owner = Instance.new("Part"), {}\nowner[part] = "me"\npart.Parent = workspace' },
	{ "a loop on a value that cannot change", "return function(on) while on do print(on); task.wait(1) end end", "Nothing changes `on` while this loop runs", 1, "return function(control) while control:Get() do print(1); task.wait(1) end end" },
	{ "a loop that never waits", "local count = 0\nwhile true do count = count + 1 end", "never waits, so it freezes", 2, "local count = 0\nwhile true do count = count + 1; task.wait() end" },
	{ "continue past the wait", "local ready = workspace.Ready\nwhile true do\n\tif not ready.Value then continue end\n\tprint(ready.Value)\n\ttask.wait(1)\nend", "`continue` skips the wait", 3,
		"local ready = workspace.Ready\nwhile true do\n\ttask.wait(1)\n\tif not ready.Value then continue end\n\tprint(ready.Value)\nend" },
	{ "removing while counting up", "return function(list) for index, item in ipairs(list) do if item.Dead then table.remove(list, index) end end end", "Removing while counting up", 1,
		"return function(list) for index = #list, 1, -1 do if list[index].Dead then table.remove(list, index) end end end" },
	{ "removing in a counted loop", "return function(list) for index = 1, #list do if list[index].Dead then table.remove(list, index) end end end", "Removing while counting up", 1,
		"return function(list) for index = 1, #list do if list[index].Dead then table.remove(list, index); break end end end" },
	{ "a function nothing calls", "local function farm() print(1) end\nlocal function other() print(2) end\nother()", "`farm` is never called", 1, "local function farm() print(1) end\nfarm()" },
	{ "a loop that blocks the rest", "local count = 0\nwhile true do count = count + 1; task.wait(1) end\nprint(count)", "This loop never ends, so nothing written after it runs", 2, "local count = 0\ntask.spawn(function() while true do count = count + 1; task.wait(1) end end)\nprint(count)" },
	{ "a countdown without a step", "return function(list) for index = #list, 1 do print(list[index]) end end", "Counting down needs a step", 1, "return function(list) for index = #list, 1, -1 do print(list[index]) end end" },
	{ "two inequalities joined with or", 'return function(item) if item.Name ~= "A" or item.Name ~= "B" then return item end return nil end', "is always true. Use `and`", 1, 'return function(item) if item.Name ~= "A" and item.Name ~= "B" then return item end return nil end' },
	{ "two equalities joined with and", 'return function(item) if item.Name == "A" and item.Name == "B" then return item end return nil end', "is never true. Use `or`", 1, 'return function(item) if item.Name == "A" or item.Name == "B" then return item end return nil end' },
	{ "a CFrame given to MoveTo", "return function(humanoid, part) humanoid:MoveTo(part.CFrame) end", "MoveTo needs a Vector3", 1, "return function(humanoid, part) humanoid:MoveTo(part.Position) end" },
	{ "a Vector3 given to PivotTo", "return function(model, part) model:PivotTo(part.Position) end", "PivotTo needs a CFrame", 1, "return function(model, part) model:PivotTo(part.CFrame) end" },
	{ "a loop over an Instance", "return function() for _, enemy in pairs(workspace.Enemies) do print(enemy.Name) end end", "Loop over `workspace.Enemies:GetChildren()`", 1, "return function() for _, enemy in pairs(workspace.Enemies:GetChildren()) do print(enemy.Name) end end" },
	{ "a loop over a service", "local Players = game:GetService(\"Players\")\nfor _, player in Players do print(player.Name) end", "Loop over `Players:GetChildren()`", 2, "local Players = game:GetService(\"Players\")\nfor _, player in Players:GetPlayers() do print(player.Name) end" },
	{ "a library that was loaded and never called", "local UI = loadstring(game:HttpGet(\"https://example.com/ui.lua\"))\nlocal window = UI:CreateWindow({ Id = \"a\", Name = \"A\" })\nreturn window", "`UI` is the loaded function", 1, "local UI = loadstring(game:HttpGet(\"https://example.com/ui.lua\"))()\nlocal window = UI:CreateWindow({ Id = \"a\", Name = \"A\" })\nreturn window" },
	{ "a control used as its value", "local farm = section:Toggle({ Id = \"farm\", Text = \"Farm\" })\nsection:Button({ Id = \"go\", Text = \"Go\", Callback = function() if farm then say(\"on\") end end })", "`farm` is the control itself", 2, "local farm = section:Toggle({ Id = \"farm\", Text = \"Farm\" })\nsection:Button({ Id = \"go\", Text = \"Go\", Callback = function() if farm:Get() then say(\"on\") end end })", lasting = true },
	{ "a control compared with true", "local farm = section:Toggle({ Id = \"farm\", Text = \"Farm\" })\nsection:Button({ Id = \"go\", Text = \"Go\", Callback = function() if farm == true then say(\"on\") end end })", "`farm` is the control itself", 2, "local farm = section:Toggle({ Id = \"farm\", Text = \"Farm\" })\nsection:Button({ Id = \"go\", Text = \"Go\", Callback = function() if farm:Get() == true then say(\"on\") end end })", lasting = true },
	{ "a slider compared as if it were a number", "local range = section:Slider({ Id = \"range\", Text = \"Range\", Min = 1, Max = 9 })\nsection:Button({ Id = \"go\", Text = \"Go\", Callback = function() if #workspace:GetChildren() > range then say(\"many\") end end })", "`range` is the control itself", 2, "local range = section:Slider({ Id = \"range\", Text = \"Range\", Min = 1, Max = 9 })\nsection:Button({ Id = \"go\", Text = \"Go\", Callback = function() if #workspace:GetChildren() > range:Get() then say(\"many\") end end })", lasting = true },
	{ "a hook that waits", "local original\noriginal = hookmetamethod(game, \"__namecall\", function(self, ...) task.wait(); return original(self, ...) end)", "A hook must not wait", 2,
		"local original\noriginal = hookmetamethod(game, \"__namecall\", function(self, ...) return original(self, ...) end)" },
	{ "a hook that drops the original", "hookmetamethod(game, \"__namecall\", function(self, ...) return nil end)", "never calls the original", 1,
		"local original\noriginal = hookmetamethod(game, \"__namecall\", newcclosure(function(self, ...) return original(self, ...) end))" },
	{ "a body kept from the start", 'local character = player.Character or player.CharacterAdded:Wait()\nlocal root = character:WaitForChild("HumanoidRootPart", 10)\nwindow:Give(RunService.Heartbeat:Connect(function() say(tostring(root.Position)) end))',
		"`root` are looked up once and still point at the old body", 2, 'window:Give(RunService.Heartbeat:Connect(function()\n\tlocal character = player.Character\n\tlocal root = character and character:FindFirstChild("HumanoidRootPart")\n\tif root then say(tostring(root.Position)) end\nend))', lasting = true },
	{ "a remote on every frame", "window:Give(RunService.Heartbeat:Connect(function() remote:FireServer(); say(\"Hitting\") end))", "FireServer runs on every frame", 1,
		"local last = 0\nwindow:Give(RunService.Heartbeat:Connect(function()\n\tif os.clock() - last < 0.5 then return end\n\tlast = os.clock(); remote:FireServer(); say(\"Hitting\")\nend))", lasting = true },
	{ "a scan of the world on every frame", "window:Give(RunService.Heartbeat:Connect(function() for _, item in ipairs(workspace:GetDescendants()) do say(item.Name) end end))", "GetDescendants runs on every frame", 1,
		"local passed = 0\nwindow:Give(RunService.Heartbeat:Connect(function(delta)\n\tpassed = passed + delta\n\tif passed < 5 then return end\n\tpassed = 0\n\tfor _, item in ipairs(workspace:GetDescendants()) do say(item.Name) end\nend))", lasting = true },
	{ "a frame handler that waits", "window:Give(RunService.Heartbeat:Connect(function() say(\"a\"); task.wait(1); say(\"b\") end))", "This handler waits", 1,
		"local busy = false\nwindow:Give(RunService.Heartbeat:Connect(function()\n\tif busy then return end\n\tbusy = true; say(\"a\"); task.wait(1); say(\"b\"); busy = false\nend))", lasting = true },
	{ "a connection that outlives the window", 'Players.PlayerAdded:Connect(function(other) say(other.Name) end)', "Wrap it: `window:Give(signal:Connect(...))`", 1, "window:Give(Players.PlayerAdded:Connect(function(other) say(other.Name) end))", lasting = true },
	{ "a connection nothing hands over", 'local link = Players.PlayerAdded:Connect(function(other) say(other.Name) end)\nif not link.Connected then say("Off") end', "Closing the window leaves this connection running", 1,
		'local link = Players.PlayerAdded:Connect(function(other) say(other.Name) end)\nwindow:OnDestroy(function() link:Disconnect() end)', lasting = true },
	{ "a connection on every pass", "window:Give(RunService.Heartbeat:Connect(function() workspace.ChildAdded:Connect(function(item) say(item.Name) end) end))", "adds another connection on every pass", 1,
		"window:Give(workspace.ChildAdded:Connect(function(item) say(item.Name) end))", lasting = true },
	{ "a failure nobody sees", "section:Button({ Id = \"hit\", Text = \"Hit\", Callback = function() pcall(function() remote:FireServer() end) end })", "A failure here is thrown away", 1,
		"section:Button({ Id = \"hit\", Text = \"Hit\", Callback = function()\n\tlocal ok, why = pcall(function() remote:FireServer() end)\n\tsay(ok and \"Hit\" or tostring(why))\nend })", lasting = true },
	{ "a lookup used straight away", 'section:Button({ Id = "read", Text = "Read", Callback = function() say(workspace:FindFirstChild("Boss").Name) end })', "FindFirstChild can return nil and this uses it straight away", 1,
		'section:Button({ Id = "read", Text = "Read", Callback = function()\n\tlocal boss = workspace:FindFirstChild("Boss")\n\tsay(boss and boss.Name or "No boss")\nend })', lasting = true },
	{ "a lookup kept and never checked", 'section:Button({ Id = "read", Text = "Read", Callback = function()\n\tlocal boss = workspace:FindFirstChild("Boss")\n\tsay(boss.Name)\nend })', "`boss` can be nil and nothing checks it", 3,
		'section:Button({ Id = "read", Text = "Read", Callback = function()\n\tif workspace:FindFirstChild("Boss") then say(workspace:FindFirstChild("Boss").Name) end\nend })', lasting = true },
	{ "a Humanoid taken for granted", 'section:Button({ Id = "read", Text = "Read", Callback = function()\n\tfor _, enemy in ipairs(workspace:GetChildren()) do say(tostring(enemy.Humanoid.Health)) end\nend })', "`.Humanoid` raises an error on the first object", 2,
		'section:Button({ Id = "read", Text = "Read", Callback = function()\n\tfor _, enemy in ipairs(workspace:GetChildren()) do\n\t\tif enemy:FindFirstChild("Humanoid") then say(tostring(enemy.Humanoid.Health)) end\n\tend\nend })', lasting = true },
	{ "a character taken for granted", 'section:Button({ Id = "read", Text = "Read", Callback = function() say(player.Character.Name) end })', "Character is nil during a respawn", 1,
		'section:Button({ Id = "read", Text = "Read", Callback = function()\n\tif player.Character then say(player.Character.Name) end\nend })', lasting = true },
	{ "a loop that run_luau ends", "task.spawn(function() while task.wait(1) do say(\"a\"); say(\"b\") end end)", "run_luau ends this loop at its timeout", 1,
		"local last = 0\nwindow:Give(RunService.Heartbeat:Connect(function()\n\tif os.clock() - last < 1 then return end\n\tlast = os.clock(); say(\"a\"); say(\"b\")\nend))", lasting = true },
	{ "a control nothing reads", 'section:Slider({ Id = "range", Text = "Range", Min = 1, Max = 9, Default = 5 })', "Nothing reads the Slider `range`", 1,
		'local range = section:Slider({ Id = "range", Text = "Range", Min = 1, Max = 9, Default = 5 })\nsection:Button({ Id = "go", Text = "Go", Callback = function() say(tostring(range:Get())) end })', lasting = true },
	{ "a range nothing reads", 'section:RangeSlider({ Id = "levels", Text = "Levels", Min = 1, Max = 90 })', "Nothing reads the RangeSlider `levels`", 1,
		'section:RangeSlider({ Id = "levels", Text = "Levels", Min = 1, Max = 90, Callback = function(range) say(tostring(range[1])) end })', lasting = true },
	{ "a player list used as the chosen player", 'local who = section:PlayerDropdown({ Id = "who", Text = "Player" })\nsection:Button({ Id = "go", Text = "Go", Callback = function() if who == "" then say("Nobody") end end })', "`who` is the control itself", 2,
		'local who = section:PlayerDropdown({ Id = "who", Text = "Player" })\nsection:Button({ Id = "go", Text = "Go", Callback = function() if who:Get() == "" then say("Nobody") end end })', lasting = true },
	{ "an endless wait for a wrong name", 'local boss = workspace:WaitForChild("Boss")\nsay(boss.Name)', "WaitForChild without a timeout", 1, 'local boss = workspace:WaitForChild("Boss", 10)\nif boss then say(boss.Name) end', lasting = true },
	{ "the old waiting functions", "window:Give(RunService.Heartbeat:Connect(function() say(\"a\") end))\nspawn(function() say(\"b\") end)", "Use task.wait, task.spawn and task.delay", 2, "window:Give(RunService.Heartbeat:Connect(function() say(\"a\") end))\ntask.spawn(function() say(\"b\") end)", lasting = true },
	{ "a message nobody reads", "window:Give(RunService.Heartbeat:Connect(function() say(\"a\"); warn(\"broken\") end))", "print and warn reach nobody", 1, "window:Give(RunService.Heartbeat:Connect(function() say(\"broken\") end))", lasting = true },
	{ "two loops that place the character",
		"local function body() return player.Character and player.Character:FindFirstChild(\"HumanoidRootPart\") end\ntask.spawn(function() while true do local root = body(); if root then root.CFrame = CFrame.new(0, 5, 0) end; task.wait(1) end end)\nwindow:Give(RunService.Heartbeat:Connect(function() local root = body(); if root then root.CFrame = CFrame.new(0, 9, 0) end end))",
		"2 loops running side by side place the character", 2,
		"local function body() return player.Character and player.Character:FindFirstChild(\"HumanoidRootPart\") end\nlocal function place(at) local root = body(); if root then root.CFrame = CFrame.new(at) end end\nwindow:Give(RunService.Heartbeat:Connect(function() place(Vector3.new(0, 5, 0)); say(\"Moving\") end))", lasting = true },
	{ "copies of a slow task", "local last = 0\nlocal function sweep() for _, part in ipairs(workspace:GetChildren()) do say(part.Name); task.wait(1) end end\nwindow:Give(RunService.Heartbeat:Connect(function()\n\tif os.clock() - last < 1 then return end\n\tlast = os.clock()\n\ttask.spawn(sweep)\nend))",
		"This starts another copy while the earlier one may still be running", 6,
		"local last, busy = 0, false\nlocal function sweep() for _, part in ipairs(workspace:GetChildren()) do say(part.Name); task.wait(1) end; busy = false end\nwindow:Give(RunService.Heartbeat:Connect(function()\n\tif busy or os.clock() - last < 1 then return end\n\tlast = os.clock()\n\tbusy = true\n\ttask.spawn(sweep)\nend))", lasting = true },
}
for _, case in ipairs(cases) do
	local rule, faulty, words, line, correct = case[1], case[2], case[3], case[4], case[5]
	local offset = case.lasting and before or 0
	local head = case.lasting and HEAD or ""
	assert(reader.read(head .. faulty), rule .. ": the faulty sample must be readable")
	assert(reader.read(head .. correct), rule .. ": the correct sample must be readable")
	local found
	local list = notes(head .. faulty)
	for _, item in ipairs(list) do
		if item.text:find(words, 1, true) then
			for _, at in ipairs(item.lines) do found = found or at == line + offset end
		end
	end
	check("catches " .. rule, found, "got " .. lines(list))
	local quiet = notes(head .. correct)
	check("leaves alone the fix for " .. rule, #quiet == 0, lines(quiet))
end

-- A window that never says anything.
local silent = [[
local RunService = game:GetService("RunService")
local UI = loadstring(game:HttpGet("https://example.com/ui.lua"))()
local window = UI:CreateWindow({ Id = "sample", Title = "Sample" })
local spot = 0
window:Give(RunService.Heartbeat:Connect(function() spot = spot + 1 end))
return spot
]]
check("catches a window that shows nothing", lines(notes(silent)):find("Nothing in the window says", 1, true))
for call, shown in pairs({ ["Stats({ Id = 'out', Items = { { Id = 'spot', Text = 'Spot', Value = 0 } } })"] = "out:SetStat('spot', spot)", ["Log({ Id = 'out' })"] = "out:Write(tostring(spot))",
	["Chart({ Id = 'out' })"] = "out:Push(spot)", ["Table({ Id = 'out', Columns = { { Id = 'spot', Title = 'Spot' } } })"] = "out:SetRows({ { Id = '1', spot = spot } })" }) do
	local spoken = silent:gsub("local spot = 0", function() return "local out = window:Tab('Main'):Section('Main'):" .. call .. "\nlocal spot = 0" end):gsub("spot = spot %+ 1", "%0; " .. shown:gsub("%%", "%%%%"))
	check("knows that " .. shown .. " tells the user", #notes(spoken) == 0, lines(notes(spoken)))
end

-- Ordinary spellings that only look unusual.
local fine = {
	["a feature test for an executor function"] = "local setter = setclipboard or toclipboard\nif setter then setter('x') end\nif syn and syn.request then syn.request({}) end",
	["a name made by code loaded at run time"] = "loadstring(game:HttpGet('https://example.com/lib.lua'))()\nLibrary.start()",
	["a global shared through getgenv"] = "getgenv().Farm = { on = true }\nprint(Farm.on)",
	["a global the script assigns"] = "counter = 0\nlocal function add() counter = counter + 1 end\nadd()",
	["types, casts and interpolation"] = "--!strict\ntype Item = { name: string, price: number? }\nlocal function show(item: Item): string return `{item.name}: {if item.price then item.price else \"free\"}` end\nlocal total: number = (1 :: any) + 2\ntotal += 1\nprint(show({ name = \"a\" } :: Item), total // 2)",
	["a counter loop with a break"] = "local tries = 0\nwhile true do tries = tries + 1; if tries > 5 then break end end",
	["a bounded wait"] = "local started = os.clock()\nrepeat task.wait() until workspace:FindFirstChild('Map') or os.clock() - started > 5",
	["a loop flag cleared by a callback"] = "local alive = true\nworkspace.Destroying:Connect(function() alive = false end)\nwhile alive do print(1); task.wait(1) end",
	["a module of functions"] = "local Module = {}\nfunction Module.start() Module.stop() end\nfunction Module.stop() print(1) end\nreturn Module",
	["a class with its own Destroy and Connect"] = "local Signal = {}\nSignal.__index = Signal\nfunction Signal.new() return setmetatable({ list = {} }, Signal) end\nfunction Signal:Connect(fn) table.insert(self.list, fn) end\nfunction Signal:Destroy() table.clear(self.list) end\nlocal made = Signal.new()\nmade:Connect(print)\nmade:Destroy()",
	["recursion and mutual recursion"] = "local even\nlocal function odd(n) if n == 0 then return false end return even(n - 1) end\nfunction even(n) if n == 0 then return true end return odd(n - 1) end\nprint(odd(3))",
	["removing the item that was looked for"] = "return function(list, wanted) for index, item in ipairs(list) do if item == wanted then table.remove(list, index) end end end",
	["a return that ends the script early"] = "local function stop() print('stopped') end\nif not workspace:FindFirstChild('Map') then return stop() end\nprint('map')",
	["the documented hook"] = "local original\noriginal = hookmetamethod(game, '__namecall', newcclosure(function(self, ...)\n\tif not checkcaller() and getnamecallmethod() == 'FireServer' then print(self) end\n\treturn original(self, ...)\nend))",
	["shadowing with the same library"] = "local task, table = task, table\ntask.wait(1)\ntable.insert({}, 1)",
	["a semicolon style one-off"] = "local part = workspace.Part; local before = part.Transparency; part.Transparency = 1; return before, part.Transparency",
	["a framework's own functions called with a dot"] = "local Knit = require(game:GetService('ReplicatedStorage').Packages.Knit)\nlocal points = Knit.GetService('PointsService')\nprint(points, Knit.GetPlayers())",
	["a table of the script that keeps a place"] = "local saved = {}\nsaved.Position = workspace.Part.CFrame\nsaved.CFrame = workspace.Part.Position\nreturn saved",
	["values of a module and attributes in a loop"] = "for name, value in pairs(require(workspace.Config)) do print(name, value) end\nfor name, value in pairs(workspace.Part:GetAttributes()) do print(name, value) end",
	["a control that may not exist yet"] = HEAD .. "local farm\nlocal function off() if farm then farm:Set(false) end end\nfarm = section:Toggle({ Id = 'farm', Text = 'Farm', Callback = function(on) say(tostring(on)) end })\nsection:Button({ Id = 'off', Text = 'Off', Callback = off })",
	["a wait for the character that says so"] = HEAD .. "local function start() while not player.Character do say('Waiting for your character'); task.wait(0.2) end; say('Ready') end\nstart()",
	["a loop the library runs later"] = HEAD .. "window:Delay(2, function() while window:Alive() do say('Alive'); task.wait(1) end end)",
	["one question asked twice"] = "return function(next) return next() == 'a' and next() == 'b' end",
	["a value returned as true"] = "return function(value) return value or true end",
	["game data that names a key as text"] = "return function(skill) return skill.KeyCode == 'E', skill.Material == 'Iron' end",
	["a queue position plus one"] = "return function(entry) return entry.Position + 1 end",
	["a function replaced on purpose"] = "local module = require(workspace.Module)\nhookfunction(module.Cooldown, function() return 0 end)",
	["a loop that a cancelled task ends"] = "local running\nreturn function(on)\n\tif running then task.cancel(running); running = nil end\n\tif on then running = task.spawn(function() while on do print(1); task.wait(1) end end) end\nend",
	["a helper that checks the enemy first"] = HEAD .. "local function alive(enemy) local humanoid = enemy:FindFirstChildOfClass('Humanoid'); return humanoid ~= nil and humanoid.Health > 0 end\nsection:Button({ Id = 'read', Text = 'Read', Callback = function()\n\tfor _, enemy in ipairs(workspace:GetChildren()) do if alive(enemy) then say(tostring(enemy.Humanoid.Health)) end end\nend })",
	["a lookup checked by a helper"] = HEAD .. "local function ready(item) return item ~= nil and item.Parent ~= nil end\nsection:Button({ Id = 'read', Text = 'Read', Callback = function()\n\tlocal boss = workspace:FindFirstChild('Boss')\n\tif ready(boss) then say(boss.Name) end\nend })",
	["a bounded wait before the window is ready"] = HEAD .. "while not game:IsLoaded() do task.wait() end\nwhile true do if workspace:FindFirstChild('Map') then break end; say('Waiting'); task.wait(0.5) end\nsay('Ready')",
	["a short retry inside a button"] = HEAD .. "section:Button({ Id = 'try', Text = 'Try', Callback = function()\n\tlocal left = 5\n\twhile left > 0 do left = left - 1; say(tostring(left)); task.wait(1) end\nend })",
	["a connection list closed with the window"] = HEAD .. "local links = {}\nlinks[1] = Players.PlayerAdded:Connect(function(other) say(other.Name) end)\nwindow:Give(function() for _, link in ipairs(links) do link:Disconnect() end end)",
	["not with a comparison to a boolean"] = "return function(a) return not a == true end",
	["the question whether two controls are the same"] = HEAD .. 'local farm = section:Toggle({ Id = "farm", Text = "Farm", Callback = function(on) say(tostring(on)) end })\nsection:Button({ Id = "same", Text = "Same", Callback = function() if window:Get("farm") == farm then say("same") end end })',
	["a value read by its Id"] = HEAD .. 'section:Toggle({ Id = "farm", Text = "Farm", Default = false })\nwindow:Give(RunService.Heartbeat:Connect(function() say(window:Get("farm"):Get() and "On" or "Off") end))',
	["switches that only decide what else applies"] = HEAD .. "section:Toggle({ Id = 'more', Text = 'More' })\nsection:Dropdown({ Id = 'mode', Text = 'Mode', Options = { 'A', 'B' } })\nlocal both = { 'more', { Id = 'mode', Value = 'B' } }\nsection:Slider({ Id = 'speed', Text = 'Speed', Min = 1, Max = 9, DependsOn = both, Callback = function(value) say(tostring(value)) end })",
	["a key that flips a switch"] = HEAD .. "section:Toggle({ Id = 'farm', Text = 'Farm', Callback = function(on) say(tostring(on)) end })\nsection:Keybind({ Id = 'farm-key', Text = 'Farm key', Toggles = 'farm' })",
	["a list that names itself"] = HEAD .. "section:Toggle({ Id = 'more', Text = 'More', Callback = function(on) say(tostring(on)) end })\nlocal rules\nrules = { 'more', rules }\nsection:Label({ Id = 'note', Text = 'Note', DependsOn = rules })",
	["constants"] = "const limit = 5\nconst a, b: number = 1, 2\nconst function add(x) return x + limit end\nlocal const = 3\nconst = add(const)\nprint(const, a, b)",
	["functions over types"] = "type function wrap(inner) return types.optional(inner) end\nexport type function keep(inner) return inner end\ntype Maybe = wrap<number>\nlocal value: Maybe = 1\nprint(value)",
	["types given to a call"] = "local function first<T>(list: { T }): T return list[1] end\nlocal box = { get = function(self, value) return value end }\nprint(first<<number>>({ 1 }), first<<{ number }>>({ { 1 } }), box:get<<string>>('a'), 1 < 2)",
	["a subscriber added to a control"] = HEAD .. "local farm = section:Toggle({ Id = 'farm', Text = 'Farm' })\nfarm:OnChanged(function(on) say(tostring(on)) end)\nwindow:OnTabChanged(function() say('Tab') end)",
	["cleanup that ignores failures"] = HEAD .. 'local link = Players.PlayerAdded:Connect(function(other) say(other.Name) end)\nwindow:OnDestroy(function() pcall(function() link:Disconnect() end) end)',
}
for label, source in pairs(fine) do
	assert(reader.read(source), label .. ": the sample must be readable")
	local list = notes(source)
	check("stays silent about " .. label, #list == 0, lines(list))
end

-- What the reader cannot follow gets no opinion, and nothing raises an error.
for _, source in ipairs({ "", "local = 1", "while true do", "x = = 2", "return `{", "return [[", "'", "local a <const = 1", ("("):rep(500), "\0\1\2", "local x = 1 goto done ::done::" }) do
	check("gives no notes for unreadable source", reader.read(source) == nil and #notes(source) == 0 or source == "")
end
local long = {}
for index = 1, 12000 do long[index] = "local v" .. index .. " = missing" .. index .. "(1)" end
check("gives no notes for source beyond its limit", reader.read(table.concat(long, "\n")) == nil)
check("every prefix of a real script is safe to read", (function()
	local source = read("ui-lib/examples/workspace.lua")
	for last = 1, #source, 37 do notes(source:sub(1, last)) end
	return true
end)())

-- Its own published examples and every script of this project.
local paths = require("source_files")("src", "ui-lib/src", "ui-lib/examples", "examples/embedding")
local globals = setmetatable({}, { __index = function() return true end })
local read_, wrong = 0, {}
for _, path in ipairs(paths) do
	local source = read(path)
	if #source <= reader.MAX_BYTES then
		assert(reader.read(source), path .. " must be readable")
		read_ = read_ + 1
		for _, item in ipairs(review.review(source, function() return globals end)) do
			-- The gallery and profile examples show controls without a use for them.
			if not (path:find("ui%-lib/examples/") and item.text:find("^Nothing reads the")) then wrong[#wrong + 1] = path .. ":" .. item.lines[1] .. " " .. item.text end
		end
	end
end
check("reads this project's " .. read_ .. " sources and finds nothing to correct", read_ > 380 and #wrong == 0, table.concat(wrong, "\n"))

-- As text for a tool result.
client.fn.loadstring = nil
local text, count = review.text("return missing(1)", nil)
check("without a compiler nothing is said about names", text == "" and count == 0)
client.fn.loadstring = h.sandbox.loadstring
text, count = review.text("return missing(1)", nil)
check("the client is asked which names it has", count == 1 and text:find("- line 1: `missing` is not defined", 1, true), text)
check("notes are introduced as advice that blocks nothing", text:find("advice only, nothing is blocked", 1, true))
check("the client's own names are known", select(2, review.text("return identifyexecutor(), game.Name, task.wait", nil)) == 0)
local many = {}
for index = 1, 14 do many[index] = "missing" .. index .. "()" end
text, count = review.text(table.concat(many, "\n"), nil)
local _, rows = text:gsub("\n", "")
check("a long list is cut to the first notes", count == 14 and rows == review.SHOWN + 1 and text:find("6 more", 1, true), text)
local source = {}
for index = 1, 1500 do source[index] = "missing" .. index .. "(1)" end
source = table.concat(source, "\n")
local whole, stopped
h.sched.spawn(function() whole = { review.text(source, { aborted = function() return false end }) } end)
h.sched.spawn(function() stopped = { review.text(source, { aborted = function() return true end }) } end)
h.sched.advance(2)
check("a long source is read across frames", whole and whole[2] == 1500)
check("a stopped session gets no notes", stopped and stopped[1] == nil and stopped[2] == nil)
for _, broken in ipairs({ "for i = 1 do print(i) end", "for i, v = 1, 2 do print(i) end", "for i = 1, 2, 3, 4 do print(i) end" }) do
	local ok, notes = pcall(review.review, broken)
	check("a counting loop that does not compile is left to the compiler", ok and #notes == 0, broken)
end
print(string.format("script review: %d checks passed", passed))
