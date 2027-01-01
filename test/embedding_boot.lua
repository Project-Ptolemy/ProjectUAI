-- Embedding boot/lifetime contracts against the generated native bundle.
-- Run after reviewing and building: luajit test/embedding_boot.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock, luau, json = require("env"), require("luau"), require("json")
local authenticate = require("password_fixture")
local file = assert(io.open("dist/uai.lua", "rb"))
local source = file:read("*a"); file:close()
-- Check and transform once. Compile each simulated build in its own sandbox.
local checked, problems, converted = luau.load(source, "embedding-boot", { entry = true })
assert(checked, problems and problems[1] and problems[1].msg)
local passed, failed = 0, 0
local function check(label, value)
	assert(value, label)
	passed = passed + 1
end
local function case(name, fn)
	local ok, why = pcall(fn)
	if ok then print("ok " .. name) else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(why)) end
end
local function fixture(context)
	local h = envMock.new({ context = context })
	local nativeNew = h.sandbox.Instance.new
	h.screensCreated = 0
	h.sandbox.Instance = { new = function(class, parent)
		if class == "ScreenGui" then h.screensCreated = h.screensCreated + 1 end
		return nativeNew(class, parent)
	end }
	return h
end
local function loader(sandbox, build, failure)
	local body = converted
	if build then body = body:gsub('local __UAI_BUILD = "[^"]+"', 'local __UAI_BUILD = "' .. build .. '"', 1) end
	if failure then
		local changed
		body, changed = body:gsub('handle%.sdk = env%.require%("embedding/sdk"%)%.attach%(handle%)',
			'env.require("runtime/dispose").add(env.context.onDispose, "boot failure fixture"); error("simulated SDK startup failure", 0)', 1)
		assert(changed == 1, "startup failure fixture must target the current SDK attachment")
	end
	local chunk = assert(loadstring(body, "@embedding-boot"))
	return setfenv(chunk, sandbox)
end
local function boot(h, context, build, failure)
	local handle = loader(h.sandbox, build, failure)(context)
	h.settle(1)
	return handle
end
local function liveScreens(h)
	local count = 0
	for _, item in ipairs(h.coreGui:GetChildren()) do if item:IsA("ScreenGui") then count = count + 1 end end
	return count
end
local function clean(h, client)
	client.destroy(); h.settle(1)
	check("cleanup releases all screens", liveScreens(h) == 0)
	check("cleanup does not fail", not client.cleanupFailed)
	check("callbacks have no asynchronous errors", #h.errors() == 0)
end

case("concurrent launches share a single Roblox client without getgenv", function()
	local h = fixture()
	h.sandbox.getgenv = nil
	local isolated = setmetatable({}, { __index = h.sandbox })
	isolated._G = isolated
	local first
	h.sched.spawn(function() first = loader(h.sandbox)() end)
	check("first startup is suspended after mounting only its startup card", first == nil and h.screensCreated == 1)
	local hidden = { ui = false, reuse = true }
	check("same-build overlap does not start a hidden client", loader(h.sandbox)(hidden) == nil)
	check("changed-build overlap cannot take over startup", loader(h.sandbox, "overlap")(hidden) == nil)
	check("isolated globals see the startup reservation", loader(isolated)(hidden) == nil and h.screensCreated == 1)
	h.settle(2)
	check("the original client alone completes startup", first and first.alive and liveScreens(h) == 1 and h.screensCreated == 2)
	check("same-build rerun reuses the original without getgenv", loader(h.sandbox)(hidden) == first)
	check("isolated globals cannot launch a second live client", loader(isolated)(hidden) == nil and h.screensCreated == 2)
	clean(h, first)
	local nextClient = assert(loader(isolated)(hidden))
	check("isolated globals can start after clean unload", nextClient.alive and liveScreens(h) == 1)
	clean(h, nextClient)
end)

case("replacement owns the launch slot throughout save and startup", function()
	local h = fixture()
	local first = assert(boot(h))
	assert(first.config.continueWithoutEncryption())
	h.settle(0.6)
	local hidden = { ui = false, reuse = true }
	h.sandbox.UAI = nil
	check("the public handle can disappear without releasing ownership", loader(h.sandbox)(hidden) == first)
	local save, saving = first.config.saveNow, false
	first.config.saveNow = function()
		if not saving then saving = true; h.sched.wait(0.2) end
		return save()
	end
	local replacement
	h.sched.spawn(function() replacement = loader(h.sandbox, "replacement-owner")() end)
	check("a competing update sees the old owner during the replacement save", saving and first.alive
		and loader(h.sandbox, "replacement-rival")(hidden) == first)
	h.sched.advance(0.2)
	check("a competing update cannot start between old teardown and new startup", not first.alive and replacement == nil
		and loader(h.sandbox, "replacement-rival")(hidden) == nil and h.screensCreated == 3)
	h.settle(2)
	check("only the designated replacement completes", replacement and replacement.alive and h.sandbox.UAI == replacement
		and h.screensCreated == 4 and liveScreens(h) == 1)
	clean(h, replacement)
end)

case("ordinary reruns keep an open window visible and respect silent reuse", function()
	local h = fixture()
	local client = assert(boot(h))
	assert(client.config.continueWithoutEncryption())
	h.settle(0.6)
	check("the window starts open", client.app.window.visible)
	check("a rerun keeps the same window open", boot(h) == client and client.app.window.visible)
	assert(client.hide())
	check("silent reuse preserves a hidden window", boot(h, { reuse = true }) == client and not client.app.window.visible)
	check("an ordinary rerun reopens it", boot(h) == client and client.app.window.visible and liveScreens(h) == 1)
	clean(h, client)
end)

case("replacement rechecks work that arrives during a yielding save", function()
	local h = fixture()
	local client = assert(boot(h))
	assert(client.config.continueWithoutEncryption())
	h.settle(0.6)
	local session = client.sessions.current()
	local persist = client.sessions.persist
	local waiting, result
	client.sessions.persist = function(item)
		local saved = persist(item)
		if item == session then waiting = true; h.sched.wait(0.2) end
		return saved
	end
	local function duringSave(change)
		waiting, result = false, nil
		h.sched.spawn(function() result = loader(h.sandbox, "late-work")() end)
		check("the save yielded before teardown", waiting and result == nil and client.alive)
		change()
		h.settle(0.4)
		check("the original owner stays live", result == client and client.alive and not client.reloadBlocked and liveScreens(h) == 1)
	end
	duringSave(function() session.preparing = true end)
	check("preparing input is left alone", session.preparing and not session.abortFlag)
	session.preparing = nil
	duringSave(function() assert(session.setDraft({ text = "Late edit" })) end)
	check("a late edit survives the save", session.draft.text == "Late edit")
	assert(session.setDraft(nil))
	duringSave(function() client.app.chatPanel.composer.field.set("Still typing") end)
	check("the late composer draft stays in place", client.app.chatPanel.composer.field.get() == "Still typing")
	client.app.chatPanel.composer.field.clear()
	client.sessions.persist = persist
	local updated = assert(boot(h, nil, "late-work"))
	check("a clean retry succeeds", updated ~= client and not client.alive and updated.alive)
	clean(h, updated)
end)

case("explicit unload failure keeps the client reserved", function()
	local h = fixture()
	local hidden = { ui = false, reuse = true }
	local client = assert(boot(h, hidden))
	client.env.require("runtime/dispose").add(function() error("fixture cleanup failure") end, "fixture")
	client.destroy()
	h.sandbox.UAI = nil
	check("failed explicit unload retains the original handle even after its screen disappears", client.cleanupFailed
		and client.reloadBlocked and not client.alive and liveScreens(h) == 0 and loader(h.sandbox)(hidden) == client)
	check("changed-build retry also stays blocked", loader(h.sandbox, "failed-unload")(hidden) == client and h.screensCreated == 1)
end)

case("hidden embedding requires a password before a real turn and host services", function()
	local context = { ui = false, reuse = true, prompt = "Host-owned assistant" }
	local h = fixture(context)
	h.http.handler = function(request)
		if request.url:find("/chat/completions", 1, true) then
			return { StatusCode = 200, Body = json.encode({ model = "embedding-fixture", choices = {
				{ message = { role = "assistant", content = "The host turn completed." }, finish_reason = "stop" },
			}, usage = { prompt_tokens = 8, completion_tokens = 5 } }) }
		end
		return { StatusCode = 200, Body = '{"data":[]}' }
	end
	local client = assert(boot(h, context))
	check("hidden boot creates the required password surface", h.screensCreated == 1 and client.uiMounted and client.app ~= nil)
	check("password gate hides the application without a boot indicator", not client.app.window.visible and client.env.loadedModules["ui/boot"] == nil)
	check("a host cannot send before authentication", client.ask("Blocked host request") == false)
	authenticate(h, client)
	check("host services are directly exposed", client.hooks == client.env.require("agent/hooks") and client.permissions == client.env.require("agent/permissions"))
	check("SDK attaches to every client", type(client.sdk) == "table")
	check("hide keeps the normal app hidden", client.hide() and h.screensCreated == 1 and not client.app.window.visible)
	local record = client.providers.blank("custom")
	record.label, record.baseUrl, record.apiKey = "Embedding fixture", "https://embedding.test/v1", "fixture-key"
	record.model, record.models, record.stream = "embedding-fixture", { "embedding-fixture" }, false
	assert(client.providers.save(record))
	assert(client.providers.setActive(record.id))
	local reply
	local session = client.sessions.current()
	assert(session.send("Read the host status", function(text) reply = text end))
	h.settle(3)
	check("UI-free turns deliver final responses", reply == "The host turn completed." and not session.busy)
	check("ordinary turns retain the hidden application", h.screensCreated == 1 and not client.app.window.visible)
	local before = session.id
	local reused = boot(h, { reuse = true, prompt = "This context is not adopted" })
	check("reuse keeps the client and context but rechallenges", reused == client and reused.env.context == context
		and h.screensCreated == 1 and not client.config.vaultStatus().ready)
	check("reuse retains the selected conversation", reused.sessions.current().id == before)
	clean(h, client)
	check("unloaded handles cannot remount or send", not client.show() and not client.toggle() and not client.openSession(before) and not client.ask("late"))
end)

case("host permission and question listeners work after hidden authentication", function()
	local h = fixture(); local client = assert(boot(h, { ui = false, reuse = true }))
	authenticate(h, client)
	-- The host-listener contract is about delivery, not the default access mode.
	client.permissions.setMode("ask")
	local session = client.sessions.current()
	local approvals, questions, writes = 0, 0, 0
	local off = session.events:connect(function(event)
		if event.kind == "permission:ask" then approvals = approvals + 1; event.resolve(true, false) end
		if event.kind == "ask:user" then questions = questions + 1; event.resolve("Keep the current settings") end
	end)
	assert(client.tools.register({ name = "embedding_fixture_write", group = "embedding", risk = "write",
		description = "Apply a harmless fixture write", run = function() writes = writes + 1; return "Applied" end }))
	local result, answer
	h.sandbox.task.spawn(function()
		result = client.tools.dispatch({ id = "fixture-write", name = "embedding_fixture_write", arguments = "{}" }, session.toolContext())
		answer = client.tools.dispatch({ id = "fixture-question", name = "ask_user", arguments = json.encode({ question = "Keep the settings?" }) }, session.toolContext())
	end)
	h.settle(3)
	check("a host can resolve live permission requests", result and result.ok and approvals == 1 and writes == 1)
	check("a host can answer questions through their event callback", answer and answer.ok and questions == 1 and answer.text:find("Keep the current settings", 1, true))
	check("request handling retains the hidden normal window", h.screensCreated == 1 and not client.app.window.visible)
	off(); clean(h, client)
end)

case("explicit show and openSession reveal the existing authenticated application", function()
	local h = fixture(); local client = assert(boot(h, { ui = false, reuse = true }))
	authenticate(h, client)
	check("invalid conversation never reveals the app", not client.openSession("absent") and not client.app.window.visible)
	local session = client.sessions.newThread({ title = "Host conversation" })
	check("opening a conversation mounts and selects it", client.openSession(session.id) and client.uiMounted and client.app ~= nil and client.sessions.activeId == session.id)
	check("lazy mount creates only the app screen", h.screensCreated == 1 and liveScreens(h) == 1)
	client.hide()
	check("hiding retains the mounted app", client.uiMounted and not client.app.window.visible)
	check("show selects the requested panel", client.show("providers") and client.app.panel == "providers" and client.app.window.visible)
	client.toggle()
	check("toggle hides without reconstructing", not client.app.window.visible and h.screensCreated == 1)
	client.toggle()
	check("toggle shows the existing app", client.app.window.visible and h.screensCreated == 1)
	clean(h, client)
end)

case("hidden updates preserve context and defer active work behind the password gate", function()
	local context = { ui = false, reuse = true, prompt = "Persistent host context" }
	local h = fixture(); local first = assert(boot(h, context))
	authenticate(h, first)
	local session = first.sessions.current()
	session.ctx.pushUser("Retain across a changed build")
	session.emit("user", { text = "Retain across a changed build" })
	local id = session.id
	local nextClient = assert(boot(h, nil, "embedding-next-build"))
	check("changed build replaces an idle UI-free client", nextClient ~= first and not first.alive and nextClient.alive)
	check("replacement preserves hidden context and conversation", nextClient.env.context == context and nextClient.sessions.threads[id]
		and h.screensCreated == 2 and not nextClient.config.vaultStatus().ready and not nextClient.app.window.visible)
	local active = nextClient.sessions.current(); active.busy = true
	local blocked = boot(h, nil, "embedding-busy-build")
	check("busy UI-free update keeps existing work alive", blocked == nextClient and nextClient.alive and active.busy)
	check("deferred updates retain the password gate", h.screensCreated == 2 and not nextClient.config.vaultStatus().ready and not nextClient.app.window.visible)
	active.busy = false
	clean(h, nextClient)
end)

case("default boot and same-build execution require password entry", function()
	local h = fixture(); local client = assert(boot(h))
	check("default startup mounts behind the gate", client.uiMounted and client.app and not client.app.window.visible and liveScreens(h) == 1)
	authenticate(h, client)
	check("authentication opens the default window", client.app.window.visible)
	check("reuse rechallenges without replacing the client", boot(h, { reuse = true }) == client and not client.app.window.visible and not client.config.vaultStatus().ready)
	authenticate(h, client)
	check("reuse restores a visible window", client.app.window.visible)
	assert(client.hide())
	check("silent reuse also rechallenges a minimized client", boot(h, { reuse = true }) == client and not client.config.vaultStatus().ready)
	authenticate(h, client)
	check("silent reuse keeps the launcher without opening the window", not client.app.window.visible and client.app.launcher.Visible)
	check("unqualified rerun also rechallenges", boot(h) == client and not client.app.window.visible and not client.config.vaultStatus().ready)
	authenticate(h, client)
	check("a normal rerun opens the minimized client after unlock", client.app.window.visible)
	clean(h, client)
end)

case("startup failures drain runtime cleanup with and without a mounted app", function()
	for _, ui in ipairs({ false, true }) do
		local h, drained = fixture(), 0
		local client = boot(h, { ui = ui, onDispose = function() drained = drained + 1 end }, nil, true)
		h.settle(7)
		check("failed startup returns no published handle", client == nil and h.sandbox.UAI == nil)
		check("failed startup drains registered cleanup", drained == 1)
		if ui then
			check("visible startup failure retains only its safe notice", liveScreens(h) == 1 and h.coreGui:FindFirstChild("UAI_Boot")
				and h.byName("BootTitle").Text == "Could not finish startup")
			h.click(assert(h.byName("DismissBootError"))); h.settle(0.2)
		end
		check("failed startup releases screen trees", liveScreens(h) == 0)
		check("failed startup callbacks settle cleanly", #h.errors() == 0)
		if not ui then check("hidden failure creates only the password app screen", h.screensCreated == 1) end
		local retry = assert(boot(h, { ui = false }))
		check("successful startup cleanup allows a retry", retry.alive and liveScreens(h) == 1)
		clean(h, retry)
	end
end)

case("failure during startup cleanup blocks future launches", function()
	local h = fixture()
	local context = { ui = false, onDispose = function() error("fixture cleanup failure") end }
	check("failed startup publishes no live handle", boot(h, context, nil, true) == nil and h.sandbox.UAI == nil)
	check("failed startup cleanup retains exclusive ownership", boot(h, { ui = false }, "failed-startup") == nil
		and liveScreens(h) == 0 and h.screensCreated == 1)
end)

print(string.format("Embedding boot: %d checks, %d failed cases", passed, failed))
if failed > 0 then os.exit(1) end
