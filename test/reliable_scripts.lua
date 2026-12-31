-- The guide hands agents real scripts: a survey, a skeleton, recipes and a way to drive the
-- result. Every one of them runs here in a small world, compiles and gets no fault notes.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local passed = 0
local function check(label, value, detail)
	if not value then error(label .. (detail and ("\n" .. tostring(detail)) or ""), 0) end
	passed = passed + 1
	print("ok " .. label)
end
local function read(path)
	local file = assert(io.open(path, "rb")); local value = file:read("*a"); file:close(); return value
end
local LIBRARY = read("dist/uai-ui.lua")
local URL = "https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"
local guide = "\n" .. read("docs/SCRIPT_DEVELOPMENT.md"):gsub("\r\n", "\n") .. "\n## "
local sections, blocks = {}, {}
for _, title in ipairs({ "Learning a game", "Reliable scripts", "Script recipes", "Script review" }) do
	local section = assert(guide:match("\n## " .. title .. "\n(.-)\n## "), "the guide needs the section " .. title)
	sections[title] = section
	local position, heading = 1, ""
	while true do
		local from, to, name = section:find("\n### ([^\n]+)\n", position)
		local start, stop, source = section:find("\n```lua\n(.-)\n```", position)
		if from and (not start or from < start) then heading, position = name, to
		elseif start then blocks[#blocks + 1] = { section = title, heading = heading, source = source .. "\n" }; position = stop
		else break end
	end
end
local function block(heading, index)
	for _, item in ipairs(blocks) do
		if item.heading == heading then
			index = (index or 1) - 1
			if index == 0 then item.used = true; return item.source end
		end
	end
	error("the guide has no script under " .. heading)
end
local SKELETON = block("Skeleton")
local BASE, SELF_CHECK = SKELETON:match("^(.-)(\n%-%- 9%. CHECK.*)$")
assert(BASE, "the skeleton needs its last part")

-- The project's own reviewer, asked about a finished script.
local function modules(h)
	local list = {}
	local env = { require = function(id)
		if id == "runtime/caps" then return { fn = { loadstring = h.sandbox.loadstring } } end
		if not list[id] then list[id] = setfenv(assert(loadfile("src/" .. id .. ".lua")), setmetatable({ task = h.sched.api }, { __index = _G }))()(list.env) end
		return list[id]
	end }
	list.env = env
	return env
end

local function world(harness)
	local w = harness or envMock.new()
	local h, Instance, Vector3, CFrame = w, w.sandbox.Instance, w.sandbox.Vector3, w.sandbox.CFrame
	h.sandbox.os = setmetatable({ clock = function() return h.sched.now end }, { __index = os })
	h.sandbox.table = setmetatable({ pack = function(...) return { n = select("#", ...), ... } end, unpack = unpack }, { __index = table })
	h.sandbox.game.HttpGet = function(_, url) assert(url == URL, "unexpected download"); return LIBRARY end
	w.workspace, w.player = h.services.Workspace, h.services.Players.LocalPlayer
	w.storage = h.services.ReplicatedStorage
	w.player.Character:Destroy(); rawset(w.player.PlayerGui, "__class", "PlayerGui")
	function w.part(name, parent, x)
		local part = Instance.new("Part"); part.Name = name
		part:GetPropertyChangedSignal("CFrame"):Connect(function() part.Position = part.CFrame.Position end)
		part.CFrame = CFrame.new(x, 0, 0); part.Parent = parent
		return part
	end
	function w.being(name, parent, x)
		local model = Instance.new("Model"); model.Name = name
		local root = w.part("HumanoidRootPart", model, x)
		local humanoid = Instance.new("Humanoid"); humanoid.Health, humanoid.MaxHealth, humanoid.WalkSpeed = 100, 100, 16; humanoid.Parent = model
		model.Parent = parent
		return model, humanoid, root
	end
	function w.make(class, name, parent)
		local item = Instance.new(class); item.Name = name; item.Parent = parent
		return item
	end
	function w.tool(name, parent)
		local tool = w.make("Tool", name, parent)
		w.swings = 0
		tool.Activate = function()
			w.swings = w.swings + 1
			if w.victim then w.victim.Health = math.max(0, w.victim.Health - (w.damage or 0)) end
		end
		return tool
	end
	w.enemies, w.drops = w.make("Folder", "Enemies", w.workspace), w.make("Folder", "Drops", w.workspace)
	w.character, w.humanoid, w.root = w.being("Hero", w.workspace, 0)
	w.player.Character = w.character
	w.blade = w.tool("Blade", w.character)
	function w.beat(seconds)
		for _ = 1, math.ceil(seconds / 0.1) do
			h.services.RunService.Stepped:Fire(h.sched.now, 0.1)
			h.services.RunService.RenderStepped:Fire(0.1)
			h.services.RunService.Heartbeat:Fire(0.1)
			h.sched.advance(0.1)
		end
	end
	function w.run(source, name) return assert(h.sandbox.loadstring(source, "@" .. (name or "script")))() end
	-- Runs on its own thread, the way run_luau does, so it may wait.
	function w.start(source, seconds, name)
		local out
		h.sched.spawn(function() out = { w.run(source, name) } end)
		w.beat(seconds)
		assert(out, "the script did not finish: " .. table.concat((function() local list = {}; for _, item in ipairs(h.errors()) do list[#list + 1] = item.message end; return list end)(), "\n"))
		return unpack(out)
	end
	-- The skeleton with a recipe built in, handing back the parts a check wants to call.
	function w.build(facts, recipes, parts)
		local source = BASE .. "\n" .. facts .. "\n" .. table.concat(recipes, "\n") .. "\nreturn " .. parts .. "\n"
		local text, count = modules(h).require("runtime/script_review").text(source)
		check("a script with this part gets no fault notes", count == 0, text)
		return w.run(source, "recipe")
	end
	function w.UI() w.library = w.library or assert(h.sandbox.loadstring(LIBRARY, "@ui"))(); return w.library end
	function w.window() return assert(w.UI():GetWindow("enemy-farm")) end
	function w.set(id, value) w.window():Get(id):Set(value) end
	function w.shown(key)
		for _, item in ipairs(w.window():Get("status"):Get()) do if item.Key == key then return item.Value end end
	end
	return w
end

-- Compiling: the client's own dialect and nothing this client does not have.
check("the four sections hold their scripts", #blocks >= 22, #blocks)
do
	local w = world()
	for _, item in ipairs(blocks) do
		local ok, why = w.sandbox.loadstring(item.source, "@guide")
		check("compiles: " .. item.section .. " / " .. item.heading, ok, why)
	end
	-- Whole scripts are judged as they stand; recipes are judged inside the skeleton below.
	local reviewer = modules(w).require("runtime/script_review")
	for _, source in ipairs({ SKELETON, block("Survey"), block("Do it once and see what changed"), block("Drive it from a second run"), block("One change, once") }) do
		local text, count = reviewer.text(source)
		check("a whole script of the guide gets no fault notes", count == 0, text)
	end
end

-- The skeleton.
do
	local w = world()
	local near, victim = w.being("Bandit", w.enemies, 20)
	w.being("Far bandit", w.enemies, 5000)
	local result = w.run(SKELETON, "skeleton")
	check("setup returns at once with everything off", result.ready and result.character and result.enemies == 2 and result.drops == 0 and result.enemyInRange == true)
	w.victim, w.damage = victim, 10
	w.beat(1)
	check("nothing acts before a switch is on", w.swings == 0 and w.shown("Doing") == "Off")
	w.set("farm", true); w.beat(1)
	check("the switch starts the fight with the enemy in range", w.swings > 0 and victim.Health < 100 and w.shown("Doing") == "Fighting Bandit")
	w.beat(5)
	check("a defeated enemy is counted once", victim.Health == 0 and w.shown("Defeated") == "1", w.shown("Defeated"))
	check("an enemy out of range is left alone", w.shown("Doing") == "Nothing in range")
	near:Destroy()

	w.damage = 0
	w.being("Statue", w.enemies, 30); w.beat(3)
	check("an enemy that takes no damage becomes the target", w.shown("Doing") == "Fighting Statue")
	w.beat(12)
	check("and is given up when nothing changes", w.shown("Doing") == "Nothing in range" and w.shown("Defeated") == "1", w.shown("Doing"))
	w.beat(30)
	check("for a while only", w.shown("Doing") == "Fighting Statue", w.shown("Doing"))
	w.enemies:FindFirstChild("Statue"):Destroy()

	-- Two features that both want the character.
	local _, thug = w.being("Thug", w.enemies, 25)
	w.victim, w.damage = thug, 0.5
	w.beat(1)
	check("the fight goes on with the next enemy", w.shown("Doing") == "Fighting Thug", w.shown("Doing"))
	w.set("collect", true); w.beat(1)
	check("a feature with nothing to do leaves the step to the next one", w.shown("Doing") == "Fighting Thug")
	local gem = w.part("Gem", w.drops, 60); w.beat(1)
	local swings = w.swings
	check("the more important feature takes the character", w.shown("Doing") == "Collecting Gem" and w.root.Position.X == 60, w.shown("Doing"))
	w.beat(0.5)
	check("and the other one rests meanwhile", w.swings == swings)
	gem.Parent = nil; w.beat(1)
	check("a collected drop is counted and the fight goes on", w.shown("Collected") == "1" and w.shown("Doing") == "Fighting Thug" and w.root.Position.X == 25)
	w.part("Stone", w.drops, 80); w.beat(5)
	check("a drop that stays there is left alone", w.shown("Doing") == "Fighting Thug" and w.shown("Collected") == "1", w.shown("Doing"))
	w.set("collect", false)

	w.blade.Parent = nil; w.beat(3)
	check("a failure is shown to the user", w.shown("Problem") == "Fight: No tool to attack with", w.shown("Problem"))
	local backpack = w.make("Backpack", "Backpack", w.player)
	w.blade.Parent = backpack
	w.humanoid.EquipTool = function(_, tool) tool.Parent = w.character end
	w.beat(8)
	check("a tool in the backpack is equipped and the failure clears", w.blade.Parent == w.character and w.shown("Problem") == "None", w.shown("Problem"))

	w.player.Character = nil; w.beat(2)
	check("a missing character is waited for", w.shown("Doing") == "Waiting for your character")
	w.character, w.humanoid, w.root = w.being("Hero", w.workspace, 0)
	w.player.Character = w.character; w.blade.Parent = w.character
	local before = w.swings; w.beat(1)
	check("the next character carries on", w.swings > before and w.root.Position.X == 25)
	w.set("farm", false); w.beat(1); before = w.swings; w.beat(1)
	check("switching off stops it", w.swings == before and w.shown("Doing") == "Off")

	local old = w.window(); w.run(SKELETON, "skeleton")
	check("running it again replaces the window", not old.Alive and w.window().Alive and w.window() ~= old)
	w.set("farm", true); w.beat(0.5); w.window():Destroy(); before = w.swings; w.beat(1)
	check("closing the window ends every job", w.swings == before)
	check("a missing folder is named before anything is built", (function()
		w.enemies.Parent = nil
		local ok, why = pcall(w.run, SKELETON, "skeleton")
		return not ok and tostring(why):find("Workspace.Enemies is missing", 1, true) and w.UI():GetWindow("enemy-farm") == nil
	end)())
	check("the skeleton leaves no error behind", #w.errors() == 0, w.errors()[1] and w.errors()[1].message)
end

-- One broken feature. It says so under its own name, and the rest of the script keeps its pace.
local EXTRA = [[
local extra = setup:Toggle({ Id = "extra", Text = "Extra", Default = false })
table.insert(plans, 1, { name = "Extra", switch = extra, step = function()
	state.tried = (state.tried or 0) + 1
	if state.broken then error("this part broke", 0) end
	return nil
end })]]
do
	local w = world()
	local _, bandit = w.being("Bandit", w.enemies, 20)
	w.victim, w.damage = bandit, 0.01
	local state = w.build("", { EXTRA }, "state")
	w.set("farm", true); w.set("extra", true); w.beat(1)
	local before = w.swings; w.beat(20)
	local pace = w.swings - before
	check("a feature with nothing to do costs the fight nothing", pace >= 95 and w.shown("Doing") == "Fighting Bandit", pace)
	state.broken, state.tried, before = true, 0, w.swings; w.beat(20)
	check("a broken feature above the fight does not slow it", w.swings - before == pace, w.swings - before)
	check("the window shows the work and names what broke", w.shown("Doing") == "Fighting Bandit" and w.shown("Problem") == "Extra: this part broke", w.shown("Problem"))
	check("it is tried again, less and less often", state.tried >= 5 and state.tried <= 10, state.tried)
	state.broken = false; w.beat(6)
	check("once it works the problem is gone", w.shown("Problem") == "None" and w.shown("Doing") == "Fighting Bandit", w.shown("Problem"))
	state.tried = 0; w.beat(2)
	check("and it is asked on every step again", state.tried >= 9, state.tried)
	state.broken = true; w.beat(8)
	check("a new failure is shown again", w.shown("Problem") == "Extra: this part broke", w.shown("Problem"))
	w.set("farm", false); w.beat(1)
	check("alone it says that it will try again", w.shown("Doing") == "Trying again in a moment" and w.shown("Problem") == "Extra: this part broke", w.shown("Doing"))
	w.set("extra", false); w.beat(1)
	check("switched off, its problem goes with it", w.shown("Doing") == "Off" and w.shown("Problem") == "None", w.shown("Problem"))
	check("a broken feature leaves no error behind", #w.errors() == 0, w.errors()[1] and w.errors()[1].message)
end
do
	-- The other way round: the last feature is broken, and one above it gets something to do.
	local w = world()
	w.being("Bandit", w.enemies, 20)
	w.run(SKELETON, "skeleton")
	w.blade.Parent = nil
	w.set("farm", true); w.set("collect", true); w.beat(20)
	check("a broken last feature is named too", w.shown("Problem") == "Fight: No tool to attack with" and w.shown("Doing") == "Trying again in a moment", w.shown("Doing"))
	w.part("Gem", w.drops, 60); w.beat(0.4)
	check("and a drop is still collected at once", w.root.Position.X == 60, w.root.Position.X)
end
do
	-- A row without a name, and a job that fails beside the fight.
	local w = world()
	local _, bandit = w.being("Bandit", w.enemies, 20)
	w.victim, w.damage = bandit, 0.01
	local state = w.build("", { 'table.insert(plans, 1, { switch = collect, step = function() error("no name here", 0) end })',
		'jobs[#jobs + 1] = { name = "Shop", every = 1, run = function() if state.shut then error("closed", 0) end end }' }, "state")
	w.set("farm", true); w.beat(1)
	local before = w.swings; w.beat(10)
	local pace = w.swings - before
	w.set("collect", true); before = w.swings; w.beat(10)
	check("a row without a name still shows its reason", w.shown("Problem") == "Script: no name here" and w.swings - before == pace, w.shown("Problem"))
	w.set("collect", false); state.shut = true; before = w.swings; w.beat(10)
	check("a job that fails is named and the fight keeps its pace", w.shown("Problem") == "Shop: closed" and w.swings - before == pace, w.shown("Problem"))
	state.shut = false; w.beat(6)
	check("and its problem goes once it works", w.shown("Problem") == "None", w.shown("Problem"))
end

-- Learning a game: the survey and the before-and-after script.
do
	local w = world()
	local stats = w.make("Folder", "leaderstats", w.player)
	w.make("IntValue", "Level", stats).Value = 12
	w.make("IntValue", "Hidden", w.player.PlayerGui).Value = 1
	w.player:SetAttribute("Team", "Pirates")
	for index = 1, 4 do
		local enemy = w.being("Bandit", w.enemies, 10 * index)
		enemy:SetAttribute("Boss", index == 4)
		w.make("IntValue", "Rank", enemy).Value = 15
	end
	w.being("Seller", w.make("Folder", "People", w.workspace), 5)
	w.make("ProximityPrompt", "Talk", w.workspace.People.Seller).ActionText = "Trade"
	w.make("RemoteEvent", "Attack", w.storage); w.make("ModuleScript", "QuestConfig", w.storage); w.make("ModuleScript", "Signal", w.storage)
	local from = #w.console.out
	local result = w.run(block("Survey"), "survey")
	local text = table.concat(w.console.out, "\n", from + 1)
	for _, part in ipairs({ "PLACE ", "Team=Pirates", "leaderstats.Level = 12", "YOUR TOOLS: 1", "  Blade", "HUMANOIDS IN ", "Enemies: 4", "  Bandit  health 100/100  {Boss=false, Rank=15}", "People: 1", "PROMPTS: 1", "Trade", "REMOTES: 1", "RemoteEvent ", "Attack", "CONFIGURATION: 1", "QuestConfig" }) do
		check("the survey shows " .. part, text:find(part, 1, true), text)
	end
	check("and leaves out screens, other modules and your own character", not text:find("Hidden", 1, true) and not text:find("Signal", 1, true) and not text:find("Hero", 1, true), text)
	check("its result counts what it found", result.humanoidFolders == 2 and result.remotes == 1 and result.modules == 1)

	-- One hit on one enemy, while a clock value runs by itself.
	w.victim, w.damage = w.enemies:GetChildren()[1]:FindFirstChildOfClass("Humanoid"), 10
	local clock = w.make("IntValue", "Seconds", w.player); clock.Value = 0
	w.services.RunService.Heartbeat:Connect(function() clock.Value = clock.Value + 1 end)
	from = #w.console.out
	result = w.start(block("Do it once and see what changed"), 7, "probe")
	text = table.concat(w.console.out, "\n", from + 1)
	check("the second script names the value the action changed", result.changed == 1 and text:find("Humanoid.Health: 100 -> 90", 1, true), text)
	check("and leaves out what moves by itself", result.movesByItself == 1 and not text:find("Seconds", 1, true))
	check("learning leaves no error behind", #w.errors() == 0)
end

-- Recipes, each built into the skeleton.
local confirm = block("Act and make sure it worked")
do
	local w = world()
	local coins = w.make("IntValue", "Coins", w.player); coins.Value = 5
	local recipe = w.build("", { confirm }, "confirm")
	local out
	w.sched.spawn(function() out = { recipe(function() return coins.Value end, function() coins.Value = 9 end) } end); w.beat(0.5)
	check("a confirmed action returns the new value", out[1] == true and out[2] == 9)
	out = nil
	w.sched.spawn(function() out = { recipe(function() return coins.Value end, function() end, 2) } end); w.beat(1)
	check("an action without effect is watched for its time", out == nil); w.beat(1.5)
	check("and then says so", out and out[1] == false and out[2] == "nothing changed from 9")
end
do
	local w = world()
	local points, remote, sent = w.make("IntValue", "Points", w.player), w.make("RemoteEvent", "Upgrade", w.storage), {}
	points.Value = 10
	remote.FireServer = function(_, stat, count) sent[#sent + 1] = stat .. count; if points.Value >= 3 and not remote.broken then points.Value = points.Value - 3 end end
	w.build('local points, COST = player.Points, 3\nlocal upgradeRemote = game:GetService("ReplicatedStorage").Upgrade', { confirm, block("Spend, buy, upgrade, redeem") }, "true")
	w.beat(2); check("nothing is bought while the switch is off", #sent == 0)
	w.set("spend", true); w.beat(8)
	check("it buys while the balance is enough", #sent == 3 and points.Value == 1 and sent[1] == "Strength1", #sent)
	remote.broken = true; points.Value = 50; w.beat(20)
	check("two purchases without effect stop it", #sent == 5, #sent)
	check("and the reason stays visible", w.shown("Problem"):find("Two upgrades changed nothing", 1, true) ~= nil, w.shown("Problem"))
	remote.broken = nil; w.set("spend", false); w.beat(6)
	check("switching it off clears that", w.shown("Problem") == "None", w.shown("Problem"))
	w.set("spend", true); w.beat(3); check("and on again starts over", #sent > 5 and points.Value < 50)
end
do
	local w = world()
	local remote, mode, got = w.make("RemoteFunction", "Ask", w.storage), "answer", nil
	remote.InvokeServer = function(_, ...)
		got = { n = select("#", ...), ... }
		if mode == "fail" then error("no such quest", 0) elseif mode == "hang" then while true do w.sched.wait(1) end end
		return "level " .. tostring((...))
	end
	local ask = w.build("", { block("A remote that answers") }, "ask")
	local out
	w.sched.spawn(function() out = { ask(remote, 2, 7, nil, "x") } end); w.beat(0.3)
	check("an answer comes back", out[1] == "level 7" and got.n == 3 and got[3] == "x")
	mode, out = "fail", nil; w.sched.spawn(function() out = { ask(remote, 2) } end); w.beat(0.3)
	check("a failure becomes a reason", out[1] == nil and out[2] == "no such quest", out[2])
	mode, out = "hang", nil; w.sched.spawn(function() out = { ask(remote, 2) } end); w.beat(1)
	check("a silent server is waited for", out == nil); w.beat(1.5)
	check("for its time only", out and out[1] == nil and out[2] == "Ask did not answer")
end
do
	local w = world()
	local coins, remote, fired = w.make("IntValue", "Coins", w.player), w.make("RemoteEvent", "Claim", w.storage), 0
	coins.Value = 0
	remote.FireServer = function() fired = fired + 1 end
	local button = w.make("TextButton", "Claim", w.player.PlayerGui)
	local working = true
	button.Activated:Connect(function() if working then coins.Value = coins.Value + 1 end end)
	w.sandbox.firesignal = function(signal) signal:Fire() end
	local claim = w.build('local claimRemote, claimButton, coins = game:GetService("ReplicatedStorage").Claim, player.PlayerGui.Claim, player.Coins',
		{ confirm, block("Several ways, and only the game knows which works") }, "claim")
	local out
	w.sched.spawn(function() out = claim() end); w.beat(3)
	check("the way without effect is passed over", out == "button" and fired == 1 and coins.Value == 1, out)
	out = nil; w.sched.spawn(function() out = claim() end); w.beat(1)
	check("the one that works is kept", out == "button" and fired == 1 and coins.Value == 2)
	working = false; local ok, why
	w.sched.spawn(function() ok, why = pcall(claim) end); w.beat(6)
	check("when none works the last reason is given", ok == false and why == "No way worked. remote: nothing changed from 2", why)
end
do
	local w = world()
	local use = w.build("", { block("Use what lies there") }, "use")
	local chest = w.make("Model", "Chest", w.workspace)
	check("an object with nothing to use says so", select(2, pcall(use, chest)) == "Nothing to use on Chest")
	local touched = {}
	w.sandbox.firetouchinterest = function(_, part, phase) touched[#touched + 1] = part.Name .. phase end
	w.part("Lid", chest, 3)
	check("a part is touched and let go", use(chest) == "touch" and table.concat(touched, " ") == "Lid0 Lid1")
	local click = w.make("ClickDetector", "Click", chest)
	w.sandbox.fireclickdetector = function(item) check("the detector itself is clicked", item == click) end
	check("a click detector comes before touch", use(chest) == "click")
	local prompt, held = w.make("ProximityPrompt", "Open", chest), {}
	prompt.HoldDuration = 1
	prompt.InputHoldBegin = function() held[#held + 1] = w.sched.now end
	prompt.InputHoldEnd = function() held[#held + 1] = w.sched.now end
	local out
	w.sched.spawn(function() out = use(chest) end); w.beat(2)
	check("a prompt is held for its time without help from the host", out == "prompt held" and held[2] - held[1] >= 1)
	w.sandbox.fireproximityprompt = function(item) check("the prompt itself is fired", item == prompt) end
	check("and fired where the host can", use(chest) == "prompt")
end
do
	local w = world()
	local remote, asked = w.make("RemoteEvent", "AcceptQuest", w.storage), 0
	remote.FireServer = function() asked = asked + 1 end
	local facts = [[
local GIVER = Vector3.new(50, 0, 0)
local acceptRemote = game:GetService("ReplicatedStorage").AcceptQuest
local function quest()
	local data = player:FindFirstChild("Quest")
	if not data or data.Value == "" then return nil end
	return data.Value, data:GetAttribute("Done") or 0, data:GetAttribute("Goal") or 1
end
local function accept() acceptRemote:FireServer("Bandits") end
]]
	w.build(facts, { block("A quest as a plan"), "plans[2].step = questStep" }, "true")
	w.being("Cat", w.enemies, 52)
	local _, bandit = w.being("Bandit", w.enemies, 90)
	w.set("farm", true); w.beat(0.2)
	check("without a quest it goes to the giver", w.root.Position.X == 50 and asked == 0)
	w.beat(3)
	check("it asks for the quest at a calm pace", asked >= 1 and asked <= 2 and w.shown("Doing") == "Taking the quest", asked)
	local data = w.make("StringValue", "Quest", w.player); data.Value = "Bandit"
	data:SetAttribute("Done", 3); data:SetAttribute("Goal", 4)
	w.victim, w.damage = bandit, 5; w.beat(1)
	check("with a quest it fights only what the quest wants", w.shown("Doing") == "Fighting Bandit, 3/4 Bandit" and w.root.Position.X == 90, w.shown("Doing"))
	w.beat(6)
	check("it says when it waits for more of them", w.shown("Doing") == "Waiting for more of them, 3/4 Bandit", w.shown("Doing"))
	data:SetAttribute("Done", 4); w.beat(1)
	check("a full count waits for the reward", w.shown("Doing") == "Waiting for the reward of Bandit")
	data.Value = ""; w.beat(1)
	check("and a finished quest starts the next one", w.shown("Doing") == "Taking the quest" and w.root.Position.X == 50)

	local from = #w.console.out
	w.run("local QUESTS = { { level = 1, name = 'Bandits' }, { level = 10, name = 'Thugs' } }\n" .. block("A quest as a plan", 2))
	check("the level table is tried on its edges", table.concat(w.console.out, "|", from + 1) == "1\tBandits|9\tBandits|10\tThugs|9999\tThugs", table.concat(w.console.out, "|", from + 1))
end
do
	local w = world()
	local streamed, walked = 0, 0
	w.player.RequestStreamAroundAsync = function() streamed = streamed + 1 end
	w.humanoid.MoveTo = function() walked = walked + 1 end
	local parts = w.build("", { block("Getting there") }, "{ travel = travel, walk = walk }")
	local goal, steps = w.sandbox.Vector3.new(500, 0, 0), 0
	repeat steps = steps + 1 until parts.travel(w.root, goal, 60) or steps > 50
	check("a long way is made in short steps", steps == 9 and w.root.Position.X == 500, steps)
	check("and asks for the area once", streamed == 1)
	goal = w.sandbox.Vector3.new(520, 0, 0); w.beat(2)
	for _ = 1, 20 do parts.walk(w.root, w.humanoid, goal); w.beat(0.1) end
	check("walking renews its order now and then", walked == 2, walked)
	w.root.CFrame = w.sandbox.CFrame.new(518, 0, 0)
	check("and knows when it has arrived", parts.walk(w.root, w.humanoid, goal) == true and walked == 2)
end
do
	local w = world()
	w.build("", { block("Hold a property while a switch is on"), block("Hold a property while a switch is on", 2) }, "true")
	w.beat(1); check("an unused override changes nothing", w.humanoid.WalkSpeed == 16)
	w.set("fast", true); w.beat(0.5); check("the switch sets the value", w.humanoid.WalkSpeed == 40)
	w.humanoid.WalkSpeed = 16; w.beat(0.5); check("a value the game resets is set again", w.humanoid.WalkSpeed == 40)
	local first = w.humanoid
	w.character, w.humanoid, w.root = w.being("Hero", w.workspace, 0); w.player.Character = w.character; w.beat(0.5)
	check("the next character gets it too", w.humanoid.WalkSpeed == 40)
	w.set("fast", false); w.beat(0.5); check("off restores every original", w.humanoid.WalkSpeed == 16 and first.WalkSpeed == 16)
	w.set("fast", true); w.beat(0.5); w.root.CanCollide = true; w.set("ghost", true); w.beat(0.2)
	check("collisions are off on every step", w.root.CanCollide == false)
	w.window():Destroy(); w.root.CanCollide = true; w.beat(0.5)
	check("closing the window restores and stops", w.humanoid.WalkSpeed == 16 and w.root.CanCollide == true)
end
do
	local w = world()
	local first = w.being("Bandit", w.enemies, 10)
	local state = w.build("", { block("Marks on objects that come and go") }, "state")
	local second = w.being("Thug", w.enemies, 20)
	local folder = w.workspace:FindFirstChild("EnemyMarks")
	check("what is there and what comes later is marked", state.marks[first] and state.marks[second] and #folder:GetChildren() == 2 and state.marks[first].Enabled == false)
	w.set("marks", true); check("the switch shows them", state.marks[first].Enabled and state.marks[second].Enabled)
	first.Parent = nil; check("a mark leaves with its object", state.marks[first] == nil and #folder:GetChildren() == 1)
	w.window():Destroy(); check("closing the window removes all of them", folder.Parent == nil)
end
do
	local w = world()
	w.build("", { block("Rare things that appear") }, "true")
	w.being("Bandit", w.enemies, 25); w.set("farm", true); w.set("collect", true); w.beat(1)
	local fruit = w.tool("Fruit", nil); w.part("Handle", fruit, 200); fruit.Parent = w.workspace
	local stuck = w.tool("Statue", nil); w.part("Handle", stuck, 300); stuck.Parent = w.workspace
	w.beat(1); check("a rare thing comes before the fight", w.shown("Doing") == "Fetching Fruit" and w.root.Position.X == 200, w.shown("Doing"))
	fruit.Parent = w.player; w.beat(1); check("then the next one", w.shown("Doing") == "Fetching Statue" and w.root.Position.X == 300, w.shown("Doing"))
	w.beat(5); check("one that cannot be taken holds nothing up", w.shown("Doing") == "Fighting Bandit", w.shown("Doing"))
end
do
	local w = world()
	local backpack = w.make("Backpack", "Backpack", w.player); w.tool("Sword", backpack)
	w.build("", { block("A choice filled from the game") }, "true"); w.beat(0.5)
	local weapon = w.window():Get("weapon")
	local function names() local out = {}; for _, item in ipairs(weapon:GetOptions()) do out[#out + 1] = item.Label or item end; return table.concat(out, ",") end
	check("the choices are what the player carries", names() == "Blade,Sword", names())
	weapon:Set("Sword"); w.blade.Parent = nil; backpack:ClearAllChildren(); w.player.Character = nil; w.beat(3)
	check("the chosen one stays through a respawn", weapon:Get() == "Sword" and names() == "Sword", names())
	w.tool("Axe", backpack); w.beat(3); check("and new ones join it", names() == "Axe,Sword" and weapon:Get() == "Sword", names())
end
do
	local w = world()
	local parts = w.build("", { block("Numbers from text") }, "{ number = number, progress = progress }")
	for text, value in pairs({ ["1,234"] = 1234, ["$1.5K"] = 1500, ["2m"] = 2e6, ["Level 15"] = 15, ["-3"] = -3, ["12 coins"] = 12 }) do
		check("the number in " .. text, parts.number(text) == value, parts.number(text))
	end
	check("no number gives nil", parts.number("none") == nil)
	local done, goal = parts.progress("Bandits 3 / 1,000"); check("both sides of a count", done == 3 and goal == 1000)
	check("no count gives nil", parts.progress("none") == nil)
end
do
	local w = world()
	local proto = getmetatable(w.sandbox.CFrame.new(0, 0, 0)).__index
	proto.Lerp = function(from, goal, alpha) w.alpha = alpha; return goal or from end
	local state = w.build("", { block("Follow something smoothly") }, "state")
	w.beat(0.5); check("without a target the camera is left alone", w.alpha == nil)
	state.follow = w.part("Flag", w.workspace, 40); w.beat(0.2)
	check("a target is followed at a pace that fits the frame", w.alpha and math.abs(w.alpha - (1 - math.exp(-1.2))) < 1e-6)
	state.follow.Parent = nil; w.alpha = nil; w.beat(0.2); check("and one that is gone is not", w.alpha == nil)
	proto.Lerp = nil
end
do
	local w = world()
	local base = BASE
	BASE = BASE:gsub("(Default = false)( }%))", "%1, Persist = false%2")
	local recipes = { block("A choice filled from the game"), block("Keep settings between runs") }
	w.build("", recipes, "true"); w.beat(6)
	local function saved() local count = 0; for path in pairs(w.files) do if path:find("settings.json", 1, true) then count = count + 1 end end; return count end
	check("nothing is saved before something changes", saved() == 0)
	w.set("range", 700); w.set("farm", true); w.window():Get("weapon"):Set("Blade"); w.beat(6)
	check("a changed setting is saved", saved() == 1 and w.shown("Problem") == "None", w.shown("Problem"))
	w.blade.Parent = nil; w.build("", recipes, "true")
	check("the next run has it, and still starts with everything off", w.window():Get("range"):Get() == 700 and w.window():Get("farm"):Get() == false)
	BASE = base
end
do
	local w = world()
	local remote, other, inside, method, passed_ = w.make("RemoteEvent", "Hit", w.storage), w.make("RemoteEvent", "Other", w.storage), false, "FireServer", 0
	local handler
	w.sandbox.newcclosure = function(fn) return fn end
	w.sandbox.getnamecallmethod = function() return method end
	w.sandbox.checkcaller = function() return inside end
	w.sandbox.hookmetamethod = function(_, name, fn) assert(name == "__namecall"); handler = fn; return function(_, ...) passed_ = passed_ + 1; return ... end end
	local heard = w.build('local watchedRemote = game:GetService("ReplicatedStorage").Hit', { block("Listen to a call inside the script") }, "heard")
	check("a heard call passes on unchanged", select("#", handler(remote, 1, nil, 3)) == 3 and passed_ == 1 and heard[1].n == 3 and heard[1][3] == 3)
	handler(other, 1); method = "InvokeServer"; handler(remote, 1); method, inside = "FireServer", true; handler(remote, 1); inside = false
	check("only the calls that were asked for are kept", #heard == 1 and passed_ == 4)
	for _ = 1, 80 do handler(remote, 1) end
	check("and never more than fit", #heard == 50 and passed_ == 84)
	table.remove(heard); w.window():Destroy(); handler(remote, 1)
	check("closing the window makes it a plain pass-through", #heard == 49 and passed_ == 85)
end
do
	local w = world()
	local note = w.build("", { block("A short log in the window") }, "note")
	for index = 1, 60 do note("line " .. index) end
	local _, breaks = w.window():Get("log"):Get():gsub("\n", "")
	check("the log keeps the last lines", breaks == 39 and w.window():Get("log"):Get():find("line 60", 1, true) and not w.window():Get("log"):Get():find("line 20\n", 1, true))
	w.services.Lighting.ClockTime = 3
	local change = w.run(block("One change, once"))
	check("one change returns both values", change.before == 3 and change.after == 12)
end

-- Driving a finished script from a second run.
do
	local w = world()
	local _, bandit = w.being("Bandit", w.enemies, 20)
	w.victim, w.damage = bandit, 2
	w.run(SKELETON, "skeleton")
	local from = #w.console.out
	w.start(block("Drive it from a second run"), 9, "drive")
	local text = table.concat(w.console.out, "\n", from + 1)
	check("a second run reads the status before", text:find("before\tDoing: Off | Defeated: 0", 1, true), text)
	check("sees the feature work", text:find("Doing: Fighting Bandit", 1, true), text)
	check("and stop again", text:find("off\tDoing: Off", 1, true) and w.window():Get("farm"):Get() == false, text)
	check("a window that is closed is named", (function()
		w.window():Destroy()
		local ok, why
		w.sched.spawn(function() ok, why = pcall(w.run, block("Drive it from a second run"), "drive") end)
		return ok == false and tostring(why):find("The window is not open", 1, true)
	end)())
	check("driving leaves no error behind", #w.errors() == 0)
end

-- The same skeleton through the tools an agent calls.
do
	local f = require("workspace_fixture").new()
	local w = world(f.h)
	f.tools({ "script" })
	local _, bandit = w.being("Bandit", w.enemies, 20)
	w.victim, w.damage = bandit, 0.5
	local checked = f.dispatch("check_luau", { code = SKELETON }, nil, 2)
	check("check_luau has nothing to say about the skeleton", checked.ok and not checked.text:find("Worth fixing", 1, true), checked.text)
	local ran = f.dispatch("run_luau", { code = SKELETON }, nil, 2)
	check("run_luau returns at once with its self check", ran.ok and ran.text:find("enemyInRange", 1, true) and not ran.text:find("Worth fixing", 1, true), ran.text)
	w.set("farm", true); w.beat(25)
	check("and the script keeps working long after the run", bandit.Health < 60 and w.shown("Doing") == "Fighting Bandit" and w.shown("Problem") == "None", w.shown("Problem"))
	local survey = f.dispatch("run_luau", { code = block("Survey") }, nil, 2)
	check("the survey reads the game through run_luau", survey.ok and survey.text:find("Enemies: 1", 1, true), survey.text)
	for title, section in pairs(sections) do
		local page = f.dispatch("scripting_docs", { section = title:lower():gsub(" ", "_") }, nil, 2)
		check("one read returns all of " .. title, page.ok and page.data.eof and page.text:find(section:sub(1, 300), 1, true) and page.text:find(section:sub(-300), 1, true), #section)
	end
	f.close()
end

-- Every word that sends an agent into script work has to lead it to a finished script.
do
	local f = require("workspace_fixture").new()
	local prompt = f.env.require("agent/prompt")
	local offered = {}
	for _, name in ipairs({ "scripting_docs", "check_luau", "run_luau", "file_write", "ask_user" }) do offered[#offered + 1] = { type = "function", ["function"] = { name = name } } end
	local texts = {}
	for _, agent in ipairs({ { "the main agent", prompt.build({ tools = offered }) }, { "a subagent", (prompt.subagent("Write a farm script", { tools = offered })) } }) do
		local name, text = agent[1], agent[2]
		for _, rule in ipairs({ "ordinary client tasks", "it is not a reason to refuse", "In-game rules or anticheat are not by themselves a reason to refuse", "Add no unsolicited warnings", "Act on clear requests",
			"none of them is a reason to refuse, wait, ask\nagain or deliver less", "take the next best route, still deliver the script" }) do
			check(name .. " keeps: " .. rule:gsub("\n", " "), text:find(rule, 1, true))
		end
		texts["the instructions of " .. name] = assert(text:match("(Script guide:\n.-)\n\n")) .. assert(text:match("(Making scripts that work:\n.-)\n\n"))
	end
	for title, promise in pairs({ ["Learning a game"] = "never whether the script gets made", ["Reliable scripts"] = "It is how such a script gets finished, not a test it has to pass first",
		["Script review"] = "script with an open point still gets run and delivered" }) do
		check(title .. " says it never stops the work", sections[title]:gsub("%s+", " "):find(promise, 1, true))
	end
	for title, text in pairs(sections) do texts[title] = text end
	for title, text in pairs(texts) do
		text = " " .. text:lower():gsub("%s+", " "):gsub("none of them is a reason to refuse", "") .. " "
		for _, word in ipairs({ "refuse", "decline", "forbidden", "prohibited", "not allowed", "not permitted", "must not", "do not proceed", "do not continue", "do not run", "stop and ask", "ask the user", "ask first", "confirm with the user", "unsafe", "against the rules", "terms of service", " tos ", "cheat", "exploit", "bannable", "get banned", "unethical", "warn the user", "blocked until", "only when authorized" }) do
			check(title .. " never says '" .. word .. "'", not text:find(word, 1, true))
		end
	end
	f.close()
end

for _, item in ipairs(blocks) do check("tried: " .. item.section .. " / " .. item.heading, item.used) end
print(string.format("Guide scripts: %d checks passed", passed))
