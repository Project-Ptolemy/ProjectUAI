-- The permission prompt.
--
-- The loop blocks on a thread while this is open, so it has to be reliable: one
-- prompt at a time, queued, and always resolved -- closing it counts as a refusal.
-- An unresolved prompt would park the agent until its own timeout.
--
-- It listens to every conversation rather than to the open one. It used to attach to
-- whichever session the transcript was showing, which meant a second conversation
-- left running in the background asked for permission into a stream nobody was
-- subscribed to: no prompt appeared, its three-minute deadline expired, and every
-- write it had planned came back to the model as a refusal. Since a prompt can now
-- arrive from a conversation that is not on screen, the modal says which one.
return function(env)
	local util = env.require("runtime/util")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local overlay = env.require("ui/overlay")
	local message = env.require("ui/chat/message")
	local toolLabels = env.require("runtime/tool_labels")
	local sessions = env.require("agent/session")
	local permissions = env.require("agent/permissions")

	local M = { queue = {}, showing = false }

	local RISK_LABEL = { read = "Read-only", write = "Makes changes", danger = "High risk" }

	local RISK_TEXT = {
		read = "This only reads. Nothing changes.",
		write = "This changes something in the game or on disk.",
		danger = "This runs code, deletes data, or reaches the server. It cannot be undone.",
	}

	local present
	-- The next prompt opens on the same frame, so a batch of tool calls does not make
	-- the user wait between decisions. One whose call has ended meanwhile is skipped.
	local function advance()
		M.sync, M.withdraw, M.showing = nil, nil, false
		while not M.showing and #M.queue > 0 do
			local request = table.remove(M.queue, 1)
			if not request.tracked or permissions.pending[request.id] then present(request) end
		end
	end

	present = function(request)
		M.showing = true

		local remember = false
		local resolved = false
		local modal

		-- Closing the dialog refuses this call only. Remembering takes a pressed answer,
		-- or a stray click outside would block the tool for good.
		local function answer(allowed, dismissed)
			if resolved then return end
			resolved = true
			pcall(request.resolve, allowed, remember and not dismissed)
			if modal then modal.close(true) end
			advance()
		end
		-- The turn stopped, the wait ran out or a new rule decided it.
		M.withdraw = function(id)
			if resolved or id ~= request.id then return end
			resolved = true
			if modal then modal.close(true) end
			advance()
		end

		modal = overlay.modal({
			title = "Allow " .. tostring(request.name) .. "?",
			description = toolLabels.describe(request.name).active .. ". " .. (RISK_TEXT[request.risk or "write"] or RISK_TEXT.write),
			width = theme.size.modalWide,
			dismissable = true,
			onClose = function() answer(false, true) end,
		})
		if not modal then
			answer(false)
			return
		end

		local badgeRow = P.row(modal.content, {
			name = "Asking",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xs,
			layoutOrder = 1,
		})
		-- Coloured words rather than a pill: this row is a caption under the title.
		P.text(badgeRow, {
			name = "Risk",
			text = RISK_LABEL[request.risk or "write"] or tostring(request.risk),
			role = "caption",
			color = theme.riskColor(request.risk or "write"),
			auto = "XY",
			size = UDim2.fromOffset(0, 0),
			layoutOrder = 1,
		})
		-- Which conversation is asking. With one prompt queue serving every open
		-- conversation, "Allow run_luau?" on its own does not say whose turn it
		-- belongs to -- and answering the wrong one is not recoverable.
		if request.sessionTitle then
			P.text(badgeRow, {
				name = "AskingIn",
				text = "in " .. tostring(request.sessionTitle),
				role = "caption",
				color = theme.color.textTertiary,
				truncate = true,
				size = UDim2.new(0, 0, 0, theme.text.caption.height),
				flex = "Fill",
				layoutOrder = 2,
			})
		end
		local waiting = P.text(badgeRow, { name = "PermissionQueue", text = "", role = "caption", color = theme.color.textTertiary,
			auto = "XY", size = UDim2.fromOffset(0, 0), visible = false, layoutOrder = 3 })
		M.sync = function()
			waiting.Text = language.format("%d more waiting", #M.queue)
			waiting.Visible = #M.queue > 0
		end
		M.sync()

		-- A tool this client has no words for brings its own description.
		if request.description and toolLabels.describe(request.name).group == "other" then
			P.text(modal.content, { name = "PermissionDescription", text = tostring(request.description), role = "small",
				color = theme.color.textSecondary, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		end

		-- The arguments are the whole point of the prompt: "allow run_luau" means
		-- nothing without seeing the code.
		local arguments = P.column(modal.content, { name = "PermissionArguments", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm, layoutOrder = 3 })
		local args = request.args or {}
		local parts, facts = message.splitArguments(args)
		local order = 0
		for _, fact in ipairs(facts) do
			order = order + 1
			-- A short value reads as a line. Only something long enough to need its own
			-- scrolling gets a listing; either way all of it can be reviewed.
			if #fact.value <= 200 and not fact.value:find("\n", 1, true) then
				C.keyValue(arguments, { key = fact.key, value = fact.value ~= "" and fact.value or "(empty)", role = "monoSmall", layoutOrder = order })
			else
				message.codeBlock(arguments, { text = fact.value, lang = "text", label = fact.key, numbers = false, maxLines = 12, layoutOrder = order })
			end
		end
		for _, part in ipairs(parts) do
			order = order + 1
			message.codeBlock(arguments, { text = part.text, lang = part.lang or "text", label = part.label or part.key, maxLines = 12, layoutOrder = order })
		end
		if order == 0 then
			P.text(arguments, { name = "NoArguments", text = "No arguments.", role = "small", color = theme.color.textSecondary })
		else
			P.button(arguments, { name = "ReviewPermissionArguments", text = "View full arguments", variant = "ghost", size = "sm", layoutOrder = order + 1,
				onClick = function()
					local ok, encoded = pcall(util.encode, args)
					if ok then overlay.code({ title = tostring(request.name) .. " arguments", code = encoded, language = "json" }) end
				end })
		end

		local rememberRow = P.row(modal.content, {
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.sm,
			layoutOrder = 4,
		})
		local rememberText = P.column(rememberRow, {
			size = UDim2.new(0, 0, 0, 0),
			auto = "Y",
			flex = "Fill",
			gap = theme.space.hair,
			layoutOrder = 1,
		})
		P.text(rememberText, { text = "Remember this answer", role = "small", wrap = true, auto = "Y" })
		P.text(rememberText, {
			text = "Applies to every future " .. tostring(request.name) .. " call. Change it later in the Tools panel.",
			role = "caption",
			color = theme.color.textTertiary,
			wrap = true,
			auto = "Y",
		})
		local switch = C.switch(rememberRow, {
			value = false,
			onChange = function(value) remember = value end,
		})
		switch.instance.LayoutOrder = 2

		-- Named, like every other control that decides something. Two buttons both
		-- called "Button" is unreadable from a dump and unreachable from a test, and
		-- this is the one dialog in the client where pressing the wrong one is not
		-- recoverable.
		P.button(modal.footer, {
			name = "PermissionDeny",
			text = "Deny",
			variant = "ghost",
			size = "sm",
			layoutOrder = 1,
			onClick = function()
				answer(false)
			end,
		})
		P.button(modal.footer, {
			name = "PermissionAllow",
			text = "Allow",
			variant = request.risk == "danger" and "danger" or "primary",
			size = "sm",
			layoutOrder = 2,
			onClick = function()
				answer(true)
			end,
		})
	end

	-- Watches every conversation in the client.
	--
	-- `attach` is kept because the app calls it whenever the open conversation changes,
	-- but it no longer decides what is heard: the subscription is to the session
	-- module's own fan-out, made once and never dropped, so a prompt from a
	-- conversation nobody is looking at still reaches the screen.
	local function onEvent(session, event)
		if event.kind ~= "permission:ask" then return end
		-- A subagent is headless and its prompts are forwarded onto its parent's
		-- stream by agent/subagent, so the child's own copy would be a second modal
		-- for one decision.
		if session and session.headless then return end
		local request = {
			id = event.id,
			name = event.name,
			risk = event.risk,
			description = event.description,
			args = event.args,
			resolve = event.resolve,
			sessionTitle = session and session.title or nil,
			tracked = permissions.pending[event.id] ~= nil,
		}
		if M.showing then
			M.queue[#M.queue + 1] = request
			if M.sync then M.sync() end
		else
			present(request)
		end
	end

	function M.watch()
		if M.watching then return M end
		M.watching = env.require("runtime/dispose").add(
			sessions.anyEvent:connect(onEvent), "permission.watch")
		env.require("runtime/dispose").add(permissions.settled:connect(function(id)
			for index = #M.queue, 1, -1 do
				if M.queue[index].id == id then table.remove(M.queue, index) end
			end
			if M.withdraw then M.withdraw(id) end
			if M.sync then M.sync() end
		end), "permission.settled")
		return M
	end

	-- Kept for the app, which calls it on every conversation switch. Starting the
	-- global watch is all it has left to do.
	function M.attach()
		return M.watch()
	end

	return M
end
