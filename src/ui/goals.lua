-- A native planning board. All mutations go through the owning session facade.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local dispose = env.require("runtime/dispose")
	local goals = env.require("runtime/micro_goals")
	local sessions = env.require("agent/session")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local icons = env.require("ui/icons")
	local overlay = env.require("ui/overlay")
	local strip = env.require("ui/chat/goals_strip")
	local drafts = setmetatable({}, { __mode = "k" })
	local opened, unloaded
	local statusNames = { active = "In progress", paused = "Paused", complete = "Complete",
		pending = "Pending", blocked = "Blocked", done = "Done" }
	local statusTones = { active = "accent", paused = "warn", complete = "good", blocked = "warn", done = "good" }
	local M = {}
	function M.hasDrafts()
		if unloaded then return false end
		for session, draft in pairs(drafts) do
			if not session.removed and draft.dirty then return true end
		end
		return false
	end
	local function label(parent, name, text, order, role)
		return P.text(parent, { name = name, text = text or "", role = role or "small", wrap = true,
			auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
	end
	local function statusLabel(parent, order)
		return P.text(parent, { name = "GoalStatus", text = "", role = "small", auto = "X", layoutOrder = order })
	end
	local function setStatus(text, status)
		text.Text = statusNames[status]
		text.TextColor3 = statusTones[status] and theme.toneColor(statusTones[status]) or theme.color.textSecondary
	end
	local function showAction(button, visible)
		button.instance.Visible = visible
		button.setEnabled(visible)
	end
	local function sameForm(a, b) return a and b and a.kind == b.kind and a.taskId == b.taskId end
	local function taskById(value, taskId)
		for _, task in ipairs(value and value.tasks or {}) do if task.id == taskId then return task end end
	end
	local function base(value) return value and { id = value.id, revision = value.revision } or {} end
	local function readable(value)
		if not value then return "No objective is present." end
		local lines = { value.objective, value.status .. " · revision " .. tostring(value.revision) }
		for _, task in ipairs(value.tasks) do
			lines[#lines + 1] = "\n" .. task.text .. " [" .. task.status .. "]\nID: " .. task.id
			lines[#lines + 1] = "Complete when: " .. task.criterion
			if #task.dependsOn > 0 then lines[#lines + 1] = "Prerequisites: " .. table.concat(task.dependsOn, ", ") end
			if task.evidence then lines[#lines + 1] = "Evidence: " .. task.evidence end
			if task.blocker then lines[#lines + 1] = "Blocker: " .. task.blocker end
		end
		return table.concat(lines, "\n")
	end
	local DEFAULT_CRITERION = "It is finished and the result has been checked."
	-- "task | how you know it is done" on each line, with list marks a paste may bring.
	function M.parseLines(text)
		local out = {}
		for _, line in ipairs(util.lines(text)) do
			local clean = util.trim(line:gsub("^%s*[%-%*]%s*", ""):gsub("^%s*•%s*", ""):gsub("^%s*%[[ xX]%]%s*", ""):gsub("^%s*%d+[%.%)]%s+", ""))
			if clean ~= "" then
				local name, criterion = clean:match("^(.-)%s*|%s*(.+)$")
				out[#out + 1] = { text = util.trim(name or (clean:gsub("%s*|%s*$", ""))), criterion = criterion or DEFAULT_CRITERION }
			end
		end
		return out
	end
	function M.open(session)
		session = session or sessions.current()
		if unloaded or not session or session.removed or not session.goalsSnapshot then return nil end
		if opened and not opened.closed then opened.close() end
		local closed, pending, editor, review, modal = false, false, nil, nil, nil
		local unsubscribes, entries = {}, {}
		local current
		local function cleanup()
			if closed then return end
			closed = true
			if review and not review.closed then review.close() end
			if editor and not editor.closed then editor.close() end
			for _, unsubscribe in ipairs(unsubscribes) do unsubscribe() end
			if session.removed or unloaded then drafts[session] = nil end
		end
		modal = overlay.modal({ title = "Micro-goals", width = theme.size.providerPicker,
			scroll = true, fitContent = true, onClose = cleanup })
		if not modal then return nil end
		opened = modal; modal.card.Name = "MicroGoals"
		local overview = P.column(modal.content, { name = "GoalsOverview", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			layoutOrder = 1, gap = theme.space.sm, padding = { bottom = theme.space.sm } })
		local conversation = label(overview, "GoalsConversation", "", 1, "caption")
		conversation.TextColor3 = theme.color.textTertiary
		local title = label(overview, "GoalsObjective", "", 2, "title")
		local facts = P.row(overview, { name = "GoalsFacts", auto = "Y", wrap = true, alignY = "Center",
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 3 })
		local statusText = statusLabel(facts, 1)
		local progressText = P.text(facts, { name = "GoalsProgressText", role = "small", auto = "X",
			color = theme.color.textSecondary, layoutOrder = 2 })
		local track = strip.track(overview, { name = "GoalsProgress", layoutOrder = 4 })
		local summary = label(overview, "GoalsSummary", "", 5)
		summary.TextColor3 = theme.color.textSecondary
		local actions = P.row(overview, { name = "GoalsActions", auto = "Y", wrap = true,
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 6 })
		local notice = label(modal.content, "GoalsNotice", "", 2, "small")
		notice.TextColor3, notice.Visible = theme.color.warn, false
		local rows = P.column(modal.content, { name = "MicroGoalTasks", auto = "Y", gap = theme.space.sm,
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 3 })
		-- One line is enough to note a step; its finish condition can be written later.
		local quickRow = P.row(modal.content, { name = "GoalQuickAdd", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.xs, alignY = "Center", layoutOrder = 4 })
		local refresh, openForm
		local function report(why)
			if not closed then notice.Text, notice.Visible = tostring(why), true end
		end
		local function apply(args, observed)
			if closed or session.removed then return nil, "The planning board is closed" end
			args = util.copy(args)
			if observed and observed.id then args.expected_id, args.expected_revision = observed.id, observed.revision end
			local value, why = session.updateGoals(args)
			if value == nil then report(why); return nil, why end
			if not closed then notice.Text, notice.Visible = "", false end
			return value
		end
		local function schedule()
			if closed or pending then return end
			pending = true
			clock.delay(0, function() pending = false; if not closed then refresh() end end)
		end
		local function formValues(draft, value)
			local task = taskById(value, draft.taskId)
			if draft.kind == "start" then return { objective = "" } end
			if draft.kind == "objective" then return { objective = value and value.objective or "" } end
			if draft.kind == "bulk" then return { lines = "" } end
			if draft.kind == "task" then
				return { text = task and task.text or "", criterion = task and task.criterion or "",
					dependencies = task and table.concat(task.dependsOn, ", ") or "" }
			end
			return { result = task and (draft.kind == "evidence" and task.evidence or task.blocker) or "" }
		end
		openForm = function(descriptor, recover)
			if closed then return end
			if editor and not editor.closed then editor.close() end
			local saved = drafts[session]
			if saved and saved.dirty and not sameForm(saved, descriptor) and not recover then
				report("Resume or discard the unfinished form before opening another one."); return
			end
			local value = session.goalsSnapshot()
			local draft = recover and saved or sameForm(saved, descriptor) and saved or {
				kind = descriptor.kind, taskId = descriptor.taskId, base = base(value), values = formValues(descriptor, value), dirty = false }
			if not draft then return end
			drafts[session] = draft
			local fields, fieldLimits, savedForm, form, feedback = {}, {}, false, nil, nil
			local syncChoices
			local function retain()
				if savedForm or session.removed or unloaded then drafts[session] = nil; return end
				for key, field in pairs(fields) do
					local value = field.get()
					if #value <= fieldLimits[key] and util.validUtf8(value) and not value:find("%z") then draft.values[key] = value end
				end
				if draft.dirty then drafts[session] = draft else drafts[session] = nil end
			end
			local function closeForm()
				retain()
				if review and not review.closed then review.close() end
				schedule()
			end
			local formTitle = draft.kind == "start" and "Start objective" or draft.kind == "objective" and "Edit objective"
				or draft.kind == "bulk" and "Add several tasks"
				or draft.kind == "task" and (draft.taskId and "Edit micro-goal" or "Add micro-goal")
				or draft.kind == "evidence" and "Record completion evidence" or "Record blocker"
			local task = taskById(value, draft.taskId)
			form = overlay.modal({ title = formTitle, description = task and util.ellipsis(task.text, 120) or nil,
				width = theme.size.modalWide, scroll = true, fitContent = true, onClose = closeForm })
			if not form then return end
			editor = form; form.card.Name = "MicroGoalEditor"
			local order = 0
			local function field(key, caption, multiline, height, limit)
				fieldLimits[key] = limit
				order = order + 1; label(form.content, "GoalFieldLabel_" .. key, caption, order, "caption")
				order = order + 1
				fields[key] = P.field(form.content, { name = "GoalField_" .. key, text = draft.values[key], multiline = multiline,
					height = height, layoutOrder = order, onChange = function(text, control)
						if #text > limit or not util.validUtf8(text) or text:find("%z") then
							if feedback then
								feedback.Text = "This field accepts up to " .. tostring(limit) .. " UTF-8 bytes. The previous text was kept."
								feedback.TextColor3, feedback.Visible = theme.color.warn, true
							end
							control.set(draft.values[key]); return
						end
						if text ~= draft.values[key] then draft.values[key], draft.dirty = text, true end
					end })
			end
			if draft.kind == "start" or draft.kind == "objective" then
				field("objective", "Objective", true, theme.size.promptTextarea, goals.limits.objective)
			elseif draft.kind == "task" then
				field("text", "Task", false, nil, goals.limits.text)
				field("criterion", "What will show this is done?", true, theme.size.control * 3, goals.limits.criterion)
				-- Prerequisites are picked by name. The field underneath keeps the IDs that
				-- are saved, so a recovered draft and a direct choice share one value.
				field("dependencies", "Finish these first (optional)", false, nil, 1024)
				fields.dependencies.shell.Visible = false
				local caption = form.content:FindFirstChild("GoalFieldLabel_dependencies")
				local choices = {}
				local function chosen()
					local found = {}
					for id in fields.dependencies.get():gmatch("[^,%s]+") do found[id] = true end
					return found
				end
				local picker = P.column(form.content, { name = "GoalDependencyChoices", auto = "Y", size = UDim2.new(1, 0, 0, 0),
					gap = theme.space.xs, layoutOrder = order + 1 })
				order = order + 1
				for index, candidate in ipairs(value and value.tasks or {}) do
					if candidate.id ~= draft.taskId then
						local row = P.row(picker, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = index })
						P.text(row, { text = candidate.text, role = "small", wrap = true, auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1 })
						local toggle = C.switch(row, { name = "GoalDependency_" .. candidate.id, value = chosen()[candidate.id] == true, onChange = function(on)
							local picked, list = chosen(), {}
							picked[candidate.id] = on or nil
							for _, item in ipairs(value.tasks) do if picked[item.id] then list[#list + 1] = item.id end end
							fields.dependencies.set(table.concat(list, ", "))
							draft.values.dependencies, draft.dirty = fields.dependencies.get(), true
						end })
						toggle.instance.LayoutOrder = 2
						choices[candidate.id] = toggle
					end
				end
				caption.Visible = next(choices) ~= nil
				picker.Visible = caption.Visible
				syncChoices = function() local picked = chosen(); for id, toggle in pairs(choices) do toggle.set(picked[id] == true, true) end end
			elseif draft.kind == "bulk" then
				field("lines", "One task on each line. Add a finish condition after a vertical bar.", true, theme.size.control * 5, 12000)
				fields.lines.instance.PlaceholderText = "Find the shop remote | Its exact path is written down\nTest buying one item"
			else
				field("result", draft.kind == "evidence" and "Observed result" or "Observed blocker", true,
					theme.size.promptTextarea, draft.kind == "evidence" and goals.limits.evidence or goals.limits.blocker)
			end
			order = order + 1
			local revising = draft.kind == "objective" or draft.kind == "task" and draft.taskId ~= nil
			feedback = label(form.content, "GoalEditorNotice", revising and "Changing the definition can reopen completed tasks." or "", order, "caption")
			feedback.TextColor3, feedback.Visible = theme.color.textSecondary, revising
			local function showCurrent()
				if form.closed then return end
				local latest = session.goalsSnapshot()
				if review and not review.closed then review.close() end
				review = overlay.modal({ title = "Review current plan", width = theme.size.modalWide, scroll = true, fitContent = true,
					description = "Inspect the current record before keeping your draft against its revision." })
				if not review then return end
				local reviewing = review
				label(review.content, "GoalCurrentRecord", readable(latest), 1)
				P.button(review.footer, { text = "Close", variant = "ghost", size = "sm", onClick = reviewing.close })
				P.button(review.footer, { name = "KeepGoalDraft", text = "Keep draft", variant = "primary", size = "sm", layoutOrder = 3,
					onClick = function()
						if form.closed then reviewing.close(); return end
						draft.base = base(latest)
						feedback.Text = "Draft kept against the reviewed plan. Save rechecks that revision."
						feedback.TextColor3, feedback.Visible = theme.color.textSecondary, true
						reviewing.close()
					end })
				P.button(review.footer, { name = "UseCurrentGoal", text = "Use current", variant = "secondary", size = "sm", layoutOrder = 2,
					onClick = function()
						if form.closed then reviewing.close(); return end
						draft.values, draft.base = formValues(draft, latest), base(latest)
						for key, control in pairs(fields) do control.set(draft.values[key]) end
						if syncChoices then syncChoices() end
						draft.dirty = false
						feedback.Text = "Current fields loaded. Select Save to confirm."
						feedback.TextColor3, feedback.Visible = theme.color.textSecondary, true
						reviewing.close()
					end })
			end
			P.button(form.footer, { name = "CloseGoalEditor", text = "Close", variant = "ghost", size = "sm", onClick = form.close })
			P.button(form.footer, { name = "ReviewGoalCurrent", text = "Review current", variant = "secondary", size = "sm", layoutOrder = 2, onClick = showCurrent })
			P.button(form.footer, { name = "SaveGoalForm", text = "Save", variant = "primary", size = "sm", layoutOrder = 3,
				onClick = function()
					if form.closed then return end
					local args
					if draft.kind == "start" or draft.kind == "objective" then args = { action = draft.kind, objective = fields.objective.get() }
					elseif draft.kind == "task" then
						local dependencies = {}; for dependency in fields.dependencies.get():gmatch("[^,%s]+") do dependencies[#dependencies + 1] = dependency end
						local task = { text = fields.text.get(), criterion = fields.criterion.get(), depends_on = dependencies }
						if draft.taskId then args = { action = "edit", id = draft.taskId, text = task.text, criterion = task.criterion, depends_on = dependencies }
						else args = { action = "add", task = task } end
					elseif draft.kind == "bulk" then
						args = { action = "add", tasks = M.parseLines(fields.lines.get()) }
						if #args.tasks == 0 then
							feedback.Text, feedback.TextColor3, feedback.Visible = "Write at least one task.", theme.color.warn, true; return
						end
					else
						args = { action = "status", id = draft.taskId, status = draft.kind == "evidence" and "done" or "blocked" }
						args[draft.kind == "evidence" and "evidence" or "blocker"] = fields.result.get()
					end
					local result, why = apply(args, draft.base)
					if result == nil then feedback.Text, feedback.TextColor3, feedback.Visible = tostring(why), theme.color.warn, true
					else savedForm = true; drafts[session] = nil; form.close() end
				end })
			schedule()
		end
		-- Sends an ordinary message about the plan, or about one task, to this conversation.
		local function work(taskId)
			if closed or not current then return end
			local sent, why = session.workOnGoals(taskId)
			if not sent then report(why); return end
			modal.close()
			overlay.toast("UAI is on it. The plan updates as it works.", "info", 3)
		end
		local go = P.button(actions, { name = "WorkOnGoals", text = "Work on goals", variant = "primary", size = "sm", layoutOrder = 1,
			onClick = function() work() end })
		local objective = P.button(actions, { name = "EditGoalsObjective", text = "Start objective", variant = "primary", size = "sm", layoutOrder = 3,
			onClick = function() openForm({ kind = (not current or current.status == "complete") and "start" or "objective" }) end })
		local add = P.button(actions, { name = "AddMicroGoal", text = "Add task", variant = "secondary", size = "sm", layoutOrder = 2,
			onClick = function() openForm({ kind = "task" }) end })
		local pause = P.button(actions, { name = "PauseMicroGoals", text = "Pause", variant = "ghost", size = "sm", layoutOrder = 4,
			onClick = function() if current then apply({ action = current.status == "paused" and "resume" or "pause" }, current) end end })
		local several = P.button(actions, { name = "AddSeveralGoals", text = "Add several", variant = "ghost", size = "sm", layoutOrder = 5,
			onClick = function() openForm({ kind = "bulk" }) end })
		local copyPlan = P.button(actions, { name = "CopyMicroGoals", text = "Copy plan", variant = "ghost", size = "sm", layoutOrder = 6,
			onClick = function()
				if not current then return end
				local ok, why = env.require("runtime/clipboard").write(goals.checklist(current))
				overlay.toast(ok and "Plan copied" or tostring(why), ok and "good" or "warn", 2)
			end })
		local quick
		local function quickAdd()
			if closed or not current then return end
			local tasks = M.parseLines(quick.get())
			if #tasks == 0 then return end
			if apply({ action = "add", tasks = tasks }, current) then quick.set("") end
		end
		quick = P.field(quickRow, { name = "GoalQuickField", placeholder = "Add a task and press Enter", size = UDim2.new(0, 0, 0, math.max(theme.size.control, env.require("ui/responsive").minTarget())),
			flex = "Fill", layoutOrder = 1, onSubmit = quickAdd })
		P.button(quickRow, { name = "GoalQuickSubmit", text = "Add", variant = "secondary", layoutOrder = 2, onClick = quickAdd })
		local resumeForm = P.button(actions, { name = "ResumeGoalForm", text = "Resume form", variant = "secondary", size = "sm", layoutOrder = 7,
			onClick = function() local draft = drafts[session]; if draft then openForm(draft, true) end end })
		local discardForm = P.button(actions, { name = "DiscardGoalForm", text = "Discard form", variant = "ghost", size = "sm", layoutOrder = 8,
			onClick = function() drafts[session] = nil; schedule() end })
		local complete = P.button(modal.footer, { name = "CompleteMicroGoals", text = "Complete objective", variant = "primary", size = "sm", layoutOrder = 3,
			onClick = function() if current then apply({ action = "complete" }, current) end end })
		local clear = P.button(modal.footer, { name = "ClearMicroGoals", text = "Clear plan", variant = "danger", size = "sm", layoutOrder = 2,
			onClick = function()
				local observed = current
				if not observed then return end
				overlay.confirm({ title = "Clear this plan?", description = "Remove this objective and its task evidence. Running tools keep their own lifetime.",
					confirmText = "Clear plan", danger = true, onConfirm = function() apply({ action = "clear" }, observed) end })
			end })
		P.button(modal.footer, { name = "CloseMicroGoals", text = "Close", variant = "ghost", size = "sm", layoutOrder = 1, onClick = modal.close })
		local function makeEntry(task)
			local entry = {}
			-- A task reads as one line of a checklist: its mark, what it is, what shows it is done.
			entry.card = P.row(rows, { name = "MicroGoal_" .. task.id, auto = "Y", size = UDim2.new(1, 0, 0, 0),
				gap = theme.space.sm, alignY = "Top", bg = theme.color.surfaceRaised, radius = theme.radius.lg, padding = theme.space.md })
			entry.stroke = P.stroke(entry.card, theme.color.borderSubtle)
			entry.mark = P.frame(entry.card, { name = "MicroGoalMark", size = UDim2.fromOffset(theme.size.iconLarge, theme.text.bodyStrong.height), layoutOrder = 1 })
			local body = P.column(entry.card, { name = "MicroGoalBody", auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill",
				gap = theme.space.xxs, layoutOrder = 2 })
			local head = P.row(body, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, alignY = "Top", layoutOrder = 1 })
			entry.heading = P.text(head, { name = "MicroGoalHeading", text = "", role = "bodyStrong", wrap = true, auto = "Y",
				size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1 })
			entry.statusText = statusLabel(head, 2)
			entry.criterion = label(body, "MicroGoalCriterion", "", 2)
			entry.criterion.TextColor3 = theme.color.textSecondary
			entry.result = label(body, "MicroGoalResult", "", 3, "caption")
			entry.result.TextColor3 = theme.color.textSecondary
			local buttons = P.row(body, { name = "MicroGoalActions", auto = "Y", wrap = true,
				size = UDim2.new(1, 0, 0, 0), gap = theme.space.xxs, layoutOrder = 4 })
			entry.ask = P.button(buttons, { name = "WorkOnMicroGoal_" .. task.id, text = "Ask UAI to do this", variant = "secondary", size = "sm", layoutOrder = 1,
				onClick = function() work(entry.task.id) end })
			local function details()
				if closed or not current then return end
				if review and not review.closed then review.close() end
				review = overlay.modal({ title = "Micro-goal details", width = theme.size.modalWide, scroll = true, fitContent = true })
				if not review then return end
				local viewing = review
				label(review.content, "FullMicroGoal", readable({ objective = entry.task.text, status = entry.task.status,
					revision = current.revision, tasks = { entry.task } }), 1)
				P.button(review.footer, { text = "Close", variant = "ghost", size = "sm", onClick = viewing.close })
			end
			entry.start = P.button(buttons, { name = "StartMicroGoal_" .. task.id, text = "Start", variant = "ghost", size = "sm", layoutOrder = 2,
				onClick = function() apply({ action = "status", id = entry.task.id,
					status = (entry.task.status == "done" or entry.task.status == "active") and "pending" or "active" }, current) end })
			entry.done = P.button(buttons, { name = "FinishMicroGoal_" .. task.id, text = "Complete", variant = "secondary", size = "sm", layoutOrder = 3,
				onClick = function() openForm({ kind = "evidence", taskId = entry.task.id }) end })
			local function move(direction)
				if not current then return end
				local order = {}; for _, item in ipairs(current.tasks) do order[#order + 1] = item.id end
				local other = entry.index + direction
				if other < 1 or other > #order then return end
				order[entry.index], order[other] = order[other], order[entry.index]
				apply({ action = "reorder", order = order }, current)
			end
			local function remove()
				local observed, taskId = current, entry.task.id
				overlay.confirm({ title = "Remove this task?", description = entry.task.text, confirmText = "Remove", danger = true,
					onConfirm = function() apply({ action = "remove", id = taskId }, observed) end })
			end
			-- What moves the task on is a button; everything else about it is one menu,
			-- so a plan of ten tasks is not a wall of eighty controls.
			P.button(buttons, { name = "MicroGoalMenu_" .. task.id, text = "More", variant = "ghost", size = "sm", trailing = "chevron", layoutOrder = 4,
				onClick = function(button)
					if closed or not current then return end
					local options = { { label = "Edit", value = "edit", icon = "pencil" }, { label = "Details", value = "details", icon = "info" } }
					if current.status == "active" and entry.task.status ~= "done" then
						options[#options + 1] = { label = "Report a blocker", value = "block", icon = "stop" }
					end
					if entry.index > 1 then options[#options + 1] = { label = "Move up", value = "up" } end
					if entry.index < #current.tasks then options[#options + 1] = { label = "Move down", value = "down" } end
					options[#options + 1] = { divider = true }
					options[#options + 1] = { label = "Remove", value = "remove", icon = "trash", tone = "bad" }
					overlay.menu({ target = button.instance, options = options, onSelect = function(value)
						if closed then return end
						if value == "edit" then openForm({ kind = "task", taskId = entry.task.id })
						elseif value == "details" then details()
						elseif value == "block" then openForm({ kind = "blocker", taskId = entry.task.id })
						elseif value == "up" then move(-1)
						elseif value == "down" then move(1)
						elseif value == "remove" then remove() end
					end })
				end })
			return entry
		end
		refresh = function()
			if closed then return end
			current = session.goalsSnapshot()
			local counts = goals.counts(current)
			local standing = goals.progress(current)
			local paused = current ~= nil and current.status == "paused"
			local finished = current ~= nil and current.status == "complete"
			local canAdd = current ~= nil and counts.total < goals.limits.tasks
			local busy = session.busy == true
			conversation.Text = util.ellipsis(session.title, 160)
			title.Text = current and current.objective or "No objective yet"
			facts.Visible, track.root.Visible, rows.Visible = current ~= nil, counts.total > 0, counts.total > 0
			if current then
				setStatus(statusText, current.status)
				progressText.Text = string.format("%d of %d tasks done", counts.done, counts.total)
				track.set(current.tasks)
			end
			local stuck = standing and standing.status == "active" and counts.done < counts.total and not standing.current and not standing.next
			summary.Text = not current and "An objective is what you want finished. Split it into small tasks and UAI works through them, keeping the result of each."
				or paused and "The plan is paused. Running tools continue."
				or busy and "UAI is working in this conversation."
				or counts.total == 0 and "Add the first task, or let UAI break the objective down."
				or stuck and "Every task left is blocked or waiting for a blocked one." or ""
			summary.Visible = summary.Text ~= ""
			objective.setText(not current and "Start objective" or finished and "New objective" or "Edit objective")
			objective.setVariant((not current or finished) and "primary" or "ghost")
			-- Finishing the plan is the one loud action once every task is done.
			local canComplete = current ~= nil and current.status == "active" and counts.total > 0 and counts.done == counts.total
			showAction(add, canAdd)
			showAction(several, canAdd)
			showAction(copyPlan, counts.total > 0)
			showAction(go, current ~= nil and current.status == "active" and not canComplete and not stuck)
			if go.instance.Visible then
				go.setText(busy and "UAI is working" or counts.total == 0 and "Plan it with UAI" or counts.done > 0 and "Keep going" or "Work on goals")
				go.setEnabled(not busy)
			end
			showAction(pause, current ~= nil and not finished)
			pause.setText(paused and "Resume" or "Pause")
			showAction(complete, canComplete)
			showAction(clear, current ~= nil)
			quickRow.Visible = canAdd and not finished
			local draft = drafts[session]
			showAction(resumeForm, draft ~= nil and draft.dirty)
			showAction(discardForm, draft ~= nil and draft.dirty)
			local keep = {}
			for index, task in ipairs(current and current.tasks or {}) do
				local entry = entries[task.id] or makeEntry(task); entries[task.id], keep[task.id] = entry, true
				entry.task, entry.index, entry.card.LayoutOrder = task, index, index
				local waiting = standing.waiting[task.id]
				local now = task.status == "active"
				entry.heading.Text = task.text
				entry.heading.TextColor3 = task.status == "done" and theme.color.textSecondary or theme.color.text
				setStatus(entry.statusText, task.status)
				if task.status == "pending" then entry.statusText.Text = waiting and "Waiting" or "Ready" end
				if entry.shown ~= task.status then
					entry.shown = task.status
					for _, child in ipairs(entry.mark:GetChildren()) do child:Destroy() end
					strip.mark(entry.mark, task.status)
					entry.stroke.Color = now and theme.color.accent or theme.color.borderSubtle
					entry.card.BackgroundColor3 = now and theme.color.accentSurface or theme.color.surfaceRaised
				end
				entry.criterion.Text = "Done when: " .. task.criterion
				entry.criterion.Visible = task.status ~= "done"
				local details = {}
				if waiting then
					local prerequisites = {}
					for _, id in ipairs(waiting) do
						local prerequisite = taskById(current, id)
						prerequisites[#prerequisites + 1] = util.ellipsis(prerequisite and prerequisite.text or id, 60)
					end
					details[#details + 1] = "Waiting for: " .. table.concat(prerequisites, ", ")
				end
				if task.evidence then details[#details + 1] = util.ellipsis(task.evidence, 400) end
				if task.blocker then details[#details + 1] = "Blocked by: " .. task.blocker end
				entry.result.Text = table.concat(details, "\n")
				entry.result.TextColor3 = task.blocker and theme.toneColor("warn") or theme.color.textSecondary
				entry.result.Visible = #details > 0
				local running = current.status == "active"
				local free = counts.active == 0 or now
				entry.start.setText(task.status == "done" and "Reopen" or now and "Return to pending" or task.status == "blocked" and "Resume task" or "Start")
				showAction(entry.ask, running and not busy and free and not waiting and (now or task.status == "pending" and counts.active == 0))
				showAction(entry.start, (running or finished and task.status == "done") and not waiting and (free or task.status == "done"))
				showAction(entry.done, running and now)
			end
			for taskId, entry in pairs(entries) do if not keep[taskId] then entry.card:Destroy(); entries[taskId] = nil end end
		end
		unsubscribes[#unsubscribes + 1] = session.events:connect(function(event) if event.kind == "goals:changed" or event.kind == "cleared" or event.kind == "turn:start" or event.kind == "turn:end" or event.kind == "status" and event.text == "Ready" then schedule() end end)
		unsubscribes[#unsubscribes + 1] = sessions.listChanged:connect(function() if session.removed then modal.close() else schedule() end end)
		refresh()
		return modal
	end
	dispose.add(function()
		unloaded = true
		if opened and not opened.closed then opened.close() end
		drafts = setmetatable({}, { __mode = "k" })
	end, "micro-goal forms")
	return M
end
