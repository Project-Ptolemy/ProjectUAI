-- One subagent, opened: what it is doing or what it reported, its steps, and its brief.
--
-- The record belongs to agent/subagent and keeps changing underneath. This draws it
-- and sends Stop, Try again and follow-ups back; it stores nothing of its own. The
-- Subagents page owns the frame subscription and calls `update` and `tick`.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local theme = env.require("ui/theme")
	local markdown = env.require("ui/markdown")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local icons = env.require("ui/icons")
	local overlay = env.require("ui/overlay")
	local subagent = env.require("agent/subagent")
	local registry = env.require("agent/registry")
	local labels = env.require("runtime/tool_labels")
	local steps = env.require("ui/chat/steps")
	local M = {}
	local SEPARATOR = "  \194\183  "

	M.STATUS = {
		queued = { label = "Waiting for a slot", colour = "textTertiary", icon = "dot" },
		running = { label = "Working", colour = "accent", icon = "working" },
		done = { label = "Finished", colour = "success", icon = "check" },
		stopped = { label = "Stopped", colour = "warn", icon = "stop" },
		failed = { label = "Failed", colour = "danger", icon = "close" },
	}
	-- The short name for a row, and what it means for the dialog.
	M.ACCESS = { read = "Read only", web = "Web", game = "Game", full = "Full access" }

	function M.status(record) return M.STATUS[record.status] or M.STATUS.done end
	function M.isLive(record) return record.status == "running" or record.status == "queued" end

	function M.describeAccess(id)
		if id == "full" then return "Full access. It can read, write and run code with the tools this conversation allows." end
		if id == "read" then return "Read only. It can inspect anything this conversation allows, but cannot write or run code." end
		local groups = subagent.PRESETS[id]
		if groups == nil then return "Unknown access" end
		local names = {}
		for group in pairs(groups) do names[#names + 1] = registry.groupLabel(group) end
		table.sort(names)
		return (M.ACCESS[id] or tostring(id)) .. ". Limited to: " .. table.concat(names, ", ") .. "."
	end

	-- Calls started and finished in the current run, not over the record's lifetime.
	function M.counts(record)
		return math.max(0, (record.calls or 0) - (record.runCallBase or 0)),
			math.max(0, (record.finishedCalls or 0) - (record.runFinishedBase or 0))
	end

	function M.elapsed(record)
		return M.isLive(record) and clock.since(record.startedAt or clock.ms()) or (record.ms or 0)
	end

	-- A report opens with "the subagent failed: ..." for the model; a person reads a sentence.
	function M.report(record)
		return (util.trim(tostring(record.report or "")):gsub("^the subagent failed:%s*", ""):gsub("^%l", string.upper))
	end

	-- What it is doing right now, in words.
	function M.headline(record)
		if record.stopping then return "Stopping after the current step" end
		if not M.isLive(record) then return M.status(record).label end
		local calls, finished = M.counts(record)
		local pending = calls - finished
		if pending > 1 then return tostring(pending) .. " tool calls in progress" end
		if pending > 0 and record.currentTool then return labels.describe(record.currentTool).active end
		if pending > 0 then return "A tool call is still in progress" end
		local preview = record.preview
		if preview and preview.text ~= "" then return "Writing a response" end
		if preview and preview.reasoning ~= "" then return "Reasoning" end
		return record.statusText or M.status(record).label
	end

	-- A square that shows the state. `paint` rebuilds the glyph only when it changes.
	function M.mark(parent, props)
		local size = theme.size.icon
		local slot = P.frame(parent, { name = "StateMark", size = UDim2.fromOffset(size, props.height or size), layoutOrder = props.layoutOrder })
		local holder = P.frame(slot, { size = UDim2.fromOffset(size, size), anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5) })
		local shown
		return function(record)
			local status = M.status(record)
			if shown == status then return end
			shown = status
			for _, child in ipairs(holder:GetChildren()) do child:Destroy() end
			if status.icon == "working" then C.workingMark(holder, { diameter = size })
			else icons.draw(status.icon, holder, size, theme.color[status.colour]) end
		end
	end

	local function setText(label, value)
		if label.Text ~= value then label.Text = value end
	end
	local function toastStop(id)
		if subagent.stop(id) then overlay.toast("Asked it to stop. It finishes the step it is on.", "info", 3) end
	end
	M.stop = toastStop

	-- `onClosed` tells the page to forget this monitor. Returns it, or nil without a screen.
	function M.open(record, onClosed)
		local monitor = { record = record, dirty = true, section = "overview" }
		local rows, released = {}, false
		local function cleanup()
			if released then return end
			released = true
			onClosed(monitor)
			monitor.record, rows, record = nil, {}, nil
		end
		local modal = overlay.modal({
			title = record.label,
			width = theme.size.modalHistory,
			scroll = true,
			height = theme.size.dialogTall,
			onClose = cleanup,
		})
		if not modal then return nil end
		monitor.modal = modal
		modal.card.Destroying:Connect(cleanup)

		local function text(host, name, role, order, color)
			return P.text(host, { name = name, text = "", raw = true, role = role or "small",
				color = theme.color[color or "textSecondary"], wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
		end
		local function heading(host, name, value, order)
			return P.text(host, { name = name, text = value, role = "label", color = theme.color.textTertiary, layoutOrder = order })
		end
		local function section(name, order, gap)
			return P.column(modal.content, { name = name, size = UDim2.new(1, 0, 0, 0), auto = "Y",
				gap = gap or theme.space.xs, padding = { y = theme.space.xs }, layoutOrder = order })
		end

		-- State: the one thing every page of the dialog has in common.
		local strip = P.row(modal.content, { name = "AgentLiveStatus", size = UDim2.new(1, 0, 0, 0), auto = "Y", alignY = "Top",
			bg = theme.color.surfaceRaised, radius = theme.radius.lg, gap = theme.space.sm, padding = theme.space.md, layoutOrder = 1 })
		local paintMark = M.mark(strip, { height = theme.text.bodyStrong.height, layoutOrder = 1 })
		local state = P.column(strip, { name = "State", size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill", gap = theme.space.hair, layoutOrder = 2 })
		local headline = text(state, "CurrentStep", "bodyStrong", 1, "text")
		local meta = text(state, "LiveMeta", "caption", 2, "textTertiary")
		local clockLabel = P.text(strip, { name = "ElapsedTime", text = "", raw = true, role = "small", color = theme.color.textSecondary,
			auto = "X", size = UDim2.fromOffset(0, theme.text.bodyStrong.height), layoutOrder = 3 })

		local tabs = C.segmented(modal.content, { name = "AgentTabs", value = "overview", fill = true, layoutOrder = 2, options = {
			{ value = "overview", label = "Progress" }, { value = "steps", label = "Steps" }, { value = "brief", label = "Task" } },
			onChange = function(id)
				if monitor.section == id then return end
				monitor.section = id
				monitor.update()
				local scroll = modal.scroll.instance
				scroll.CanvasPosition = Vector2.new(0, 0)
			end })

		-- Progress while it works, the report once it is done ------------------------
		local report = section("AgentReport", 3)
		local problem = P.row(report, { name = "Problem", size = UDim2.new(1, 0, 0, 0), auto = "Y", bg = theme.color.dangerSurface,
			radius = theme.radius.md, padding = theme.space.md, visible = false, layoutOrder = 1 })
		local problemText = text(problem, "ProblemText", "small", 1, "text")
		local reportBody = P.column(report, { name = "Report", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.md, layoutOrder = 2 })
		local drawnReport

		local progress = section("AgentMessages", 4, theme.space.md)
		local now = P.column(progress, { name = "Now", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xxs, layoutOrder = 1 })
		heading(now, "NowTitle", "Right now", 1)
		local work = text(now, "CurrentProgress", "small", 2)
		local message = P.column(progress, { name = "Message", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xxs, layoutOrder = 2 })
		local messageTitle = heading(message, "MessageTitle", "Latest message", 1)
		local messageLabel = text(message, "LatestMessage", "body", 2, "text")
		local delivery = text(message, "Delivery", "caption", 3, "textTertiary")
		local thought = P.column(progress, { name = "Reasoning", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xxs, layoutOrder = 3 })
		local reasoningOpen = false
		local reasoningLabel
		local reasoningToggle = P.button(thought, { name = "ReasoningToggle", text = "Show reasoning", variant = "ghost", size = "sm", layoutOrder = 1,
			onClick = function(button)
				reasoningOpen = not reasoningOpen
				reasoningLabel.Visible = reasoningOpen
				button.setText(reasoningOpen and "Hide reasoning" or "Show reasoning")
			end })
		reasoningLabel = text(thought, "LatestReasoning", "small", 2)
		reasoningLabel.Visible = false

		-- Every call, as the chat draws its steps ------------------------------------
		local activity = section("AgentActivity", 5, theme.space.sm)
		local activityHint = text(activity, "ActivityHint", "small", 1, "textTertiary")
		local callList = P.column(activity, { name = "Calls", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = 0, layoutOrder = 2 })
		local function callRoom()
			return modal.card.Size.X.Offset - theme.space.lg * 2 - theme.space.sm * 2 - theme.size.icon - theme.space.md
		end

		-- What it was asked and what it may touch -------------------------------------
		local brief = section("AgentTaskDetails", 6, theme.space.md)
		local task = P.column(brief, { name = "TaskText", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xxs, layoutOrder = 1 })
		heading(task, "TaskTitle", "What it was asked", 1)
		local taskLabel = text(task, "Task", "body", 2, "text")
		local facts = P.column(brief, { name = "Facts", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xs, layoutOrder = 2 })
		local factLabels = {}
		for index, fact in ipairs({ { "access", "Access" }, { "model", "Model" }, { "limit", "Limit" }, { "conversation", "Asked from" }, { "id", "Id" } }) do
			local row, value = C.keyValue(facts, { key = fact[2], value = "", role = fact[1] == "id" and "monoSmall" or nil,
				color = theme.color.textSecondary, layoutOrder = index })
			factLabels[fact[1]] = { row = row, value = value }
		end
		local function setFact(id, value)
			factLabels[id].row.Visible = value ~= nil
			if value then setText(factLabels[id].value, value) end
		end
		local openChat = P.button(brief, { name = "OpenConversation", text = "Open conversation", variant = "secondary", size = "sm", layoutOrder = 3,
			onClick = function()
				local parent = record and record.parent
				if not parent then return end
				modal.close()
				env.require("ui/app").openSession(parent.id)
			end })

		-- Continue it with the same context -------------------------------------------
		local follow = section("AgentFollowup", 7)
		heading(follow, "FollowupTitle", "Follow up", 1)
		local sendButton, submitting = nil, false
		local input
		local function canSend()
			return record ~= nil and not M.isLive(record) and record.session ~= nil and not submitting and util.trim(input.get()) ~= ""
		end
		local function send(value, clear)
			if not record or submitting or M.isLive(record) or not record.session or util.trim(value) == "" then return end
			submitting = true
			local accepted, why = subagent.startFollowUp({ id = record.id, task = util.trim(value) })
			submitting = false
			if accepted then
				if clear then input.set("") end
				monitor.section = "overview"
				tabs.set("overview")
				modal.scroll.instance.CanvasPosition = Vector2.new(0, 0)
			else overlay.toast(tostring(why), "warn", 4) end
			monitor.update()
		end
		input = P.field(follow, { name = "AgentFollowupInput", placeholder = "Ask a question or give it the next task…", multiline = true,
			height = theme.size.control * 2, layoutOrder = 2, onSend = function() if canSend() then send(input.get(), true) end end,
			onChange = function() if sendButton then sendButton.setEnabled(canSend()) end end })
		local sendRow = P.row(follow, { name = "FollowupActions", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm, layoutOrder = 3 })
		local followHint = P.text(sendRow, { name = "FollowupHint", text = "", raw = true, role = "caption", color = theme.color.textTertiary,
			wrap = true, auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1 })
		sendButton = P.button(sendRow, { name = "SendAgentFollowup", text = "Send", variant = "primary", size = "sm", layoutOrder = 2,
			enabled = false, onClick = function() send(input.get(), true) end })

		local copyButton = P.button(modal.footer, { name = "CopyReport", text = "Copy report", variant = "secondary", size = "sm", layoutOrder = 1,
			onClick = function()
				if not record then return end
				local copied, why = env.require("runtime/clipboard").write(M.report(record))
				overlay.toast(copied and "Report copied" or why, copied and "good" or "warn", 2)
			end })
		local retryButton = P.button(modal.footer, { name = "RetryAgent", text = "Try again", variant = "primary", size = "sm", layoutOrder = 2,
			onClick = function() if record then send(record.currentTask or record.task) end end })
		local stopButton = P.button(modal.footer, { name = "StopAgent", text = "Stop", variant = "danger", size = "sm", layoutOrder = 3,
			onClick = function() if record then toastStop(record.id) end end })

		function monitor.tick()
			if not record or modal.closed then return end
			local elapsed = M.elapsed(record)
			setText(clockLabel, elapsed >= 1000 and util.formatDuration(elapsed) or "")
		end

		local function paintSteps()
			local entries, kept = record.activity or {}, {}
			local calls = M.counts(record)
			setText(activityHint, #entries == 0 and (M.isLive(record) and "Tool calls appear here as they start." or "It used no tools in this run.")
				or calls > #entries and ("Showing the latest " .. tostring(#entries) .. " calls; earlier calls are omitted.") or "")
			activityHint.Visible = activityHint.Text ~= ""
			for index, item in ipairs(entries) do
				local key = item.index
				kept[key] = true
				local row = rows[key]
				if not row then
					-- The same row as a step in the chat, read from the register's record.
					local step = { kind = "tool", name = item.name, words = labels.describe(item.name) }
					row = steps.row(callList, step, callRoom)
					row.step, row.root.Name = step, "Call_" .. tostring(key)
					rows[key] = row
				end
				local step, ended = row.step, item.done or item.interrupted
				local said = util.trim((tostring(ended and item.summary or item.progress or ""):gsub("%s+", " ")))
				step.live, step.version, step.progress, step.brief = not ended, ended and 1 or 0, said, said
				step.took = item.ms and item.ms >= 1000 and util.formatDuration(item.ms) or nil
				step.result = ended and { ok = item.ok == true and not item.interrupted, error = item.interrupted and "aborted" or nil, text = said } or nil
				row.place(index, index == 1, index == #entries)
				row.paint()
			end
			for key, row in pairs(rows) do
				if not kept[key] then row.root:Destroy(); rows[key] = nil end
			end
		end

		local function paintProgress(live)
			local lines, active = {}, 0
			for _, item in ipairs(record.activity or {}) do
				if not item.done then
					active = active + 1
					if #lines < 4 then
						lines[#lines + 1] = labels.describe(item.name).active
							.. (item.progress and (": " .. util.ellipsis(item.progress, 220)) or "")
					end
				end
			end
			if active > #lines then lines[#lines + 1] = "and " .. tostring(active - #lines) .. " more" end
			setText(work, table.concat(lines, "\n"))
			now.Visible = #lines > 0
			local preview = record.preview
			local writing = preview and preview.text ~= ""
			local thinking = preview and preview.reasoning ~= ""
			local latest = writing and preview.text or record.latestText
			local reasoning = thinking and preview.reasoning or record.latestReasoning
			local excerpt = record.textExcerpt
			if writing then excerpt = preview.textExcerpt end
			setText(messageTitle, (writing and "Writing now" or "Latest message") .. (excerpt and " (latest excerpt)" or ""))
			setText(messageLabel, latest and markdown.plain(latest) or "No message delivered yet.")
			messageLabel.TextColor3 = latest and theme.color.text or theme.color.textTertiary
			setText(delivery, preview and preview.limited and "Live preview limit reached; waiting for the full response."
				or record.request and not writing and not latest and "Some providers send text only when the response completes." or "")
			delivery.Visible = delivery.Text ~= ""
			thought.Visible = reasoning ~= nil and reasoning ~= ""
			setText(reasoningLabel, reasoning and markdown.plain(reasoning) or "")
			progress.Visible = live and monitor.section == "overview"
		end

		local function paintReport(live)
			report.Visible = not live and monitor.section == "overview"
			if live then return end
			local said = M.report(record)
			local broken = record.status == "failed"
			problem.Visible, reportBody.Visible = broken, not broken
			if broken then setText(problemText, said ~= "" and said or "It ended without saying why."); return end
			if said == "" then said = "Nothing was reported." end
			if drawnReport ~= said then
				drawnReport = said
				env.require("ui/chat/message").renderBlocks(reportBody, said)
			end
		end

		local paintedLive
		function monitor.update()
			if released or modal.closed then cleanup(); return end
			if subagent.get(record.id) ~= record then modal.close(); return end
			monitor.dirty = false
			local live, position = M.isLive(record), modal.scroll.instance.CanvasPosition
			local overview = monitor.section == "overview"
			paintMark(record)
			setText(headline, M.headline(record))
			local calls, finished = M.counts(record)
			local parts = {}
			if calls > 0 then parts[1] = string.format("%d of %d calls finished", finished, calls) end
			if record.model then parts[#parts + 1] = tostring(record.model) end
			if (record.runs or 1) > 1 then parts[#parts + 1] = "run " .. tostring(record.runs) end
			if #parts == 0 then parts[1] = M.ACCESS[record.preset] or tostring(record.preset) end
			setText(meta, table.concat(parts, SEPARATOR))
			monitor.tick()
			if paintedLive ~= live then
				paintedLive = live
				setText(tabs.buttons.overview.label, live and "Progress" or record.status == "failed" and "Problem" or "Report")
			end
			setText(tabs.buttons.steps.label, calls > 0 and ("Steps (" .. tostring(calls) .. ")") or "Steps")

			paintProgress(live)
			paintReport(live)
			activity.Visible = monitor.section == "steps"
			paintSteps()

			brief.Visible = monitor.section == "brief"
			setText(taskLabel, record.currentTask or record.task)
			setFact("access", M.describeAccess(record.preset))
			setFact("model", record.model and (tostring(record.model) .. (record.provider and (" from " .. tostring(record.provider)) or "")) or nil)
			setFact("limit", record.unlimited and "No time or step limit"
				or record.budget and (util.formatDuration(record.budget * 1000) .. " and " .. util.pluralise(record.turns or 0, "tool round")) or nil)
			setFact("conversation", record.parentTitle)
			setFact("id", tostring(record.id))
			openChat.instance.Visible = record.parent ~= nil and not record.parent.headless and not record.parent.removed

			local resumable = record.session ~= nil
			follow.Visible = overview
			input.shell.Visible, sendButton.instance.Visible = resumable, resumable
			setText(followHint, not resumable and "Its context has been released, so it can no longer be continued."
				or live and "You can write now and send when it finishes." or "It still remembers everything from this work.")
			sendButton.setEnabled(canSend())

			copyButton.instance.Visible = not live and util.trim(tostring(record.report or "")) ~= ""
			retryButton.instance.Visible = not live and resumable and (record.status == "failed" or record.status == "stopped")
			stopButton.instance.Visible = live
			stopButton.setText(record.stopping and "Stopping" or "Stop")
			local enabled = live and not record.stopping
			if stopButton.enabled ~= enabled then stopButton.setEnabled(enabled) end
			modal.scroll.instance.CanvasPosition = position
		end
		monitor.update()
		return monitor
	end

	return M
end
