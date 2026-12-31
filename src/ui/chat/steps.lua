-- The steps behind one line of work: a timeline to scan, and a page for each step.
--
-- Rows exist only while this dialog is open. The records they draw belong to
-- ui/chat/activity and keep changing underneath; a row repaints when its record did.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")
	local theme = env.require("ui/theme")
	local markdown = env.require("ui/markdown")
	local overlay = env.require("ui/overlay")
	local activity = env.require("ui/chat/activity")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local icons = env.require("ui/icons")
	local M = { pageSize = 40 }
	local SEPARATOR = "  \194\183  "

	-- What one step says in the list: a title, what it worked on, and how it went.
	local function describe(step)
		if step.kind == "thought" then
			return { icon = "spark", title = "Thought", detail = markdown.plain(util.ellipsis(step.text, 600)) }
		elseif step.kind == "text" then
			return { icon = "dot", title = markdown.plain(util.ellipsis(step.text, 600)) }
		elseif step.kind == "notice" then
			return { icon = "info", title = step.text, color = step.tone == "warn" and "warn" or nil, fixed = true }
		elseif step.kind == "agent" then
			return { icon = step.live and "working" or "bot", title = step.live and step.words.active or step.words.done,
				detail = step.target, note = activity.progress(step), noteColor = step.ok == false and (step.aborted and "warn" or "danger") or nil }
		end
		local outcome, answer = activity.outcome(step), activity.answer(step)
		local worked = step.result and step.result.ok
		local out = { icon = step.live and "working" or step.words.icon, title = worked and step.words.done or step.words.active,
			detail = step.run and step.run.target(step) }
		if step.live then out.note = step.progress
		elseif outcome then
			out.state, out.stateColor = outcome[1], outcome[2]
			out.note, out.noteColor = outcome[3] or util.ellipsis(step.result.text, 160), outcome[2]
		elseif answer then out.note = "You answered: " .. util.ellipsis(answer, 160) end
		if not out.state and step.result and (step.result.ms or 0) >= 1000 then out.state = activity.duration(step.result.ms) end
		if step.agent then out.note, out.noteColor = activity.progress(step.agent), nil end
		-- A list whose rows have no page of their own says what came back, and how fast.
		out.note, out.state = out.note or step.brief, out.state or step.took
		return out
	end

	local function text(parent, name, value, order, role, color)
		return P.text(parent, { name = name, text = tostring(value or ""), raw = true, role = role or "small",
			color = theme.color[color or "textSecondary"], wrap = true, size = UDim2.new(1, 0, 0, 0), auto = "Y", layoutOrder = order })
	end
	local function column(parent, name, order, gap)
		return P.column(parent, { name = name, size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = gap or theme.space.xs, layoutOrder = order })
	end
	local function setText(label, value)
		if label.Text ~= value then label.Text = value end
		label.Visible = value ~= ""
	end

	-- One row; without `onOpen` it is only read. The rail joins the icons, and stops
	-- short of each so it never runs through a glyph.
	local function stepRow(list, step, room, onOpen)
		local size, line, inset = theme.size.icon, theme.textRole("label").height, theme.space.sm
		local fixed = onOpen == nil
		local row = P.rowButton(list, { name = "Step", auto = "Y", size = UDim2.new(1, 0, 0, 0), alignY = "Top",
			padding = { x = inset, y = inset }, gap = theme.space.md, radius = theme.radius.md, onClick = onOpen })
		if fixed then row.setEnabled(false) end
		local function slot(name, order)
			return P.frame(row.row, { name = name, size = UDim2.fromOffset(size, line), layoutOrder = order })
		end
		local function centred(parent)
			return P.frame(parent, { size = UDim2.fromOffset(size, size), anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5) })
		end
		local lead = slot("StepIcon", 1)
		local body = P.column(row.row, { name = "StepBody", size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill",
			gap = theme.space.hair, layoutOrder = 2 })
		local title = text(body, "StepTitle", "", 1, "label", "text")
		-- A path or a script reads as code; a question or a thought reads as words.
		local detailRole = step.kind == "tool" and step.name ~= "ask_user" and "monoSmall" or "caption"
		local detail = text(body, "StepDetail", "", 2, detailRole, "textTertiary")
		local note = text(body, "StepNote", "", 3, "caption", "textTertiary")
		local state = P.text(row.row, { name = "StepState", text = "", role = "caption", auto = "X",
			size = UDim2.fromOffset(0, line), layoutOrder = 3 })
		if not fixed then icons.chevron(centred(slot("Caret", 4)), size, theme.color.textTertiary, "right") end
		local middle, reach = inset + math.floor(size / 2), inset + line
		local function rail(name, position, length)
			return P.frame(row.instance, { name = name, bg = theme.color.border, position = position, size = length })
		end
		local above = rail("RailAbove", UDim2.fromOffset(middle, 0), UDim2.fromOffset(theme.stroke.hair, inset - theme.space.hair))
		local below = rail("RailBelow", UDim2.fromOffset(middle, reach + theme.space.hair), UDim2.new(0, theme.stroke.hair, 1, -(reach + theme.space.hair)))
		local handle, version, icon = { root = row.instance }, nil, nil
		-- Two lines are enough to recognise a step; its own page has the rest.
		local function clipped(value, role, share)
			local glyph = theme.textRole(role).size * (role == "monoSmall" and 0.62 or 0.52)
			return util.ellipsis(value or "", math.max(24, math.floor(room() / glyph) * 2 - 4) * (share or 1))
		end
		function handle.place(order, first, last)
			row.instance.LayoutOrder = order
			above.Visible, below.Visible = not first, not last
		end
		function handle.paint()
			if version == step.version and not step.live then return end
			version = step.version
			local shown = describe(step)
			setText(title, clipped(shown.title, "label", step.kind == "notice" and 4 or 1))
			title.TextColor3 = theme.color[shown.color or "text"]
			setText(detail, clipped(shown.detail, detailRole))
			setText(note, clipped(shown.note, "caption"))
			note.TextColor3 = theme.color[shown.noteColor or "textTertiary"]
			setText(state, shown.state or "")
			state.TextColor3 = theme.color[shown.stateColor or "textTertiary"]
			local tint = shown.stateColor == "danger" and "danger" or shown.icon == "working" and "accent" or "textSecondary"
			if icon ~= shown.icon .. tint then
				icon = shown.icon .. tint
				for _, child in ipairs(lead:GetChildren()) do child:Destroy() end
				local holder = centred(lead)
				if shown.icon == "working" then C.workingMark(holder, { diameter = size })
				else icons.draw(shown.icon, holder, size, theme.color[tint]) end
			end
		end
		return handle
	end

	M.row = stepRow

	-- The steps of a line of work, or of one delegated task, in the order they happened.
	-- A long one starts with its newest page; older steps join above on request.
	local function timeline(host, source, order, room, open)
		local list = column(host, "Steps", order, 0)
		local trimmed = text(list, "StepsTrimmed", "Older steps are no longer saved.", -2, "caption", "textTertiary")
		local rows, limit, sync = {}, M.pageSize, nil
		local earlier = P.button(list, { name = "EarlierSteps", text = "Show earlier steps", variant = "ghost", size = "sm", layoutOrder = -1,
			onClick = function() limit = limit + M.pageSize; sync() end })
		function sync()
			local steps, kept = source.steps, {}
			local first = math.max(1, #steps - limit + 1)
			for index = first, #steps do
				local step = steps[index]
				kept[step] = true
				rows[step] = rows[step] or stepRow(list, step, room, step.kind ~= "notice" and function() open(step) end or nil)
				rows[step].place(index, index == 1, index == #steps)
				rows[step].paint()
			end
			for step, row in pairs(rows) do if not kept[step] then row.root:Destroy(); rows[step] = nil end end
			earlier.instance.Visible = first > 1
			trimmed.Visible = source.trimmed == true
		end
		return sync
	end

	-- A delegated task: what was asked, how far it is, what it reported and every step.
	local function agentPage(host, agent, order, room, open)
		local section = column(host, "AgentTask", order, theme.space.md)
		local task = column(section, "TaskSection", 1, theme.space.xxs)
		text(task, "TaskLabel", "Task", 1, "label", "textTertiary")
		text(task, "TaskText", agent.task ~= "" and agent.task or agent.target, 2)
		local progress = text(section, "TaskProgress", "", 2, "caption", "textTertiary")
		local report, sync, stepsLabel
		return function()
			setText(progress, activity.progress(agent))
			if not report and not agent.live and (agent.text or "") ~= "" then
				report = column(section, "Report", 3, theme.space.xs)
				text(report, "ReportLabel", agent.ok and "Report" or "Outcome", 1, "label", "textTertiary")
				local body = column(report, "ReportText", 2, theme.space.md)
				env.require("ui/chat/message").renderBlocks(body, agent.text)
			end
			if #agent.steps == 0 and not sync then return end
			if not sync then
				stepsLabel = text(section, "StepsLabel", "Steps", 4, "label", "textTertiary")
				sync = timeline(section, agent, 5, room, open)
			end
			stepsLabel.Visible = #agent.steps > 0
			sync()
		end
	end

	-- A call: the exact input it was given and everything it returned.
	local function toolPage(host, step, room, open)
		local message = env.require("ui/chat/message")
		local facts = text(host, "StepFacts", "", 1, "caption", "textTertiary")
		local progress = text(host, "StepProgress", "", 2, "small", "textSecondary")
		local arguments = util.decode(step.arguments)
		local agent, result
		local function input()
			local code, values = message.splitArguments(arguments)
			if #values > 0 then
				local section = column(host, "Arguments", 3, theme.space.xxs)
				text(section, "ArgumentsLabel", "Input", 0, "label", "textTertiary")
				for index, fact in ipairs(values) do C.keyValue(section, { key = fact.key, value = fact.value,
					role = "monoSmall", color = theme.color.textSecondary, layoutOrder = index }) end
			end
			if #code > 0 and config.get("ui.showToolCode", true) ~= false then
				local listing = column(host, "Listing", 4, theme.space.sm)
				for index, part in ipairs(code) do message.codeBlock(listing, { text = part.text,
					lang = part.lang or part.key, label = part.label, layoutOrder = index }) end
			elseif #values == 0 and #code == 0 and util.trim(step.arguments) ~= "" and util.trim(step.arguments) ~= "{}" then
				message.codeBlock(host, { text = step.arguments, lang = "json", numbers = false, layoutOrder = 3 })
			end
		end
		local function output(outcome)
			result = column(host, "Result", 6)
			local value, answer = step.result and step.result.text or "", activity.answer(step)
			local worked = step.result and step.result.ok
			if outcome and outcome[3] then text(result, "ResultText", outcome[3], 1); return end
			text(result, "ResultLabel", answer and "You answered" or worked and "Result" or outcome[1], 1, "label", outcome and outcome[2] or "textTertiary")
			if not answer and (value:find("\n") or #value > 300) then
				message.codeBlock(result, { text = value, lang = "output", expanded = not worked, layoutOrder = 2 })
			else
				text(result, "ResultText", answer or value ~= "" and value or "It returned nothing.", 2, answer and "small" or "monoSmall",
					not worked and outcome[2] or nil)
			end
			if step.result and step.result.truncated then text(result, "Truncation", "Trimmed before the model saw it.", 3, "caption", "warn") end
		end
		-- A delegated task has a page of its own. Its request and its reply are on it, so
		-- the raw call would only repeat them.
		if not step.agent then input() end
		return function()
			local outcome, parts = activity.outcome(step), { step.name }
			if outcome then parts[2] = outcome[1] end
			if step.result and step.result.ms then parts[#parts + 1] = activity.duration(step.result.ms) end
			setText(facts, table.concat(parts, SEPARATOR))
			setText(progress, step.live and step.progress or "")
			if step.agent and not agent then agent = agentPage(host, step.agent, 5, room, open) end
			if agent then agent() end
			if not step.live and not result and (not step.agent or not (step.result and step.result.ok)) then output(outcome) end
		end
	end

	local function page(host, step, room, open)
		if step.kind == "tool" then return toolPage(host, step, room, open) end
		if step.kind == "agent" then return agentPage(host, step, 1, room, open) end
		if step.kind == "thought" then
			local thought = env.require("ui/chat/message").thought(host, step.text, step.truncated, 1)
			return function() thought.setText(step.text, step.truncated) end
		end
		env.require("ui/chat/message").renderBlocks(host, step.text)
		return function() end
	end

	-- Opens the steps of `run`. Work that amounts to one finished step opens on it.
	function M.open(run)
		local pages, queued, modal, open = {}, false, nil, nil
		local watching, stop
		local function release()
			run.observer = nil
			if watching then watching:Disconnect(); watching = nil end
			if stop then stop(); stop = nil end
		end
		modal = overlay.modal({ title = run.title(), width = theme.size.modalWide, scroll = true, fitContent = true, onClose = release })
		if not modal then return nil end
		-- The words of a row: the dialog, less its insets, the icon, the arrow and gaps.
		local function room()
			return modal.card.Size.X.Offset - theme.space.lg * 2 - theme.space.sm * 2 - theme.size.icon * 2 - theme.space.md * 2
		end
		-- Work in progress reads from its newest step, until the reader scrolls up.
		local function toNewest()
			clock.delay(0.05, function() if not modal.closed and #pages == 1 then modal.scroll.toBottom() end end)
		end
		local function refresh()
			queued = false
			if modal.closed then return end
			local current = pages[#pages]
			local follows = #pages == 1 and run.isLive() and modal.scroll.atBottom(theme.space.lg)
			modal.setTitle(current.title()); current.update()
			if follows then toNewest() end
		end
		local function show(y)
			for index, entry in ipairs(pages) do entry.host.Visible = index == #pages end
			modal.setBack(#pages > 1 and function()
				table.remove(pages).host:Destroy()
				show(pages[#pages].y)
			end or nil)
			refresh()
			local scroll = modal.scroll.instance
			scroll.CanvasPosition = Vector2.new(0, y)
			if #pages > 1 or y > 0 then
				P.rest(scroll)
				P.unveil(modal.card, theme.color.surface, { position = scroll.Position, size = scroll.Size })
			end
		end
		local function push(title, build)
			if pages[#pages] then pages[#pages].y = modal.scroll.instance.CanvasPosition.Y end
			local host = column(modal.content, "Page" .. tostring(#pages + 1), #pages + 1, theme.space.md)
			pages[#pages + 1] = { host = host, title = title, update = build(host), y = 0 }
			show(0)
		end
		function open(step)
			push(function() return util.ellipsis(describe(step).title, 120) end, function(host) return page(host, step, room, open) end)
		end
		run.observer = function()
			if queued then return end
			queued = true
			clock.delay(0.1, refresh)
		end
		-- A conversation that closes or is redrawn takes its records with it.
		watching = run.root.Destroying:Connect(function() modal.close() end)
		-- Delegated tasks show how long they have been at it.
		stop = clock.interval(1, refresh)
		local only = #run.steps == 1 and not run.isLive() and run.steps[1] or nil
		if only and only.kind ~= "notice" then open(only)
		else
			push(run.title, function(host) return timeline(host, run, 1, room, open) end)
			if run.isLive() then toNewest() end
		end
		return modal
	end

	return M
end
