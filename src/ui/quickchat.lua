-- Quick chat: one keypress, one message, gone again.
--
-- The window is the place to read a conversation; this is the place to start one
-- without leaving what you were doing. It floats in the middle of the screen, takes
-- a line or a few, sends to the same session the Chat panel shows -- so whatever is
-- typed here appears there -- and dismisses itself. Nothing about it is a second
-- transcript.
--
-- The key is captured rather than typed into a field: a user thinks "this key", not
-- "Enum.KeyCode.Semicolon", and capturing it also sidesteps mapping characters to
-- key codes across keyboard layouts.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")
	local dispose = env.require("runtime/dispose")
	local P = env.require("ui/primitives")
	local sessions = env.require("agent/session")
	local providers = env.require("provider/registry")

	local M = { visible = false, mounted = false }
	local visibilityGeneration = 0
	local pending
	local refreshHint, refreshSend

	local DEFAULT_KEY = "Semicolon"

	-- The bound key as an EnumItem, or nil when the stored name no longer exists.
	function M.keyCode()
		local name = tostring(config.get("ui.quickKey", DEFAULT_KEY))
		local ok, item = pcall(function() return Enum.KeyCode[name] end)
		if ok and item then return item end
		return Enum.KeyCode.Semicolon
	end

	function M.keyName()
		return tostring(config.get("ui.quickKey", DEFAULT_KEY))
	end

	function M.setKey(keyCode)
		local name = keyCode and keyCode.Name or DEFAULT_KEY
		config.set("ui.quickKey", name)
		return name
	end

	function M.mount(layer)
		if M.mounted and M.root and M.root.Parent then return M.root end
		M.visible = false
		local mobile = responsive.isMobile()
		local pad = theme.space.md
		local gap = theme.space.sm

		M.root = P.frame(layer, {
			name = "QuickChat",
			size = UDim2.fromScale(1, 1),
			zIndex = theme.z.quick,
			visible = false,
		})
		M.root.Active = false
		local root = M.root

		-- A scrim, so the rest of the screen recedes and a click outside dismisses.
		local scrim = Instance.new("TextButton", M.root)
		scrim.Name = "QuickScrim"
		scrim.Text = ""
		scrim.AutoButtonColor = false
		scrim.BorderSizePixel = 0
		scrim.Size = UDim2.fromScale(1, 1)
		scrim.BackgroundColor3 = theme.color.scrim
		scrim.BackgroundTransparency = 1
		scrim.ZIndex = theme.z.quick
		M.scrim = scrim
		scrim.Activated:Connect(function() M.hide() end)

		-- Holds only the card, so the card can glide while the scrim stays put.
		M.stage = P.frame(M.root, { name = "QuickStage", size = UDim2.fromScale(1, 1), zIndex = theme.z.quick + 1 })
		local card = P.group(M.stage, {
			name = "QuickCard",
			size = UDim2.new(0, math.min(math.max(responsive.viewport.X * 0.5, theme.size.modal), theme.size.reading * 0.6), 0, 0),
			anchor = Vector2.new(0.5, 0.5),
			position = UDim2.fromScale(0.5, 0.42),
			bg = theme.color.surfaceRaised,
			radius = theme.radius.xl,
			clip = true,
			zIndex = theme.z.quick + 1,
		})
		card.Active = true
		card.GroupTransparency = 1
		local outline = P.stroke(card, theme.color.border)
		M.card = card
		local scroll = P.scroll(card, { name = "QuickBody", size = UDim2.fromScale(1, 1), padding = pad, gap = 0 })
		local content, contentLayout = P.column(scroll.instance, {
			name = "QuickContent", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = gap,
		})

		local head = P.row(content, {
			name = "QuickHeader",
			size = UDim2.new(1, 0, 0, math.max(theme.size.controlSmall, responsive.minTarget())),
			gap = theme.space.sm,
			layoutOrder = 1,
		})
		local mark = P.frame(head, {
			name = "QuickBrand", size = UDim2.fromOffset(theme.size.iconLarge, theme.size.iconLarge), layoutOrder = 0,
		})
		env.require("ui/brand").draw(mark, theme.size.iconLarge)
		P.text(head, {
			text = "Quick chat",
			role = "heading",
			size = UDim2.new(0, 0, 0, theme.text.heading.height),
			flex = "Fill",
			truncate = true,
			layoutOrder = 1,
		})
		P.iconButton(head, {
			name = "DismissQuickChat", icon = "close",
			diameter = theme.size.controlSmall, layoutOrder = 2,
			onClick = function() M.hide() end,
		})

		local function linePad() return env.require("ui/line_break").pad(math.max(theme.size.control, responsive.minTarget())) end
		-- One line until there is more than one to show, then as tall as the text.
		local lineWidth = 0
		local function fitField()
			local shell, single = M.field.shell, math.max(theme.size.control, responsive.minTarget())
			local height, width = single, M.field.instance.AbsoluteSize.X
			-- A field that was just remade has no size of its own yet.
			if width > 0 then lineWidth = width else width = lineWidth end
			if M.field.instance.MultiLine then
				height = math.max(single, env.require("ui/line_break").height(M.field.get(), width, linePad(),
					math.min(theme.size.composerTall, responsive.viewport.Y * (mobile and 0.25 or 0.4))))
			end
			if shell.Size.Y.Offset ~= height then shell.Size = UDim2.new(1, 0, 0, height) end
		end
		local setLines
		local function buildField(multiline, text)
			M.field = P.field(content, {
				name = "QuickPrompt",
				placeholder = "Tell your agent what you have in mind…",
				bare = true,
				text = text,
				height = math.max(theme.size.control, responsive.minTarget()),
				multiline = multiline,
				padY = linePad(),
				layoutOrder = 2,
				onFocus = function() P.animate(outline, "hover", { Color = theme.color.accent }) end,
				onBlur = function() P.animate(outline, "hover", { Color = theme.color.border }) end,
				onChange = function(value, field)
					if M.root ~= root or M.field ~= field then return end
					if pending and value ~= pending.text then pending.edited = true end
					refreshSend(providers.admissionProblem()); fitField()
					if mobile or field.instance.MultiLine == (value:find("\n", 1, true) ~= nil) then return end
					clock.delay(0, function()
						if M.root ~= root or M.field ~= field then return end
						setLines(M.field.get():find("\n", 1, true) ~= nil, true)
					end)
				end,
				onSubmit = function(value) if not mobile then M.submit(value) end end,
				onSend = function() M.submit(M.field.get()) end,
				onNewLine = function() M.addLine() end,
			})
			M.field.instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() if M.root == root and M.field.shell.Parent then fitField() end end)
			fitField()
		end
		-- Changing MultiLine on a live TextBox leaves its alignment wrong, so the field
		-- is made again, like the message box in the full window.
		setLines = function(multiline, follow)
			if mobile or M.field.instance.MultiLine == multiline then return end
			local old, text = M.field, M.field.get()
			local focused, caret = follow and env.uis:GetFocusedTextBox() == old.instance, old.caret()
			old.shell:Destroy()
			buildField(multiline, text)
			if focused then
				if caret > 0 then M.field.focusAt(caret) else M.field.focus() end
			end
			refreshHint()
		end
		function M.addLine()
			if M.root ~= root or not M.visible then return end
			local caret, anchor = M.field.caret()
			setLines(true)
			M.field.newline(caret, anchor)
		end
		function M.setText(text)
			if text:find("\n", 1, true) then setLines(true) end
			M.field.set(text)
		end
		function M.singleLine() if M.root == root and M.field.get() == "" then setLines(false) end end
		buildField(mobile)

		M.hint = P.text(content, {
			name = "QuickHint",
			text = "",
			role = "caption",
			color = theme.color.textTertiary,
			size = UDim2.new(1, 0, 0, 0), auto = "Y", wrap = true,
			layoutOrder = 3,
		})
		local footer = P.row(content, {
			name = "QuickFooter",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.sm,
			alignX = "Right", layoutOrder = 5,
		})
		-- Beside Send, which is disabled for as long as this one is showing.
		M.providerSetupButton = P.button(footer, {
			name = "OpenQuickProviders", text = "Open Providers", variant = "primary",
			size = "sm", layoutOrder = 1,
			onClick = function()
				M.hide()
				env.require("ui/app").show("providers")
			end,
		})
		P.iconButton(footer, {
			name = "OpenFullChat", icon = "windowMaximize", diameter = theme.size.controlSmall, layoutOrder = 2,
			onClick = function()
				if not M.visible then return end
				local text = M.field.get()
				local app = env.require("ui/app")
				app.show("chat")
				if app.chatPanel and app.chatPanel.composer then
					if text ~= "" then app.chatPanel.composer.insert(text) end
					M.field.clear()
					M.hide()
					app.chatPanel.composer.focus()
				end
			end,
		})
		P.iconButton(footer, {
			name = "NewLine", icon = "newline", diameter = theme.size.controlSmall, layoutOrder = 3,
			onClick = function() M.addLine() end,
		})
		M.sendButton = P.button(footer, {
			name = "SendQuickChat", text = "Send", icon = "send",
			variant = "primary", size = "sm", layoutOrder = 4, enabled = false,
			onClick = function() M.submit(M.field.get()) end,
		})
		local function layoutCard()
			local bounds = responsive.usableRect(layer, theme.space.md)
			local width = math.min(bounds.width,
				math.max(responsive.viewport.X * 0.5, theme.size.modal), theme.size.reading * 0.6)
			local measured = contentLayout.AbsoluteContentSize
			-- Layout initially reports zero, including while hidden. Keep enough room
			-- for the fixed controls until the first measured pass arrives.
			local minimum = head.Size.Y.Offset + M.field.shell.Size.Y.Offset + gap
				+ math.max(theme.size.controlSmall, responsive.minTarget()) + gap
				+ math.ceil(P.measureText(M.hint.Text, { role = "caption", width = math.max(1, width - pad * 2) }).Y) + gap
			local wanted = math.max(minimum, measured and measured.Y or 0)
			local height = math.max(1, math.min(bounds.height, wanted + pad * 2))
			card.Size = UDim2.fromOffset(math.max(math.floor(width), 1), math.floor(height))
			local half = height / 2
			local y = util.clamp(bounds.height * 0.42, math.min(half, bounds.height / 2), math.max(bounds.height / 2, bounds.height - half))
			card.Position = UDim2.fromOffset(math.floor(bounds.x + bounds.width / 2), math.floor(bounds.y + y))
		end
		M.layout = layoutCard
		contentLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(layoutCard)
		layoutCard()
		local unsubscribe = dispose.add(responsive.changed:connect(layoutCard), "quick chat layout")
		local unsubscribeProviders = dispose.add(providers.changed:connect(function()
			refreshHint()
			layoutCard()
		end), "quick chat providers")
		local unsubscribeConfig = dispose.add(config.changed:connect(function(path)
			if path == nil or path == "agent" or path == "agent.fallback"
				or path == "providers" or (type(path) == "string" and util.startsWith(path, "providers.")) then
				refreshHint()
				layoutCard()
			end
		end), "quick chat provider settings")
		root.Destroying:Connect(function()
			unsubscribe()
			unsubscribeProviders()
			unsubscribeConfig()
			if M.root == root then M.mounted = false; M.visible = false end
		end)
		local function rebuild()
			if M.root ~= root or not M.mounted then return end
			local text, visible = M.field.get(), M.visible
			local cursor, selection = M.field.instance.CursorPosition, M.field.instance.SelectionStart
			root:Destroy()
			M.mount(layer)
			M.setText(text)
			if visible then M.show({ cursor = cursor, selection = selection }) end
		end
		local queueRebuild, cancelRebuild = clock.debounce(rebuild, theme.duration("fast"))
		local stopTheme = dispose.add(theme.changed:connect(queueRebuild), "quick chat theme")
		local stopMode = dispose.add(responsive.modeChanged:connect(function()
			-- Rotation changes the bounds, not the mobile input. Keeping the native
			-- TextBox preserves selection, composition and the open keyboard.
			if mobile and responsive.isMobile() then return end
			queueRebuild()
		end), "quick chat mode")
		root.Destroying:Connect(function()
			cancelRebuild()
			stopTheme()
			stopMode()
		end)

		M.mounted = true
		refreshHint()
		layoutCard()
		return M.root
	end

	-- Send is only offered when there is something to send and somewhere to send it.
	refreshSend = function(problem)
		if M.sendButton then M.sendButton.setEnabled(not pending and problem == nil and util.trim(M.field.get()) ~= "") end
	end

	refreshHint = function()
		if not M.hint then return end
		local record = providers.active()
		local problem = providers.admissionProblem()
		refreshSend(problem)
		M.providerSetupButton.instance.Visible = problem ~= nil
		M.hint.TextColor3 = problem and theme.color.textSecondary or theme.color.textTertiary
		M.hint.Visible = true
		M.hint.Text = problem and language.text("Sending is disabled. " .. problem) or (record
			and language.format(responsive.isMobile() and "%s  ·  Tap Send to send"
				or M.field.instance.MultiLine and "%s  ·  Ctrl+Enter to send  ·  Esc to close"
				or "%s  ·  Enter to send  ·  Shift+Enter for a new line  ·  Esc to close", tostring(record.label))
			or "")
	end

	function M.show(selection)
		local vault = config.vaultStatus()
		if vault.required == true and vault.ready ~= true then return end
		if not M.mounted or M.visible then return end
		M.singleLine()
		M.visible = true
		visibilityGeneration = visibilityGeneration + 1
		refreshHint()
		if M.layout then M.layout() end
		-- Retarget an in-progress exit from its current opacity. Resetting it here
		-- made rapid reopen flash and restarted a scale-driven layout on every key.
		M.root.Visible = true
		M.card.Interactable = true
		local card = M.card
		P.glide(M.stage, theme.space.xl)
		P.animate(card, "modalEnter", { GroupTransparency = 0 }, function()
			if M.visible and M.card == card then card.GroupTransparency = 0 end
		end)
		P.animate(M.scrim, "modalEnter", { BackgroundTransparency = theme.opacity.scrim })
		-- One frame late: capturing focus in the same frame the surface becomes
		-- visible is unreliable.
		local root = M.root
		local generation = visibilityGeneration
		clock.delay(theme.duration("fast"), function()
			if M.visible and M.root == root and visibilityGeneration == generation then
				M.field.focus()
				if selection then
					M.field.instance.CursorPosition = selection.cursor
					M.field.instance.SelectionStart = selection.selection
				end
			end
		end)
	end

	function M.hide()
		if not M.mounted or not M.visible then return end
		if pending then pending.dismissed = true end
		M.visible = false
		visibilityGeneration = visibilityGeneration + 1
		pcall(function() M.field.instance:ReleaseFocus() end)
		M.card.Interactable = false
		if responsive.reduceMotion then
			P.animate(M.card, "instant", { GroupTransparency = 1 })
			P.animate(M.scrim, "instant", { BackgroundTransparency = 1 })
			M.root.Visible = false
			return
		end
		P.glide(M.stage, theme.space.sm, "modalExit", true)
		P.animate(M.card, "modalExit", { GroupTransparency = 1 })
		local root = M.root
		P.animate(M.scrim, "modalExit", { BackgroundTransparency = 1 }, function()
			-- Only hide if nothing reopened it while the tween ran.
			if not M.visible and M.root == root then root.Visible = false end
		end)
	end

	function M.toggle()
		if M.visible then M.hide() else M.show() end
	end

	function M.submit(text)
		local vault = config.vaultStatus()
		if vault.required == true and vault.ready ~= true then M.hide(); return end
		if not M.mounted or not M.visible or pending then return end
		local message = util.trim(tostring(text or ""))
		if message == "" then return end
		if providers.admissionProblem() then
			refreshHint()
			if M.layout then M.layout() end
			return false
		end
		-- Preparing input and saving history can yield. Keep the send across
		-- field rebuilds, but never dismiss a reopened card or erase later edits.
		local sent = { text = M.field.get() }
		pending = sent
		refreshSend()
		local called, accepted, reason = pcall(function()
			local session = sessions.current()
			if not session then return false, "Open the full window to create a conversation." end
			return session.send(message)
		end)
		pending = nil
		if not M.mounted or not M.root.Parent then return end
		refreshSend(providers.admissionProblem())
		if sent.edited or M.field.get() ~= sent.text then return end
		if called and accepted then
			M.field.clear()
			if not sent.dismissed then M.hide() end
		elseif M.visible and not sent.dismissed then
			M.hint.Text = called and tostring(reason) or "Could not confirm the send. Check the conversation before trying again."
			M.hint.TextColor3 = theme.color.warn
			M.hint.Visible = true
			M.field.focus()
		end
	end

	-- Bound once, on the service, because the point of the shortcut is that it works
	-- when nothing of this interface has focus.
	function M.bind()
		if M.bound then return end
		M.bound = true

		dispose.connection(env.uis.InputBegan:Connect(function(input, processed)
			if input.UserInputType ~= Enum.UserInputType.Keyboard then return end

			if M.visible then
				if input.KeyCode == Enum.KeyCode.Escape then M.hide() end
				return
			end

			-- `processed` means the keystroke already went somewhere -- a text box, a
			-- CoreGui field. Opening on it would fire every time the bound character is
			-- typed into the composer, which is the one thing that would make this
			-- feature intolerable.
			if processed then return end
			local focused = nil
			pcall(function() focused = env.uis:GetFocusedTextBox() end)
			if focused then return end

			if M.capture then
				-- Shift, Ctrl, Alt and Meta start a combination rather than name a key.
				local name = input.KeyCode.Name
				if name == "Unknown" or name:find("^Left%u") or name:find("^Right%u") then
					if name ~= "LeftBracket" and name ~= "RightBracket" then return end
				end
				local pending = M.capture
				M.capture = nil
				pending(name ~= "Escape" and input.KeyCode or nil)
				return
			end

			if input.KeyCode == M.keyCode() then M.show() end
		end))

	end

	-- Settings asks for the next keypress rather than parsing a typed character.
	-- Escape keeps the current key.
	function M.captureNext(callback)
		M.capture = function(keyCode)
			local name = keyCode and M.setKey(keyCode) or M.keyName()
			if callback then pcall(callback, name) end
		end
	end

	function M.cancelCapture()
		M.capture = nil
	end

	return M
end
