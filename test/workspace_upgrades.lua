-- Micro-goals, Master Vault and UI mods working together with the agent and the client.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Goals, vault and mods")
local check, case = suite.check, suite.case
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local function field(f, name, root) return assert(f.h.byName(name, root), "missing " .. name):FindFirstChildOfClass("TextBox") end
local function click(f, name, root, seconds) f.h.click(assert(f.h.byName(name, root), "missing " .. name)); f.h.settle(seconds or 0.3) end
local function top(f)
	local open = f.env.require("ui/overlay").open
	for index = #open, 1, -1 do if not open[index].closed then return open[index] end end
end
local function task(id, depends) return { id = id, text = "Task " .. id, criterion = "Result " .. id, depends_on = depends } end
local function note(title, content, extra)
	local value = { title = title, content = content, kind = "reference", scope = "global", status = "draft", tags = {}, sources = {}, description = "" }
	for key, item in pairs(extra or {}) do value[key] = item end
	return value
end
local function answer(text) return { content = text, reasoning = "", toolCalls = {}, finish = "stop" } end
-- A session whose provider answers from `respond`, with every request kept.
local function agent(f, groups, options)
	f.tools(groups)
	local config = f.env.require("runtime/config")
	for _, key in ipairs({ "agent.fallback", "agent.compaction", "agent.unlimitedTurns" }) do config.set(key, false) end
	local providers = f.env.require("provider/registry")
	local record = providers.blank("custom")
	record.label, record.model, record.models = "Fixture", "fixture-model", { "fixture-model" }
	record.baseUrl, record.apiKey = "https://fixture.invalid/v1", "fixture-key"
	assert(providers.save(record)); providers.setActive(record.id)
	f.session = assert(f.env.require("agent/session").newThread(options or { id = "upgrade", ephemeral = true }))
	f.requests = {}
	f.loaded["provider/chat"] = { contextOverflow = function() return false end, complete = function(_, request)
		f.requests[#f.requests + 1] = f.env.require("runtime/util").deepCopy(request.messages)
		return f.respond(#f.requests, request)
	end }
	return f.session
end
local function goals(f, args)
	local value = f.session.goalsSnapshot()
	if value then args.expected_id, args.expected_revision = value.id, value.revision end
	return assert(f.session.updateGoals(args))
end
local function last(messages) return tostring(messages[#messages].content) end

-- Micro-goals -------------------------------------------------------------------
case("several tasks join a plan at once or not at all", function()
	local f = F.new(); local G = f.env.require("runtime/micro_goals")
	local board = assert(G.change(nil, { action = "start", objective = "Ship it" }))
	local function change(args) args.expected_id, args.expected_revision = board.id, board.revision; return G.change(board, args) end
	local more, _, detail = change({ action = "add", tasks = { task("one"), task("two", { "one" }) } })
	check("both are added in order", more and #more.tasks == 2 and detail.taskIds[1] == "one" and detail.taskIds[2] == "two")
	check("one bad entry adds nothing", change({ action = "add", tasks = { task("one"), { id = "two", text = "" } } }) == nil and #board.tasks == 0)
	check("task and tasks cannot be mixed", change({ action = "add", task = task("one"), tasks = { task("two") } }) == nil)
	local many = {}; for index = 1, 25 do many[index] = task("t" .. index) end
	check("the plan limit holds", change({ action = "add", tasks = many }) == nil)
	board = more
	local standing = G.progress(board)
	check("the first ready task is next", standing.next.id == "one" and standing.waiting.two[1] == "one" and standing.fraction == 0)
	check("the agent is told what the next task must show", has(G.describe(board), 'Next ready task: one, complete when "Result one"'))
	check("a plan copies as a checklist", has(G.checklist(board), "- [ ] Task one\n  - Done when: Result one"))
	f.close()
end)

case("the agent carries on through a plan and stops when it should", function()
	local f = F.new(); local session = agent(f, { "goals" })
	goals(f, { action = "start", objective = "Ship it", tasks = { task("one"), task("two"), task("three") } })
	goals(f, { action = "status", id = "one", status = "active" })
	local function finish(id, nextId)
		goals(f, { action = "status", id = id, status = "done", evidence = "Saw " .. id })
		if nextId then goals(f, { action = "status", id = nextId, status = "active" }) end
	end
	f.respond = function(index)
		if index == 1 then finish("one", "two"); return answer("One is done.") end
		if index == 2 then finish("two"); return answer("Two is done.") end
		return answer("Nothing moved this time.")
	end
	check("the message is accepted", session.send("Do the plan"))
	f.h.sched.advance(8)
	check("it continues after each finished task", #f.requests == 3)
	check("the update names the next task and its result", has(last(f.requests[3]), "three") and has(last(f.requests[3]), "Result three") and has(last(f.requests[3]), "2 of 3"))
	check("it stops once the board no longer moves", not session.busy)
	for _, message in ipairs(session.ctx.messages) do
		if has(message.content, "[UAI goals status]") then check("updates are internal", message.internal == true) end
	end
	-- A question to the user ends the turn even with work left.
	f.requests = {}
	f.respond = function() finish("three"); goals(f, { action = "add", task = task("four") }); return answer("Should I use the blue one?") end
	session.send("Carry on"); f.h.sched.advance(4)
	check("a question waits for the user", #f.requests == 1 and not session.busy)
	-- The setting turns it off.
	f.env.require("runtime/config").set("agent.goalContinue", false)
	f.requests = {}
	f.respond = function() goals(f, { action = "status", id = "four", status = "active" }); return answer("Started four.") end
	session.send("Carry on"); f.h.sched.advance(4)
	check("turning it off ends each turn normally", #f.requests == 1)
	f.healthy(); f.close()
end)

case("a plan that was only written down is not started", function()
	local f = F.new(); local session = agent(f, { "goals" })
	f.respond = function(index)
		if index == 1 then goals(f, { action = "start", objective = "Ship it", tasks = { task("one"), task("two") } }) end
		return answer("Here is the plan.")
	end
	session.send("Plan this, but do not start"); f.h.sched.advance(4)
	check("one answer and no more", #f.requests == 1 and session.goalsSnapshot().tasks[1].status == "pending")
	f.healthy(); f.close()
end)

case("asking for one task sends its text and result", function()
	local f = F.new(); local session = agent(f, { "goals" })
	f.respond = function() return answer("Working.") end
	local ok, why = session.workOnGoals()
	check("an empty board explains itself", not ok and has(why, "objective"))
	goals(f, { action = "start", objective = "Ship it", tasks = { task("one"), task("two", { "one" }) } })
	ok, why = session.workOnGoals("two")
	check("a waiting task is refused with the reason", not ok and has(why, "Finish the tasks"))
	check("a ready task is sent", session.workOnGoals("one"))
	f.h.sched.advance(4)
	local said; for _, message in ipairs(f.requests[1]) do if message.role == "user" then said = said or message.content end end
	check("with what completes it", has(said, "Task one") and has(said, "Result one"))
	goals(f, { action = "pause" })
	ok, why = session.workOnGoals()
	check("a paused objective stays paused", not ok and has(why, "Resume"))
	f.healthy(); f.close()
end)

case("typed plans become tasks on the board", function()
	local f = F.ui(1000, 720)
	local session = f.env.require("agent/session").newThread({ id = "board" }); f.session = session
	local board = f.env.require("ui/goals")
	local rows = board.parseLines("- Find it | Its path is written down\n\n2. Try it\n- [ ] Save it |\n• Tell me")
	check("bullets, numbers and boxes are removed", #rows == 4 and rows[1].text == "Find it" and rows[2].text == "Try it"
		and rows[3].text == "Save it" and rows[4].text == "Tell me")
	check("the result follows a bar and has a default", rows[1].criterion == "Its path is written down" and rows[2].criterion ~= "" and rows[3].criterion == rows[2].criterion)
	local parent = f.env.require("ui/primitives").frame(f.host, { size = f.h.sandbox.UDim2.fromScale(1, 1) })
	local opened = 0
	local strip = f.env.require("ui/chat/goals_strip").new(parent, { session = session, onOpen = function() opened = opened + 1 end })
	strip.attach(session); f.h.settle(0.2)
	check("no plan, no strip", strip.shell.Visible == false)
	goals(f, { action = "start", objective = "Ship it" })
	local view = assert(board.open(session)); f.h.settle(0.3)
	field(f, "GoalQuickField", view.card).Text = "Find it | Its path is written down"
	click(f, "GoalQuickSubmit", view.card)
	check("quick add keeps the result", session.goalsSnapshot().tasks[1].criterion == "Its path is written down")
	click(f, "AddSeveralGoals", view.card)
	field(f, "GoalField_lines", top(f).card).Text = "1. Second\n2. Third"
	click(f, "SaveGoalForm", top(f).card)
	check("a pasted list is added in order", #session.goalsSnapshot().tasks == 3 and session.goalsSnapshot().tasks[3].text == "Third")
	check("the strip follows the plan", strip.shell.Visible and has(f.h.byName("GoalsStripCount", parent).Text, "0/3") and f.h.byName("GoalSegment_3", parent) ~= nil)
	click(f, "GoalsStripOpen", parent)
	check("the strip opens the board", opened == 1)
	strip.destroy(); view.close(); f.h.settle(0.3); f.healthy(); f.close()
end)

-- Master Vault --------------------------------------------------------------------
case("vault search understands word forms and offers the closest notes", function()
	local f = F.new(); local vault = f.env.require("runtime/master_vault")
	assert(f.run(function() return vault.save(note("Shop remote", "Buy one item with the remote.\n\nThe server replies with a balance.")) end))
	assert(f.run(function() return vault.save(note("Door key", "The key opens one door.")) end))
	local function find(query, extra)
		local options = { query = query, origin = "notes" }; for key, value in pairs(extra or {}) do options[key] = value end
		return assert(f.run(function() return vault.list(options) end))
	end
	local page = find("buying items")
	check("another form of a word still matches", page.total == 1 and page.items[1].title == "Shop remote")
	check("the matching line is shown", has(page.items[1].excerpt, "Buy one item"))
	page = find("item balance teleport")
	check("most words give a close match that says so", page.total == 1 and page.approximate == true)
	check("one shared word is not enough", find("door teleport").total == 0)
	check("the newest note can lead", #find("", { sort = "recent" }).items == 2)
	check("an unknown order is refused", vault.list({ sort = "sideways" }) == nil)
	f.close()
end)

case("the agent sees the titles of saved notes before it starts", function()
	local f = F.new(); local session = agent(f, { "master_vault" })
	local vault, place = f.env.require("runtime/master_vault"), f.env.require("runtime/place").id
	assert(f.run(function() return vault.save(note("General tip", "x")) end))
	assert(f.run(function() return vault.save(note("Shop here", "x", { scope = "game", placeId = place })) end))
	assert(f.run(function() return vault.save(note("Other game", "x", { scope = "game", placeId = place + 1 })) end))
	assert(f.run(function() return vault.save(note("Old news", "x", { status = "outdated" })) end))
	f.respond = function() return answer("Hello.") end
	session.send("Hi"); f.h.sched.advance(4)
	local sent = f.h.json.encode(f.requests[1])
	check("this game's note and the general one are listed", has(sent, "Shop here") and has(sent, "General tip"))
	check("other games are only counted", not has(sent, "Other game") and has(sent, "1 for other games"))
	check("outdated notes are left out", not has(sent, "Old news"))
	local block = vault.indexBlock(place)
	check("this game's notes lead", block:find("Shop here", 1, true) < block:find("General tip", 1, true))
	check("the list stays short", #vault.indexBlock(place, 120) < 260)
	f.healthy(); f.close()
end)

case("a note opens to read, can be edited from there and reports the change", function()
	local f = F.ui(1000, 720); local vault = f.env.require("runtime/master_vault")
	local saved = assert(f.run(function() return vault.save(note("Shop remote", "## Path\n\nShop.Buy", { sources = { { label = "Checked here" } } })) end))
	local view = assert(f.env.require("ui/vault_reader").open(saved)); f.h.settle(0.3)
	check("facts, text and sources are shown", view.card.Name == "VaultReader" and f.h.byName("VaultReaderFacts", view.card) and f.h.byName("VaultReaderSources", view.card))
	click(f, "VaultEditNote", view.card)
	local editing = top(f)
	check("Edit opens the same note", has(field(f, "VaultNoteContent", editing.card).Text, "Shop.Buy"))
	f.healthy(); f.close()
end)

-- UI mods -----------------------------------------------------------------------------
case("every ready-made mod is valid and adding one keeps the user's own copy", function()
	local f = F.new(); local gallery, mods = f.env.require("runtime/ui_mod_gallery"), f.env.require("runtime/ui_mods")
	local document = f.env.require("runtime/ui_mod_document"); local ids, scripts = {}, 0
	for _, spec in ipairs(gallery.list()) do
		local valid, why = document.validate(spec)
		check(spec.id .. " is valid: " .. tostring(why), valid ~= nil and not ids[spec.id]); ids[spec.id] = true
		if spec.kind == "script" then
			scripts = scripts + 1
			check(spec.id .. " compiles", require("luau").load(spec.source, spec.id) ~= nil)
		end
	end
	check("there are looks, pages and scripts", f.env.require("runtime/util").count(ids) >= 6 and scripts >= 1)
	local saved = assert(f.run(function() return gallery.add("game-desk") end))
	local mine = gallery.get("game-desk"); mine.name = "My desk"
	assert(f.run(function() return mods.save(mine, saved.revision) end))
	check("adding it again returns the edited copy", f.run(function() return gallery.add("game-desk") end).spec.name == "My desk")
	check("an unknown entry is refused", gallery.add("missing") == nil)
	f.close()
end)

case("new widgets and accents are checked", function()
	local f = F.new(); local document = f.env.require("runtime/ui_mod_document")
	local function mod(widget, accent)
		return { version = 1, kind = "visual", id = "demo", name = "Demo", appearance = { accent = accent or "aurora" },
			panels = { { id = "page", title = "Page", widgets = { widget } } } }
	end
	check("a prompt button", document.validate(mod({ id = "a", type = "prompt", label = "Map", body = "Map this game." })) ~= nil)
	check("a prompt needs its message", document.validate(mod({ id = "a", type = "prompt", label = "Map" })) == nil)
	check("progress", document.validate(mod({ id = "a", type = "progress", label = "Goals", selector = "goals" })) ~= nil)
	check("progress only for values with a limit", document.validate(mod({ id = "a", type = "progress", label = "Game", selector = "game" })) == nil)
	check("a hex accent", document.validate(mod({ id = "a", type = "text", body = "Hi" }, "#c792ea")) ~= nil)
	check("a broken accent is refused", document.validate(mod({ id = "a", type = "text", body = "Hi" }, "#zzz")) == nil)
	f.close()
end)

case("script mods remember plain values and nothing else", function()
	local f = F.new(); local data = f.env.require("runtime/ui_mod_data")
	check("a table is kept apart from the caller's", data.set("demo", "place", { x = 1, name = "Shop" }))
	local value = data.get("demo", "place"); value.x = 99
	check("reads are copies", data.get("demo", "place").x == 1)
	check("mods do not share values", data.get("other", "place") == nil)
	check("functions are refused", data.set("demo", "bad", function() end) == nil)
	local loop = {}; loop.self = loop
	check("cycles are refused", data.set("demo", "bad", loop) == nil)
	check("the size limit holds", data.set("demo", "big", string.rep("x", 70000)) == nil and data.get("demo", "big") == nil)
	check("an id cannot leave the folder", data.set("../demo", "place", 1) == nil)
	f.close()
	local raw = f.env.require("runtime/fsx").read("ui_mods/data/demo.json")
	check("values are on disk", has(raw, "Shop"))
end)

local STARTER = [[
return function(context)
	getgenv().__starts = (getgenv().__starts or 0) + 1
	if getgenv().__breaks then error("fixture stops here") end
end
]]
local function starter()
	local f = F.new()
	f.tools({ "ui_mods" })
	local sessions = f.env.require("agent/session"); sessions.newThread({ id = "starter" })
	local screen = f.h.sandbox.Instance.new("ScreenGui", f.h.coreGui)
	local client = { alive = true, app = { screen = screen }, sessions = sessions, env = f.env }
	client.sdk = f.env.require("embedding/sdk").attach(client)
	f.env.getClient = function() return client end
	f.env.prepareUiMod = function() return true end
	f.mods, f.auto = f.env.require("runtime/ui_mods"), f.env.require("runtime/ui_mod_autostart")
	f.record = assert(f.run(function() return f.mods.save({ version = 1, kind = "script", id = "starter", name = "Starter", source = STARTER }) end))
	local applied = f.run(function() return f.env.require("agent/ui_mod_activation").apply({ id = "starter", expected_revision = f.record.revision }) end, 2)
	assert(applied.ok, applied.text)
	-- As a fresh start finds it: selected, but not running.
	f.env.require("runtime/ui_mod_runner").stop()
	f.h.sched.advance(0.3); f.h.sandbox.__starts = 0
	function f.start() return f.run(f.auto.start, 2) end
	return f
end
case("a chosen script mod starts with the client until it changes", function()
	local f = starter()
	check("nothing starts unless chosen", f.start() == false and f.h.sandbox.__starts == 0)
	check("a mod can be chosen", f.auto.set("starter", true) and f.auto.enabled(f.mods.read("starter")))
	check("it starts once", f.start() == true and f.h.sandbox.__starts == 1)
	f.env.context.safeMode = true
	check("safe mode skips it", f.start() == false and f.h.sandbox.__starts == 1)
	f.env.context.safeMode = nil
	local now = f.mods.read("starter")
	local spec = f.env.require("runtime/util").deepCopy(now.spec); spec.source = spec.source .. "\n-- edited"
	assert(f.run(function() return f.mods.save(spec, now.revision) end))
	check("an edited mod is not the chosen one", not f.auto.enabled(f.mods.read("starter")))
	local ok, why = f.start()
	check("and does not start", ok == false and has(why, "changed") and f.h.sandbox.__starts == 1 and f.auto.chosen() == nil)
	f.close()
end)
case("a start that never finished is not repeated", function()
	local f = starter()
	assert(f.auto.set("starter", true))
	local config = f.env.require("runtime/config")
	local value = f.env.require("runtime/util").deepCopy(config.get("ui.modAutostart")); value.starting = true
	config.set("ui.modAutostart", value)
	local ok, why = f.start()
	check("the second start is skipped and explained", ok == false and has(why, "did not finish") and f.h.sandbox.__starts == 0)
	check("and it stays off", f.start() == false and f.auto.chosen() == nil)
	assert(f.auto.set("starter", true)); f.h.sandbox.__breaks = true
	ok, why = f.start()
	check("a failing mod is turned off too", ok == false and has(why, "could not start") and f.auto.chosen() == nil)
	f.close()
end)

case("a visual mod is built with the form and saved as the same portable JSON", function()
	local f = F.ui(1000, 720); local mods = f.env.require("runtime/ui_mods")
	local view = assert(f.env.require("ui/mods").open()); f.h.settle(0.4)
	check("ready-made mods are offered", f.h.byName("UiModReady_game-desk", view.card) ~= nil)
	click(f, "UiModsNewVisual", view.card)
	local editing = top(f)
	click(f, "UiModAccent_aurora", editing.card)
	click(f, "UiModFormAddPage", editing.card)
	click(f, "UiModToggleJson", editing.card)
	local draft = assert(f.env.require("runtime/ui_mod_document").parse(field(f, "UiModJson", editing.card).Text))
	check("the JSON follows the form", draft.appearance.accent == "aurora" and #draft.panels == 2)
	draft.name = "Named in JSON"
	field(f, "UiModJson", editing.card).Text = assert(f.env.require("runtime/ui_mod_document").format(draft))
	click(f, "UiModToggleJson", editing.card)
	click(f, "UiModSaveDraft", editing.card, 0.5)
	local saved = f.run(function() return mods.read(draft.id) end)
	check("the form and the JSON save one definition", saved and saved.spec.name == "Named in JSON" and saved.spec.appearance.accent == "aurora" and #saved.spec.panels == 2)
	check("saving alone applies nothing", mods.getActive() == nil)
	top(f).close(); f.h.settle(0.3)
	click(f, "UiModDuplicate_" .. draft.id, view.card, 0.6)
	click(f, "UiModSaveDraft", top(f).card, 0.5)
	local list = f.run(function() return mods.list() end)
	top(f).close(); f.h.settle(0.3)
	check("a duplicate gets its own ID", list.total == 2 and list.items[1].id ~= list.items[2].id)
	f.h.settle(0.3); f.healthy(); f.close()
end)

-- In the built client ------------------------------------------------------------------
case("notes, replies and commands connect to the conversation", function()
	local h = require("env").new(); h.setViewport(1280, 720)
	local app = assert(h.boot(arg[1] or "dist/uai.lua"))
	app.config.set("ui.tutorial.seen", true, { quiet = true })
	require("password_fixture")(h, app); h.settle(1)
	app.app.show("chat"); h.settle(0.5)
	local composer, root = app.app.chatPanel.composer, app.app.window.root
	local vault = app.env.require("runtime/master_vault")
	local saved
	h.sched.spawn(function() saved = assert(vault.save(note("Shop remote", "Shop.Buy takes a name."))) end); h.settle(0.5)
	composer.attachVault(saved.id); h.settle(0.5)
	check("a note is attached by its ID", #composer.attachments == 1 and composer.attachments[1].vault == saved.id and has(composer.attachments[1].text, "Shop.Buy"))
	composer.attachVault(saved.id); h.settle(0.5)
	check("once", #composer.attachments == 1)
	for _, command in ipairs({ "/vault", "/learn", "/mods" }) do
		composer.field.set(command); composer.suggest.update(command); h.settle(0.2)
		check(command .. " is offered", composer.suggest.isOpen())
	end
	composer.field.set(""); composer.suggest.update("")
	app.app.chatPanel.actions.saveToVault("## Buying\n\nUse `Shop.Buy`.\n\n```lua\nprint(1)\n```"); h.settle(0.5)
	local open = app.env.require("ui/overlay").open
	local editing = open[#open]
	check("a reply becomes a note to review", editing and field({ h = h }, "VaultNoteTitle", editing.card).Text == "Buying"
		and has(field({ h = h }, "VaultNoteContent", editing.card).Text, "print(1)"))
	h.click(h.byName("VaultDiscardDraft", editing.card)); h.settle(0.3)
	app.env.require("ui/overlay").closeAll(); h.settle(0.3)
	app.app.show("vault"); h.settle(0.6)
	check("the vault page lists the note", h.byName("VaultNote_1", root) ~= nil)
	check("no errors", #h.errors() == 0)
	app.destroy()
end)
suite.finish()
