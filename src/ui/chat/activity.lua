-- The work behind a conversation.
--
-- Every tool call, thought and delegated task is a plain record here. The transcript
-- shows one quiet line for a whole stretch of them, so a long turn costs a single row
-- however many calls it made; ui/chat/steps draws the records once that line is opened.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local icons = env.require("ui/icons")
	local toolLabels = env.require("runtime/tool_labels")
	local support = env.require("runtime/support")
	local M = {}
	local SEPARATOR = "  \194\183  "
	-- A question that got no answer is not "Done", and the rest of its result is
	-- guidance for the model.
	local UNANSWERED = {
		{ prefix = "Nobody answered", state = "No answer", text = "Nobody answered within ten minutes." },
		{ prefix = "The user dismissed", state = "Dismissed", text = "You closed the question without answering." },
	}
	local ANSWER = "The user answered:"

	function M.duration(ms)
		ms = math.max(0, tonumber(ms) or 0)
		return ms >= 1000 and util.formatDuration(ms) or string.format("%dms", ms)
	end
	-- A running clock counts whole seconds.
	local function ticking(ms)
		return ms < 60000 and math.floor(math.max(0, ms) / 1000) .. "s" or util.formatDuration(ms)
	end

	-- How a call ended, as { word, theme colour, a sentence that replaces the result }.
	-- Nothing for a call that simply worked.
	function M.outcome(step)
		local result = step.result
		if not result then return step.live and { "Running", "accent" } or { "Unavailable", "textTertiary", "No result in the stored transcript." } end
		if step.name == "ask_user" and result.ok then
			for _, item in ipairs(UNANSWERED) do
				if util.startsWith(result.text, item.prefix) then return { item.state, "textTertiary", item.text } end
			end
		end
		if result.ok then return nil end
		if result.error == "aborted" or result.status == "aborted" then return { "Stopped", "warn" } end
		if result.error == "timeout" or result.status == "timeout" then return { "Timed out", "danger" } end
		return result.denied and { "Declined", "warn" } or { "Failed", "danger" }
	end
	-- What the reader replied to a question, or nil.
	function M.answer(step)
		local result = step.result
		if step.name ~= "ask_user" or not result or not result.ok or not util.startsWith(result.text, ANSWER) then return nil end
		return util.trim(result.text:sub(#ANSWER + 1))
	end
	-- One line about a delegated task: how far it is, how long it took and what it does now.
	function M.progress(agent)
		local parts = {}
		if agent.calls > 0 then parts[1] = string.format("%d of %s", agent.finished, util.pluralise(agent.calls, "tool")) end
		parts[#parts + 1] = agent.live and ticking(clock.since(agent.startedAt)) or M.duration(agent.ms)
		parts[#parts + 1] = util.ellipsis(agent.status, 160)
		return table.concat(parts, SEPARATOR)
	end

	-- A record stays while it runs, or while the saved history has one of its events.
	local function held(step)
		if step.live or next(step.transcriptIds or {}) then return true end
		if step.agent and held(step.agent) then return true end
		for _, child in ipairs(step.steps or {}) do if held(child) then return true end end
		return false
	end

	function M.new(render)
		local A = {}

		-- What a call works on, as one line: its path, its question, or how its code
		-- starts. Read when it is first shown, which for most of a long history is never.
		local function target(step)
			local arguments = util.decode(step.arguments)
			local code = type(arguments) == "table" and (arguments.code or arguments.source or arguments.script)
			if type(code) ~= "string" then code = nil end
			step.target = util.trim(util.ellipsis(code or render.summarise(arguments, step.arguments), 160))
			return step.target
		end
		function A.target(step) return step.target or target(step) end

		-- Words in the transcript, flush with the reply around them. Finished work has no
		-- box: an outline around "Ran a script" outweighed the answer after it. Work in
		-- progress, and a line under the pointer, sit on a quiet fill that reaches a
		-- little past the text on both sides, so nothing moves when it comes and goes.
		local function line(parent, props)
			local height = math.max(theme.text.small.height + theme.space.sm, responsive.minTarget())
			local holder = P.frame(parent, { name = props.name, size = UDim2.new(1, 0, 0, height), layoutOrder = props.order })
			local button = Instance.new("TextButton", holder)
			button.Name, button.Text, button.AutoButtonColor = props.button, "", false
			button.BackgroundTransparency, button.BorderSizePixel = 1, 0
			button.BackgroundColor3 = theme.color.surfaceRaised
			local reach = theme.space.sm
			button.Position, button.Size = UDim2.fromOffset(-reach, 0), UDim2.new(1, reach * 2, 1, 0)
			P.corner(button, theme.radius.md)
			local outline = P.stroke(button, theme.color.accent)
			outline.Transparency = 1
			local row = P.row(button, { name = props.row or "Line", size = UDim2.fromScale(1, 1), gap = theme.space.sm, padding = { x = reach } })
			local size = theme.size.icon
			local slot = P.frame(row, { name = "Lead", size = UDim2.fromOffset(size, size), visible = false, layoutOrder = 1 })
			local function label(name, order, role, color, flex)
				return P.text(row, { name = name, text = "", role = role, color = color, auto = "X", truncate = flex ~= nil, flex = flex,
					size = UDim2.new(0, 0, 1, 0), layoutOrder = order })
			end
			local head = { root = holder, button = button,
				-- A long target gives way; what follows it never loses its last word.
				label = label("RunSummary", 2, "small", theme.color.textSecondary, "Shrink"),
				target = label("RunTarget", 3, "monoSmall", theme.color.textTertiary, "Shrink"),
				state = label("RunState", 4, "caption", theme.color.textTertiary),
				failures = label("RunFailures", 5, "caption", theme.color.danger) }
			head.target.Visible, head.state.Visible, head.failures.Visible = false, false, false
			local caret = P.frame(row, { name = "Caret", size = UDim2.fromOffset(size, size), visible = false, layoutOrder = 6 })
			icons.chevron(caret, size, theme.color.textTertiary, "right")
			local hovered, open, live = false, false, false
			local function paint()
				local lit = open and hovered
				P.animate(head.label, "hover", { TextColor3 = (lit or live) and theme.color.text or theme.color.textSecondary })
				P.animate(button, "hover", { BackgroundColor3 = lit and theme.color.surfaceHover or theme.color.surfaceRaised,
					BackgroundTransparency = (lit or live) and 0 or 1 })
			end
			function head.setLive(value)
				if live == value then return end
				live = value; paint()
			end
			button.MouseEnter:Connect(function() hovered = true; paint() end)
			button.MouseLeave:Connect(function() hovered = false; paint() end)
			button.SelectionGained:Connect(function() outline.Transparency = 0 end)
			button.SelectionLost:Connect(function() outline.Transparency = 1 end)
			button.Activated:Connect(function() if open then props.onClick() end end)
			-- A line with nothing behind it takes no taps and shows no arrow.
			function head.setOpenable(value)
				open = value
				button.Active, button.Selectable, caret.Visible = value, value, value
				if hovered then paint() end
			end
			local shown
			function head.lead(icon)
				if shown == icon then return end
				shown = icon
				for _, child in ipairs(slot:GetChildren()) do child:Destroy() end
				slot.Visible = icon ~= nil
				if icon == "working" then C.workingMark(slot, { diameter = size })
				elseif icon then icons.draw(icon, slot, size, theme.color.textTertiary) end
			end
			-- An empty word leaves the row, or its gap would push the arrow away.
			function head.set(property, value)
				if property ~= "target" then value = language.text(value) end
				if head[property].Text ~= value then head[property].Text = value end
				head[property].Visible = value ~= ""
				-- Beside a target the verb keeps its full width; alone, it is what gives way.
				if property == "target" then
					head.label:FindFirstChildOfClass("UIFlexItem").FlexMode = value ~= "" and Enum.UIFlexMode.None or Enum.UIFlexMode.Shrink
				end
			end
			head.setOpenable(false)
			return head
		end

		function A.toolRun(parent, order, startedAt)
			local run = { steps = {}, ids = {}, calls = 0, failures = 0, trimmed = false, target = A.target }
			local head = line(parent, { name = "ToolRun", button = "RunHeader", order = order,
				onClick = function() env.require("ui/chat/steps").open(run) end })
			run.root = head.root
			local started, finished, status, stopped = tonumber(startedAt) or clock.ms(), nil, nil, false
			local groups, active, paused, stop = {}, {}, false, nil

			function run.isLive() return not finished and (status ~= nil or #active > 0) end
			-- The settled words for this work, which are also the heading of its steps.
			function run.title()
				local summary, icon = toolLabels.summary(groups)
				if summary ~= "" then return summary, icon end
				if run.isLive() then return "Working" end
				local thought = false
				for _, step in ipairs(run.steps) do if step.kind == "thought" then thought = true; break end end
				local ms = (finished or clock.ms()) - started
				return language.format(stopped and "Stopped after %s" or thought and "Thought for %s" or "Worked for %s",
					ms >= 1000 and M.duration(ms) or language.text("a moment")), thought and "spark" or nil
			end
			local function paint()
				local live = run.isLive()
				local current, detail, works = live and active[#active], "", ""
				local title, icon = run.title()
				if current then
					title, works = current.words.active, (A.target(current):gsub("%s+", " "))
					if #active > 1 then detail = #active .. " running" end
				elseif live and next(groups) then detail = status
				elseif live then title = status end
				if live then
					local elapsed = clock.ms() - started
					if elapsed >= 1000 then detail = detail .. (detail ~= "" and SEPARATOR or "") .. ticking(elapsed) end
				end
				-- Settled work says how long it took, when that was long enough to notice.
				if finished and next(groups) and finished - started >= 1000 then detail = M.duration(finished - started) end
				head.set("label", title); head.set("target", works); head.set("state", detail)
				head.setLive(live and not paused)
				head.set("failures", run.failures > 0 and run.failures .. " failed" or "")
				head.lead(live and not paused and "working" or icon)
				if live and not paused then stop = stop or clock.interval(1, paint)
				elseif stop then stop(); stop = nil end
			end
			-- History is read in one go: its lines are drawn when they are complete.
			local function repaint() if not paused then paint() end end
			local function touch(step)
				while step do
					step.version = step.version + 1
					step = step.parent
				end
				if run.observer then run.observer() end
			end
			local function add(step, parentStep)
				step.run, step.root, step.version, step.parent = run, run.root, 0, parentStep
				step.list = parentStep and parentStep.steps or run.steps
				step.list[#step.list + 1] = step
				if #run.steps == 1 then head.setOpenable(true) end
				touch(step)
				return step
			end
			local function call(event, parentStep)
				local step = { kind = "tool", live = true, name = tostring(event.name or "tool"), words = toolLabels.describe(event.name),
					arguments = tostring(event.arguments or "") }
				return add(step, parentStep)
			end
			local function settle(step, event, ok)
				local text = tostring(event.summary or event.text or "")
				step.live, step.result = false, { ok = ok, text = ok and text or support.plain(text), ms = event.ms,
					error = event.error, denied = event.denied, truncated = event.truncated,
					status = type(event.data) == "table" and event.data.status or nil }
				touch(step)
			end
			local function rest(step)
				for index, item in ipairs(active) do if item == step then table.remove(active, index); break end end
				-- The status still names the calls that just ended.
				if #active == 0 and status then status = "Working" end
			end
			local function count(step)
				local group = step.words.group
				groups[group] = (groups[group] or 0) + 1
			end

			function run.call(event)
				local step = call(event)
				run.calls, finished, stopped = run.calls + 1, nil, false
				active[#active + 1] = step
				count(step); repaint()
				return step
			end
			function run.finish(step, event)
				if step.result then return end
				local ok = event.kind ~= "tool:error" and event.ok ~= false
				settle(step, event, ok)
				if not ok then run.failures = run.failures + 1 end
				rest(step); repaint()
			end
			function run.progress(step, value)
				step.progress = util.ellipsis(value, 160); touch(step)
			end
			-- The stored history holds no end for this step.
			function run.stale(step)
				local function close(item)
					if item.live and item.kind == "agent" then
						item.ms, item.status = clock.since(item.startedAt), "No report in the stored transcript."
					end
					item.live = false
					for _, child in ipairs(item.steps or {}) do close(child) end
				end
				close(step); touch(step)
				rest(step); repaint()
			end
			function run.think()
				local step = add({ kind = "thought", text = "", truncated = false })
				repaint()
				return step
			end
			function run.setThought(step, value, truncated)
				if step.text == value and step.truncated == truncated then return end
				step.text, step.truncated = value, truncated
				touch(step)
			end
			function run.note(tone, value) return add({ kind = "notice", tone = tone, text = value }) end

			-- A delegated task: nested in the call that started it, or a step of its own.
			function run.delegate(event, host)
				local agent = { kind = "agent", live = true, steps = {}, calls = 0, finished = 0, failures = 0, status = "Starting",
					words = toolLabels.describe(event.followUp and "agent_followup" or "dispatch_agent"),
					target = util.ellipsis(event.label or "Delegated task", 160), task = util.trim(tostring(event.task or "")),
					startedAt = tonumber(event.startedAt or event.at) or clock.ms() }
				local calls = {}
				if host then
					agent.run, agent.root, agent.version, agent.parent = run, run.root, 0, host
					host.agent = agent; touch(agent)
				else add(agent); count(agent); repaint() end
				local function say(value) agent.status = value; touch(agent) end
				function agent.update(value)
					value = util.trim(tostring(value or ""))
					if value ~= "" and value ~= "Ready" then say(value) end
				end
				function agent.say(value)
					value = util.trim(tostring(value or ""))
					if value == "" then return nil end
					agent.status = value
					return add({ kind = "text", text = value }, agent)
				end
				function agent.call(item)
					local id = tostring(item.callId or agent.calls + 1)
					if calls[id] then return calls[id] end
					agent.calls = math.max(agent.calls + 1, tonumber(item.index) or 0)
					calls[id] = call(item, agent)
					say(calls[id].words.active)
					return calls[id]
				end
				function agent.finish(item)
					local step = calls[tostring(item.callId or "")]
					if step and step.result then return step end
					agent.finished = math.max(agent.finished + 1, tonumber(item.finishedCalls) or 0)
					if item.ok == false then agent.failures = agent.failures + 1 end
					local words = step and step.words or toolLabels.describe(item.name)
					agent.status = item.ok == false and words.active .. " failed" or words.done
					if step then settle(step, item, item.ok ~= false) else touch(agent) end
					return step
				end
				function agent.report(item)
					agent.calls = math.max(agent.calls, tonumber(item.calls) or 0)
					agent.finished = math.max(agent.finished, tonumber(item.finishedCalls) or 0)
					agent.live, agent.ms = false, tonumber(item.ms) or clock.since(agent.startedAt)
					agent.ok, agent.aborted, agent.text = item.ok ~= false, item.aborted == true, util.trim(tostring(item.text or ""))
					for _, child in ipairs(agent.steps) do child.live = false end
					say(agent.aborted and "Stopped before it finished" or not agent.ok and "Task failed"
						or agent.failures > 0 and "Reported back, " .. agent.failures .. " failed" or "Reported back")
					if not host and not agent.ok then run.failures = run.failures + 1; repaint() end
				end
				return agent
			end

			-- Takes a step out: at once, or only when nothing in the history needs it.
			function run.drop(step)
				if not step.list then return end
				for index, item in ipairs(step.list) do if item == step then table.remove(step.list, index); break end end
				step.list = nil
				if #run.steps == 0 then head.setOpenable(false) end
				touch(step)
			end
			function run.release(step)
				while step and not held(step) do
					if step.list then (step.parent or run).trimmed = true; run.drop(step) end
					step = step.parent
				end
			end

			function run.set(value)
				status, finished, stopped = tostring(value or "Working"), nil, false
				repaint()
			end
			function run.complete(at, wasStopped)
				finished, stopped, status, paused = tonumber(at) or clock.ms(), wasStopped == true, nil, false
				paint(); touch()
			end
			-- A hidden conversation keeps its lines but runs no clocks for them.
			function run.pause() paused = true; paint() end
			function run.resume() paused = false; paint() end
			head.root.Destroying:Connect(function() paused = true; if stop then stop(); stop = nil end end)
			return run
		end

		-- The standing sign of delegated work; opening it leads to the tasks themselves.
		function A.tasks(parent, order, onOpen)
			local head = line(parent, { name = "RunningTasks", button = "OpenTasks", order = order, onClick = onOpen })
			head.setOpenable(onOpen ~= nil)
			head.lead("bot")
			return { root = head.root, set = function(count) head.set("label", util.pluralise(count, "running task")) end }
		end

		-- What the agent is doing before it has any work to show. A label that moves and a
		-- clock that counts up separate "thinking" from "hung".
		function A.working(parent, order, startedAt)
			local head = line(parent, { name = "Working", button = "WorkingButton", row = "WorkingStatus", order = order })
			local started = tonumber(startedAt) or clock.ms()
			head.lead("working"); head.set("label", "Thinking")
			local stop = clock.interval(1, function()
				local waited = clock.since(started)
				if waited >= 1000 then head.set("state", ticking(waited)) end
			end)
			head.root.Destroying:Connect(stop)
			return { root = head.root, label = head.label, set = function(value) head.set("label", tostring(value)) end }
		end
		return A
	end
	return M
end
