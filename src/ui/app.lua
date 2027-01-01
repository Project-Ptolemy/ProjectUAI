-- The application shell: the ScreenGui, the launcher, the window, navigation, and
-- the wiring between the session and the interface.
--
-- Surfaces here are pure functions of state, which is what makes the rebuild on a
-- layout-mode change safe: the transcript replays from the session log, every
-- panel re-reads config, and nothing is lost by throwing the tree away.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local place = env.require("runtime/place")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")
	local icons = env.require("ui/icons")
	local dispose = env.require("runtime/dispose")
	local P = env.require("ui/primitives")
	local overlay = env.require("ui/overlay")
	local quickchat = env.require("ui/quickchat")
	local windowModule = env.require("ui/window")
	local sidebarModule = env.require("ui/sidebar")
	local sessions = env.require("agent/session")
	local providers = env.require("provider/registry")
	local usage = env.require("agent/usage")

	-- Chat, Cowork and Code share the mode switch. Master Vault has its own row;
	-- the remaining destinations are reached from the app menu or sidebar More.
	local PANELS = {
		{ id = "chat", label = "Chat", icon = "message" },
		{ id = "cowork", label = "Cowork", icon = "monitor" },
		{ id = "code", label = "Code", icon = "code" },
		{ id = "vault", label = "Master Vault", icon = "book" },
		{ id = "mods", label = "Mod workspace", icon = "palette" },
		{ id = "agents", label = "Subagents", icon = "bot" },
		{ id = "providers", label = "Providers", icon = "plug" },
		{ id = "tools", label = "Tools", icon = "wrench" },
		{ id = "infinite", label = "Infinite Yield", icon = "infinity" },
		{ id = "settings", label = "Settings", icon = "gear" },
		{ id = "logs", label = "Logs", icon = "document" },
	}

	local M = { panel = config.get("ui.panel", "chat"), built = false, history = { entries = {}, index = 0 },
		suppressInitialShow = env.context and env.context.ui == false }
	local credentialGate, accessSyncing, restoreHidden
	local function credentialAccessRequired()
		local vault = config.vaultStatus()
		return vault.required == true and vault.ready ~= true
	end
	-- The language comes before the password, so that screen is already in it. A client
	-- that was started hidden asks when it is first shown.
	local picker = env.require("ui/language_picker")
	local function languageRequired() return picker.needed() and (credentialAccessRequired() or not M.suppressInitialShow) end
	local function accessRequired() return credentialAccessRequired() or languageRequired() end
	local function languageChosen()
		credentialGate = nil
		if M.flushAppearance then M.flushAppearance() end
		M.syncCredentialAccess()
	end

	-- Recheck at every public entry point as well as the runtime notification.
	-- The hidden window and launcher cannot be exposed by closing the gate.
	local function syncAccess()
		if accessRequired() then
			local entering = not M.credentialsGated
			-- A warm password challenge temporarily hides both surfaces. Restore
			-- a minimized client to its launcher unless an explicit show follows.
			if M.credentialsGated == false then restoreHidden = M.window and not M.window.visible end
			M.credentialsGated = true
			if M.window then M.window.hide(); M.window.root.Visible = false end
			if M.launcher then M.launcher.Visible = false end
			quickchat.hide()
			if quickchat.root then quickchat.root.Visible = false end
			pcall(function()
				local field = env.uis:GetFocusedTextBox()
				if field and M.window and field:IsDescendantOf(M.window.root) then field:ReleaseFocus() end
			end)
			if entering then overlay.closeAll() end
			if languageRequired() then
				credentialGate = picker.open({ onChoose = languageChosen })
			else
				credentialGate = env.require("ui/credentialvault").open("required", { onClose = M.syncCredentialAccess })
			end
			return false
		end
		local wasGated = M.credentialsGated
		M.credentialsGated = false
		-- An operation publishes ready before returning to its dialog. Let that
		-- dialog finish and report verified success instead of cancelling it here.
		if credentialGate and not credentialGate.closed and not credentialGate.operationPending then credentialGate.close() end
		credentialGate = nil
		if wasGated then
			if M.launcher then M.launcher.Visible = not M.suppressInitialShow end
			if M.window and not M.suppressInitialShow and not restoreHidden then M.window.show() end
			restoreHidden = nil
		end
		return true
	end
	function M.syncCredentialAccess()
		if M.disposed or dispose.draining or not M.screen or not M.screen.Parent then return not accessRequired() end
		if accessSyncing then return not accessRequired() end
		accessSyncing = true
		local ok, open = pcall(syncAccess)
		-- A failure must not leave this marked as running, or no later call would ask.
		accessSyncing = false
		if not ok then error(open, 0) end
		return open
	end

	local KOFI_URL = "https://ko-fi.com/davidkreutzer"
	local DONATION_PLACE_ID = 80876331264594

	function M.joinDiscord()
		if not M.syncCredentialAccess() then return end
		return env.require("ui/community").open()
	end

	-- Supporting the project, from the profile menu. Donations are optional, and
	-- neither route works from a client GUI by itself: the Ko-fi link goes to the
	-- clipboard and the Roblox route moves the player to the donation place, behind
	-- a confirmation because a teleport is not reversible from here.
	function M.teleportToDonationPlace()
		local ok, err = pcall(function()
			env.services.TeleportService:Teleport(DONATION_PLACE_ID, env.plr)
		end)
		if ok then
			overlay.toast("Teleporting to the Project Ptolemy donation place", "good", 3)
		else
			overlay.toast("Could not start the teleport: " .. tostring(err), "bad", 4)
		end
	end

	function M.donate()
		if not M.syncCredentialAccess() then return end
		local modal = overlay.modal({
			title = "Support Project Ptolemy",
			description = "Project UAI is free. Donations pay for the servers and the time that keep it running.",
			width = theme.size.modal,
		})
		if not modal then return end
		local community = env.require("runtime/community")
		community.markShown("donate")
		local options = P.card(modal.content, { name = "DonationOptions", padding = theme.space.md,
			gap = theme.space.sm, bg = theme.color.surface, layoutOrder = 1 })
		P.text(options, { text = "Choose how to support us", role = "label",
			size = UDim2.new(1, 0, 0, 0), auto = "Y", wrap = true, layoutOrder = 1 })
		P.text(options, {
			name = "DonationNote",
			text = "Robux donations go to the Project Ptolemy donation place; supporters are thanked in our Discord. "
				.. "Ko-fi copies its link, which you can open in a browser. Choosing either pauses this reminder for two weeks.",
			role = "small",
			color = theme.color.textSecondary,
			wrap = true,
			auto = "Y",
			size = UDim2.new(1, 0, 0, 0),
			layoutOrder = 2,
		})
		P.button(modal.footer, { name = "DonationLater", text = "Not now", variant = "ghost", size = "sm",
			layoutOrder = 0, onClick = function() modal.close() end })
		P.button(modal.footer, {
			text = "Ko-fi",
			variant = "secondary",
			size = "sm",
			layoutOrder = 1,
			onClick = function()
				community.rest("donate")
				modal.close()
				if caps.clipboard then
					local ok = env.require("runtime/clipboard").write(KOFI_URL)
					overlay.toast(ok and "Ko-fi link copied" or KOFI_URL, ok and "good" or "info", ok and 2 or 4)
				else
					overlay.toast(KOFI_URL, "info", 4)
				end
			end,
		})
		P.button(modal.footer, {
			text = "Donate with Robux",
			variant = "primary",
			size = "sm",
			layoutOrder = 2,
			onClick = function()
				modal.close()
				overlay.confirm({
					title = "Open the donation place?",
					description = "Roblox will move you to the Project Ptolemy donation place. "
						.. "Your conversations and settings are saved before you leave.",
					confirmText = "Teleport",
					onConfirm = function() community.rest("donate"); M.teleportToDonationPlace() end,
				})
			end,
		})
		return modal
	end

	-- Where a client GUI can live. gethui is the sturdiest under an executor
	-- (nothing in the game can see it); CoreGui is next; PlayerGui always works but
	-- is wiped on respawn, so it is the last resort.
	local function parentGui()
		if caps.fn.gethui then
			local ok, container = pcall(caps.fn.gethui)
			if ok and container then return container end
		end
		local okCore, coreGui = pcall(function() return env.services.CoreGui end)
		if okCore and coreGui then return coreGui end
		if env.plr then
			local playerGui = env.plr:FindFirstChild("PlayerGui") or env.plr:WaitForChild("PlayerGui")
			if playerGui then return playerGui end
		end
		return nil
	end

	function M.mount()
		if M.disposed or dispose.draining then return M end
		if M.screen and M.screen.Parent then M.syncCredentialAccess(); return M end

		local container = parentGui()
		if not container then
			log.error("app", "nowhere to parent the interface")
			return M
		end

		local screen = Instance.new("ScreenGui")
		screen.Name = "UAI_" .. tostring(math.floor(clock.ms() % 100000))
		screen.ResetOnSpawn = false
		screen.IgnoreGuiInset = false
		screen.DisplayOrder = 2147480000
		screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		-- Safe-area handling: on a notched phone the interface must not sit under the
		-- cutout, and on a console it must stay inside the title-safe region.
		pcall(function() screen.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
		pcall(function() screen.SafeAreaCompatibility = Enum.SafeAreaCompatibility.FullscreenExtension end)
		screen.Parent = container
		M.screen = screen
		env.root = screen
		local stopApp = dispose.add(function() M.disposed = true end, "app lifetime")
		screen.Destroying:Connect(stopApp)

		responsive.init(screen)
		theme.rebuild()
		theme.watchSeasonal(screen)
		overlay.mount(screen)

		-- Quick chat lives on the overlay layer and outlives every rebuild: it holds no
		-- transcript of its own, only a field, so there is nothing in it to rebuild.
		quickchat.mount(overlay.layer)
		quickchat.bind()

		M.buildLauncher()
		M.buildWindow()
		dispose.add(config.changed:connect(function(path)
			if path == nil or path == "security" or path == "security.vault" then M.syncCredentialAccess() end
		end), "app.credentialAccess")
		M.syncCredentialAccess()

		-- Layout switches retain the original panes. Theme changes (accent,
		-- density, text scale, either font, the code palette, the reading width)
		-- rebuild too: colours and metrics are read at build time by design, which
		-- keeps every component free of subscription bookkeeping.
		--
		-- Both are registered for disposal, because after an unload a config write must
		-- not rebuild an interface that is no longer there.
		dispose.add(responsive.modeChanged:connect(function()
			if theme.handheld ~= responsive.isMobile() or theme.compactShell ~= (responsive.isMobile() and not responsive.isRoomy()) then
				theme.rebuild()
			else
				M.layoutNavigation()
			end
		end), "app.modeChanged")

		local themePending = false
		local rebuildForTheme, cancelThemeRebuild = clock.debounce(function()
			themePending = false
			M.rebuild("theme")
		end, 0.2)
		local stopTheme = theme.changed:connect(function() themePending = true; rebuildForTheme() end)
		function M.flushAppearance()
			if not themePending or M.disposed then return end
			themePending = false; cancelThemeRebuild(); M.rebuild("ui-mod")
		end
		dispose.add(function() stopTheme(); cancelThemeRebuild() end, "app.themeChanged")

		-- Two settings decide what a transcript row *shows* rather than how it looks, so
		-- the theme's token list does not cover them and nothing else would notice they
		-- moved. Every row reads them at build time like everything else here, which
		-- meant the switch did nothing to the rows already on screen: turning reasoning
		-- on left the conversation exactly as it was, which reads as a broken toggle
		-- rather than as a setting that applies from the next turn.
		local VIEW_KEYS = {
			["ui.showReasoning"] = true,
			["ui.showToolCode"] = true,
			["ui.showActivity"] = true,
			["ui.suggestReplies"] = true,
		}
		local rebuildForView, cancelViewRebuild = clock.debounce(function()
			M.rebuild("view setting")
		end, 0.2)
		local stopView = config.changed:connect(function(path)
			if path == "ui.sidebarCollapsed" then M.layoutNavigation() end
			if VIEW_KEYS[tostring(path)] then rebuildForView() end
		end)
		dispose.add(function() stopView(); cancelViewRebuild() end, "app.viewSettings")

		-- One policy owns shortcuts; typing, other dialogs and hidden windows keep
		-- their input. The connection belongs to this mounted application.
		local stopShortcuts = dispose.connection(env.uis.InputBegan:Connect(function(input, processed)
			if not M.window or not M.screen.Enabled then return end
			-- An embedding host that has not shown the interface keeps it hidden.
			if not M.window.visible and M.suppressInitialShow then return end
			local ok, modifiers, focused = pcall(function()
				local function held(left, right) return env.uis:IsKeyDown(left) or env.uis:IsKeyDown(right) end
				return {
					control = held(Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl),
					shift = held(Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift),
					alt = held(Enum.KeyCode.LeftAlt, Enum.KeyCode.RightAlt),
				}, env.uis:GetFocusedTextBox() ~= nil
			end)
			if not ok then return end
			local action = env.require("runtime/shortcuts").resolve(input.KeyCode.Name, modifiers, {
				focused = focused, processed = processed, overlay = #overlay.open > 0,
				hidden = not M.window.visible, gated = credentialAccessRequired(), disposed = M.disposed or dispose.draining,
			})
			if action == "window" then M.toggle()
			elseif action == "commands" then M.showCommands()
			elseif action == "new" then M.newConversation()
			elseif action == "search" then M.showSearch()
			elseif action == "settings" then M.showSettingsDialog("general")
			elseif action == "focus" then M.focusComposer()
			elseif action == "outline" then M.showOutline()
			elseif action == "promptPrevious" then M.stepPrompt(-1)
			elseif action == "promptNext" then M.stepPrompt(1) end
		end), "app.shortcuts")
		screen.Destroying:Connect(stopShortcuts)

		-- Any conversation working is worth the launcher's dot, not just the open one:
		-- switching conversation does not stop the one you left. The list fires on every
		-- busy transition. Unread replies have their own badge, so the pulse only
		-- represents work that is actually still running.
		dispose.add(sessions.listChanged:connect(function()
			if not M.window then return end
			M.setLauncherBusy(sessions.busyCount() > 0 and not M.window.visible)
			M.syncNav()
		end), "app.busyPulse")
		dispose.add(providers.changed:connect(function() M.syncSubtitle() end), "app.subtitle")
		dispose.add(sessions.usageChanged:connect(function() M.syncRequestCount() end), "app.requestCount")

		-- Notifications for background conversations -----------------------------
		--
		-- The window can be closed for the whole of a long turn, and until now the only
		-- sign anything happened was a dot that was already pulsing while it ran. A
		-- finished answer, a failed request and a stopped turn are the three things
		-- someone minimized is waiting on, and they can come from any conversation --
		-- switching away does not stop the one you left.
		--
		-- Two outputs: a toast (the overlay layer sits on the ScreenGui, not the window,
		-- so it shows over the game with the window closed) and a count on the launcher
		-- that survives however long the user takes to look.
		M.notifications = {}
		local function note(kind, text, tone, session)
			local entry = {
				kind = kind,
				text = text,
				tone = tone,
				-- Keep navigation and acknowledgement tied to this conversation.
				sessionId = session and session.id or nil,
				at = clock.ms(),
			}
			M.notifications[#M.notifications + 1] = entry
			-- Bounded, same reasoning as the request history: an overnight session
			-- would otherwise pile hundreds onto a list nobody scrolls.
			while #M.notifications > 30 do
				local oldest = table.remove(M.notifications, 1)
				if oldest.toast then oldest.toast.close(true) end
			end
			M.setLauncherBadge(#M.notifications)
			if config.get("ui.notifications", true) ~= false and not accessRequired() and not M.suppressInitialShow then
				local heading = ({ turn = "Reply ready", error = "Task failed", stop = "Task stopped" })[kind] or "Project UAI"
				entry.toast = overlay.toast(text, tone, 6, {
					title = heading .. (session and session.title and ("  ·  " .. session.title) or ""),
					actionText = "Open chat",
					onActivate = function()
						if not M.openSession(entry.sessionId) then
							M.readNotifications(entry.sessionId)
							overlay.toast("This conversation is no longer available.", "info")
						end
					end,
				})
			end
			return entry
		end

		local function notificationFor(session, event)
			local kind = event.kind
			if kind == "turn:end" then
				-- Failed turns already emitted an error; do not follow it with a
				-- second notification calling the failed work a successful reply.
				if event.failed then return end
				local reply = util.trim(tostring(event.text or ""))
				local short = util.ellipsis(env.require("ui/markdown").plain(reply ~= "" and reply or "Task finished."), 160)
				note("turn", short, "good", session)
			elseif kind == "error" then
				note("error", "Could not finish: " .. util.ellipsis(tostring(event.message or "error"), 160),
				"bad", session)
			elseif kind == "abort" then
				note("stop", "Task stopped.", "warn", session)
			end
		end

		dispose.add(sessions.anyEvent:connect(function(session, event)
			if not M.window then return end
			if not session or session.headless then return end
			-- A visible conversation is already reporting its own progress. Other
			-- conversations still need a notice, including while Settings is open.
			if M.window.visible and M.panel == "chat" and sessions.activeId == session.id then return end
			notificationFor(session, event)
		end), "app.notifications")

		-- The prompt watch is client-wide and starts with the interface, so a
		-- conversation that asks for permission before anything has been opened is still
		-- answered.
		env.require("ui/panels/permission").watch()
		-- Same shape, same reason: a question can arrive from a conversation nobody is
		-- looking at, and the turn it belongs to is parked until it is answered.
		env.require("ui/panels/ask").watch()
		local releaseCommunity = dispose.add(env.require("ui/community").watch(M), "community invitation")
		screen.Destroying:Connect(releaseCommunity)
		dispose.add(env.require("ui/report").watch(M), "problem report offer")
		-- The tutorial owns its pending display and screen-destruction listener.
		-- It waits for a visible, available window after the boot indicator leaves.
		dispose.add(env.require("ui/tutorial").firstRun(M), "intro tour")
		dispose.add(env.require("ui/host_notice").watch(M), "host notice")

		log.info("app", "interface mounted in " .. tostring(container.Name) .. " as " .. responsive.mode)
		return M
	end

	-- Called only after bootstrap completes. Authentication and visibility are
	-- checked by the notice watcher, so UI-hidden embeddings keep it pending.
	function M.finishStartup()
		if M.startupReady or M.disposed then return end
		M.startupReady = true
		dispose.add(env.require("ui/changelog").oncePerRelease(M), "release notice")
	end

	-- Launcher ---------------------------------------------------------------

	-- How far a press has to travel before it counts as a drag rather than a click.
	-- The window uses the same number for the same reason; both are here rather than
	-- shared because a shared one would be a module for one integer.
	local DRAG_SLOP = 6

	function M.buildLauncher()
		if M.launcher and M.launcher.Parent then return end
		local diameter = math.max(theme.size.launcher, responsive.minTarget())

		local button = Instance.new("TextButton", M.screen)
		button.Name = "Launcher"
		button.Visible = not accessRequired() and not M.suppressInitialShow
		button.Text = ""
		button.AutoButtonColor = false
		button.BackgroundColor3 = theme.color.surfaceRaised
		button.BorderSizePixel = 0
		button.Size = UDim2.fromOffset(diameter, diameter)
		button.AnchorPoint = Vector2.new(0, 0)
		button.ZIndex = theme.z.header
		button.Selectable = true
		-- A rounded tile rather than a circle, with the mark in it: the same shape an
		-- application icon is, which reads as a thing you open rather than as a bubble
		-- someone left on the screen.
		P.corner(button, theme.radius.lg)
		local outline = P.stroke(button, theme.color.border)

		local preferred
		if config.get("ui.launcher.placed", false) then
			preferred = Vector2.new(config.get("ui.launcher.x", 0), config.get("ui.launcher.y", 0))
		end
		local function positionAt(x, y)
			local bounds = responsive.usableRect(M.screen, theme.space.xs, false)
			button.Position = UDim2.fromOffset(
				math.floor(util.clamp(x, bounds.x, math.max(bounds.x, bounds.x + bounds.width - diameter))),
				math.floor(util.clamp(y, bounds.y, math.max(bounds.y, bounds.y + bounds.height - diameter))))
		end
		-- The space a press was measured in. A press survives any change that leaves it alone.
		local area
		local function placementArea()
			local bounds = responsive.usableRect(M.screen, theme.space.xs, false)
			return table.concat({ bounds.x, bounds.y, bounds.width, bounds.height,
				math.max(theme.size.launcher, responsive.minTarget()) }, "|")
		end
		local function layout()
			diameter = math.max(theme.size.launcher, responsive.minTarget())
			button.Size = UDim2.fromOffset(diameter, diameter)
			area = placementArea()
			local bounds = responsive.usableRect(M.screen, theme.space.lg)
			positionAt(preferred and preferred.X or bounds.x + bounds.width - diameter,
				preferred and preferred.Y or bounds.y + bounds.height - diameter)
		end
		layout()

		icons.brand(button, theme.size.iconLarge)

		local pulse = P.statusDot(button, {
			diameter = theme.size.dot,
			color = theme.color.accent,
			anchor = Vector2.new(1, 0),
			position = UDim2.new(1, theme.space.hair, 0, -theme.space.hair),
		})
		pulse.Visible = false

		-- The missed-notification count, on the edge the pulse is not: a small filled
		-- pill with the number in it, which says "three things happened" where a dot
		-- says only "something did". Built here so it exists before the first note
		-- lands, and hidden until there is a count to show.
		local badge = P.frame(button, {
			name = "LauncherBadge",
			bg = theme.color.danger,
			radius = theme.radius.pill,
			anchor = Vector2.new(0, 1),
			position = UDim2.new(0, -theme.space.hair, 1, theme.space.hair),
			size = UDim2.fromOffset(0, 0),
			zIndex = theme.z.header + 2,
		})
		local badgeCount = P.text(badge, {
			name = "LauncherBadgeCount",
			text = "",
			role = "caption",
			line = theme.line.tight,
			color = theme.color.textOnAccent,
			size = UDim2.new(1, 0, 1, 0),
			align = "Center",
			alignY = "Center",
			zIndex = theme.z.header + 3,
		})
		badge.Visible = false

		local capture = env.require("runtime/remote_capture")
		local captureBadge = P.frame(button, {
			name = "LauncherCapture", bg = theme.color.danger, radius = theme.radius.sm,
			anchor = Vector2.new(0.5, 1), position = UDim2.new(0.5, 0, 1, 0),
			size = UDim2.new(1, 0, 0, theme.text.caption.height + theme.space.xxs), zIndex = theme.z.header + 4,
		})
		local captureLabel = P.text(captureBadge, { text = "REC", role = "caption", color = theme.color.textOnAccent,
			size = UDim2.fromScale(1, 1), align = "Center", alignY = "Center", zIndex = theme.z.header + 5 })
		local function captureStatus()
			local state = capture.status
			captureBadge.Visible = state == "running" or state == "paused" or state == "starting" or #capture.rules > 0
			captureLabel.Text = #capture.rules > 0 and "RULES" or state == "paused" and "PAUSED" or "REC"
			captureBadge.BackgroundColor3 = state == "paused" and theme.color.warn or theme.color.danger
		end
		local offCapture = capture.changed:connect(captureStatus)
		captureStatus()

		-- Keep the original grab offset in parent coordinates throughout a gesture.
		-- AbsolutePosition includes the ScreenGui inset; copying it into Position
		-- and changing anchors on the first move made the launcher jump.
		local alive, hovered = true, false
		local gesture, dragConnection
		local blockedInputs = setmetatable({}, { __mode = "k" })
		local suppressActivation = false
		local fillTween, outlineTween
		local releases = {}
		local function feedback()
			if not alive then return end
			if fillTween then fillTween:Cancel() end
			if outlineTween then outlineTween:Cancel() end
			fillTween = env.tween:Create(button, theme.tween("hover"), {
				BackgroundColor3 = gesture and theme.color.accentSurface
					or (hovered and theme.color.surfaceHover or theme.color.surfaceRaised),
			})
			outlineTween = env.tween:Create(outline, theme.tween("hover"), {
				Color = gesture and theme.color.accent or (hovered and theme.color.accentBorder or theme.color.border),
			})
			fillTween:Play()
			outlineTween:Play()
		end
		local function finish(cancelled)
			if not gesture then return end
			if gesture.moved or cancelled then
				suppressActivation = true
				if cancelled and gesture.input then blockedInputs[gesture.input] = true end
			end
			if gesture.moved and not cancelled then
				preferred = Vector2.new(button.Position.X.Offset, button.Position.Y.Offset)
				config.set("ui.launcher.x", preferred.X, { quiet = true })
				config.set("ui.launcher.y", preferred.Y, { quiet = true })
				config.set("ui.launcher.placed", true, { quiet = true })
			end
			gesture = nil
			if dragConnection then dragConnection:Disconnect(); dragConnection = nil end
			feedback()
		end
		button.InputBegan:Connect(function(input)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
			if not alive then return end
			-- A mouse has one left button, so a new press means the release of the last
			-- one never arrived. Treating it as a second pointer would ignore the click.
			if gesture then
				local held, state = gesture.input, gesture.input.UserInputState
				if (kind == Enum.UserInputType.MouseButton1 and held.UserInputType == kind)
					or state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then finish(true) end
			end
			if gesture then
				blockedInputs[input] = true
				return
			end
			blockedInputs[input] = nil
			suppressActivation = false
			gesture = { input = input, origin = input.Position, position = button.Position, moved = false }
			dragConnection = input.Changed:Connect(function()
				local state = input.UserInputState
				if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
					finish(state == Enum.UserInputState.Cancel)
				end
			end)
			feedback()
		end)

		local function matchesGestureInput(input)
			if not gesture or not input then return false end
			if input == gesture.input then return true end
			local kind = input.UserInputType
			local gkind = gesture.input and gesture.input.UserInputType
			return kind == gkind and (kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch)
		end

		releases[#releases + 1] = dispose.connection(env.uis.InputChanged:Connect(function(input)
			if not alive or not gesture then return end
			local kind = input.UserInputType
			if gesture.input.UserInputType == Enum.UserInputType.Touch then
				if input ~= gesture.input then return end
			elseif kind ~= Enum.UserInputType.MouseMovement then return end
			local delta = input.Position - gesture.origin
			if delta.X * delta.X + delta.Y * delta.Y > DRAG_SLOP * DRAG_SLOP then gesture.moved = true end
			if not gesture.moved then return end
			suppressActivation = true
			positionAt(gesture.position.X.Offset + delta.X, gesture.position.Y.Offset + delta.Y)
		end), "launcher.move")
		releases[#releases + 1] = dispose.connection(env.uis.InputEnded:Connect(function(input)
			if gesture and matchesGestureInput(input) then
				finish(input.UserInputState == Enum.UserInputState.Cancel)
			end
		end), "launcher.release")
		releases[#releases + 1] = dispose.connection(env.uis.WindowFocusReleased:Connect(function()
			hovered = false
			finish(true)
			feedback()
		end), "launcher.focus")
		releases[#releases + 1] = responsive.changed:connect(function()
			if not alive or gesture and placementArea() == area then return end
			finish(true)
			layout()
		end)

		button.MouseEnter:Connect(function()
			hovered = true
			feedback()
		end)
		button.MouseLeave:Connect(function()
			hovered = false
			feedback()
		end)
		button.Activated:Connect(function(input)
			if not alive then return end
			if gesture and gesture.moved then return end
			local isPointer = (not input) or (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
			if (input and blockedInputs[input]) or (isPointer and suppressActivation) then
				suppressActivation = false
				if input then blockedInputs[input] = nil end
				return
			end
			if gesture and not gesture.moved then
				finish(false)
			end
			M.toggle()
		end)
		local release = dispose.add(function()
			alive = false
			offCapture()
			finish(true)
			for _, stop in ipairs(releases) do stop() end
			if fillTween then fillTween:Cancel() end
			if outlineTween then outlineTween:Cancel() end
			if M.launcher == button then
				if M.launcherTween then M.launcherTween:Cancel(); M.launcherTween = nil end
				M.launcher, M.launcherPulse, M.launcherBadge, M.launcherBadgeCount = nil, nil, nil, nil
			end
		end, "launcher")
		button.Destroying:Connect(release)

		M.launcher = button
		M.launcherPulse = pulse
		M.launcherBadge = badge
		M.launcherBadgeCount = badgeCount
		M.setLauncherBadge(#(M.notifications or {}))
	end

	-- The missed-notification count on the launcher. Called whenever the list grows;
	-- acknowledged when its conversation is opened.
	function M.readNotifications(sessionId)
		local kept = {}
		for _, entry in ipairs(M.notifications or {}) do
			if entry.sessionId == sessionId then
				if entry.toast then entry.toast.close(true) end
			else kept[#kept + 1] = entry end
		end
		M.notifications = kept
		M.setLauncherBadge(#kept)
	end

	function M.setLauncherBadge(count)
		if not M.launcherBadge then return end
		local n = math.floor(tonumber(count) or 0)
		if n <= 0 then
			M.launcherBadge.Visible = false
			return
		end
		-- Sized to the digits: a one-digit pill is a circle, a two-digit one a pill,
		-- and "9+" is where a count stops meaning anything precise.
		local shown = n > 9 and "9+" or tostring(n)
		local height = math.max(theme.size.dot * 2, theme.text.caption.height + theme.space.xxs)
		local width = math.max(height, math.ceil(P.measureText(shown, { role = "caption" }).X) + theme.space.xs * 2)
		M.launcherBadge.Size = UDim2.fromOffset(width, height)
		if M.launcherBadgeCount then M.launcherBadgeCount.Text = shown end
		M.launcherBadge.Visible = true
	end

	-- A dot named "pulse" that had never pulsed: the only thing on screen saying a
	-- turn is still running with the window closed, and it was a static toggle.
	function M.setLauncherBusy(value)
		if not M.launcherPulse then return end
		local on = value == true
		M.launcherPulse.Visible = on
		if M.launcherTween then
			pcall(function() M.launcherTween:Cancel() end)
			M.launcherTween = nil
		end
		if not on or responsive.reduceMotion then
			M.launcherPulse.BackgroundTransparency = 0
			return
		end
		M.launcherPulse.BackgroundTransparency = theme.opacity.dim
		M.launcherTween = env.tween:Create(M.launcherPulse, theme.motion.pulse,
			{ BackgroundTransparency = 0 })
		M.launcherTween:Play()
	end

	-- Window -----------------------------------------------------------------

	function M.buildWindow()
		M.window = windowModule.new(M.screen, {
			name = "UAI_Window",
			minWidth = M.sidebarVisible()
				and (theme.size.sidebar + theme.size.modalMin + theme.space.xl * 2)
				or theme.size.modalMin + theme.space.xl * 2,
			minHeight = math.floor(300 * theme.metricScale + 0.5),
		})
		M.buildChrome()
		-- The body is the heavy half of the mount: it builds the open panel, and the
		-- chat panel's composer and transcript are the single largest synchronous chunk
		-- of the whole boot. The window is still hidden here, so the boot indicator can
		-- yield across this break and keep animating rather than freezing on the last
		-- stretch. The hook is only set during the first mount, so a rebuild does not
		-- pay for it.
		if env.onMountPhase then env.onMountPhase("building the interface") end
		M.buildBody()
		-- Rotation, a mode change and a double click all change this without the button.
		local shownMaximised = M.window.maximised
		M.window.onLayout = function()
			if M.maximiseButton and shownMaximised ~= M.window.maximised then
				shownMaximised = M.window.maximised
				M.maximiseButton.setIcon(shownMaximised and "windowRestore" or "windowMaximize")
			end
			M.layoutNavigation()
			M.syncNav()
		end
		-- Returning to the conversation should land on the newest message. The
		-- transcript pins itself only while it is at the bottom, and a hidden
		-- scroll frame loses its canvas position to the engine -- so re-showing
		-- the window with pinned stale read as "you were reading up" and the view
		-- stayed wherever the engine left it. Re-pinning on show is the whole fix:
		-- the user was at the bottom when they minimized, so they are at the
		-- bottom when they come back.
		M.window.onShow = function()
			if accessRequired() then M.syncCredentialAccess(); return end
			for _, layer in ipairs(M.weather or {}) do layer.setRunning(true) end
			local panel = M.panels and M.panels[M.panel]; if panel and panel.setVisible then panel.setVisible(true) end
			if responsive.isMobile() and M.launcher then M.launcher.Visible = false end
			M.setLauncherBusy(false)
			if M.panel == "chat" then M.readNotifications(sessions.activeId) end
			if M.chatPanel and M.chatPanel.view then
				M.chatPanel.view.repin()
			end
		end
		M.window.onHide = function()
			for _, layer in ipairs(M.weather or {}) do layer.setRunning(false) end
			local panel = M.panels and M.panels[M.panel]; if panel and panel.setVisible then panel.setVisible(false) end
			if responsive.isMobile() then
				if M.launcher then
					M.launcher.Visible = not accessRequired() and not M.suppressInitialShow
					if M.launcher.Visible then P.pop(M.launcher) end
				end
				pcall(function()
					local field = env.uis:GetFocusedTextBox()
					if field and field:IsDescendantOf(M.window.root) then field:ReleaseFocus() end
				end)
			end
			M.setLauncherBusy(sessions.busyCount() > 0)
		end
		local modRunner = env.loadedModules and env.loadedModules["runtime/ui_mod_runner"]
		if modRunner then modRunner.notifyMount(M.screen) end
	end

	-- Config is the only source of truth for this.
	--
	-- It used to be a field on the module seeded once inside mount, which mount returns
	-- early from on re-entry -- so the field and `ui.sidebarCollapsed` could diverge and
	-- never reconcile, and the switch in the appearance pane wrote a value nothing read.
	function M.sidebarVisible()
		if config.get("ui.sidebarCollapsed", false) == true then return false end
		return responsive.isMobile() or responsive.mode == "window"
	end

	-- Keep the original desktop panes mounted at every handheld size. Only an
	-- explicit sidebar toggle hides it; rotation never replaces the composition.
	-- `animated` is for the toggle itself. The conversation is measured once at its
	-- final width and then only moves; the sidebar slides past the window's edge.
	function M.pageEdge() return theme.handheld and theme.space.xs or theme.space.sm end
	function M.layoutNavigation(animated)
		if not M.window or not M.mainHolder then return end
		local shown = M.sidebarVisible()
		M.window.setMinWidth((shown and theme.size.sidebar or 0) + theme.size.modalMin + theme.space.xl * 2)
		-- The page is a card: the desk shows as an even margin around it.
		local edge = M.pageEdge()
		local offset = shown and theme.size.sidebar or edge
		local width = theme.size.sidebar
		local from = M.mainHolder.Position.X.Offset
		for _, part in ipairs({ M.sideHolder, M.mainHolder, M.window.header }) do P.rest(part) end
		M.sideHolder.Position = UDim2.fromOffset(0, 0)
		M.sideHolder.Visible = shown
		M.mainHolder.Position = UDim2.fromOffset(offset, edge)
		M.mainHolder.Size = UDim2.new(1, -offset - edge, 1, -edge * 2)
		local header, side = M.window.header, M.sideHolder
		local place, size = UDim2.fromOffset(offset, edge), UDim2.new(1, -offset - edge, 0, M.window.headerHeight)
		if animated and from ~= offset then
			local travel = from - offset
			P.arrive(M.mainHolder, 0, travel)
			-- The header holds the window's own buttons, which stay against its right edge.
			header.Position, header.Size = UDim2.fromOffset(from, edge), UDim2.new(1, -from - edge, 0, M.window.headerHeight)
			P.animate(header, "enter", { Position = place, Size = size })
			if shown then
				P.arrive(side, 0, travel)
			else
				side.Visible = true
				side.Position = UDim2.fromOffset(from - width, 0)
				P.animate(side, "enter", { Position = UDim2.fromOffset(-width, 0) }, function()
					side.Visible, side.Position = false, UDim2.fromOffset(0, 0)
				end)
			end
		else header.Position, header.Size = place, size end
		if M.navMenu then M.navMenu.instance.Visible = not shown end
		-- The sidebar carries the name; the page shows the mark once that is closed.
		if M.headerBrand then M.headerBrand.Visible = not shown
			or theme.compactShell and responsive.orientation == "landscape" end
		if M.navCollapse then
			M.navCollapse.instance.Visible = responsive.isMobile() or responsive.mode == "window"
		end
		if M.maximiseButton then M.maximiseButton.instance.Visible = responsive.mode ~= "tv" end
	end

	-- The header reads left to right as what you are looking at, then the window
	-- controls. Navigation itself lives in the sidebar, which is where the interface
	-- this follows puts it -- and when there is no sidebar, the hamburger on the left
	-- is the whole of it. That branch used to be "sheet or narrower than 500", which
	-- left a tablet in portrait and a console with no way to change panel at all.
	function M.buildChrome()
		local header = M.window.header

		local left = P.row(header, {
			name = "Left",
			size = UDim2.new(0, 0, 1, 0),
			gap = theme.space.sm,
			flex = "Fill",
			layoutOrder = 1,
		})

		do
			local menuButton = P.iconButton(left, {
				name = "Nav_menu",
				icon = "bars",
				diameter = theme.size.control,
				layoutOrder = 1,
			})
			menuButton.instance.LayoutOrder = 1
			M.navMenu = menuButton
			menuButton.instance.Activated:Connect(function()
				M.showAppMenu(menuButton.instance)
			end)
			local collapse = P.iconButton(left, {
				name = "Nav_collapse",
				icon = "sidebarToggle",
				diameter = theme.size.control,
				layoutOrder = 2,
				onClick = function() M.toggleSidebar() end,
			})
			collapse.instance.LayoutOrder = 2
			M.navCollapse = collapse
			-- Where you were, beside what you are looking at. A phone keeps this pair in
			-- its sidebar, where there is room.
			M.navBack, M.navForward = nil, nil
			if not theme.compactShell then
				M.navBack = P.iconButton(left, { name = "Nav_back", icon = "arrowLeft", diameter = theme.size.controlSmall,
					enabled = M.canBack(), onClick = function() M.back() end })
				M.navForward = P.iconButton(left, { name = "Nav_forward", icon = "arrowRight", diameter = theme.size.controlSmall,
					enabled = M.canForward(), onClick = function() M.forward() end })
				M.navBack.instance.LayoutOrder, M.navForward.instance.LayoutOrder = 2, 2
			end
		end

		-- What is on screen, named. The title is the conversation on the chat panel and
		-- the panel's own name everywhere else, with the place under it -- which is the
		-- one piece of context a window floating over a game needs.
		--
		-- Both lines are set at a UI line height rather than the reading one. At body's
		-- 1.6 the pair measured 40px inside a 42px header, so the title sat one pixel
		-- under the window's top edge and the subtitle one pixel above the transcript --
		-- which is what "some stuff isn't aligned" looks like from the outside.
		--
		-- The column fills and both lines truncate, so a long provider name in the
		-- subtitle eats its own label rather than the window controls beside it: the
		-- right cluster is anchored to the header's edge, not to how wide the longest
		-- line happened to measure.
		local brandSlot = P.frame(left, {
			name = "HeaderBrand",
			size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
			layoutOrder = 3,
		})
		icons.brand(brandSlot, theme.size.icon)
		M.headerBrand = brandSlot

		local titleColumn = P.column(left, {
			name = "Title",
			size = UDim2.new(0, 0, 1, 0),
			flex = "Fill",
			gap = theme.space.hair,
			alignY = "Center",
			clip = true,
			layoutOrder = 4,
		})
		M.titleLabel = P.text(titleColumn, {
			name = "TitleText",
			text = "",
			role = "bodyStrong",
			line = theme.line.tight,
			color = theme.color.text,
			truncate = true,
			size = UDim2.new(1, 0, 0, math.ceil(theme.text.bodyStrong.size * theme.line.tight)),
			layoutOrder = 1,
		})
		local titleDetail = P.row(titleColumn, {
			name = "TitleDetails", size = UDim2.new(1, 0, 0, math.ceil(theme.text.caption.size * theme.line.tight)),
			gap = theme.space.xs, layoutOrder = 2,
		})
		M.requestDetailRow = titleDetail
		M.requestCountLabel = P.text(titleDetail, {
			name = "ConversationRequests", text = "", role = "caption", line = theme.line.tight,
			color = theme.color.textSecondary, auto = "X", size = UDim2.fromScale(0, 1), layoutOrder = 1,
		})
		M.subtitleLabel = P.text(titleDetail, {
			name = "TitleDetail",
			text = "",
			role = "caption",
			line = theme.line.tight,
			color = theme.color.textTertiary,
			truncate = true,
			size = UDim2.fromScale(0, 1), flex = "Fill",
			layoutOrder = 2,
		})
		titleDetail:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() M.syncRequestCount() end)
		-- A window dragged narrow keeps its title; the history arrows and the mark yield.
		local function fitHeader()
			if not M.navBack or header.AbsoluteSize.X <= 0 then return end
			local wide = header.AbsoluteSize.X >= theme.size.modalMin * 1.6
			M.navBack.instance.Visible, M.navForward.instance.Visible = wide, wide
		end
		header:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHeader)
		fitHeader()

		local right = P.row(header, {
			name = "Right",
			size = UDim2.new(0, 0, 1, 0),
			auto = "X",
			gap = theme.space.xxs,
			layoutOrder = 3,
			-- Anchors the control cluster to the header's right edge regardless of
			-- what the title column beside it measures. Without it the row's own
			-- auto-width order could hand the cluster's slot to whichever sibling
			-- measured widest first.
			alignX = "Right",
		})

		do
			local minimize = P.iconButton(right, {
				name = "Minimize",
				icon = "minus",
				diameter = theme.size.control,
				layoutOrder = 1,
				onClick = function() M.hide() end,
			})
			minimize.instance.LayoutOrder = 1

			local maximise = P.iconButton(right, {
				name = "Maximise",
				icon = M.window.maximised and "windowRestore" or "windowMaximize",
				diameter = theme.size.control,
				layoutOrder = 2,
			})
			maximise.instance.LayoutOrder = 2
			M.maximiseButton = maximise
			maximise.instance.Activated:Connect(function() M.window.toggleMaximised() end)
		end

		local close = P.iconButton(right, {
			name = "Close",
			icon = "close",
			diameter = theme.size.control,
			layoutOrder = 3,
			onClick = function() M.hide() end,
		})
		close.instance.LayoutOrder = 3
	end

	-- Flips the stored flag.
	--
	-- It used to read `M.sidebarCollapsed = not M.sidebarVisible()`, which is a fixed
	-- point in both directions and therefore did nothing at all: visible means collapsed
	-- is false, and `not true` is false again, so the flag was written back unchanged.
	-- The rebuild underneath it still ran, which is what made the button look wired --
	-- the whole tree was torn down and rebuilt byte-identical.
	function M.toggleSidebar()
		local collapsed = config.get("ui.sidebarCollapsed", false) == true
		config.set("ui.sidebarCollapsed", not collapsed, { quiet = true })
		M.layoutNavigation(true)
	end

	function M.buildBody()
		local sidebarWidth = theme.size.sidebar

		local host = M.window.body
		do
			local sideHolder = P.frame(host, {
				name = "SidebarHolder",
				size = UDim2.new(0, sidebarWidth, 1, 0),
				position = UDim2.new(0, 0, 0, 0),
			})
			-- The window behind it is the sidebar's colour, so it needs no fill of its own
			-- and the window's rounded corners stay clear.
			M.weather = { env.require("ui/season").weather(sideHolder, theme.color.sidebar, 0.3) }
			M.sidebar = sidebarModule.new(sideHolder, M)
			M.sideHolder = sideHolder

			host = P.frame(host, {
				name = "MainHolder",
				bg = theme.color.canvas,
				radius = theme.radius.lg,
			})
			env.require("ui/season").outline(P.stroke(host, theme.color.borderSubtle), theme.color.borderSubtle)
		end
		M.mainHolder = host
		M.layoutNavigation()

		local headerHeight = M.window.headerHeight or theme.size.header
		-- No fill: the card's rounded corners are its own.
		M.body = P.frame(host, {
			name = "Panels",
			size = UDim2.new(1, 0, 1, -headerHeight),
			position = UDim2.fromOffset(0, headerHeight),
		})

		-- Behind every panel. A panel that fills itself, such as Code, simply covers it.
		env.require("ui/season").backdrop(M.body, theme.color.canvas)
		M.weather[#M.weather + 1] = env.require("ui/season").weather(M.body, theme.color.canvas)

		M.panels = {}
		M.showPanel(M.panel)
	end

	-- Panels -----------------------------------------------------------------

	local function buildChatPanel(parent)
		local panel = {}
		local column = P.frame(parent, {
			name = "Chat",
			size = UDim2.fromScale(1, 1),
		})

		panel.todos = env.require("ui/chat/todo").new(column, {
			layoutOrder = 1,
			session = sessions.current(),
		})
		panel.goals = env.require("ui/chat/goals_strip").new(column, { session = sessions.current(), onOpen = function() M.showGoals() end })
		panel.loops = env.require("ui/chat/loops").new(column)
		-- What the home page shows under the message box while that box is in the middle.
		local dock = P.scroll(column, { name = "HomeDock", visible = false, gap = 0,
			padding = { x = theme.space.page, top = theme.space.md, bottom = theme.space.md } })
		local home, sizeTranscript = nil, nil
		local function wantsDock() return not theme.compactShell and column.AbsoluteSize.Y >= theme.size.homeDock end

		local middle = P.frame(column, {
			name = "TranscriptHolder",
			size = UDim2.new(1, 0, 1, 0),
			layoutOrder = 2,
		})

		-- One set of message actions for the transcript, the composer and the keyboard.
		panel.actions = env.require("ui/chat/actions").new({
			insert = function(text) if panel.composer then panel.composer.insert(text) end end,
			onModel = function() env.require("ui/chat/composer").providerMenu(nil, panel.composer) end,
		})
		if env.onMountPhase then env.onMountPhase("building the transcript") end
		panel.view = env.require("ui/chat/view").new(middle, {
			visible = M.window and M.window.visible and M.panel == "chat",
			actions = panel.actions,
			homeDock = function() return wantsDock() and dock.instance or nil end,
			onHome = function(card, docked)
				local before = home
				home = card and docked and card or nil
				dock.instance.Visible = home ~= nil
				if home then
					dock.instance.CanvasPosition = Vector2.new(0, 0)
					home:GetPropertyChangedSignal("Size"):Connect(function() if sizeTranscript then sizeTranscript() end end)
				end
				-- The first message sends the box down to where it stays.
				if sizeTranscript then sizeTranscript(before ~= nil and home == nil) end
			end,
			onInsert = function(text) if panel.composer then panel.composer.insert(text) end end,
			-- Sent on its own: whatever is being written in the composer stays there.
			onContinue = function()
				local ok, reason = sessions.current().send("Continue")
				if not ok then overlay.toast(tostring(reason), "warn", 2) end
			end,
			onModel = function() env.require("ui/chat/composer").providerMenu(nil, panel.composer) end,
			onTasks = function() M.show("agents") end,
			isTaskRunning = function(id)
				for _, record in ipairs(env.require("agent/subagent").running()) do if record.id == id then return true end end
				return false
			end,
		})
		function panel.setVisible(value) panel.view.setVisible(value and M.window and M.window.visible) end

		if env.onMountPhase then env.onMountPhase("building the composer") end
		panel.composer = env.require("ui/chat/composer").new(column, {
			layoutOrder = 3,
			actions = panel.actions,
			placeholder = not responsive.isMobile() and "Message UAI, / for commands, @ to mention" or nil,
			shortPlaceholder = "Message UAI…",
			-- A long message stops growing before it pushes itself off the home page.
			headroom = function() return home and home.Parent and home.Size.Y.Offset + theme.space.lg * 3 or 0 end,
			onRefresh = function() panel.view.refresh() end,
			onSend = function(text, files)
				local session = sessions.current()
				local ok, reason = session.send(text, nil, files)
				if not ok then overlay.toast(tostring(reason), "warn", 2) end
				return ok
			end,
			onStop = function()
				sessions.current().abort()
			end,
			onClear = function()
				overlay.confirm({
					title = "Clear this conversation?",
					description = "The transcript and the model's context are both discarded.",
					confirmText = "Clear",
					onConfirm = function() sessions.current().clear() end,
				})
			end,
		})
		-- Lifted off the panel's bottom edge by the same inset the sidebar gives its
		-- own bottom row, so the composer's bottom lines up with the profile bar's
		-- rather than sitting flush against the window edge below it.
		local BOTTOM_GAP = math.max(1, math.floor(3 * theme.metricScale + 0.5))
		panel.composer.shell.AnchorPoint = Vector2.new(0, 1)

		-- Pin the input to the panel edge. Auto-height rows inside a filling list
		-- can grow the flex basis and leave a dead region beneath the composer.
		function sizeTranscript(settle)
			if not middle.Parent then return end
			local goalHeight = panel.goals.shell.Visible and panel.goals.shell.AbsoluteSize.Y or 0
			panel.todos.shell.Position = UDim2.fromOffset(0, goalHeight)
			local planHeight = goalHeight + (panel.todos.shell.Visible and panel.todos.shell.AbsoluteSize.Y or 0)
			local loopHeight = panel.loops.shell.Visible and panel.loops.shell.Size.Y.Offset or 0
			panel.loops.shell.Position = UDim2.fromOffset(0, planHeight)
			planHeight = planHeight + loopHeight
			local shell = panel.composer.shell
			local composerHeight = shell.AbsoluteSize.Y + BOTTOM_GAP
			P.rest(shell)
			if home and home.Parent then
				-- Greeting, message box and starters read as one block, high enough that
				-- recent conversations fit under it.
				local greeting = home.Size.Y.Offset + theme.space.lg * 2
				local room = column.AbsoluteSize.Y - planHeight
				local top = math.floor(math.max(greeting, math.min(room * 0.35, room - composerHeight - theme.size.promptCard * 2)))
				middle.Position = UDim2.fromOffset(0, planHeight + top - greeting)
				middle.Size = UDim2.new(1, 0, 0, greeting)
				shell.Position = UDim2.fromOffset(0, planHeight + top + composerHeight)
				dock.instance.Position = UDim2.fromOffset(0, planHeight + top + composerHeight)
				dock.instance.Size = UDim2.new(1, 0, 1, -(planHeight + top + composerHeight))
				return
			end
			local resting = UDim2.new(0, 0, 1, -BOTTOM_GAP)
			local travel = settle and shell.AbsolutePosition.Y - (column.AbsolutePosition.Y + column.AbsoluteSize.Y - composerHeight) or 0
			shell.Position = resting
			if travel < 0 then P.arrive(shell, travel) end
			middle.Position = UDim2.fromOffset(0, planHeight)
			middle.Size = UDim2.new(1, 0, 1, -(planHeight + composerHeight))
		end
		panel.composer.shell:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() sizeTranscript() end)
		panel.goals.shell:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() sizeTranscript() end)
		panel.goals.shell:GetPropertyChangedSignal("Visible"):Connect(function() sizeTranscript() end)
		panel.todos.shell:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() sizeTranscript() end)
		panel.todos.shell:GetPropertyChangedSignal("Visible"):Connect(function() sizeTranscript() end)
		panel.loops.shell:GetPropertyChangedSignal("Visible"):Connect(function() sizeTranscript() end)
		column:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			-- A window that grows or shrinks past the line gets the other arrangement.
			if panel.view.welcomeCard and wantsDock() ~= (home ~= nil) then panel.view.greeting() end
			sizeTranscript()
		end)
		sizeTranscript()

		function panel.destroy()
			if panel.view then panel.view.destroy() end
			if panel.todos then panel.todos.destroy() end
			if panel.goals then panel.goals.destroy() end
		end

		return panel
	end

	local BUILDERS = {
		chat = buildChatPanel,
		cowork = function(parent) return env.require("ui/panels/cowork").new(parent) end,
		code = function(parent) return env.require("ui/panels/code").new(parent) end,
		vault = function(parent) return env.require("ui/panels/vault").new(parent) end,
		mods = function(parent) return env.require("ui/panels/mods").new(parent, M) end,
		agents = function(parent) return env.require("ui/panels/agents").new(parent) end,
		providers = function(parent) return env.require("ui/panels/providers").new(parent) end,
		tools = function(parent) return env.require("ui/panels/tools").new(parent) end,
		infinite = function(parent) return env.require("ui/panels/infinite").new(parent) end,
		settings = function(parent) return env.require("ui/panels/settings").new(parent) end,
		logs = function(parent) return env.require("ui/panels/logs").new(parent) end,
	}

	function M.panelLabel(id)
		for _, entry in ipairs(PANELS) do
			if entry.id == id then return entry.label end
		end
		return tostring(id)
	end

	-- Panels that use every pixel they are given. The rest are read as a column, so
	-- they stop at the reading width and sit in the middle of a wide window.
	local FULL_WIDTH = { code = true }
	-- Which body each panel is being built for. A build can wait on files or storage,
	-- and a second build of the same panel would leave the first one on screen with
	-- nothing left that knows how to hide it.
	local building = {}

	function M.showPanel(id)
		if M.disposed or dispose.draining or not M.body then return end
		if not BUILDERS[id] then id = "chat" end
		-- The last panel asked for wins, however long an earlier one takes to build.
		M.requestedPanel = id
		-- Keep the current panel usable until the requested view is ready.
		if not M.panels[id] then
			local body, panels = M.body, M.panels
			if building[id] == body then return end
			building[id] = body
			local full = FULL_WIDTH[id]
			local holder = P.frame(body, {
				name = "Panel_" .. id,
				size = UDim2.fromScale(1, 1),
				maxSize = not full and Vector2.new(id == "chat" and theme.size.reading or theme.size.panel, math.huge) or nil,
				anchor = not full and Vector2.new(0.5, 0) or nil,
				position = not full and UDim2.fromScale(0.5, 0) or nil,
				visible = false,
			})
			local ok, panel = pcall(BUILDERS[id], holder)
			if building[id] == body then building[id] = nil end
			-- The window was rebuilt or unloaded meanwhile. This panel belongs to neither.
			if M.panels ~= panels or M.disposed or dispose.draining then
				if ok and panel.destroy then pcall(panel.destroy) end
				holder:Destroy()
				return
			end
			if not ok then
				if M.requestedPanel == id then M.requestedPanel = M.panel end
				log.error("app", "panel '" .. id .. "' failed to build: " .. util.ellipsis(tostring(panel), 600), panel)
				holder:Destroy()
				overlay.toast("Could not open " .. M.panelLabel(id) .. ". Open Logs and copy the failed-to-build error for help.", "warn")
				return
			end
			panel.root = holder
			M.panels[id] = panel
			if id == "chat" then M.chatPanel = panel end
			if M.requestedPanel ~= id then
				-- Kept for next time, but someone has since moved on.
				if panel.setVisible then pcall(panel.setVisible, false) end
				return
			end
		end
		-- Flip every holder first (pure property writes) so two panels can never stay
		-- drawn on top of each other, then publish M.panel before callbacks read it.
		for key, panel in pairs(M.panels or {}) do
			if panel.root then panel.root.Visible = (key == id) end
		end
		-- The chosen panel settles into place.
		if M.panel ~= id and M.window and M.window.visible then
			P.unveil(M.body, theme.color.canvas, { radius = theme.radius.lg })
			P.arrive(M.panels[id].root, theme.space.lg)
		end
		M.panel = id
		local failedTarget = false
		for key, panel in pairs(M.panels or {}) do
			if panel.setVisible then
				local ok, err = pcall(panel.setVisible, key == id)
				if not ok then
					log.warn("app", "panel '" .. tostring(key) .. "' visibility callback failed: " .. tostring(err), err)
					if key == id then failedTarget = true end
				end
			end
		end
		-- Re-assert after callbacks in case one touched another holder's Visible flag.
		for key, panel in pairs(M.panels or {}) do
			if panel.root then panel.root.Visible = (key == id) end
		end
		config.set("ui.panel", id, { quiet = true })
		if id == "chat" then M.attachSession() end
		M.record()
		M.syncNav()
		if failedTarget then
			overlay.toast("Could not update " .. M.panelLabel(id) .. " view. Reopen the panel to retry.", "warn")
		end
	end

	local rebuilding, rebuildAgain, restoreWindow, showAfter = false, nil, false, nil
	local function windowOpen()
		local window = M.window
		return window ~= nil and window.visible and window.root.Visible and window.root.Parent ~= nil
	end
	-- Opens the window. Returns false when the language or password question is in the way.
	-- On the last attempt a page that fails does not keep the window closed.
	local function present(id, last)
		if not M.syncCredentialAccess() then return false end
		if not M.window then error("the window was not built", 0) end
		if M.launcher then M.launcher.Visible = not responsive.isMobile() end
		local shown, why = pcall(M.showPanel, id or M.panel)
		if not shown and not last then error(why, 0) end
		M.window.show()
		if not windowOpen() then error("the window was closed by an earlier failure", 0) end
		if not shown then error(why, 0) end
		return true
	end
	function M.show(id)
		if M.disposed or dispose.draining then return end
		restoreHidden = nil
		M.suppressInitialShow = false
		if not M.screen then M.mount() end
		-- The window being replaced cannot be opened; the new one opens once it is built.
		if rebuilding then showAfter = id or M.panel; return end
		local ok, opened = pcall(present, id)
		if not ok then
			-- Whatever broke the old interface may be over, so build it again and retry.
			log.error("app", "window failed to open: " .. util.ellipsis(tostring(opened), 600), opened)
			M.rebuild("recovery")
			if M.disposed or dispose.draining then return end
			ok, opened = pcall(present, id, true)
			if not ok then
				-- The log is inside the window that did not open, so say it outside as well.
				local reason = util.ellipsis(tostring(opened), 300)
				log.error("app", "window still failed after a rebuild: " .. reason, opened)
				pcall(warn, "[uai] The window could not open properly: " .. reason)
				pcall(overlay.toast, "UAI could not open properly: " .. reason .. " Rejoin the game, then run UAI again.", "warn", 15)
			end
		end
		if not windowOpen() then return end
		M.setLauncherBusy(false)
		if M.panel == "chat" then M.readNotifications(sessions.activeId) end
	end

	function M.showModPanel(key)
		if M.disposed or dispose.draining or not env.require("runtime/ui_mod_panels").snapshot(key) then
			return nil, "This native mod panel is unavailable"
		end
		if not M.syncCredentialAccess() then return nil, "Unlock Project UAI before opening a native mod panel" end
		M.show("mods")
		local panel = M.panels and M.panels.mods
		if not panel or not panel.select then return nil, "The native mod workspace could not open" end
		return panel.select(key)
	end

	function M.hide()
		if M.credentialsGated then restoreHidden = true end
		if M.window then M.window.hide() end
	end

	function M.toggle()
		if windowOpen() then M.hide() else M.show() end
	end

	-- Opens a conversation: switches the thread, points the transcript at it, and
	-- lands on the chat panel. This is what a row in the sidebar does, and it is the
	-- thing those rows used to fake by typing their own label into the composer.
	function M.openSession(id)
		restoreHidden = nil
		M.suppressInitialShow = false
		if not M.syncCredentialAccess() then return false end
		if id and sessions.activeId ~= id then
			if not sessions.switch(id) then return false end
		end
		M.show("chat")
		if not responsive.isMobile() and M.chatPanel and M.chatPanel.composer then M.chatPanel.composer.focus() end
		return true
	end

	-- Navigation history -----------------------------------------------------

	-- Where you have been, so the two arrows in the sidebar mean something. An entry
	-- is a panel plus the conversation that was open, which is what "back" has to
	-- restore for the pair to be useful in a client whose main panel has several
	-- states.
	local HISTORY_LIMIT = 40

	function M.record()
		if M.navigating then return end
		local entry = { panel = M.panel, sessionId = sessions.activeId }
		local current = M.history.entries[M.history.index]
		if current and current.panel == entry.panel and current.sessionId == entry.sessionId then
			return
		end
		-- Anything forward of here is a branch that was not taken.
		for index = #M.history.entries, M.history.index + 1, -1 do
			table.remove(M.history.entries, index)
		end
		M.history.entries[#M.history.entries + 1] = entry
		while #M.history.entries > HISTORY_LIMIT do
			table.remove(M.history.entries, 1)
		end
		M.history.index = #M.history.entries
		if M.sidebar then M.sidebar.refresh() end
	end

	local function applyHistory(entry)
		if not entry then return end
		M.navigating = true
		if entry.sessionId and sessions.threads[entry.sessionId] then
			sessions.switch(entry.sessionId)
		end
		M.showPanel(entry.panel)
		M.navigating = false
		if M.sidebar then M.sidebar.refresh() end
	end

	-- The nearest place in that direction that still exists and is not already on
	-- screen. A deleted conversation, or what is left either side of one, is neither.
	local function nextPlace(step)
		local index = M.history.index + step
		while M.history.entries[index] do
			local entry = M.history.entries[index]
			local gone = entry.panel == "chat" and entry.sessionId and not sessions.threads[entry.sessionId]
			local here = entry.panel == M.panel and (entry.panel ~= "chat" or entry.sessionId == sessions.activeId)
			if not gone and not here then return index end
			index = index + step
		end
		return nil
	end

	local function travel(step)
		local index = nextPlace(step)
		if not index then return false end
		M.history.index = index
		applyHistory(M.history.entries[index])
		return true
	end

	function M.canBack() return nextPlace(-1) ~= nil end
	function M.canForward() return nextPlace(1) ~= nil end
	function M.back() return travel(-1) end
	function M.forward() return travel(1) end

	function M.syncSubtitle()
		if not M.subtitleLabel then return end
		local parts = { place.label() }
		local record = providers.active()
		if record then
			local model = util.trim(tostring(record.model or ""))
			-- In a conversation the message box names the model already.
			if M.panel ~= "chat" then
				parts[#parts + 1] = model ~= "" and (record.label .. "  " .. model) or record.label
			end
		else
			parts[#parts + 1] = language.text("no provider")
		end
		-- More than one conversation running is the fact this header was missing:
		-- with the transcript showing one of them, nothing else on screen said the
		-- others were still going.
		local working = sessions.busyCount()
		if working > 1 or (working == 1 and not sessions.current().busy) then
			parts[#parts + 1] = util.pluralise(working, "conversation") .. " working"
		end
		M.subtitleLabel.Text = table.concat(parts, "  \194\183  ")
	end

	function M.syncNav()
		local session = sessions.current()
		M.syncRequestCount()
		if M.titleLabel then
			if M.panel == "chat" then
				M.titleLabel.Text = session.title == "New chat" and language.text("New chat") or session.title
			else
				M.titleLabel.Text = language.text(M.panelLabel(M.panel))
			end
		end
		M.syncSubtitle()
		if M.navBack then M.navBack.setEnabled(M.canBack()); M.navForward.setEnabled(M.canForward()) end
		if M.sidebar then M.sidebar.refresh() end
	end

	function M.syncRequestCount()
		if not M.requestCountLabel then return end
		M.requestCountLabel.Visible = M.panel == "chat"
		if M.panel ~= "chat" then return end
		local used = sessions.conversationUsage(sessions.current())
		local count = util.formatNumber(used.requests)
		local full, short = language.format(used.requests == 1 and "%s request" or "%s requests", count), language.format("%s req.", count)
		local share, dot = env.require("runtime/request_accounting").cacheShare(used), "  \194\183"
		-- Widest first. A narrow header shortens "requests" before it drops the share.
		local labels = { full .. dot, short }
		if share then
			local cache = dot .. "  " .. share .. " cached"
			labels = { full .. cache .. dot, short .. cache, full .. dot, short }
		end
		local available = M.requestDetailRow and M.requestDetailRow.AbsoluteSize.X or 0
		local chosen = available > 0 and #labels or 1
		for index = 1, #labels - 1 do
			if available > 0 and P.measureText(labels[index], { role = "caption" }).X <= available then chosen = index; break end
		end
		M.requestCountLabel.Text = labels[chosen]
	end

	-- Menus and dialogs -------------------------------------------------------

	function M.newConversation(folderId)
		if not M.syncCredentialAccess() then return end
		return env.require("ui/conversations").choose(M, nil, folderId)
	end

	function M.moveConversation(session)
		if not M.syncCredentialAccess() then return end
		return env.require("ui/conversations").choose(M, session)
	end

	function M.manageFolders()
		if not M.syncCredentialAccess() then return end
		return env.require("ui/conversations").manage(M)
	end

	function M.showCommands(query)
		if not M.syncCredentialAccess() then return end
		return env.require("ui/commands").open(M, query)
	end

	function M.showGoals()
		if not M.syncCredentialAccess() then return end
		return env.require("ui/goals").open(sessions.current())
	end
	function M.showUiMods()
		if not M.syncCredentialAccess() then return end
		return env.require("ui/mods").open({ getSession = sessions.current })
	end

	function M.showShortcuts()
		if not M.syncCredentialAccess() then return end
		return env.require("ui/shortcuts").open()
	end

	function M.exportConversation(session)
		if not M.syncCredentialAccess() then return end
		return env.require("ui/conversation_export").open(session or sessions.current())
	end

	function M.showOutline()
		if not M.syncCredentialAccess() then return end
		if M.panel ~= "chat" then M.showPanel("chat") end
		return M.chatPanel and M.chatPanel.view.openOutline() or nil
	end
	function M.stepPrompt(direction)
		if M.panel ~= "chat" or not M.chatPanel then return false end
		return M.chatPanel.view.stepPrompt(direction)
	end

	function M.focusComposer()
		if not M.syncCredentialAccess() then return end
		M.show("chat")
		if M.chatPanel and M.chatPanel.composer then M.chatPanel.composer.focus() end
	end

	function M.showSettingsDialog(category)
		if not M.syncCredentialAccess() then return end
		return env.require("ui/panels/settingsdialog").open(category)
	end

	-- The hamburger. Every panel, plus the two things that are not panels: a new
	-- conversation and the search.
	function M.showAppMenu(target)
		if not M.syncCredentialAccess() then return end
		local options = { { label = "New conversation", value = "new", icon = "plus" }, { divider = true } }
		for _, entry in ipairs(PANELS) do
			options[#options + 1] = {
				label = entry.label,
				value = entry.id,
				icon = entry.icon,
				selected = entry.id == M.panel,
			}
		end
		options[#options + 1] = { divider = true }
		options[#options + 1] = { label = "Find a command", value = "commands", icon = "command", shortcut = "Ctrl+K" }
		options[#options + 1] = { label = "Micro-goals", value = "microGoals", icon = "target" }
		options[#options + 1] = { label = "Manage UI mods", value = "uiMods", icon = "palette" }
		options[#options + 1] = { label = "Search conversations", value = "search", icon = "search" }
		options[#options + 1] = { label = "Conversation folders", value = "folders", icon = "folder" }
		options[#options + 1] = { label = "Export conversation", value = "export", icon = "download" }
		-- The one thing a phone has no other road to: with no sidebar there is no
		-- profile row, and Settings is several taps deeper. Unload is offered here
		-- so every layout mode can reach the same exit.
		options[#options + 1] = { label = "Unload UAI", value = "unload", icon = "signOut", tone = "bad" }

		-- With no sidebar there is nowhere else the conversation list can be, and a
		-- phone is exactly where someone is most likely to be picking up an older one.
		-- Every conversation carries the same actions its sidebar row has -- open,
		-- rename, delete -- because a phone without them is a phone that can look at
		-- its history but never manage it. The submenu is one level deep, opened from
		-- the row it belongs to, rather than a fourth flat option per conversation.
		if not M.sidebarVisible() then
			local recent = sessions.list()
			if #recent > 0 then options[#options + 1] = { divider = true } end
			for index, session in ipairs(recent) do
				if index > 8 then break end
				options[#options + 1] = {
					label = session.title,
					value = "session:" .. session.id,
					detail = sessions.folderLabel(session),
					selected = session.id == sessions.activeId,
					icon = "circleHollow",
					chevron = true,
				}
			end
		end

		overlay.menu({
			target = target,
			width = theme.size.menuWide,
			options = options,
			onSelect = function(value, option)
				if value == "new" then
					M.newConversation()
				elseif value == "search" then
					M.showSearch()
				elseif value == "folders" then
					M.manageFolders()
				elseif value == "commands" then
					M.showCommands()
				elseif value == "microGoals" then
					M.showGoals()
				elseif value == "uiMods" then
					M.showUiMods()
				elseif value == "export" then
					M.exportConversation()
				elseif value == "unload" then
					env.require("ui/unload").confirm()
				elseif util.startsWith(tostring(value), "session:") then
					local id = tostring(value):sub(9)
					local session = sessions.threads[id]
					-- A row with a chevron is a folder of actions rather than a straight
					-- open; the menu it opens is anchored to this one, so it has a target.
					if session and option and option.chevron and target then
						env.require("ui/conversations").menu(M, session, target)
					else
						M.openSession(id)
					end
				else
					M.show(value)
				end
			end,
		})
	end

	function M.showProfileMenu(target, onClose)
		if not M.syncCredentialAccess() then return end
		local menu = overlay.menu({
			target = target,
			width = theme.size.menuWide,
			rowHeight = theme.size.controlLarge,
			-- This short menu fits its contents on desktop; the overlay still clamps
			-- it to usable screen space and scrolls when the viewport is smaller.
			maxHeight = math.huge,
			onClose = onClose,
			options = {
				env.require("ui/profile").menuHeader(),
				{ label = "Settings", value = "settings", icon = "gear", shortcut = "Ctrl ," },
				{ label = "Providers & models", value = "providers", icon = "plug" },
				{ label = "Find a command", value = "commands", icon = "command", shortcut = "Ctrl+K" },
				{ label = "Keyboard shortcuts", value = "shortcuts", icon = "keyboard" },
				{ divider = true },
				{ label = env.require("ui/changelog").menuLabel(), value = "changelog", icon = "gift" },
				{ label = "ProjectUAI", value = "project", icon = "brand" },
				{ label = "About this build", value = "about", icon = "info" },
				{ label = "Tutorial", value = "tutorial", icon = "graduation" },
				{ label = "Report a problem", value = "report", icon = "shield" },
				{ label = "Join Discord", value = "discord", icon = "message" },
				{ label = "Donate", value = "donate", icon = "heart" },
				{ divider = true },
				{ label = "Unload UAI", value = "unload", icon = "signOut", tone = "bad" },
			},
			onSelect = function(value)
				if value == "settings" then
					M.showSettingsDialog("general")
				elseif value == "providers" then
					M.show("providers")
				elseif value == "commands" then
					M.showCommands()
				elseif value == "shortcuts" then
					M.showShortcuts()
				elseif value == "changelog" then
					M.showChangelog()
				elseif value == "project" then
					env.require("ui/project").open()
				elseif value == "about" then
					M.showAbout()
				elseif value == "tutorial" then
					env.require("ui/tutorial").open()
				elseif value == "report" then
					env.require("ui/report").open()
				elseif value == "discord" then
					M.joinDiscord()
				elseif value == "donate" then
					M.donate()
				elseif value == "unload" then
					env.require("ui/unload").confirm()
				end
			end,
		})
		-- A slightly quieter card lets the standard hover surface remain visible.
		if menu then menu.card.BackgroundColor3 = theme.color.surfaceRaised end
		return menu
	end

	-- What this build actually is. Read rather than written: the version, the identity
	-- that goes on the wire, what the host can do, and where it is running.
	function M.showAbout()
		if not M.syncCredentialAccess() then return end
		local ua = env.require("net/ua")
		local registry = env.require("agent/registry")
		local modal = overlay.modal({
			title = "UAI " .. tostring(env.info and env.info.version or ""),
			description = "An agent running inside a Roblox client, identifying itself on the wire "
				.. "as the Claude Code CLI.",
			width = theme.size.modalWide,
		})
		if not modal then return nil end
		local rows = {
			{ key = "Identity", value = ua.userAgent() },
			{ key = "Transport", value = caps.http .. (caps.requestName and (" (" .. caps.requestName .. ")") or "") },
			{ key = "Capabilities", value = caps.summary() },
			{ key = "Tools", value = util.pluralise(registry.stats().total, "tool") },
			{ key = "Viewport", value = responsive.describe() },
			{ key = "Place", value = place.describe() },
		}
		env.require("ui/settingsrows").facts(modal.content, rows, { name = "AboutFacts", layoutOrder = 1 })
		if caps.clipboard then
			P.button(modal.footer, {
				text = "Copy",
				variant = "ghost",
				size = "sm",
				layoutOrder = 1,
				onClick = function()
					local lines = {}
					for _, row in ipairs(rows) do lines[#lines + 1] = row.key .. ": " .. row.value end
					local ok, why = env.require("runtime/clipboard").write(table.concat(lines, "\n"))
					overlay.toast(ok and "Copied" or why, ok and "good" or "warn", 2)
				end,
			})
		end
		-- The other half of this modal's job: what this version changed, one tap
		-- away. Closes About first so two modals never stack on the same scrim.
		P.button(modal.footer, {
				text = "Discord",
				variant = "secondary",
				size = "sm",
				layoutOrder = 2,
				onClick = function() M.joinDiscord() end,
			})
		P.button(modal.footer, {
				text = "What's new",
				variant = "secondary",
				size = "sm",
				layoutOrder = 3,
				onClick = function()
					modal.close()
					M.showChangelog()
				end,
			})
		P.button(modal.footer, {
			text = "Close",
			variant = "primary",
			size = "sm",
			layoutOrder = 4,
			onClick = function() modal.close() end,
			})
		return modal
	end

	-- The release notes. Reachable from the app menu and from About, and marked
	-- read the moment it opens -- the marker on the menu row is what brought
	-- the reader here, and leaving it after the fact would be a stale flag.
	function M.showChangelog()
		if not M.syncCredentialAccess() then return end
		return env.require("ui/changelog").show()
	end

	-- Search across every conversation: titles first, then what was said in them. The
	-- results are rows that open the conversation, which is the only thing a search
	-- result can usefully be.
	function M.showSearch()
		if not M.syncCredentialAccess() then return end
		local modal = overlay.modal({
			title = "Search conversations",
			description = "Matches a title, a message or a reply. " ..
				util.pluralise(#sessions.list(), "conversation") .. " on this client.",
			width = theme.size.dialog,
		})
		if not modal then return nil end
		local results = P.column(modal.content, {
			name = "SearchResults",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.hair,
			layoutOrder = 2,
		})

		local shown = 12
		local function render(query, keepPage)
			if modal.closed then return end
			if not keepPage then shown = 12; modal.scroll.instance.CanvasPosition = Vector2.new(0, 0) end
			for _, child in ipairs(results:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			local clean = util.trim(query)
			if clean == "" then
				local hint = P.text(results, {
					name = "SearchHint",
					text = "Type to search.",
					role = "caption",
					color = theme.color.textTertiary,
					wrap = true,
					auto = "Y",
					layoutOrder = 1,
				})
				hint.Size = UDim2.new(1, 0, 0, 0)
				return
			end
			local matches = sessions.search(clean)
			if #matches == 0 then
				local none = P.text(results, {
					name = "SearchEmpty",
					text = "Nothing matched " .. clean .. ".",
					role = "caption",
					color = theme.color.textTertiary,
					wrap = true,
					auto = "Y",
					layoutOrder = 1,
				})
				none.Size = UDim2.new(1, 0, 0, 0)
				return
			end
			for index, match in ipairs(matches) do
				if index > shown then break end
				local row = P.rowButton(results, {
					name = "Result_" .. tostring(index),
					vertical = true,
					height = theme.size.bar,
					size = UDim2.new(1, 0, 0, theme.size.bar),
					padding = { x = theme.space.sm },
					alignY = "Center",
					gap = 0,
					layoutOrder = index,
					onClick = function()
						modal.close()
						M.openSession(match.session.id)
					end,
				})
				P.text(row.row, {
					text = match.session.title,
					role = "small",
					color = theme.color.text,
					truncate = true,
					size = UDim2.new(1, 0, 0, theme.text.small.height),
					layoutOrder = 1,
				})
				P.text(row.row, {
					text = string.format("%s  \194\183  %s%s", sessions.folderLabel(match.session),
						match.where, match.snippet and ("  \194\183  " .. match.snippet) or ""),
					role = "caption",
					color = theme.color.textTertiary,
					truncate = true,
					size = UDim2.new(1, 0, 0, theme.text.caption.height),
					layoutOrder = 2,
				})
			end
			if #matches > shown then
				P.button(results, {
					name = "SearchMore",
					text = string.format("Show more (%d remaining)", #matches - shown),
					variant = "ghost", size = "sm",
					layoutOrder = 100,
					onClick = function() shown = shown + 12; render(query, true) end,
				})
			end
		end

		-- Every saved transcript is read for a search, so wait for a pause in typing.
		local searchSoon, stopSearch = clock.debounce(render, theme.motion.fast)
		modal.scrim.Destroying:Connect(stopSearch)
		local field = P.field(modal.content, {
			name = "SearchField",
			placeholder = "Search",
			layoutOrder = 1,
			onChange = function(text)
				if util.trim(text) == "" then stopSearch(); render(text) else searchSoon(text) end
			end,
			onSubmit = function(text) stopSearch(); render(text) end,
		})
		render("")
		local focusSoon, stopFocus = clock.debounce(function() if not modal.closed then field.focus() end end, theme.motion.fast)
		focusSoon()
		modal.scrim.Destroying:Connect(stopFocus)

		P.button(modal.footer, {
			text = "Close",
			variant = "ghost",
			size = "sm",
			layoutOrder = 1,
			onClick = function() modal.close() end,
		})
		return modal
	end

	-- Session wiring ---------------------------------------------------------

	function M.attachSession()
		local session = sessions.current()
		if M.chatPanel and M.chatPanel.composer then M.chatPanel.composer.attach(session) end
		if M.chatPanel and M.chatPanel.view then M.chatPanel.view.attach(session) end
		-- The plan the strip shows belongs to this conversation, so it moves with it.
		if M.chatPanel and M.chatPanel.todos then M.chatPanel.todos.attach(session) end
		if M.chatPanel and M.chatPanel.goals then M.chatPanel.goals.attach(session) end
		if M.window and M.window.visible and M.panel == "chat" then M.readNotifications(session.id) end
		-- Starts the client-wide prompt watch. It is not per-session any more: a
		-- conversation left running in the background still has to be able to ask.
		env.require("ui/panels/permission").watch()
		env.require("ui/panels/ask").watch()

		if M.sessionUnsubscribe then M.sessionUnsubscribe() end
		M.sessionUnsubscribe = session.events:connect(function(event)
			local panel = M.chatPanel
			if panel and panel.composer and (event.kind:sub(1, 8) == "message:" or event.kind == "queue:state") then
				panel.composer.syncQueue()
			end
			if event.kind == "status" then
				-- "Ready" is the loop's own idle text and it is emitted from inside the
				-- turn, one line after turn:end and before session.send clears the flag.
				-- Reading session.busy here would therefore re-arm the composer a moment
				-- after turn:end had just disarmed it, which is what left the send button
				-- showing Stop for the rest of the conversation.
				local ready = event.text == "Ready"
				if panel and panel.composer then
					if ready then
						panel.composer.setUsage(usage.line())
					else
						panel.composer.setStatus(event.text)
					end
					panel.composer.setBusy(not ready and session.busy)
				end
				M.syncNav()
			elseif event.kind == "turn:end" or event.kind == "error" or event.kind == "abort" then
				if panel and panel.composer then
					panel.composer.setBusy(false)
					panel.composer.setUsage(usage.line())
				end
				M.syncNav()
				M.setLauncherBusy(not M.window.visible and sessions.busyCount() > 0)
			elseif event.kind == "usage" then
				if panel and panel.composer and not session.busy then
					panel.composer.setUsage(usage.line())
				end
				if panel and panel.composer then panel.composer.syncContext() end
			elseif event.kind == "user" then
				-- The first message names the conversation, and the sidebar is what shows
				-- that name.
				M.syncNav()
			end
		end)

		if M.chatPanel and M.chatPanel.composer then
			M.chatPanel.composer.setBusy(session.busy)
			M.chatPanel.composer.setUsage(usage.line())
			M.chatPanel.composer.syncContext()
		end
		M.syncNav()
	end

	-- Rebuild ----------------------------------------------------------------

	-- Throws the tree away and builds it again for the current mode and tokens.
	-- Cheap enough to be the answer to every discrete change, and it means no
	-- component has to know how to re-theme itself in place.
	local function rebuildNow(reason)
		-- A rebuild that failed part way leaves a closed window behind, so what was open is
		-- remembered until one succeeds.
		local wasVisible = restoreWindow or M.window and M.window.visible
		restoreWindow = wasVisible
		local panel = M.requestedPanel or M.panel

		if M.sessionUnsubscribe then
			M.sessionUnsubscribe()
			M.sessionUnsubscribe = nil
		end
		for _, existing in pairs(M.panels or {}) do
			if existing.destroy then pcall(existing.destroy) end
		end
		M.panels = {}
		M.chatPanel = nil
		M.sidebar = nil
		M.titleLabel = nil
		M.subtitleLabel = nil
		M.requestCountLabel = nil
		M.requestDetailRow = nil
		if M.window then M.window.destroy() end
		if M.launcher then
			M.launcher:Destroy()
			M.launcher = nil
		end

		-- Panel cleanup can yield while saving. Unload may have completed meanwhile.
		if M.disposed or dispose.draining then return end
		M.panel = panel
		M.buildLauncher()
		M.buildWindow()
		if M.syncCredentialAccess() and wasVisible then M.window.show() end
		restoreWindow = false
		M.setLauncherBusy(not wasVisible and sessions.busyCount() > 0)
		log.debug("app", "rebuilt for " .. tostring(reason) .. " as " .. responsive.mode)
	end

	-- One at a time. Saving panels can wait, and a second rebuild inside that wait
	-- would build a window that nothing owns; it runs once the first has finished.
	function M.rebuild(reason)
		if M.disposed or dispose.draining or not M.screen then return end
		if rebuilding then rebuildAgain = reason or "repeat"; return end
		rebuilding = true
		local ok, why = pcall(rebuildNow, reason)
		if not ok and not M.disposed and not dispose.draining then
			-- One failure would otherwise leave a launcher with nothing to open.
			log.warn("app", "rebuild failed, trying again: " .. util.ellipsis(tostring(why), 600), why)
			ok, why = pcall(rebuildNow, reason)
		end
		rebuilding = false
		local again = rebuildAgain
		rebuildAgain = nil
		if not ok then log.error("app", "rebuild failed: " .. util.ellipsis(tostring(why), 600), why) end
		if again then M.rebuild(again) end
		if showAfter and not rebuilding then
			local id = showAfter
			showAfter = nil
			M.show(id)
		end
	end

	return M
end
