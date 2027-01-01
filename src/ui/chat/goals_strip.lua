-- The focused objective, above the conversation that is working on it.
--
-- One line says how far the plan is and what is being done now; the line under it has one
-- piece per task. Selecting it opens the board. It is hidden while there is no open plan.
return function(env)
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local icons = env.require("ui/icons")
	local P = env.require("ui/primitives")
	local goals = env.require("runtime/micro_goals")
	local M = {}
	local COLOURS = { done = "success", active = "accent", blocked = "warn", pending = "surfaceActive" }

	-- A task's state as a mark: a tick when done, a filled dot while it is being worked on,
	-- a bar when blocked and an empty ring while it waits.
	function M.mark(parent, status)
		local centre, middle = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		if status == "done" or status == "blocked" then
			local slot = P.frame(parent, { name = "Mark", size = UDim2.fromOffset(theme.size.icon, theme.size.icon), anchor = centre, position = middle })
			icons.draw(status == "done" and "check" or "minus", slot, theme.size.icon, theme.color[COLOURS[status]])
			return slot
		end
		local ring = P.frame(parent, { name = "Mark", size = UDim2.fromOffset(theme.size.icon - theme.space.xxs, theme.size.icon - theme.space.xxs),
			anchor = centre, position = middle, radius = theme.radius.pill, bg = status == "active" and theme.color.accent or nil })
		P.stroke(ring, status == "active" and theme.color.accent or theme.color.textTertiary)
		return ring
	end

	-- One piece per task in plan order, so the bar shows where the work stands and not
	-- only how much of it is over.
	function M.track(parent, props)
		local root = P.row(parent, { name = props.name or "GoalTrack", size = UDim2.new(1, 0, 0, theme.size.track),
			gap = theme.space.hair, layoutOrder = props.layoutOrder, position = props.position })
		local handle, pieces = { root = root }, {}
		function handle.set(tasks)
			for index, task in ipairs(tasks) do
				local piece = pieces[index]
				local colour = theme.color[COLOURS[task.status] or "surfaceActive"]
				if not piece then
					piece = P.frame(root, { name = "GoalSegment_" .. index, size = UDim2.new(0, 0, 1, 0), flex = "Fill",
						bg = colour, radius = theme.radius.pill, layoutOrder = index })
					pieces[index] = piece
				else P.animate(piece, "hover", { BackgroundColor3 = colour }) end
			end
			for index = #pieces, #tasks + 1, -1 do pieces[index]:Destroy(); pieces[index] = nil end
		end
		return handle
	end

	function M.new(parent, props)
		props = props or {}
		local shell = P.column(parent, { name = "GoalsStrip", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = 0,
			bg = theme.color.canvas, visible = false, clip = true })
		local height = math.max(theme.size.control, responsive.minTarget())
		local open = P.rowButton(shell, { name = "GoalsStripOpen", height = height, radius = theme.radius.none, gap = theme.space.xs,
			padding = { x = theme.space.page }, layoutOrder = 1, onClick = function() if props.onOpen then props.onOpen() end end })
		local slot = P.frame(open.row, { size = UDim2.fromOffset(theme.size.icon, theme.size.icon), layoutOrder = 1 })
		icons.draw("target", slot, theme.size.icon, theme.color.accent)
		local count = P.text(open.row, { name = "GoalsStripCount", text = "", role = "label", auto = "X", layoutOrder = 2 })
		local now = P.text(open.row, { name = "GoalsStripNow", text = "", role = "label", color = theme.color.textSecondary,
			truncate = true, size = UDim2.new(0, 0, 1, 0), flex = "Fill", layoutOrder = 3 })
		local handle = { shell = shell, session = nil }
		local go = P.button(open.row, { name = "GoalsStripGo", text = "Keep going", variant = "ghost", size = "sm", layoutOrder = 4,
			onClick = function()
				if not handle.session then return end
				local sent, why = handle.session.workOnGoals()
				if not sent then env.require("ui/overlay").toast(tostring(why), "warn", 3) end
			end })
		local holder = P.column(shell, { name = "GoalsStripProgress", size = UDim2.new(1, 0, 0, theme.size.track + theme.space.sm),
			padding = { x = theme.space.page }, layoutOrder = 2 })
		local track = M.track(holder, { name = "GoalsStripTrack" })
		P.frame(shell, { name = "Rule", size = UDim2.new(1, 0, 0, theme.stroke.hair), bg = theme.color.borderSubtle, layoutOrder = 3 })
		local function paint()
			local session = handle.session
			local value = session and not session.removed and session.goalsSnapshot and session.goalsSnapshot()
			local standing = value and goals.progress(value)
			shell.Visible = standing ~= nil and standing.status ~= "complete"
			if not shell.Visible then return end
			local total = standing.total
			count.Text = total > 0 and string.format("%d/%d", standing.done, total) or "Objective"
			local stuck = total > 0 and standing.done < total and not standing.current and not standing.next
			now.Text = standing.status == "paused" and "Paused: " .. standing.objective
				or standing.current and standing.current.text
				or total > 0 and standing.done == total and "Every task is done. Review and complete the objective."
				or stuck and "Blocked: " .. standing.objective
				or standing.next and "Next: " .. standing.next.text or standing.objective
			now.TextColor3 = standing.current and theme.color.text or theme.color.textSecondary
			holder.Visible = total > 0
			if total > 0 then track.set(value.tasks) end
			go.instance.Visible = standing.status == "active" and not session.busy and not stuck and not (total > 0 and standing.done == total)
			go.setText(total == 0 and "Plan it" or standing.done == 0 and not standing.current and "Start" or "Keep going")
		end
		local release
		function handle.attach(session)
			if release then release(); release = nil end
			handle.session = session
			if session and session.events then
				release = session.events:connect(function(event)
					if event.kind == "goals:changed" or event.kind == "cleared" or event.kind == "turn:start" or event.kind == "turn:end"
						or event.kind == "status" and event.text == "Ready" then
						env.require("runtime/clock").delay(0, function() if shell.Parent and handle.session == session then paint() end end)
					end
				end)
			end
			paint()
		end
		local function cleanup() if release then release(); release = nil end end
		shell.Destroying:Connect(cleanup)
		function handle.destroy() cleanup(); pcall(function() shell:Destroy() end) end
		handle.attach(props.session)
		return handle
	end
	return M
end
