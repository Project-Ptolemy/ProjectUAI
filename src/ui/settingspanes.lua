-- What is in the settings, as a list of panes.
--
-- Two surfaces render these: the Settings panel stacks every pane in one scroll, and
-- the settings dialog the sidebar opens shows one at a time behind a category list.
-- Declaring them once is what keeps the two from drifting -- the dialog used to hold
-- its own copy of three appearance rows, none of which were wired to anything, while
-- the panel held the real ones.
--
-- A pane is `{ id, section, label, icon, build(container) }`. `build` is handed a
-- column to fill and returns nothing. Controls read their initial configuration
-- when built; a retaining dialog invalidates panes when that configuration or
-- their live facts change, preserving drafts only for unchanged bound values.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local configTransfer = env.require("runtime/config_transfer")
	local credentials = env.require("runtime/credentials")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local fsx = env.require("runtime/fsx")
	local place = env.require("runtime/place")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local overlay = env.require("ui/overlay")
	local quickchat = env.require("ui/quickchat")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local R = env.require("ui/settingsrows")
	local permissions = env.require("agent/permissions")
	local state = env.require("agent/state")
	local usage = env.require("agent/usage")
	local stats = env.require("agent/stats")
	local registry = env.require("agent/registry")
	local sessions = env.require("agent/session")
	local providers = env.require("provider/registry")
	local ua = env.require("net/ua")
	local http = env.require("net/http")
	local bridgeModule = env.require("net/bridge")

	local M = {}
	function M.observeChanges(callback)
		local subscriptions = { config.changed:connect(callback), providers.changed:connect(callback),
			permissions.changed:connect(callback), usage.changed:connect(callback), stats.changed:connect(callback) }
		return function() for _, unsubscribe in ipairs(subscriptions) do unsubscribe() end end
	end

	-- The token budgets. They stop where the widest models of the moment do -- a
	-- million in, a hundred and twenty-eight thousand out -- rather than where a
	-- default conversation needs, because a ceiling that cannot reach the model is
	-- indistinguishable from the model not having it.
	local BUDGET_STOPS = {
		4000, 8000, 12000, 16000, 24000, 32000, 48000, 64000, 96000,
		128000, 160000, 200000, 256000, 320000, 400000, 512000, 750000, 1000000,
	}
	local REPLY_STOPS = { 256, 512, 1024, 2048, 4096, 8192, 16000, 24000, 32000, 64000, 96000, 128000 }
	local RESULT_STOPS = { 1000, 2000, 4000, 6000, 8000, 12000, 16000, 24000, 32000, 48000, 64000, 96000, 128000 }

	-- The request timeout. The top stop is the default and is the highest of any
	-- clock in this client: no other deadline can rescue a model call that times out,
	-- so it has to sit above every other budget by default. The stops are the
	-- plausible lowerings rather than a linear scale -- the difference between sixty
	-- seconds and ninety is a setting someone might want, and the difference between
	-- eight hours and nine is not.
	local REQUEST_STOPS = { 30, 60, 120, 180, 300, 600, 900, 1800, 3600, 7200, 21600, 43200, 86400 }

	-- Each pane builds into a fresh column, so the layout order it needs is just a
	-- running count. This is the only bookkeeping a pane does.
	local function builder(container)
		local order = 0
		local api = {}
		function api.order()
			order = order + 1
			return order
		end
		-- A heading, then its rows in one card with a hairline between them. A pane whose first section would only repeat the pane's own title
		-- passes no title, and its description then reads as the pane's caption.
		function api.section(title, description)
			local heading = not title and description and container:FindFirstChild("SettingsPaneHeading")
			if heading then
				R.paragraph(heading, description, { layoutOrder = 2 })
				description = nil
			end
			return R.section(container, {
				title = title,
				description = description,
				grouped = true,
				layoutOrder = api.order(),
			})
		end
		function api.note(text, colour)
			return R.paragraph(container, text, { color = colour, layoutOrder = api.order() })
		end
		return api
	end

	local function accentOptions()
		local out = {}
		for key, entry in pairs(theme.ACCENTS) do
			out[#out + 1] = { value = key, label = entry.label }
		end
		table.sort(out, function(a, b) return a.label < b.label end)
		return out
	end

	-- General -----------------------------------------------------------------

	local function paneGeneral(container)
		local build = builder(container)

		local appearance = build.section("Appearance")

		R.select(appearance, {
			name = "Language", label = "Language", path = "ui.language",
			hint = "The language of menus, buttons and settings. Longer explanations and Code stay in English.",
			options = env.require("ui/language").options(),
		})
		R.select(appearance, {
			name = "Theme", label = "Theme", path = "ui.theme",
			hint = "A seasonal theme you pick stays on all year.",
			options = {
				{ value = "default", label = "Standard" },
				{ value = "pitch", label = "Pitch", detail = "Pure black and white." },
				{ value = "newyear", label = "New Year", detail = "Automatic December 31–January 2." },
				{ value = "lunar", label = "Lunar New Year", detail = "Automatic for its first three days." },
				{ value = "valentine", label = "Valentine's Day", detail = "Automatic February 14." },
				{ value = "patrick", label = "St Patrick's Day", detail = "Automatic March 17." },
				{ value = "easter", label = "Easter", detail = "Automatic on Easter Sunday." },
				{ value = "earthday", label = "Earth Day", detail = "Automatic April 22." },
				{ value = "spring", label = "Spring", detail = "Blossom. Only when you pick it." },
				{ value = "pride", label = "Pride", detail = "Automatic June 1–30." },
				{ value = "summer", label = "Summer", detail = "Sun and sea. Only when you pick it." },
				{ value = "peace", label = "Peace Day", detail = "International Peace Day, September 21." },
				{ value = "autumn", label = "Autumn", detail = "Falling leaves. Only when you pick it." },
				{ value = "halloween", label = "Halloween", detail = "Automatic October 30–November 2." },
				{ value = "diwali", label = "Diwali", detail = "Automatic on the day." },
				{ value = "christmas", label = "Christmas", detail = "Automatic December 20–26." },
				{ value = "winter", label = "Winter", detail = "Peaks and snow. Only when you pick it." },
			},
		})
		R.toggle(appearance, {
			label = "Automatic seasonal themes", path = "ui.seasonalThemes",
			hint = "While Standard is selected, follow holidays by your local date.",
		})
		R.toggle(appearance, {
			label = "Seasonal effects", path = "ui.seasonalEffects",
			hint = "Snow, hearts, fireworks and more behind the conversation. Reduced motion also stops them.",
		})
		R.select(appearance, {
			name = "Accent", label = "Accent", path = "ui.accent", options = accentOptions(),
			hint = "Used by Standard. Seasonal themes bring their own.",
		})
		R.segmented(appearance, {
			name = "Density", label = "Density", path = "ui.density",
			options = {
				{ value = "comfortable", label = "Comfortable" },
				{ value = "compact", label = "Compact" },
			},
		})
		R.segmented(appearance, {
			name = "Layout", label = "Layout", path = "ui.layout",
			hint = "Auto follows the size of the screen.",
			options = {
				{ value = "auto", label = "Auto" },
				{ value = "sheet", label = "Sheet" },
				{ value = "panel", label = "Panel" },
				{ value = "window", label = "Window" },
			},
		})
		if responsive.isMobile() then
			R.toggle(appearance, {
				name = "SquareWindow",
				label = "Square window",
				hint = "A smaller 1:1 window that leaves more of the game in view. Used while Layout is Auto.",
				path = "ui.squareWindow",
			})
		end
		R.number(appearance, "Text scale", nil, "ui.fontScale", 0.85, 1.4, 0.05)

		local conversation = build.section("Conversation")
		R.toggle(conversation, {
			label = "Show reasoning",
			hint = "Show the model's thinking when it sends any.",
			path = "ui.showReasoning",
		})
		R.toggle(conversation, {
			label = "Show the code a tool was given",
			hint = "Show the script, file or properties when you open a tool call.",
			path = "ui.showToolCode",
		})
		R.toggle(conversation, {
			label = "Show token counts",
			hint = "Adds tokens and cost to the composer's options menu.",
			path = "ui.showUsage",
		})
		R.toggle(conversation, {
			label = "Show the activity card",
			hint = "The greeting and counters on an empty conversation.",
			path = "ui.showActivity",
		})
		R.toggle(conversation, {
			label = "Suggest replies",
			hint = "Offer one-tap answers when a reply ends with a question or a list of options.",
			path = "ui.suggestReplies",
		})
		R.toggle(conversation, {
			label = "Notify while minimized",
			hint = "Show a notice when a turn finishes, fails or stops while the window is closed.",
			path = "ui.notifications",
		})

		local shortcuts = build.section("Shortcuts")
		local slot = R.setting(shortcuts, {
			label = "Quick chat key",
			hint = "Opens a small box that sends one message to the current conversation. Select the button, then press a key. Esc keeps the current one.",
		})
		local holder = P.row(slot, { size = UDim2.new(1, 0, 0, 0), auto = "Y", alignX = "Right" })
		local keyButton
		keyButton = P.button(holder, {
			name = "QuickKey",
			text = quickchat.keyName(),
			variant = "secondary",
			size = "sm",
			width = theme.size.keyColumn + theme.space.xxl,
			onClick = function()
				keyButton.setText("Press a key")
				-- Captured rather than typed: a user thinks "this key", and a character
				-- would not survive a different keyboard layout.
				quickchat.captureNext(function(name)
					if not keyButton.instance.Parent then return end
					keyButton.setText(name)
				end)
			end,
		})
		-- Leaving this page must not let a later keypress become the shortcut.
		keyButton.instance.Destroying:Connect(quickchat.cancelCapture)
	end

	-- Privacy -----------------------------------------------------------------

	local function paneprivacy(container)
		local build = builder(container)

		local where = build.section("Where your data goes",
			"Enabled providers and connected local relays are listed below. The selected route receives "
			.. "your messages and relevant tool results. Tools can make additional requests when used.")

		local list = {}
		for _, record in ipairs(providers.list()) do
			if record.enabled ~= false then
				list[#list + 1] = {
					key = record.label,
					value = credentials.cleanUrl(record.baseUrl),
					tone = record.id == (providers.active() or {}).id and "good" or nil,
				}
			end
		end
		if env.require("net/bridge_connection").enabled() then
			list[#list + 1] = { key = "Web bridge", value = bridgeModule.status().url }
		end
		local relayLink = env.require("net/relay_link")
		if relayLink.usable() then
			list[#list + 1] = { key = "Companion relay", value = "127.0.0.1:" .. tostring(relayLink.status().port) }
		end
		if #list == 0 then
			R.paragraph(where, "No enabled provider or connected local relay.")
		else
			R.facts(where, list, { name = "Endpoints" })
		end

		local storage = build.section("Provider credential storage",
			"Choose password encryption or explicitly save without encryption. Protected credentials need your password each time UAI starts. Other scripts can still intercept credentials while you use them.")
		local storageStatus = R.paragraph(storage, "", { name = "CredentialStorageStatus", layoutOrder = 1 })
		local function refreshStorage()
			if not storage.Parent then return end
			local vault = config.vaultStatus()
			local unverified = type(config.storageError) == "string" and config.storageError ~= ""
			storageStatus.Text = unverified and "Saved credential storage could not be verified. Keep this run open to preserve your keys and retry the storage choice."
				or not fsx.enabled and "Filesystem access is unavailable. UAI needs verified storage before it can save your protection choice."
				or vault.enabled and (vault.locked and "Saved provider credentials are encrypted and locked. Enter your master password to open UAI."
					or "Saved provider credentials are encrypted. The vault is unlocked for this run.")
				or vault.protection == "unprotected" and "Your API keys are saved without encryption. Their byte encoding is reversible; anyone with file access can recover them. Password prompts are skipped."
				or "Set a master password or explicitly continue without encryption. Existing keys and key-pool settings carry over after storage is verified."
			storageStatus.TextColor3 = (unverified or not vault.enabled) and theme.color.warn or theme.color.textSecondary
		end
		R.paragraph(storage,
			"The vault covers provider keys, custom headers, query parameters and body overrides. Existing copies, clipboard history, backups and other scripts are outside the vault. "
			.. "Review remaining configuration before sharing it; notes and other text can contain anything you entered.", { layoutOrder = 2 })
		R.paragraph(storage,
			"Replace personal keys regularly at the provider and revoke the old keys. Revoke immediately if theft is suspected. Daily replacement can shorten exposure, but it does not stop a malicious script stealing the replacement. "
			.. "UAI's Rotate keys option only shares conversations between keys; it does not renew or revoke them.", { layoutOrder = 3 })
		refreshStorage()
		local unsubscribeStorage = config.changed:connect(function(path)
			if path == nil or path == "security" or path == "security.vault" then refreshStorage() end
		end)
		storage.Destroying:Connect(unsubscribeStorage)

		local vaultSection = build.section("Master-password vault",
			"Encrypted storage requires unlocking each run. There is no password recovery: forgotten-password reset removes saved vault credentials. You can also choose unprotected storage after unlocking.")
		local vaultStatus = R.paragraph(vaultSection, "", { name = "CredentialVaultStatus", layoutOrder = 1 })
		local vaultActions = P.row(vaultSection, { size = UDim2.new(1, 0, 0, 0), auto = "Y", layoutOrder = 2 })
		local vaultButton = P.button(vaultActions, { name = "ManageCredentialVault", text = "Set master password", size = "sm",
			onClick = function() env.require("ui/credentialvault").open() end })
		local function refreshVault()
			if not vaultSection.Parent then return end
			local vault = config.vaultStatus()
			vaultStatus.Text = vault.busy and "A vault operation is in progress."
				or vault.error or (vault.enabled and (vault.locked and "Locked. Your encrypted credentials need your master password."
					or "Unlocked for this run. Lock the vault or change the master password below.")
				or vault.protection == "unprotected" and "Unprotected storage is active. Set a master password to encrypt your saved credentials."
				or "Choose password protection or continue without encryption before using UAI.")
			vaultStatus.TextColor3 = (vault.error or vault.protection == "unprotected") and theme.color.warn or theme.color.textSecondary
			vaultButton.setText(vault.enabled and (vault.locked and "Unlock credential vault" or "Manage credential vault") or "Set master password")
			vaultButton.setEnabled(not vault.busy)
		end
		refreshVault()
		local unsubscribeVault = config.changed:connect(function(path)
			if path == nil or path == "security" or path == "security.vault" then refreshVault() end
		end)
		vaultSection.Destroying:Connect(unsubscribeVault)

		local secrets = build.section("Logs and exports",
			"Request logs mask recognised credentials. Configuration and diagnostic exports exclude credential fields by default. "
			.. "Only the explicitly labelled private configuration copy includes credentials; keep it private.")
		R.toggle(secrets, {
			label = "Mirror the log to the console",
			hint = "Also print every entry with print/warn, which a developer console can read.",
			path = "logs.mirror",
			onChange = function(value) log.mirror = value == true end,
		})
		R.segmented(secrets, {
			name = "LogLevel",
			label = "Log level",
			path = "logs.level",
			options = {
				{ value = "debug", label = "Debug" },
				{ value = "info", label = "Info" },
				{ value = "warn", label = "Warn" },
				{ value = "error", label = "Error" },
			},
			onChange = function(value) log.setLevel(value) end,
		})

		local clear = build.section("Clear stored data", "This cannot be undone.")
		R.actions(clear, {
			{
				name = "ClearRequests",
				text = "Request history",
				variant = "ghost",
				onClick = function()
					http.clearHistory()
					overlay.toast("Request history cleared", "good", 2)
				end,
			},
			{
				name = "ClearLog",
				text = "Log",
				variant = "ghost",
				onClick = function()
					log.clear()
					overlay.toast("Log cleared", "good", 2)
				end,
			},
			{
				name = "ClearConversations",
				text = "All conversations",
				variant = "danger",
				onClick = function()
					overlay.confirm({
						title = "Delete every conversation?",
						description = "Every transcript on disk is removed. The activity counters are kept.",
						confirmText = "Delete",
						danger = true,
						onConfirm = function()
							for _, session in ipairs(sessions.list()) do
								sessions.remove(session.id)
							end
							overlay.toast("Conversations deleted", "good", 2)
						end,
					})
				end,
			},
			{
				name = "ClearActivity",
				text = "Activity history",
				variant = "danger",
				onClick = function()
					overlay.confirm({
						title = "Reset the activity history?",
						description = "Every day, model and token count this client has recorded is discarded. "
							.. "The conversations themselves are kept.",
						confirmText = "Reset",
						danger = true,
						onConfirm = function()
							stats.reset()
							overlay.toast("Activity history reset", "good", 2)
						end,
					})
				end,
			},
		})
	end

	-- Usage -------------------------------------------------------------------

	local function paneUsage(container)
		local build = builder(container)

		local live = build.section("This session",
			"Reported by the provider since UAI started.")
		local liveText = P.text(live, {
			name = "UsageLine",
			text = usage.line(),
			role = "small",
			color = theme.color.text,
			wrap = true,
			auto = "Y",
		})
		liveText.Size = UDim2.new(1, 0, 0, 0)
		local unsubscribe = usage.changed:connect(function()
			if not liveText.Parent then return end
			liveText.Text = usage.line()
		end)
		liveText.Destroying:Connect(function() pcall(unsubscribe) end)
		R.actions(live, { {
			name = "ResetCounters",
			text = "Reset counters",
			variant = "ghost",
			onClick = function() usage.reset() end,
		} })

		local window = stats.window("all")
		local totals = build.section("All time", "Kept on this device across restarts.")
		local facts = {
			{ key = "Conversations", value = util.formatNumber(window.sessions) },
			{ key = "Messages", value = util.formatNumber(window.messages) },
			{ key = "Requests", value = util.formatNumber(window.requests) },
			{ key = "Tokens in", value = util.formatNumber(window.tokensIn) },
			{ key = "Tokens out", value = util.formatNumber(window.tokensOut) },
			{ key = "Tool calls", value = util.formatNumber(window.toolCalls) },
			{ key = "Active days", value = util.formatNumber(window.activeDays) },
		}
		local cost = usage.formatCost(window.cost)
		if cost ~= "" then
			facts[#facts + 1] = { key = "Known cost estimate", value = cost }
		end
		if window.tokensFrom then
			facts[#facts + 1] = { key = "Tokens since", value = clock.describeDay(clock.dayKey(window.tokensFrom)) }
		end
		R.facts(totals, facts, { name = "Totals" })
		if not window.tokensFrom then
			R.paragraph(totals,
				"No requests recorded yet. Messages and conversations from before counting began come from saved transcripts, which hold no token counts.")
		end

		if #window.models > 0 then
			local models = build.section("By model")
			for index, row in ipairs(window.models) do
				C.keyValue(models, {
					key = row.id,
					value = string.format("%s tokens, %s, %d%%",
						util.formatCompact(row.tokens), util.pluralise(row.requests, "request"),
						math.floor((row.share or 0) * 100 + 0.5)),
					layoutOrder = index,
				})
			end
		end

		local tools = stats.topTools(8)
		if #tools > 0 then
			local toolCard = build.section("Most used tools")
			for index, entry in ipairs(tools) do
				C.keyValue(toolCard, {
					key = entry.name,
					value = util.formatNumber(entry.count),
					layoutOrder = index,
				})
			end
		end
	end

	-- Claude Code -------------------------------------------------------------

	-- A live sample of one code palette, drawn in that palette's own colours rather
	-- than the active one -- which is what lets both be shown side by side and picked
	-- by pressing the one you want, the way the reference client does it.
	local function codePreview(parent, name, order, onPick)
		local palette = theme.CODE_THEMES[name] or theme.CODE_THEMES.dark
		local selected = theme.codeThemeName == name
		local lineHeight = theme.text.monoSmall.height + theme.space.hair
		-- Four sample lines, a bar, and the two hair-thin paddings around them. Stated
		-- once and passed as the card's own size: P.rowButton takes `size` when it is
		-- given one and ignores `height` unless the button is auto-sizing, so passing
		-- both -- with a zero height in the size -- gave the card no height at all and
		-- spilled a hundred pixels of preview over the control below it.
		local cardHeight = lineHeight * 4 + theme.size.rowTight + theme.space.hair * 2
		local card = P.rowButton(parent, {
			name = "CodePreview_" .. name,
			vertical = true,
			size = UDim2.new(0.5, -theme.space.sm, 0, cardHeight),
			height = cardHeight,
			bg = palette.surface,
			radius = theme.radius.md,
			gap = 0,
			padding = theme.space.hair,
			alignY = "Top",
			clip = true,
			stroke = true,
			strokeColor = selected and theme.color.accent or palette.border,
			bgHover = palette.surface,
			bgPress = palette.surface,
			bgSelected = palette.surface,
			selected = selected,
			layoutOrder = order,
			onClick = function()
				config.set("ui.codeTheme", name)
				if onPick then pcall(onPick, name) end
			end,
		})

		local head = P.row(card.row, {
			name = "PreviewBar",
			size = UDim2.new(1, 0, 0, theme.size.rowTight),
			bg = palette.bar,
			padding = { x = theme.space.xs },
			gap = theme.space.xs,
			layoutOrder = 1,
		})
		P.text(head, {
			text = palette.label,
			role = "caption",
			color = palette.gutter,
			size = UDim2.new(0, 0, 1, 0),
			flex = "Fill",
			truncate = true,
			layoutOrder = 1,
		})

		local lines = {
			{ number = 1, prefix = " ", text = "local function greet(name)" },
			{ number = 2, prefix = "-", text = 'return "Hello, " .. name', tone = "remove" },
			{ number = 2, prefix = "+", text = 'return string.format("Hi %s!", name)', tone = "add" },
			{ number = 3, prefix = " ", text = "end" },
		}
		for index, line in ipairs(lines) do
			local fill, ink = nil, palette.text
			if line.tone == "add" then
				fill, ink = palette.addSurface, palette.addText
			elseif line.tone == "remove" then
				fill, ink = palette.removeSurface, palette.removeText
			end
			local row = P.row(card.row, {
				name = "Line" .. tostring(index),
				size = UDim2.new(1, 0, 0, lineHeight),
				bg = fill,
				gap = theme.space.xs,
				padding = { x = theme.space.xs },
				layoutOrder = index + 1,
			})
			P.text(row, {
				text = tostring(line.number),
				role = "monoSmall",
				color = palette.gutter,
				align = "Right",
				size = UDim2.fromOffset(theme.space.md, theme.text.monoSmall.height),
				layoutOrder = 1,
			})
			P.text(row, {
				text = line.prefix,
				role = "monoSmall",
				color = ink,
				size = UDim2.fromOffset(theme.space.sm, theme.text.monoSmall.height),
				layoutOrder = 2,
			})
			P.text(row, {
				text = line.text,
				role = "monoSmall",
				color = ink,
				size = UDim2.new(0, 0, 0, theme.text.monoSmall.height),
				flex = "Fill",
				truncate = true,
				layoutOrder = 3,
			})
		end
		return card
	end

	local function paneClaudeCode(container)
		local build = builder(container)

		local appearance = build.section("Code", "Pick a palette for code blocks.")
		local row = P.row(appearance, {
			name = "CodeThemes",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.md,
			alignY = "Top",
		})
		for index, key in ipairs(theme.CODE_THEME_ORDER) do
			codePreview(row, key, index)
		end

		local fontOptions = {}
		for _, key in ipairs(theme.CODE_ORDER) do
			fontOptions[#fontOptions + 1] = { value = key, label = theme.CODE_FONTS[key].label }
		end
		R.segmented(appearance, {
			name = "CodeFont",
			label = "Code font",
			path = "ui.codeFont",
			options = fontOptions,
		})

		local interface = build.section("Text")
		local interfaceOptions = {}
		for _, key in ipairs(theme.INTERFACE_ORDER) do
			interfaceOptions[#interfaceOptions + 1] = { value = key, label = theme.INTERFACE_FONTS[key].label }
		end
		R.select(interface, {
			name = "InterfaceFont",
			label = "Interface font",
			-- Without the modern type stack every heavier role falls back to a legacy
			-- weight. Saying so is cheaper than someone wondering why headings look
			-- like body text.
			hint = not theme.hasFontFace and "This client has a legacy font set, so some weights look alike." or nil,
			path = "ui.interfaceFont",
			options = interfaceOptions,
		})

		-- Text size is the same setting as the scale slider under General, expressed the
		-- way the reference client expresses it. One value, two controls: the segmented
		-- one reads the scale back rather than keeping a second copy of it.
		local scale = tonumber(config.get("ui.fontScale", 1)) or 1
		local currentSize = "medium"
		if scale < 0.95 then currentSize = "small" end
		if scale > 1.08 then currentSize = "large" end
		R.segmented(interface, {
			name = "TranscriptSize",
			label = "Transcript text size",
			hint = "Sets the text scale under General.",
			value = currentSize,
			options = {
				{ value = "small", label = "Small" },
				{ value = "medium", label = "Medium" },
				{ value = "large", label = "Large" },
			},
			onChange = function(value)
				local scales = { small = 0.9, medium = 1, large = 1.15 }
				config.set("ui.fontScale", scales[value] or 1)
			end,
		})

		R.segmented(interface, {
			name = "TranscriptWidth",
			label = "Transcript width",
			hint = "How wide messages and the composer grow on a large screen.",
			path = "ui.transcriptWidth",
			options = {
				{ value = "narrow", label = "Narrow" },
				{ value = "medium", label = "Medium" },
				{ value = "wide", label = "Wide" },
			},
		})
	end

	-- Cowork ------------------------------------------------------------------

	local function paneCowork(container)
		local build = builder(container)
		-- The page draws its own cards, so this is a caption and no card of rows.
		R.paragraph(container:FindFirstChild("SettingsPaneHeading") or container,
			"Continue this conversation in a browser on the same computer, through a small local bridge.",
			{ layoutOrder = build.order() + 1 })
		env.require("ui/panels/cowork").rows(container, { layoutOrder = build.order() })
		build.order()
	end

	-- Import and export -------------------------------------------------------

	local EXPORT_DIR = "export"

	-- What an export contains, and what it deliberately does not.
	local function exportPayload()
		local settings = credentials.sanitise(config.data)
		return {
			exportedAt = clock.ms(),
			version = env.info and env.info.version or "",
			place = place.facts(),
			settings = settings,
			activity = stats.data,
		}
	end

	local function fullConfigImport()
		local modal = overlay.modal({
			title = "Import configuration",
			description = "Paste a configuration copy and review it before replacing your settings. Private copies can contain credentials.",
			width = theme.size.modalWide,
			height = theme.size.dialogTall,
			scroll = true,
		})
		if not modal then return end
		local candidate, applyButton, passwordModal
		local sourceRevision = 0
		modal.scrim.Destroying:Connect(function()
			candidate = nil
			if passwordModal and not passwordModal.closed then passwordModal.close() end
		end)
		local status = P.text(modal.content, {
			name = "ConfigImportStatus",
			text = "Paste your JSON below, then select Review.",
			role = "small",
			color = theme.color.textSecondary,
			wrap = true,
			auto = "Y",
			layoutOrder = 1,
		})
		local field = P.field(modal.content, {
			name = "ConfigImportJSON",
			placeholder = '{"format":"project-uai-config","version":1,...}',
			role = "monoSmall",
			multiline = true,
			height = theme.text.monoSmall.height * 8 + theme.space.md * 2,
			layoutOrder = 2,
			onChange = function()
				sourceRevision = sourceRevision + 1
				candidate = nil
				if passwordModal and not passwordModal.closed then passwordModal.close() end
				if applyButton then applyButton.setEnabled(false) end
				status.Text = "Select Review to validate this configuration."
				status.TextColor3 = theme.color.textSecondary
			end,
		})
		P.text(modal.content, {
			text = "Applying replaces providers, credentials, permissions and preferences. Copies that exclude credentials require you to enter them again. This device keeps its storage choice and any vault password. Conversations, activity history, workspace files and skill files stay on this device.",
			role = "caption",
			color = theme.color.textTertiary,
			wrap = true,
			auto = "Y",
			layoutOrder = 3,
		})
		P.button(modal.footer, {
			text = "Cancel", variant = "ghost", size = "sm", layoutOrder = 1,
			onClick = function() modal.close() end,
		})
		local function displayPreview(preview, err)
			if modal.closed then return end
			candidate = preview
			applyButton.setEnabled(preview ~= nil)
			if not preview then
				status.Text = tostring(err)
				status.TextColor3 = theme.color.warn
				return
			end
			local summary = preview.summary
			status.Text = string.format("Ready to import\n%s · %s\nActive provider: %s\nPermission mode: %s · %s\n%s · Desktop discovery %s",
				util.pluralise(summary.providers, "provider"), util.pluralise(summary.keys, "API key"),
				util.ellipsis(summary.active, 64), permissions.MODE_LABELS[summary.permissionMode] or summary.permissionMode,
				util.pluralise(summary.rules, "rule"), util.pluralise(summary.memory, "memory entry"),
				summary.bridgeAutoDiscover and "enabled" or "disabled")
			status.Text = status.Text .. (summary.credentialsIncluded == false
				and "\nCredentials excluded: enter your credentials again after import."
				or "\nThis copy can include private credentials.")
			status.Text = status.Text .. (config.vaultStatus().enabled
				and "\nThis device keeps its own master-password vault."
				or summary.rememberCredentials == true and "\nThis device remembers provider credentials using reversible byte encoding."
				or "\nProvider credentials will stay in this run only.")
			status.TextColor3 = theme.color.text
		end
		P.button(modal.footer, {
			name = "ReviewConfigImport", text = "Review", variant = "secondary", size = "sm", layoutOrder = 2,
			onClick = function()
				if passwordModal and not passwordModal.closed then return end
				local source, revision = field.get(), sourceRevision
				local preview, err, reason = configTransfer.preview(source)
				if reason == "password" then
					candidate = nil; applyButton.setEnabled(false)
					status.Text, status.TextColor3 = "Enter the source master password to review this encrypted copy.", theme.color.textSecondary
					passwordModal = env.require("ui/credentialvault").open("import", {
						cancelled = function() return modal.closed or sourceRevision ~= revision end,
						submit = function(password, options)
							local unlocked, why = configTransfer.preview(source, { password = password, progress = options.progress, cancelled = options.cancelled })
							return unlocked ~= nil, unlocked or why
						end,
						onSuccess = function(unlocked) if not modal.closed and sourceRevision == revision then displayPreview(unlocked) end end,
					})
				else
					displayPreview(preview, err)
				end
			end,
		})
		applyButton = P.button(modal.footer, {
			name = "ApplyConfigImport", text = "Apply", variant = "primary", size = "sm", layoutOrder = 3,
			enabled = false,
			onClick = function()
				if not candidate then return end
				local ok, persisted = configTransfer.apply(candidate)
				if not ok then
					status.Text = tostring(persisted)
					status.TextColor3 = theme.color.warn
					return
				end
				log.setLevel(config.get("logs.level", "info"))
				log.mirror = config.get("logs.mirror", false) == true
				providers.changed:fire("import")
				permissions.changed:fire("import")
				state.memoryChanged:fire(config.get("memory.entries", {}))
				env.require("runtime/skills").changed:fire(nil, nil)
				modal.close(true)
				-- The Settings dialog survives app rebuilds, so close its stale controls.
				for index = #overlay.open, 1, -1 do
					local entry = overlay.open[index]
					if entry.card and entry.card.Name == "SettingsDialog" then entry.close() end
				end
				overlay.toast(persisted and "Configuration imported with this device's credential storage preference"
					or "Configuration imported for this session", "good", 4)
			end,
		})
		clock.delay(theme.duration("fast"), function()
			if not modal.closed then field.focus() end
		end)
	end

	local function paneImportExport(container)
		local build = builder(container)

		local transfer = build.section("Configuration transfer",
			"Copy provider records, permissions and preferences to another device. The default copy excludes credential fields, custom headers, query parameters and body overrides. Enter those again after import.")
		R.paragraph(transfer,
			"Saved memory and skill preferences are included. Review other text before sharing it. Conversations, activity history, workspace files and skill files are not included.")
		local transferActions = P.row(transfer, { name = "TransferActions", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			wrap = true, gap = theme.space.sm })
		local copyButton = P.button(transferActions, {
			name = "CopyFullConfig",
			text = "Copy without credentials",
			variant = "secondary",
			size = "sm",
			layoutOrder = 1,
			enabled = caps.clipboard,
			onClick = function()
				local copied, err = configTransfer.copyToClipboard(caps.fn.clipboard)
				overlay.toast(copied and "Configuration copied with credential fields excluded" or tostring(err), copied and "good" or "warn", 4)
			end,
		})
		copyButton.setEnabled(caps.clipboard)
		local privateCopyButton = P.button(transferActions, {
			name = "CopyPrivateConfig", text = "Copy with credentials", variant = "ghost", size = "sm", layoutOrder = 3,
			enabled = caps.clipboard,
			onClick = function()
				local copied, err = configTransfer.copyToClipboard(caps.fn.clipboard, { includeCredentials = true })
				local message = config.vaultStatus().enabled and "Private configuration copied with encrypted provider credentials. Import requires its master password. Other settings and connection tokens remain readable; keep it private."
					or "Private configuration copied with recoverable provider credentials and connection tokens. Do not share it."
				overlay.toast(copied and message
					or tostring(err), copied and "good" or "warn", 5)
			end,
		})
		privateCopyButton.setEnabled(caps.clipboard)
		R.paragraph(transfer,
			"Private copies retain your storage mode. Encrypted copies require the source vault's password; unprotected copies contain recoverable credentials. Other settings and bridge/relay tokens remain readable. Clipboard managers may retain either copy.")
		if not caps.clipboard then
			R.paragraph(transfer, "This host cannot write to the clipboard. You can still paste an export to import it.")
		end
		P.button(transferActions, {
			name = "PasteFullConfig", text = "Import from paste", variant = "secondary", size = "sm", layoutOrder = 2,
			onClick = fullConfigImport,
		})

		local out = build.section("Diagnostic export",
			"A copy of your settings and activity history. Credential fields, custom headers, query parameters, "
			.. "body overrides and connection tokens are excluded. Review remaining text before sharing.")
		local outPath = EXPORT_DIR .. "/uai-export.json"
		local result = P.text(out, {
			name = "ExportResult",
			text = fsx.enabled and ("Will write " .. fsx.root .. "/" .. outPath)
				or "This host has no filesystem, so an export can only go to the clipboard.",
			role = "caption",
			color = theme.color.textTertiary,
			wrap = true,
			auto = "Y",
		})
		result.Size = UDim2.new(1, 0, 0, 0)

		local actions = {}
		if fsx.enabled then
			actions[#actions + 1] = {
				name = "ExportFile",
				text = "Export to a file",
				variant = "secondary",
				onClick = function()
					local ok, err = fsx.writeJson(outPath, exportPayload())
					result.Text = ok and ("Written to " .. fsx.root .. "/" .. outPath)
						or ("Could not write it: " .. tostring(err))
					overlay.toast(ok and "Exported" or "Export failed", ok and "good" or "warn", 2)
				end,
			}
		end
		if caps.clipboard then
			actions[#actions + 1] = {
				name = "ExportClipboard",
				text = "Copy to clipboard",
				variant = "ghost",
				onClick = function()
					local okEncode, body = pcall(util.encode, exportPayload())
					if not okEncode then
						overlay.toast("Could not encode the export", "warn", 2)
						return
					end
					local ok = env.require("runtime/clipboard").write(body)
					overlay.toast(ok and "Copied" or "Could not reach the clipboard",
						ok and "good" or "warn", 2)
				end,
			}
		end
		if #actions > 0 then R.actions(out, actions) end

		local inbound = build.section("Import a file",
			"Applies the preferences from a diagnostic export. Provider settings and keys are not part of it.")
		local importResult = P.text(inbound, {
			name = "ImportResult",
			text = "",
			role = "caption",
			color = theme.color.textTertiary,
			wrap = true,
			auto = "Y",
		})
		importResult.Size = UDim2.new(1, 0, 0, 0)
		R.actions(inbound, { {
			name = "ImportFile",
			text = "Import from a file",
			variant = "secondary",
			onClick = function()
				overlay.prompt({
					title = "Import settings",
					description = "A path inside " .. fsx.root .. ", as it appears in the folder.",
					placeholder = EXPORT_DIR .. "/uai-export.json",
					value = outPath,
					confirmText = "Import",
					onConfirm = function(path)
						local data = fsx.readJson(path, nil)
						local incoming = type(data) == "table" and (data.settings or data) or nil
						if type(incoming) ~= "table" then
							importResult.Text = "Nothing readable at " .. tostring(path)
							return
						end
						local applied, sections = 0, { "ui", "agent", "logs", "identity" }
						local merged = util.deepCopy(config.data)
						for _, section in ipairs(sections) do
							if type(incoming[section]) == "table" then merged[section] = util.merge(merged[section], incoming[section]) end
						end
						-- A value of the wrong kind gets its default, as in a damaged settings file.
						env.require("runtime/config_repair").apply(merged, config.defaults)
						for _, section in ipairs(sections) do
							if type(incoming[section]) == "table" then
								config.set(section, merged[section])
								applied = applied + 1
							end
						end
						importResult.Text = applied > 0
							and (util.pluralise(applied, "section") .. " imported")
							or "That file had no settings in it"
						overlay.toast(importResult.Text, applied > 0 and "good" or "warn", 2)
					end,
				})
			end,
		} })
	end

	-- Desktop app -------------------------------------------------------------

	local function paneDesktop(container)
		local build = builder(container)

		local shell = build.section(nil, "Where UAI opens and what the sidebar shows.")
		R.select(shell, {
			name = "OpenPanel",
			label = "Open on",
			hint = "The page shown when UAI starts.",
			path = "ui.panel",
			options = {
				{ value = "chat", label = "Chat" },
				{ value = "cowork", label = "Cowork" },
				{ value = "vault", label = "Master Vault" },
				{ value = "providers", label = "Providers" },
				{ value = "tools", label = "Tools" },
				{ value = "logs", label = "Logs" },
			},
		})
		R.toggle(shell, {
			label = "Start with the sidebar collapsed",
			hint = "The toggle in the header brings it back.",
			path = "ui.sidebarCollapsed",
		})
		R.toggle(shell, {
			label = "Keep the panel list open",
			hint = "Start with the sidebar's More section expanded.",
			path = "ui.sidebarExpanded",
		})
		R.actions(shell, {
			{
				name = "ResetWindow",
				text = "Reset window position",
				variant = "ghost",
				onClick = function()
					config.set("ui.window", util.deepCopy(util.get(config.defaults, "ui.window")))
					overlay.toast("Window position reset", "good", 2)
				end,
			},
			{
				name = "ResetLauncher",
				text = "Reset launcher position",
				variant = "ghost",
				onClick = function()
					config.set("ui.launcher", util.deepCopy(util.get(config.defaults, "ui.launcher")))
					overlay.toast("Launcher reset", "good", 2)
				end,
			},
		})

		local host = build.section("This host",
			"Detected at startup. These decide which features are available.")
		local checked, missing = env.require("runtime/host_check").assess(), {}
		for index, item in ipairs(checked.missing) do missing[index] = item.name end
		local facts = {
			{ key = "Client", value = tostring(env.info and env.info.version or "")
				.. (env.info and env.info.channel == "beta" and " Beta" or "") },
			{ key = "Transport", value = caps.http .. (caps.requestName and (" (" .. caps.requestName .. ")") or "") },
			{ key = "Identity", value = caps.uaSupported and "Can be sent" or "Cannot be sent here", tone = caps.uaSupported and "good" or "warn" },
			{ key = "Filesystem", value = caps.fs and "Yes" or "No", tone = caps.fs and "good" or "warn" },
			{ key = "Executor", value = caps.executor },
			{ key = "Missing", value = #checked.missing > 0 and table.concat(missing, ", ") or "Nothing", tone = checked.weak and "warn" or "good" },
			{ key = "Viewport", value = responsive.describe() },
		}
		if caps.studio then facts[#facts + 1] = { key = "Studio", value = "Yes" } end
		for _, entry in ipairs(place.facts()) do facts[#facts + 1] = entry end
		R.facts(host, facts, { name = "HostFacts" })
	end

	-- Developer ---------------------------------------------------------------

	local function paneDeveloper(container)
		local build = builder(container)

		local logs = build.section("Diagnostics",
			"Something broken? Report a problem makes a full diagnostic report to post on our Discord, without your API keys or messages.")
		local counts = P.text(logs, {
			name = "LogCounts",
			text = "",
			role = "small",
			color = theme.color.text,
			wrap = true,
			auto = "Y",
		})
		counts.Size = UDim2.new(1, 0, 0, 0)
		local function describeCounts()
			counts.Text = string.format("%s in the history\n%s in the log\n%s registered for cleanup",
				util.pluralise(#http.history, "request"),
				util.pluralise(#log.entries, "line"),
				util.pluralise(env.require("runtime/dispose").count(), "handle"))
		end
		describeCounts()
		R.actions(logs, {
			{
				name = "ReportProblem",
				text = "Report a problem",
				variant = "primary",
				onClick = function() env.require("ui/report").open() end,
			},
			{
				name = "OpenLogs",
				text = "Open the log",
				variant = "secondary",
				onClick = function()
					env.require("ui/app").show("logs")
				end,
			},
			{
				name = "RefreshCounts",
				text = "Refresh",
				variant = "ghost",
				onClick = describeCounts,
			},
			{
				name = "ClearEvidence",
				text = "Clear evidence",
				variant = "ghost",
				onClick = function()
					local current = sessions.activeId and sessions.get(sessions.activeId)
					if not current then overlay.toast("No active conversation", "warn", 3); return end
					local evidence = env.require("runtime/evidence")
					local before = evidence.state(current)
					evidence.clear(current)
					overlay.toast(string.format("Cleared %s, %.1f KiB",
						util.pluralise(before.records or 0, "evidence record"), (before.bytes or 0) / 1024), "good", 3)
				end,
			},
			{
				name = "CopyDiagnostics",
				text = "Copy diagnostics",
				variant = "ghost",
				onClick = function()
					local report = table.concat({
						"UAI " .. tostring(env.info and env.info.version or ""),
						caps.summary(),
						responsive.describe(),
						place.describe(),
						ua.describe(),
						usage.line(),
						log.export(),
					}, "\n")
					if caps.clipboard then
						local ok = env.require("runtime/clipboard").write(report)
						overlay.toast(ok and "Diagnostics copied" or "Could not reach the clipboard",
							ok and "good" or "warn", 2)
					else
						log.info("diagnostics", report)
						overlay.toast("No clipboard here, so it went to the log", "info", 3)
					end
				end,
			},
		})

		local identity = build.section("Client identity",
			"Requests are sent as the Claude Code CLI. Gateways that gate on it accept them; "
			.. "others ignore the extra headers.")
		R.toggle(identity, {
			label = "Send the Claude Code identity",
			hint = "Applies to every inference request.",
			path = "identity.claudeUa",
		})
		R.field(identity, {
			name = "IdentityVersion",
			label = "Identity version",
			path = "identity.version",
			placeholder = ua.DEFAULT_VERSION,
			transform = function(text)
				if util.trim(text) == "" then return ua.DEFAULT_VERSION end
				return util.trim(text)
			end,
		})
		local identityText = P.text(identity, {
			name = "IdentityPreview",
			text = ua.describe(),
			role = "monoSmall",
			color = theme.color.textTertiary,
			wrap = true,
			auto = "Y",
		})
		identityText.Size = UDim2.new(1, 0, 0, 0)
		local unsubscribe = config.changed:connect(function(path)
			if not identityText.Parent then return end
			if path == nil or util.startsWith(tostring(path), "identity.") then
				identityText.Text = ua.describe()
			end
		end)
		identityText.Destroying:Connect(function() pcall(unsubscribe) end)
		if not caps.uaSupported then
			R.paragraph(identity,
				"This host has no executor HTTP function, so Roblox sends its own User-Agent and "
				.. "drops ours. Everything else still works.", { color = theme.color.warn })
		end

		local danger = build.section("Reset",
			"Resetting keeps your providers, permission rules and memory.")
		R.actions(danger, {
			{
				name = "ResetSettings",
				text = "Reset all settings",
				variant = "danger",
				onClick = function()
					overlay.confirm({
						title = "Reset all settings?",
						description = "Appearance and agent settings go back to defaults. Providers, rules and memory are kept.",
						confirmText = "Reset",
						danger = true,
						onConfirm = function()
							config.reset("ui")
							config.reset("agent")
							overlay.toast("Settings reset", "good")
						end,
					})
				end,
			},
			{
				name = "UnloadUai",
				text = "Unload UAI",
				variant = "danger",
				onClick = function() env.require("ui/unload").confirm() end,
			},
		})
	end

	-- Agent -------------------------------------------------------------------

	local function paneAgent(container)
		local build = builder(container)
		local personas = env.require("runtime/personas")
		local personality = build.section()
		R.select(personality, {
			name = "AgentPersona", label = "Persona", path = "agent.persona", options = personas.options(),
			hint = "The agent's voice, from the next request on. Custom instructions can override it.",
		})
		local preview = R.paragraph(personality, "", { name = "AgentPersonaPreview" })
		local function showPersona()
			local selected = personas.get(config.get("agent.persona", "uai"))
			preview.Text = selected.description .. "\nExample: " .. selected.sample
		end
		showPersona()
		local stopPersona = config.changed:connect(function(path)
			if path == nil or path == "agent" or path == "agent.persona" then showPersona() end
		end)
		preview.Destroying:Connect(stopPersona)

		local agent = build.section("Tools and execution")
		R.number(agent, "Step limit", "Tool rounds allowed in one turn.",
			"agent.maxTurns", 4, 60, 1, "agent.unlimitedTurns")
		R.toggle(agent, {
			label = "Unlimited tool calls",
			hint = "Ignore the step limit and the fifteen-minute turn deadline. The repeat breaker, tool timeouts and Stop still apply; subagents keep their own budgets.",
			path = "agent.unlimitedTurns",
		})
		R.toggle(agent, {
			label = "Keep going on micro-goals",
			hint = "A turn that is working through micro-goals goes on to the next ready task. It stops when the plan is done, paused or blocked, or when you press Stop.",
			path = "agent.goalContinue",
		})
		R.number(agent, "Parallel tools", "Tool calls run at once within one step.",
			"agent.toolConcurrency", 1, 8, 1)
		R.select(agent, {
			label = "Tool profile",
			hint = "Smaller profiles declare fewer tools up front. The rest stay reachable through tool_search with the same permissions.",
			path = "agent.toolProfile",
			options = env.require("agent/tool_profiles").options(),
		})
		R.select(agent, {
			label = "Tool evidence",
			hint = "Which tool results are saved for later recovery. Large saves those of 8 KiB and over. Source and file tools are always kept.",
			path = "agent.evidence",
			options = {
				{ value = "large", label = "Large results (8 KiB+)" },
				{ value = "all", label = "All results" },
				{ value = "off", label = "Off" },
			},
		})
		R.number(agent, "Tool timeout",
			"Seconds before a tool is abandoned. Subagents use their own budget.",
			"agent.toolTimeout", 5, 60, 1)
		R.number(agent, "Tool result cap",
			"Most bytes kept from one result, at roughly four bytes per token of English. A tool's own page limit can be smaller.",
			"agent.resultCap", RESULT_STOPS)

		local requests = build.section("Model requests")
		R.field(requests, {
			name = "GlobalRequestsPerMinute",
			label = "Requests per minute",
			hint = "0 is unlimited. Shared by every conversation and subagent, and retries count. Provider caps apply too.",
			path = "agent.requestsPerMinute",
			value = config.get("agent.requestsPerMinute", 0),
			placeholder = "0",
			transform = function(text) return text == "" and 0 or tonumber(text) end,
			validate = function(value)
				return type(value) == "number" and value >= 0 and value <= 1000000 and value % 1 == 0,
					"Enter a whole number from 0 to 1000000."
			end,
		})
		R.number(requests, "Request timeout",
			"Seconds to wait for a model. Direct requests cap at 300; hosts and providers may stop sooner. Cowork bridge requests have no limit.",
			"agent.requestTimeout", REQUEST_STOPS, nil, nil, "agent.requestUnlimited")
		R.toggle(requests, {
			label = "Maximum request wait",
			hint = "Ignore the timeout and wait as long as the transport allows, up to 300 seconds for direct requests.",
			path = "agent.requestUnlimited",
		})
		R.number(requests, "Retries", "Attempts per provider before moving to the next.",
			"agent.retries", 1, 6, 1)
		R.toggle(requests, {
			label = "Ask for streams",
			hint = "Streamed replies carry reasoning text and usage counts.",
			path = "agent.stream",
		})
		R.toggle(requests, {
			label = "Provider fallback",
			hint = "Try the next enabled provider when one fails.",
			path = "agent.fallback",
		})

		local delegation = build.section("Subagents")
		R.number(delegation, "Subagent budget",
			"Seconds one subagent may work before it wraps up.",
			"agent.subagentBudget", 30, 900, 30, "agent.subagentUnlimited")
		-- The switch the step-limit message asks for. A subagent that stops mid-job and
		-- says "I reached this session's step limit" has spent the whole dispatch and
		-- answered nothing, and until this existed the only way past it was to edit
		-- config.json -- `Unlimited tool calls` deliberately stops at the conversation the
		-- user is watching.
		R.toggle(delegation, {
			label = "Unlimited subagents",
			hint = "Ignore the subagent budget and step limit. The repeat breaker, tool timeouts, the limits below and Stop still apply, and ending the parent turn stops unfinished subagents.",
			path = "agent.subagentUnlimited",
		})
		R.choice(delegation, "Parallel subagents",
			"Most subagents running at once, including those started by other subagents. With a limit, the rest wait for a slot.",
			"agent.subagentConcurrency", { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 16, 24, 0 },
			{ "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "16", "24", "No limit" })
		-- Two ceilings that had no control anywhere: the only way to change either was
		-- to edit config.json, which for the depth cap means the only switch that can
		-- turn delegation off entirely was unreachable.
		R.number(delegation, "Subagent steps",
			"Tool rounds one subagent may take before it reports what it has.",
			"agent.subagentTurns", 1, 30, 1, "agent.subagentUnlimited")
		R.number(delegation, "Delegation depth",
			"How many levels deep subagents can start their own. 0 turns delegation off.",
			"agent.subagentDepth", 0, 4, 1)

		local context = build.section("Conversation memory")
		R.number(context, "Context budget",
			"Most tokens kept before older turns are summarised, whatever the model's window.",
			"agent.contextTokens", BUDGET_STOPS)
		R.number(context, "Compact at",
			"Share of the model's context window, when known, at which older turns are summarised. Lower is cheaper; higher keeps more history.",
			"agent.contextFraction", 0.5, 0.95, 0.05)
		R.toggle(context, {
			label = "Summarise old turns",
			hint = "Keeps a long conversation inside the context budget.",
			path = "agent.compaction",
		})

		local response = build.section("Responses")
		R.number(response, "Reply ceiling",
			"Most tokens generated per request, including reasoning where the provider counts it. The model's own limits may lower it.",
			"agent.maxTokens", REPLY_STOPS)
		R.choice(response, "Effort",
			"Faster on the left, deeper reasoning to the right. Provider default sends no effort level and may still think at length. "
			.. "Raw provider parameters can override it.",
			"agent.effort",
			{ "low", "medium", "high", "xhigh", "max", "off" },
			{ "Low", "Medium", "High", "Very high", "Max", "Provider default" })
		R.number(response, "Temperature",
			"Lower is steadier. Not sent to current Claude models, which reject it.",
			"agent.temperature", 0, 1.5, 0.05)
		-- One field, and the only half of the old language picker that was ever wired to
		-- anything. That control was a grid of eleven tiles behind a modal behind a menu
		-- entry, and it advertised two effects: the language the agent answers in, which
		-- src/agent/prompt.lua does read, and the locale dates are formatted with, which
		-- nothing reads at all. What survives is the effect that exists.
		R.field(response, {
			name = "ReplyLanguage",
			label = "Reply language",
			hint = "Leave empty to match the conversation. Code and identifiers stay as they are.",
			path = "agent.replyLanguage",
			placeholder = "Japanese",
		})

		-- The user's own standing instructions. This is the personal half of the prompt;
		-- the built-in half is fixed on purpose, and the copy action below is how it is
		-- inspected -- read-only, on the record, diffable between versions.
		local custom = build.section("Custom instructions",
			"Added to every turn after the built-in rules, and they win when the two disagree.")
		R.textarea(custom, {
			name = "CustomInstructions",
			path = "agent.customInstructions",
			height = theme.size.formTextarea,
			placeholder = "e.g. Reply short. I build obby games. My alt account is DaveAlt99, so ignore it when counting players.",
			hint = "Saved when you leave the box. Applies from the next turn, subagents included.",
		})
		R.actions(custom, { {
			name = "CopySystemPrompt",
			text = "Copy system prompt",
			variant = "ghost",
			onClick = function()
				-- The assembled thing rather than the module's constants, so what is on
				-- the clipboard is what the next request will carry: the environment
				-- block, the permission line, this pane's own instructions included.
				local providers = env.require("provider/registry")
				local prompt = env.require("agent/prompt")
				local record = providers.active()
				local body = prompt.build({
					model = record and record.model or nil,
					provider = record and record.label or nil,
				})
				if caps.clipboard then
					local ok = env.require("runtime/clipboard").write(body)
					overlay.toast(ok and "System prompt copied" or "Could not reach the clipboard",
						ok and "good" or "warn", 2)
				else
					log.info("prompt", body)
					overlay.toast("No clipboard here, so it went to the log", "info", 3)
				end
			end,
		} })
	end

	-- Permissions -------------------------------------------------------------

	local function panePermissions(container)
		local build = builder(container)
		local card = build.section()

		local modeOptions = {}
		for _, mode in ipairs(permissions.MODES) do
			modeOptions[#modeOptions + 1] = { value = mode, label = permissions.MODE_LABELS[mode] or mode }
		end
		local modeHint
		R.select(card, {
			name = "PermissionMode",
			label = "When tools can run",
			options = modeOptions,
			value = permissions.mode(),
			onChange = function(value)
				permissions.setMode(value)
				if modeHint then modeHint.Text = permissions.MODE_HINTS[value] or "" end
			end,
		})
		modeHint = P.text(card, {
			text = permissions.MODE_HINTS[permissions.mode()] or "",
			role = "caption",
			color = theme.color.textTertiary,
			wrap = true,
			auto = "Y",
		})
		modeHint.Size = UDim2.new(1, 0, 0, 0)

		R.toggle(card, {
			label = "Offer to remember",
			hint = "Show the remember switch on each prompt.",
			path = "permissions.remember",
		})

		local saved = build.section("Saved rules")
		local clearRules
		local rulesLabel = P.text(saved, {
			text = "",
			role = "small",
			color = theme.color.textSecondary,
			wrap = true,
			auto = "Y",
		})
		rulesLabel.Size = UDim2.new(1, 0, 0, 0)
		local function refreshRules()
			local rules = permissions.listRules()
			if clearRules then clearRules.Visible = #rules > 0 end
			if #rules == 0 then
				rulesLabel.Text = "No per-tool rules saved."
				return
			end
			local parts = {}
			for _, rule in ipairs(rules) do
				parts[#parts + 1] = rule.pattern .. ": " .. rule.verdict
			end
			rulesLabel.Text = table.concat(parts, "\n")
		end
		local unsubscribe = permissions.changed:connect(function()
			if not rulesLabel.Parent then return end
			refreshRules()
		end)
		rulesLabel.Destroying:Connect(function() pcall(unsubscribe) end)
		clearRules = R.actions(saved, { {
			name = "ClearRules",
			text = "Clear saved rules",
			variant = "secondary",
			onClick = function()
				permissions.clearRules()
				refreshRules()
			end,
		} })
		refreshRules()
	end

	-- Skills ------------------------------------------------------------------

	local function paneSkills(container)
		local build = builder(container)

		-- Skills (playbooks) ------------------------------------------------
		--
		-- .md files under skills/, each a frontmatter description and a body of
		-- instructions. The list is files on disk rather than config state, so
		-- the honest subtitle is where they come from: dropped in by hand,
		-- written by the agent, or installed from GitHub. The toggle is the one
		-- bit of state kept, and it is stored per filename.
		local skillsCard = build.section("Playbooks",
			"Instructions the agent reads when they are relevant or you ask for them. Drop a .md file into skills/, "
			.. "or ask the agent to install one from GitHub.")
		local skillsEngine = env.require("runtime/skills")

		local skillsList = P.column(skillsCard, {
			name = "SkillsList",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.md,
		})
		local function refreshSkills()
			-- Keep the layout: clearing it stacked every installed skill at (0, 0).
			for _, child in ipairs(skillsList:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			local list = skillsEngine.list()
			if #list == 0 then
				R.paragraph(skillsList, "No skills installed yet.",
					{ role = "small", color = theme.color.textSecondary, layoutOrder = 1 })
				return
			end
			for index, skill in ipairs(list) do
				local row = P.row(skillsList, {
					name = "Skill_" .. skill.file,
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = theme.space.lg,
					layoutOrder = index,
				})
				local text = P.column(row, {
					size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill", gap = theme.space.hair, layoutOrder = 1,
				})
				P.text(text, { text = skill.name, role = "small", wrap = true, auto = "Y" })
				local detail = skill.description ~= "" and util.ellipsis(skill.description, 140)
					or (skill.unreadable and "Could not be read.") or "No description."
				P.text(text, {
					text = detail,
					role = "caption",
					color = theme.color.textTertiary,
					wrap = true,
					auto = "Y",
				})
				local switch = C.switch(row, {
					value = skill.enabled,
					onChange = function(value)
						skillsEngine.setEnabled(skill.file, value)
					end,
				})
				switch.instance.LayoutOrder = 2
			end
		end
		refreshSkills()
		local unsubscribeSkills = skillsEngine.changed:connect(function()
			if not skillsList.Parent then return end
			refreshSkills()
		end)
		skillsList.Destroying:Connect(function() pcall(unsubscribeSkills) end)

		local memory = build.section("Memory",
			"Facts the agent keeps between sessions.")
		R.toggle(memory, {
			label = "Use memory",
			hint = "When off, nothing new is stored and nothing is added to requests.",
			path = "memory.enabled",
		})
		local memoryList = P.column(memory, {
			name = "MemoryEntries", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xs,
		})
		local forgetAll
		local function refreshMemory()
			for _, child in ipairs(memoryList:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			local list = state.memoryList()
			if forgetAll then forgetAll.Visible = #list > 0 end
			if #list == 0 then
				P.text(memoryList, { text = "Nothing stored.", role = "small", color = theme.color.textSecondary,
					auto = "Y", wrap = true })
				return
			end
			for index, entry in ipairs(list) do
				local row = P.row(memoryList, {
					name = "MemoryEntry_" .. entry.key, size = UDim2.new(1, 0, 0, 0), auto = "Y",
					gap = theme.space.sm, alignY = "Top", layoutOrder = index,
				})
				P.text(row, {
					text = entry.key .. ": " .. util.ellipsis(entry.value, 120),
					role = "caption", color = theme.color.textSecondary, wrap = true, auto = "Y",
					size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1,
				})
				local key = entry.key
				P.iconButton(row, {
					name = "ForgetOne", icon = "trash", variant = "ghost", diameter = theme.size.controlSmall,
					layoutOrder = 2,
					onClick = function() state.forget(key) end,
				})
			end
		end
		local unsubscribe = state.memoryChanged:connect(function()
			if not memoryList.Parent then return end
			refreshMemory()
		end)
		memoryList.Destroying:Connect(function() pcall(unsubscribe) end)
		forgetAll = R.actions(memory, { {
			name = "ForgetEverything",
			text = "Forget everything",
			variant = "danger",
			onClick = function()
				overlay.confirm({
					title = "Clear memory?",
					description = "Every stored fact is deleted.",
					confirmText = "Clear",
					danger = true,
					onConfirm = function()
						state.clearMemory()
						refreshMemory()
					end,
				})
			end,
		} })
		refreshMemory()

		local host = build.section("Host instructions",
			"Added by a script that embeds this client.")
		local hostPrompt = env.context and env.context.prompt
		local hooks = env.require("agent/hooks")
		local hookCounts = {}
		for kind in pairs(hooks.KINDS) do
			local count = hooks.count(kind, "stats")
			if count > 0 then hookCounts[#hookCounts + 1] = { key = kind, value = tostring(count) } end
		end
		if type(hostPrompt) == "string" and util.trim(hostPrompt) ~= "" then
			R.paragraph(host, util.ellipsis(hostPrompt, 600), { role = "small", color = theme.color.text })
		else
			R.paragraph(host, "None. This client was loaded on its own.", { role = "small", color = theme.color.textSecondary })
		end
		if #hookCounts > 0 then
			table.sort(hookCounts, function(a, b) return a.key < b.key end)
			R.facts(host, hookCounts, { name = "Hooks" })
		end
	end

	-- Connectors --------------------------------------------------------------

	local function paneConnectors(container)
		local build = builder(container)

		local card = build.section("Model providers")
		local list = providers.list()
		if #list == 0 then
			R.paragraph(card, "No providers yet.", { role = "small", color = theme.color.textSecondary })
		else
			local facts = {}
			for _, record in ipairs(list) do
				local detail = record.baseUrl
				if util.trim(tostring(record.model or "")) ~= "" then
					detail = record.model .. "  " .. record.baseUrl
				end
				facts[#facts + 1] = {
					key = record.label,
					value = detail,
					tone = (providers.active() or {}).id == record.id and "good" or nil,
				}
			end
			R.facts(card, facts, { name = "Providers" })
		end
		R.actions(card, { {
			name = "OpenInference",
			text = "Manage providers",
			variant = "secondary",
			onClick = function()
				env.require("ui/app").show("providers")
			end,
		} })

		local bridgeCard = build.section("Web bridge", "Shares this conversation with a browser on the same computer.")
		local status = bridgeModule.status()
		R.facts(bridgeCard, {
			{ key = "State", value = status.running and (status.online and "Connected" or "Polling") or "Off",
				tone = status.running and (status.online and "good" or "warn") or nil },
			{ key = "Address", value = status.url },
		}, { name = "BridgeFacts" })
		R.actions(bridgeCard, { {
			name = "OpenCowork",
			text = "Open Cowork",
			variant = "secondary",
			onClick = function()
				env.require("ui/app").show("cowork")
			end,
		} })
	end

	-- Infinite Yield ------------------------------------------------------------

	-- The mode picker is a segmented control rather than a toggle because there
	-- are three honest states, not two: off, hidden (IY's engine, no IY pixels)
	-- and visible (IY exactly as it draws itself). A toggle would have to fold
	-- "off" and "hidden" into one position, and they are different decisions --
	-- one withholds the commands from the agent, the other only the interface.
	--
	-- Changing the mode does not load anything here. Loading is a megabyte
	-- fetch, a compile and a GUI; a settings row is not where that should spend
	-- itself. The next iy_cmd call picks the new mode up, and the status lines
	-- below say which state it will find.
	local function paneInfiniteYield(container)
		local build = builder(container)
		local card = build.section(nil, "Gives the agent every Infinite Yield command. Each one still follows your permission mode.")

		local iy = env.require("runtime/iy")
		local facts
		local function refresh()
			for _, child in ipairs(facts:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			for index, row in ipairs(iy.status()) do
				-- The control above already shows the mode.
				if row[1] ~= "Setting" then
					local value = tostring(row[2])
					-- A prefix is typed exactly as shown.
					if row[1] ~= "Prefix" then value = value:gsub("^%l", string.upper) end
					C.keyValue(facts, { key = tostring(row[1]), value = value, layoutOrder = index })
				end
			end
		end

		R.segmented(card, {
			name = "IyMode",
			label = "Mode",
			hint = "Hidden keeps its interface off your screen. If Infinite Yield is already running, that copy is used as it is.",
			layoutOrder = 1,
			options = {
				{ value = "off", label = "Off" },
				{ value = "hidden", label = "Hidden" },
				{ value = "visible", label = "With GUI" },
			},
			value = config.get("iy.mode", "hidden"),
			onChange = function(value)
				iy.setMode(value)
				refresh()
			end,
		})
		R.actions(card, { {
			name = "OpenInfiniteYield",
			text = "Open Infinite Yield",
			variant = "secondary",
			onClick = function() env.require("ui/app").show("infinite") end,
		} }, { layoutOrder = 4 })
		facts = P.column(card, {
			name = "IyStatus",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xxs,
			layoutOrder = 3,
		})
		refresh()

		if not caps.exec then
			R.paragraph(card,
				"This host cannot compile code, so UAI cannot load Infinite Yield here. "
				.. "One you start yourself still works.",
				{ color = theme.color.warn, layoutOrder = 2 })
		end
	end

	-- Plugins -----------------------------------------------------------------

	local function panePlugins(container)
		local build = builder(container)
		local card = build.section(nil, "Tools in a group you turn off are never offered to the model.")

		for _, group in ipairs(registry.groups()) do
			local detail = util.pluralise(group.total, "tool")
			if group.unavailable > 0 then
				detail = detail .. ", " .. tostring(group.unavailable) .. " unavailable on this host"
			end
			R.toggle(card, {
				name = "Group_" .. group.id,
				label = group.label,
				hint = detail,
				value = group.enabled == true,
				onChange = function(value)
					registry.setGroupEnabled(group.id, value)
				end,
			})
		end

		R.actions(card, { {
			name = "OpenTools",
			text = "See every tool",
			variant = "secondary",
			onClick = function()
				env.require("ui/app").show("tools")
			end,
		} })
	end

	-- The list -----------------------------------------------------------------

	-- Grouped the way the reference client groups them. "Agent" is the one section it
	-- does not have, and it is not optional here: the step limit, the context budget
	-- and the permission mode are the settings this client is actually about, and
	-- filing them under Developer to preserve a menu shape would hide them.
	M.PANES = {
		{ id = "general", section = "App", label = "General", icon = "gear", build = paneGeneral },
		{ id = "privacy", section = "App", label = "Privacy", icon = "eye", build = paneprivacy },
		{ id = "usage", section = "App", label = "Usage", icon = "chart", build = paneUsage },
		{ id = "claude_code", section = "App", label = "Project UAI", icon = "info", build = paneClaudeCode },
		{ id = "cowork", section = "App", label = "Cowork", icon = "monitor", build = paneCowork },
		{ id = "import_export", section = "App", label = "Import & export", icon = "download", build = paneImportExport },
		{ id = "agent", section = "Agent", label = "Behaviour", icon = "bot", build = paneAgent },
		{ id = "permissions", section = "Agent", label = "Permissions", icon = "shield", build = panePermissions },
		{ id = "desktop_general", section = "Desktop", label = "Window", icon = "windowMaximize", build = paneDesktop },
		{ id = "developer", section = "Desktop", label = "Developer", icon = "code", build = paneDeveloper },
		{ id = "skills", section = "Customize", label = "Skills", icon = "graduation", build = paneSkills },
		{ id = "connectors", section = "Customize", label = "Connectors", icon = "plug", build = paneConnectors },
		{ id = "obsidian", section = "Customize", label = "Obsidian", icon = "book", build = function(container) env.require("ui/obsidian").build(container) end },
		{ id = "infinite_yield", section = "Customize", label = "Infinite Yield", icon = "terminal", build = paneInfiniteYield },
		{ id = "plugins", section = "Customize", label = "Plugins", icon = "worktree", build = panePlugins },
	}

	function M.pane(id)
		for _, entry in ipairs(M.PANES) do
			if entry.id == id then return entry end
		end
		return nil
	end

	-- The dialog's nav, in declaration order, with the section headings kept.
	function M.sections()
		local out, seen = {}, {}
		for _, entry in ipairs(M.PANES) do
			if not seen[entry.section] then
				seen[entry.section] = { title = entry.section, panes = {} }
				out[#out + 1] = seen[entry.section]
			end
			local group = seen[entry.section]
			group.panes[#group.panes + 1] = entry
		end
		return out
	end

	-- One pane into a container of its own. Used by the dialog when a category is
	-- chosen, and by the Settings panel for every pane in turn.
	function M.render(id, container)
		local entry = M.pane(id)
		if not entry then return false end
		local heading = P.column(container, { name = "SettingsPaneHeading", size = UDim2.new(1, 0, 0, 0),
			auto = "Y", gap = theme.space.hair, layoutOrder = -1 })
		P.text(heading, { name = "SettingsPaneTitle", text = entry.label, role = "title",
			auto = "Y", wrap = true, layoutOrder = 1 })
		local ok, err = pcall(entry.build, container)
		if not ok then
			log.warn("settings", "the " .. tostring(id) .. " pane failed to build", err)
			R.paragraph(container, "This pane could not be built: " .. tostring(err),
				{ color = theme.color.danger })
		end
		return ok
	end

	return M
end
