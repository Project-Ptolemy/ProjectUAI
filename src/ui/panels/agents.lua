-- Subagents: what has been delegated, what is still running, and how it is limited.
--
-- A dispatch is the longest-lived and least visible thing this client does. It runs
-- for minutes on its own context, calls its own tools, and the only trace of it in a
-- conversation is a line that scrolls away. This page is the register: work in
-- progress first, then what finished, each one row to scan and a dialog to read
-- (ui/panels/agent_dialog). Nothing here is computed for display -- it is
-- `agent/subagent`'s own record.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local theme = env.require("ui/theme")
	local markdown = env.require("ui/markdown")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local page = env.require("ui/panels/page")
	local overlay = env.require("ui/overlay")
	local subagent = env.require("agent/subagent")
	local dialog = env.require("ui/panels/agent_dialog")
	local isLive = dialog.isLive
	local SEPARATOR = "  \194\183  "

	local M = {}

	function M.new(parent)
		local panel = {}
		local elapsedLabels = {}
		local cards, monitors = {}, {}
		local visible, dirty, limitsDirty, destroyed = true, false, true, false
		local membershipDirty = false
		local emptyState, lastCapacity
		local function setText(label, value)
			if label.Text ~= value then label.Text = value end
		end

		local scroll = P.scroll(parent, {
			name = "Agents",
			size = UDim2.new(1, 0, 1, 0),
			gap = theme.space.lg,
			padding = page.padding(),
		})

		page.header(scroll.instance, {
			caption = "Work the agent handed off. Open a task to follow it, read its report or give it more to do.",
			layoutOrder = 1,
		})

		-- What is in force, and the way to change it ----------------------------

		-- The limits are stated here and changed in Settings: two sets of controls for
		-- one key can disagree, and one of them is always stale.
		local overview = P.card(scroll.instance, { name = "OverviewCard", layoutOrder = 2, gap = theme.space.md, padding = theme.space.md })
		local overviewRow = P.row(overview, { name = "Overview", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm, alignY = "Top", layoutOrder = 1 })
		local overviewText = P.column(overviewRow, { name = "OverviewText", size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill",
			gap = theme.space.hair, layoutOrder = 1 })
		local capacityText = P.text(overviewText, { name = "CapacityText", text = "", raw = true, role = "bodyStrong", color = theme.color.text,
			wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
		local limitText = P.text(overviewText, { name = "LimitFacts", text = "", raw = true, role = "caption", color = theme.color.textTertiary,
			wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		local stopAll = P.button(overviewRow, { name = "StopAll", text = "Stop all", variant = "danger", size = "sm", layoutOrder = 2,
			onClick = function()
				local stopped = subagent.stopAll()
				overlay.toast(stopped == 0 and "Nothing was running" or ("Stopping " .. util.pluralise(stopped, "subagent")), "info", 2)
			end })
		P.iconButton(overviewRow, { name = "OpenAgentSettings", icon = "gear", diameter = theme.size.controlSmall, layoutOrder = 3,
			onClick = function() env.require("ui/app").showSettingsDialog("agent") end })
		-- Only a limit gives the bar something to measure against.
		local capacityBar = C.progress(overview, { value = 0, layoutOrder = 2 })

		-- The register ----------------------------------------------------------

		local list = P.column(scroll.instance, { name = "Dispatches", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.lg, layoutOrder = 3 })
		local function group(name, title, order)
			local root = P.column(list, { name = name, size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xs, visible = false, layoutOrder = order })
			local head = P.row(root, { name = "GroupHead", size = UDim2.new(1, 0, 0, theme.size.controlSmall), gap = theme.space.xs,
				padding = { left = theme.space.xxs }, layoutOrder = 1 })
			P.text(head, { name = "GroupTitle", text = title, role = "label", color = theme.color.textSecondary, auto = "X",
				size = UDim2.fromOffset(0, theme.text.label.height), layoutOrder = 1 })
			local count = P.text(head, { name = "GroupCount", text = "", raw = true, role = "caption", color = theme.color.textTertiary,
				size = UDim2.new(0, 0, 0, theme.text.label.height), flex = "Fill", layoutOrder = 2 })
			local surface = P.column(root, { name = "Rows", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = 0, bg = theme.color.surfaceRaised,
				radius = theme.radius.lg, padding = theme.space.xxs, layoutOrder = 2 })
			P.stroke(surface, theme.color.borderSubtle)
			return { root = root, head = head, count = count, rows = surface }
		end
		local working, finished = group("Working", "Working now", 1), group("Finished", "Finished", 2)
		P.button(finished.head, { name = "ClearFinished", text = "Clear", variant = "ghost", size = "sm", layoutOrder = 3,
			onClick = function()
				overlay.confirm({ title = "Clear finished tasks?", danger = true, confirmText = "Clear",
					description = "Their reports leave this page and they can no longer be continued. A report the agent has not read yet stays.",
					onConfirm = function() subagent.clearHistory() end })
			end })

		local function open(record)
			local monitor = dialog.open(record, function(closed) monitors[closed] = nil end)
			if monitor then monitors[monitor] = true end
		end

		local function newRow(record)
			local card = P.column(working.rows, { name = "Agent_" .. tostring(record.id), size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = 0 })
			local rule = P.frame(card, { name = "Rule", size = UDim2.new(1, 0, 0, theme.stroke.hair), padding = { x = theme.space.sm }, layoutOrder = 1 })
			P.divider(rule, {}).Size = UDim2.fromScale(1, 1)
			local row = P.rowButton(card, { name = "Open", auto = "Y", size = UDim2.new(1, 0, 0, 0), alignY = "Top", gap = theme.space.sm,
				padding = theme.space.sm, radius = theme.radius.md, layoutOrder = 2, onClick = function() open(record) end })
			local line = theme.text.label.height
			local paintMark = dialog.mark(row.row, { height = line, layoutOrder = 1 })
			local body = P.column(row.row, { name = "Body", size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill", gap = theme.space.hair, layoutOrder = 2 })
			local function text(name, role, order, color)
				return P.text(body, { name = name, text = "", raw = true, role = role, color = theme.color[color], wrap = true, auto = "Y",
					size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
			end
			local title = text("Label", "label", 1, "text")
			title.Text = record.label
			local note, facts = text("Note", "small", 2, "textSecondary"), text("Facts", "caption", 3, "textTertiary")
			local elapsed = P.text(row.row, { name = "Elapsed", text = "", raw = true, role = "caption", color = theme.color.textTertiary,
				auto = "X", size = UDim2.fromOffset(0, line), layoutOrder = 3 })
			-- An icon, because on a phone the word took the room the task's name needs.
			local stop = P.iconButton(row.row, { name = "Stop", icon = "stop", iconColor = theme.color.danger, diameter = theme.size.controlSmall,
				layoutOrder = 4, onClick = function() dialog.stop(record.id) end })
			return { card = card, rule = rule, paintMark = paintMark, note = note, facts = facts, elapsed = elapsed, stop = stop }
		end

		local function renderRecord(record, place)
			local view = cards[record.id]
			if not view then view = newRow(record); cards[record.id] = view end
			local live = isLive(record)
			local home = live and working or finished
			home.used = (home.used or 0) + 1
			if view.card.Parent ~= home.rows then view.card.Parent = home.rows end
			if view.card.LayoutOrder ~= place then view.card.LayoutOrder = place end
			view.rule.Visible = home.used > 1
			view.paintMark(record)
			local elapsed = dialog.elapsed(record)
			setText(view.elapsed, elapsed >= 1000 and util.formatDuration(elapsed) or "")
			if live then elapsedLabels[record.id] = { record = record, label = view.elapsed } end
			local calls, done = dialog.counts(record)
			local facts = { dialog.ACCESS[record.preset] or tostring(record.preset) }
			if calls > 0 then facts[#facts + 1] = live and string.format("%d of %s", done, util.pluralise(calls, "call")) or util.pluralise(calls, "call") end
			if (record.depth or 1) > 1 then facts[#facts + 1] = "started by another subagent" end
			if (record.runs or 1) > 1 then facts[#facts + 1] = util.pluralise(record.runs, "run") end
			if record.parentTitle then facts[#facts + 1] = record.parentTitle end
			setText(view.facts, table.concat(facts, SEPARATOR))
			-- A different agent's progress must not reread every retained report.
			local source = live and dialog.headline(record) or tostring(record.status) .. tostring(record.report)
			if view.noteSource ~= source then
				view.noteSource = source
				local shown = live and source or dialog.report(record)
				if not live and record.status == "stopped" and shown == "" then shown = "Stopped" end
				if not live then
					-- The report's first sentence, not its heading or the start of its list.
					for part in shown:gmatch("[^\n]+") do
						if part:find("%S") and not part:find("^%s*#") then shown = part; break end
					end
				end
				shown = util.ellipsis((markdown.plain(shown):gsub("%s+", " ")), live and 160 or 200)
				setText(view.note, shown)
				view.note.Visible = shown ~= ""
				view.note.TextColor3 = record.status == "failed" and theme.color.danger or theme.color.textSecondary
			end
			view.stop.instance.Visible = live
			local enabled = live and not record.stopping
			if view.stop.enabled ~= enabled then view.stop.setEnabled(enabled) end
		end

		local function renderLimits()
			local unlimited = subagent.unlimited()
			local depth = tonumber(config.get("agent.subagentDepth", 2)) or 2
			local ceiling = subagent.concurrencyLimit()
			setText(limitText, depth <= 0 and "Delegation is turned off, so the agent does everything itself." or table.concat({
				ceiling == math.huge and "No limit on how many run at once" or ("Up to " .. tostring(ceiling) .. " at once, the rest wait"),
				unlimited and "no time limit" or (util.formatDuration(subagent.budgetSeconds() * 1000) .. " each"),
				util.pluralise(depth, "level") .. " of delegation" }, SEPARATOR))
		end

		local function render()
			if not scroll.instance.Parent then return end
			elapsedLabels = {}
			if limitsDirty then renderLimits(); limitsDirty = false end

			local records = subagent.list()
			local running, ceiling = #subagent.running(), subagent.concurrencyLimit()
			local limited = ceiling ~= math.huge
			setText(capacityText, running == 0 and "Nothing is running" or limited and string.format("%d of %d slots in use", running, ceiling)
				or util.pluralise(running, "subagent") .. " running")
			local capacity = limited and math.min(running / ceiling, 1) or 0
			if lastCapacity ~= capacity then capacityBar.set(capacity); lastCapacity = capacity end
			capacityBar.instance.Visible = limited and running > 0
			stopAll.instance.Visible = running > 1

			working.used, finished.used = 0, 0
			local retained = {}
			for index, record in ipairs(records) do
				retained[record.id] = true
				renderRecord(record, index)
			end
			for id, view in pairs(cards) do
				if not retained[id] then view.card:Destroy(); cards[id] = nil end
			end
			for _, each in ipairs({ working, finished }) do
				each.root.Visible = each.used > 0
				setText(each.count, tostring(each.used))
			end
			if #records == 0 and not emptyState then
				emptyState = page.empty(list, {
					icon = "bot", title = "No delegated work yet",
					text = "Ask for a big job and tell the agent to split it up. Each part appears here while it runs, and its report stays when it is done.",
					layoutOrder = 3,
				})
			elseif #records > 0 and emptyState then
				emptyState:Destroy(); emptyState = nil
			end
		end
		render()

		-- One owned frame subscription drains changes at most ten times a second.
		-- Continuous output cannot postpone its own redraw, and updates retain rows,
		-- focused controls and scroll positions. Hidden registers do no drawing.
		local unsubscribe = subagent.changed:connect(function()
			dirty, membershipDirty = true, true
			for monitor in pairs(monitors) do monitor.dirty = true end
		end)
		local unsubscribeConfig = config.changed:connect(function(path)
			if path == nil or path == "agent" or util.startsWith(tostring(path), "agent.subagent") then
				dirty, limitsDirty = true, true
			end
		end)
		local refreshElapsed, timerElapsed = 0, 0
		local heartbeat = env.run.Heartbeat:Connect(function(dt)
			if destroyed or (not visible and next(monitors) == nil and not membershipDirty) then return end
			refreshElapsed, timerElapsed = refreshElapsed + dt, timerElapsed + dt
			if refreshElapsed >= 0.1 then
				refreshElapsed = 0
				if dirty and visible then dirty = false; render() end
				if membershipDirty and not visible then
					local retained = {}
					for _, record in ipairs(subagent.list()) do retained[record.id] = true end
					for id, view in pairs(cards) do
						if not retained[id] then
							view.card:Destroy(); cards[id], elapsedLabels[id] = nil, nil
						end
					end
				end
				membershipDirty = false
				for monitor in pairs(monitors) do if monitor.dirty then monitor.update() end end
			end
			if timerElapsed >= 0.5 then
				timerElapsed = 0
				if visible then
					for _, entry in pairs(elapsedLabels) do
						if entry.label.Parent and isLive(entry.record) then
							local elapsed = clock.since(entry.record.startedAt or clock.ms())
							setText(entry.label, elapsed >= 1000 and util.formatDuration(elapsed) or "")
						end
					end
				end
				for monitor in pairs(monitors) do if isLive(monitor.record) then monitor.tick() end end
			end
		end)
		scroll.instance.Destroying:Connect(function()
			destroyed = true
			unsubscribe(); unsubscribeConfig(); heartbeat:Disconnect()
			for monitor in pairs(monitors) do monitor.modal.close() end
			monitors, cards, elapsedLabels = {}, {}, {}
		end)

		panel.scroll = scroll
		panel.render = render
		function panel.setVisible(value)
			visible = value == true
			if visible and dirty and not destroyed then dirty = false; render() end
		end
		return panel
	end

	return M
end
