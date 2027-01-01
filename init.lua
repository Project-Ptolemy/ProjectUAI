--!globals __UAI_MODULES __UAI_BUILD
-- Bootstrap.
--
-- Everything above this file is a factory of the form `return function(env)`. This
-- is the one chunk that is not: it builds the env, wires the module loader, and
-- mounts the interface. The bundler emits it last, after the module table, so
-- `__UAI_MODULES` is a local in the finished artifact.
--
-- Run it as:
--     loadstring(game:HttpGet("<url>/dist/uai.lua"))()
-- or, when embedding it in a host script, pass a context table:
--     loadstring(...)({ prompt = "You also control X", hooks = { preTool = fn } })

local MODULES = __UAI_MODULES
if type(MODULES) ~= "table" then
	warn("[uai] no module table -- run the bundled dist/uai.lua, not src/init.lua")
	return nil
end

local hostContext = ...
local replacementConfig, replacementVault

local VERSION = "4.3.7"
local FOLDER = "UAI"
-- "stable" on main, "beta" on the beta branch. Only a stable build offers the other.
local CHANNEL = "stable"
local BUILD = type(__UAI_BUILD) == "string" and __UAI_BUILD or VERSION

local slotName = "__ProjectUAIClient"
local registry = _G
local slot, globalTable
if type(getgenv) == "function" then
	local ok, globals = pcall(getgenv)
	if ok and type(globals) == "table" then globalTable = globals end
end

local function detachScreen(app)
	local screen = app and app.screen
	if screen then
		screen:Destroy()
		assert(screen.Parent == nil, "client screen is still attached")
	end
end

local function releaseSlot()
	local wasBusy = slot.busy
	slot.busy = true
	local released = pcall(function()
		slot.marker:Destroy()
		assert(slot.marker.Parent == nil, "client reservation is still attached")
	end)
	if released then rawset(registry, slotName, nil) else slot.blocked = true end
	slot.busy = wasBusy
end

-- Re-running the same build reopens it; a changed build replaces an idle client.
-- Never tear down active work or mount over a cleanup that did not finish.
local function reuse()
	local existing = slot.client
	if existing then
		local function notice(message)
			local shown, toast = pcall(function()
				local overlay = existing.env.loadedModules and existing.env.loadedModules["ui/overlay"]
				if overlay and existing.app and existing.app.screen then return overlay.toast(message, "warn", 7) end
			end)
			if not shown or not toast or not existing.alive then warn("[uai] " .. message) end
		end
		if existing.reloadBlocked then
			notice("The previous client did not finish unloading. Rejoin before loading the update.")
			return existing
		end
		if existing.unloading then
			notice("The previous client is still finishing cleanup. Wait for it to finish before loading UAI again.")
			return existing
		end
		-- Reuse and replacement both begin a fresh password challenge. Retaining
		-- the live key permits safe saves and accepted replies, never new work.
		if existing.config and existing.config.requireVault then
			existing.config.requireVault()
			if existing.app and existing.app.syncCredentialAccess then existing.app.syncCredentialAccess() end
		end
		if existing.build == BUILD then
			local options = type(hostContext) == "table" and hostContext
				or (globalTable and type(globalTable.UAI_CONTEXT) == "table" and globalTable.UAI_CONTEXT) or {}
			if options.safeMode == true and type(existing.recoverUi) == "function" then
				local called, recovered, why = pcall(existing.recoverUi)
				if not called or not recovered then notice(why or "UI mod recovery could not finish; stop outstanding mod work and retry.") end
			end
			if options.reuse ~= true and type(existing.show) == "function" then pcall(existing.show) end
			return existing
		end
		existing.pendingBuild = BUILD
		local modules = existing.env.loadedModules or {}
		local workspace = modules["runtime/code_store"]
		local busy = "Let the current work finish or stop it, then run the loader again."
		local changed = "Your work changed while saving. Run the loader again when you're ready."
		local function needsSave(session)
			return not session.headless and not session.ephemeral and (session.depth or 0) == 0
		end
		-- Host writes can yield. Check the live client on both sides of the saves,
		-- without repeating a write or opening a panel just to inspect its drafts.
		local function blocker(saved)
			if existing.config.vaultStatus and existing.config.vaultStatus().busy then return busy end
			local runner = modules["tools/code_runner"]
			if runner and runner.busy and runner.busy() then return busy end
			for _, id in ipairs({ "runtime/master_vault", "runtime/ui_mods", "runtime/ui_mod_runner", "agent/ui_mod_activation" }) do
				local work = modules[id]
				if work and work.isBusy and work.isBusy() then return busy end
			end
			local child = modules["agent/subagent"]
			if child and #child.running() > 0 then return busy end
			for _, session in pairs(existing.sessions.threads or existing.sessions.list()) do
				if session.busy or session.preparing or session.persistenceWriting then return busy end
				local ctx = session.ctx or {}
				if session.ephemeral and (#(session.log or {}) > 0 or #(ctx.messages or {}) > 0
					or (type(ctx.summary) == "string" and ctx.summary ~= "") or session.named or (session.turns or 0) > 0
					or session.draft or session.goals or session.workflow or (session.hasQueued and session.hasQueued())) then
					return "Save or remove your isolated conversations before running the loader again."
				end
				if saved and needsSave(session) and (not saved[session] or session.persistenceDirty) then return changed end
			end
			if saved and (existing.config.dirty or (workspace and workspace.isDirty and workspace.isDirty())) then return changed end
			local notes = modules["runtime/obsidian_drafts"]
			if notes and notes.list and #notes.list() > 0 then
				return "Save, review or discard your Obsidian drafts before running the loader again."
			end
			local vaultEditor = modules["ui/vault_editor"]
			if vaultEditor and vaultEditor.listDrafts and #vaultEditor.listDrafts() > 0 then
				return "Save or discard your Master Vault drafts before running the loader again."
			end
			local goalsEditor = modules["ui/goals"]
			if goalsEditor and goalsEditor.hasDrafts and goalsEditor.hasDrafts() then
				return "Save or discard your Micro-goals form before running the loader again."
			end
			local modEditor = modules["ui/mods"]
			if modEditor and modEditor.hasDrafts and modEditor.hasDrafts() then
				return "Save or discard your UI mod drafts before running the loader again."
			end
			local composer = existing.app and existing.app.chatPanel and existing.app.chatPanel.composer
			local chatLoops = modules["runtime/chatloops"]
			if chatLoops and #chatLoops.running() > 0 then
				return "Stop your chat loops before running the loader again."
			end
			local composerModule = modules["ui/chat/composer"]
			local quick = modules["ui/quickchat"]
			local function hasText(field)
				return field and type(field.get) == "function" and tostring(field.get()):find("%S") ~= nil
			end
			if (composer and (hasText(composer.field) or #(composer.attachments or {}) > 0))
				or (composerModule and composerModule.hasDrafts and composerModule.hasDrafts()) then
				return "Send or clear your draft and attachments before running the loader again."
			end
			if quick and hasText(quick.field) then
				return "Send or clear your Quick Chat draft before running the loader again."
			end
		end
		local function canReplace(saved)
			local checked, reason = pcall(blocker, saved)
			if checked and not reason then return true end
			notice("Update ready. " .. (checked and reason or "Could not check active work and drafts. This client is staying open."))
			return false
		end
		if not canReplace() then return existing end
		local checkpoints = {}
		local saved, complete, problem = pcall(function()
			if workspace and workspace.preflightReplacement then
				local preserved, why = workspace.preflightReplacement()
				if not preserved then return false, why end
			end
			local fsx = existing.env.require("runtime/fsx")
			if not fsx.enabled then return false end
			if not existing.config.saveNow() then return false end
			for _, session in ipairs(existing.sessions.list()) do
				if needsSave(session) then
					if not existing.sessions.persist(session) then return false end
					checkpoints[session] = true
				end
			end
			replacementConfig = existing.env.require("runtime/util").deepCopy(existing.config.data)
			local vault = modules["runtime/credential_vault"]
			if vault then replacementVault = vault.handoff(replacementConfig.credentialVault) end
			return true
		end)
		if not saved or not complete then
			notice("Update ready. " .. (problem or "Settings and conversations could not be saved, so this client is staying open."))
			return existing
		end
		if slot.client ~= existing or existing.unloading or not canReplace(checkpoints) then return existing end
		if hostContext == nil and existing.env and type(existing.env.context) == "table" then
			hostContext = existing.env.context
		end
		local unloaded, result = pcall(function() return existing.destroy() end)
		local checked, detached = pcall(function()
			return not existing.app or not existing.app.screen or existing.app.screen.Parent == nil
		end)
		if not unloaded or result == false or existing.alive or existing.cleanupFailed or not checked or not detached then
			existing.reloadBlocked = true
			notice("The previous client did not finish unloading. Rejoin before loading the update.")
			return existing
		end
		slot.client = nil
	end
end

-- Services are resolved lazily and memoised. GetService is the correct accessor
-- even for Workspace and Players: a game may have renamed the instance, and
-- indexing `game.Workspace` would then miss.
local services = setmetatable({}, {
	__index = function(cache, name)
		local ok, service = pcall(function() return game:GetService(name) end)
		if not ok or not service then return nil end
		cache[name] = service
		return service
	end,
})

local env = {
	info = { name = "UAI", version = VERSION, build = BUILD, folder = FOLDER, channel = CHANNEL },
	services = services,
}

env.hs = services.HttpService
env.uis = services.UserInputService
env.tween = services.TweenService
env.run = services.RunService
env.guisvc = services.GuiService
env.players = services.Players
env.plr = env.players and env.players.LocalPlayer or nil

local function acquireSlot()
	local held = rawget(registry, slotName)
	if held then return held end
	-- The marker is shared by loader environments in this Roblox client. The
	-- check and parent assignment run without yielding in serial Luau.
	if not env.plr then return nil, "The local player is unavailable. Run the loader after joining." end
	if env.plr:FindFirstChild(slotName) then return nil, "Another loader owns UAI in this Roblox client." end
	local existing = globalTable and rawget(globalTable, "UAI")
	if type(existing) ~= "table" or not (existing.alive or existing.reloadBlocked or existing.unloading) then existing = nil end
	local marker = Instance.new("Folder")
	marker.Name, marker.Archivable = slotName, false
	marker.Parent = env.plr
	assert(marker.Parent == env.plr, "client reservation could not be attached")
	held = { marker = marker, client = existing }
	rawset(registry, slotName, held)
	return held
end

-- The loader. Cycles are an error rather than a hang: a module that is already
-- loading has been reached again, and returning a half-built table would fail
-- somewhere far away from the cause.
local loaded, loading, requireStack = {}, {}, {}

-- How many modules this artifact carries, counted rather than written down: the
-- bundler decides it, and a literal here would go stale on the next build. It is the
-- only denominator available to the boot indicator, and it is deliberately *not*
-- treated as a target -- a normal boot loads about four fifths of it and never
-- reaches the rest, because a panel's module is loaded the first time that panel is
-- opened.
env.moduleTotal = 0
for _ in pairs(MODULES) do env.moduleTotal = env.moduleTotal + 1 end
env.moduleCount = 0

-- The ids under one folder, sorted, for modules that are found rather than listed.
function env.modulesIn(prefix)
	local ids = {}
	for id in pairs(MODULES) do if id:sub(1, #prefix) == prefix then ids[#ids + 1] = id end end
	table.sort(ids)
	return ids
end

function env.require(id)
	local cached = loaded[id]
	if cached ~= nil then return cached end
	if loading[id] then
		local cycle = {}
		for index = 1, #requireStack do cycle[#cycle + 1] = requireStack[index] end
		cycle[#cycle + 1] = id
		error("[uai] circular require: " .. table.concat(cycle, " -> "), 2)
	end
	local factory = MODULES[id]
	if type(factory) ~= "function" then
		error("[uai] no module '" .. tostring(id) .. "'", 2)
	end
	loading[id] = true
	requireStack[#requireStack + 1] = id
	local ok, result = pcall(factory, env)
	requireStack[#requireStack] = nil
	loading[id] = nil
	if not ok then
		error("[uai] module '" .. tostring(id) .. "' failed to load: " .. tostring(result), 2)
	end
	if result == nil then
		error("[uai] module '" .. tostring(id) .. "' returned nothing", 2)
	end
	loaded[id] = result
	env.moduleCount = env.moduleCount + 1
	-- The one hook in the loader, and it exists for the boot indicator: the count is
	-- real work finishing, which is the only progress this client can honestly report
	-- before the interface is up. pcall because a watcher must never be able to stop a
	-- module from loading.
	if env.onModuleLoaded then pcall(env.onModuleLoaded, id, env.moduleCount, env.moduleTotal) end
	return result
end

env.loadedModules = loaded

local startingHandle
local function start()
	env.context = (type(hostContext) == "table" and hostContext)
		or (globalTable and type(globalTable.UAI_CONTEXT) == "table" and globalTable.UAI_CONTEXT)
		or {}
	local mountAtBoot = env.context.ui ~= false
	-- The boot indicator first, before a single other module loads.
	--
	-- It is dependency free on purpose, so it can paint within a frame of execution
	-- rather than after the theme and the control set are built -- the seconds those
	-- take are exactly what it exists to cover, and it used to appear only once three
	-- quarters of them were already spent. It is only a pcall deep because a client
	-- that cannot draw it must still boot: a progress bar is not worth failing a
	-- start over.
	local boot
	if mountAtBoot then pcall(function() boot = env.require("ui/boot").show() end) end

	-- The loader reports real work finishing -- the only honest progress there is
	-- before the interface is up -- and yields on a budget while it does, so the
	-- indicator animates instead of freezing until the mount is done. A Roblox GUI
	-- does not paint until the thread building it yields, and the whole boot used to
	-- run start-to-finish without one; the throttle keeps a fast client from paying
	-- for yields it does not need while still repainting a slow one a few times a
	-- second. pcall on step because a watcher must never stop a module loading.
	local lastYield = os.clock()
	env.onModuleLoaded = function(id, count, total)
		if boot then pcall(boot.step, id, count, total) end
		if os.clock() - lastYield >= 0.03 then
			task.wait()
			lastYield = os.clock()
		end
	end

	-- The interface build is the tail of the boot that module counting cannot see:
	-- once every module is loaded the counter sits still while the window, the
	-- transcript and the composer are constructed -- the single largest synchronous
	-- chunk of the whole start, and where the bar used to jump to four fifths and then
	-- freeze. app.mount calls this at those construction boundaries, so the indicator
	-- yields across them and keeps animating. Set only for the first mount and cleared
	-- with the loader below, so a later rebuild never pays for it.
	if mountAtBoot then
		env.onMountPhase = function(text)
			if boot then pcall(boot.phase, text) end
			task.wait()
		end
	end

	-- Force the first paint before the heavy loading begins, so the indicator is on
	-- screen for the whole of it rather than appearing at the end.
	if boot then task.wait() end

	-- Startup order matters in exactly one place: config has to be read before
	-- anything derives from it, because the theme and the provider list are both
	-- built from stored values.
	if boot then boot.stage("prepare", "Checking capabilities and loading preferences.") end
	local caps = env.require("runtime/caps")
	env.caps = caps
	local log = env.require("runtime/log")
	local config = env.require("runtime/config")

	config.requireVault()
	config.load(replacementConfig, replacementVault)
	replacementConfig, replacementVault = nil, nil
	log.mirror = config.get("logs.mirror", false) == true
	log.setLevel(config.get("logs.level", "info"))
	log.info("boot", string.format("UAI %s starting -- %s", VERSION, caps.summary()))

	-- Asked for early and answered in the background: the place name is what the
	-- conversation list groups by, and it is a web call.
	env.require("runtime/place").resolve()

	env.require("agent/hooks").adoptContext()
	env.require("agent/registry").load()

	-- Before anything reads the provider list: saved records keep the attribution
	-- headers they were created with, so the repository move has to be carried into
	-- existing installs here rather than only into records created from now on.
	env.require("provider/registry").migrate()

	-- The workspace migration, before anything that reads files/: the file tools,
	-- the paste fallbacks, the attach menu. For a returning user with older files
	-- this is the step between "it used to see my notes" and the tidy layout, so it
	-- is reported through the boot indicator while it happens rather than logged
	-- where nobody looks. A fresh install sweeps an empty root and reports nothing.
	if boot then boot.stage("restore", "Restoring your workspace and conversations.") end
	pcall(function()
		local fsx = env.require("runtime/fsx")
		local alreadyMigrated = config.get("fs.migrated", false) == true
		local hasDisplacedSkills = fsx.isDir("skills", { scope = "files" })
		if alreadyMigrated and not hasDisplacedSkills then return end

		local swept = fsx.list("")
		local pending = 0
		for _, entry in ipairs(swept) do
			if not tostring(entry.path or ""):find("/", 1, true) then
				local name = tostring(entry.name or "")
				local clientOwns = name == "files" or name == "pastes" or name == "skills" or fsx.isClientState(name)
				if not clientOwns then pending = pending + 1 end
			end
		end
		if (pending > 0 or hasDisplacedSkills) and boot then
			boot.phase("Updating your workspace layout.")
		end
		local moved = fsx.migrate(function(count, name)
			if boot then boot.phase(string.format("Moved %d: %s", count, name)) end
		end)
		if moved and moved > 0 and boot then
			boot.phase(string.format("Moved %d file(s) into files/", moved))
		end
		config.set("fs.migrated", true)
		config.save()
		fsx.ensure("skills")
		fsx.ensure("files")
	end)

	local sessions = env.require("agent/session")
	sessions.restore()
	local workflow = env.require("runtime/script_workflow")
	env.require("runtime/dispose").add(env.require("runtime/code_store").changed:connect(function(event)
		if event.kind == "source" or event.kind == "create" or event.kind == "delete" then
			for _, session in ipairs(sessions.list()) do workflow.invalidate(session) end
		end
	end), "Script goal source revisions")

	-- After the restore, because the first run recovers the real message history out
	-- of whatever transcripts are already on disk, and before the interface, because
	-- the home card reads it as soon as it builds.
	env.require("agent/stats").init()

	local app, handle
	local mounting, mountFailure = false, nil
	local function mountApp()
		if handle and not handle.alive then return nil, "client is unloaded" end
		if mounting then return nil, "interface is already mounting" end
		if mountFailure then return nil, mountFailure end
		mounting = true
		local ok, why = pcall(function()
			app = env.require("ui/app")
			if handle then handle.app = app end
			app.mount()
			if not app.screen or not app.screen.Parent then error("nowhere to parent the interface", 0) end
		end)
		mounting = false
		if not ok then
			mountFailure = tostring(why)
			log.error("app", "could not mount interface", mountFailure)
			return nil, mountFailure
		end
		if handle then handle.uiMounted = true end
		return app
	end
	-- Even an embedding that hides the application must present its password
	-- prompt. The app keeps its normal window hidden after UI-free authentication.
	if boot then boot.stage("interface", "Preparing your workspace controls.") end
	local mounted, mountWhy = mountApp()
	if not mounted then error(mountWhy, 0) end
	if mountAtBoot then
		app.show(config.get("ui.panel", "chat"))
	else
		-- A hidden client still has a selected conversation for the bridge and ask().
		sessions.current()
	end

	-- Mount callbacks are only needed during initial construction.
	env.onMountPhase = nil

	-- After the interface, because the bridge attaches to whichever thread is
	-- active and the interface is what establishes that on a fresh install.
	-- The desktop app is discovered automatically on its dedicated local port.
	local bridge = env.require("net/bridge")

	-- The handle a host script (or the user, from a console) can drive.
	-- Declared before it is populated: `local handle = { ... }` does not put `handle`
	-- in scope inside its own initialiser, so every closure below that reaches for
	-- `handle` would have captured a nil global instead. `destroy` did exactly that,
	-- which is why unloading raised rather than unloading.
	handle = {
		alive = true,
		uiMounted = app ~= nil and app.screen ~= nil and app.screen.Parent ~= nil,
		version = VERSION,
		build = BUILD,
		env = env,
		app = app,
		sessions = sessions,
		config = config,
		log = log,
		caps = caps,
		bridge = bridge,
		hooks = env.require("agent/hooks"),
		permissions = env.require("agent/permissions"),
		providers = env.require("provider/registry"),
		tools = env.require("agent/registry"),
		toggle = function()
			local mounted, why = mountApp()
			if not mounted then return false, why end
			mounted.toggle()
			return true
		end,
		show = function(panel)
			local mounted, why = mountApp()
			if not mounted then return false, why end
			mounted.show(panel)
			return true
		end,
		hide = function()
			if not handle.alive then return false, "client is unloaded" end
			if app then app.hide() end
			return true
		end,
		openSession = function(id)
			if not handle.alive then return false, "client is unloaded" end
			if id ~= nil and not sessions.threads[id] then return false, "conversation no longer exists" end
			local mounted, why = mountApp()
			if not mounted then return false, why end
			return mounted.openSession(id)
		end,
		ask = function(text)
			if not handle.alive then return false, "client is unloaded" end
			local session = sessions.current()
			return session.send(text)
		end,
		-- The kill switch. Destroying the ScreenGui is not unloading: timers keep
		-- ticking, input handlers keep firing on the service, and a config write
		-- would rebuild an interface that is no longer on screen. Everything that
		-- outlives the instance tree registers a cleanup in runtime/dispose, and
		-- this is what drains it.
		--
		--     getgenv().UAI.destroy()
		destroy = function()
			if handle.unloading then return false, "The client is still finishing cleanup." end
			if not handle.alive then return 0 end
			if slot.client ~= handle then return false, "The client is still starting." end
			if config.vaultStatus().busy then
				return false, "Finish or cancel credential storage before unloading UAI."
			end
			local knowledge = env.loadedModules and env.loadedModules["runtime/master_vault"]
			if knowledge and knowledge.isBusy and knowledge.isBusy() then
				return false, "Finish the Master Vault write before unloading UAI."
			end
			for _, id in ipairs({ "runtime/ui_mods", "runtime/ui_mod_runner", "agent/ui_mod_activation" }) do
				local work = env.loadedModules and env.loadedModules[id]
				if work and work.isBusy and work.isBusy() then
					return false, "Finish or disable the UI mod application, write or native startup before unloading UAI."
				end
			end
			handle.unloading, handle.alive = true, false
			-- Invalidate all turns immediately. The disposer owns cancellation and
			-- final dirty saves once; aborting here used to rewrite every history and
			-- refresh the sidebar, then repeat the same work during disposal.
			sessions.beginShutdown()
			local ran, failed = env.require("runtime/dispose").drain()
			local screenOk = pcall(detachScreen, app)
			handle.uiMounted = false
			handle.cleanupFailed = not screenOk or #(failed or {}) > 0
			if handle.cleanupFailed then handle.reloadBlocked = true end
			pcall(function() config.saveNow() end)
			env.require("runtime/util").clearTextCache()
			log.info("boot", string.format("unloaded -- %d cleanups run", ran or 0))
			for _, problem in ipairs(failed or {}) do
				log.warn("boot", "cleanup failed", problem)
			end
			handle.unloading = false
			if not handle.cleanupFailed then
				if globalTable and rawget(globalTable, "UAI") == handle then pcall(rawset, globalTable, "UAI", nil) end
				slot.client = nil
				if not slot.busy then releaseSlot() end
			end
			return ran
		end,
		unload = function() return handle.destroy() end,
	}
	startingHandle = handle
	env.exitClient = function() return handle.destroy() end
	env.getClient = function() return handle end
	env.prepareUiMod = function()
		if not handle.alive or not app or app.disposed then return false, "The mod interface is unavailable" end
		app.flushAppearance()
		return true
	end
	handle.sdk = env.require("embedding/sdk").attach(handle)
	handle.safeMode = env.context.safeMode == true
	handle.disableUiMods = function()
		if not handle.alive then return { ok = false, text = "The client is unloaded" } end
		return env.require("agent/ui_mod_activation").disable()
	end
	handle.recoverUi = function()
		if not handle.alive then return false, "The client is unloaded" end
		env.context.safeMode, handle.safeMode = true, true
		local disabled = handle.disableUiMods()
		-- Recreate base tokens even when a script edited the theme tables directly.
		env.require("ui/theme").rebuild()
		app.flushAppearance()
		if env.require("runtime/ui_mod_runner").isBusy() then
			return false, "Safe mode is active and registered resources were released. Raw or native mod work is still outstanding; wait for it to finish."
		end
		return disabled.ok, disabled.text
	end
	-- Pairing and discovery wait until setup/unlock succeeds. Warm challenges
	-- retain accepted transport ownership; those modules gate new admissions.
	local linksStarted = false
	local function startLinks()
		if linksStarted or not handle.alive or config.accessProblem() or config.vaultStatus().busy then return end
		linksStarted = true
		handle.providers.migrate()
		local bridgeOk, bridgeWhy = bridge.sync()
		if not bridgeOk and bridgeWhy then log.warn("bridge", "not started", bridgeWhy) end
		env.require("net/relay_link").ensure()
	end
	env.require("runtime/dispose").add(config.changed:connect(function(path)
		if path == "security.vault" then startLinks() end
	end), "password-gated connections")
	app.syncCredentialAccess()
	startLinks()

	env.onModuleLoaded = nil
	if boot then
		pcall(boot.done, "Your workspace is ready.")
		env.require("runtime/dispose").add(boot.destroy, "Startup card")
	end
	log.info("boot", "ready")
	app.finishStartup()
	slot.client = handle
	if globalTable then pcall(rawset, globalTable, "UAI", handle) end
	-- After everything else is up, so a mod the user chose to start with the client meets
	-- the same finished client that Apply does.
	if not env.context.safeMode then
		env.require("runtime/clock").spawn(function()
			local called, started, why = pcall(function() return env.require("runtime/ui_mod_autostart").start() end)
			if not handle.alive then return end
			if not called then log.warn("mods", "automatic start stopped", started)
			elseif not started and why then env.require("ui/overlay").toast(why, "warn", 7) end
		end)
	end
	return handle
end

local function cleanupStartup(why)
	env.onModuleLoaded = nil
	env.onMountPhase = nil
	if startingHandle then startingHandle.alive = false end
	local disposer = loaded["runtime/dispose"]
	local drained, failures = true, nil
	if disposer then
		local ok, _, failed = pcall(disposer.drain)
		drained, failures = ok, failed
	end
	local detached = pcall(detachScreen, loaded["ui/app"])
	slot.blocked = not drained or #(failures or {}) > 0 or not detached
	local boot = loaded["ui/boot"]
	if boot then pcall(boot.fail, why) end
end

-- The Main or Beta question is off: every run starts this build. Uncomment to restore it.
--[==[
-- A plain run of the released loader asks which build to start. A script that passes
-- a context, or sets getgenv().UAI_CHANNEL to "main" or "beta", has already decided.
-- An executor without getgenv can set it in _G.
if CHANNEL == "stable" and hostContext == nil and not rawget(registry, "__ProjectUAIChosen")
	and not (globalTable and type(globalTable.UAI_CONTEXT) == "table") then
	local picked, choice, close = pcall(function()
		local channel = env.require("ui/channel")
		local wanted = channel.valid((globalTable and globalTable.UAI_CHANNEL) or rawget(registry, "UAI_CHANNEL"))
		if wanted then return wanted end
		return channel.ask()
	end)
	if not picked then
		warn("[uai] The version choice could not be shown: " .. tostring(choice))
	elseif not choice then
		warn("[uai] Choose a version in the card that is already open.")
		return nil
	elseif choice == "beta" then
		local run, why = env.require("ui/channel").fetch()
		if close then close() end
		if run then
			-- Whatever the branch holds, the answer stands: it must not ask again.
			rawset(registry, "__ProjectUAIChosen", true)
			local started, handle = pcall(run)
			rawset(registry, "__ProjectUAIChosen", nil)
			if not started then warn("[uai] Beta stopped while starting: " .. tostring(handle)) end
			return started and handle or nil
		end
		warn("[uai] Beta " .. tostring(why) .. ". Starting Main instead.")
	elseif close then close() end
end
]==]

local claimed, reservation, reason = pcall(acquireSlot)
if not claimed or not reservation then
	warn("[uai] " .. (claimed and reason or "Could not establish exclusive client ownership."))
	return nil
end
slot = reservation
if slot.busy then
	warn("[uai] Another UAI launch is in progress.")
	return slot.client
end
if slot.blocked then
	warn("[uai] The previous client did not finish cleanup. Rejoin before loading UAI again.")
	return nil
end

slot.busy = true
local starting = false
local ok, result = pcall(function()
	local existing = reuse()
	if existing then return existing end
	starting = true
	return start()
end)
if not ok then
	warn("[uai] failed to start: " .. tostring(result))
	warn("[uai] Please report this on our Discord with a screenshot of the console: https://discord.gg/9xYyyYuKap")
	if starting then cleanupStartup(result) end
end
if not slot.client and not slot.blocked then releaseSlot() end
slot.busy = false
if ok then return result end
return nil
