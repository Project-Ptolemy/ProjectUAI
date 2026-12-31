-- Reader intent, activity disclosure and incremental replay in the native client.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local Layout = require("chat_layout")
local suite = F.suite("Chat reading")
local check, case = suite.check, suite.case

local function setup()
	local f = F.ui(900, 650)
	local session = f.env.require("agent/session").newThread()
	for index = 1, 15 do
		session.emit("user", { text = "Question " .. index })
		session.emit("assistant:text", { text = "Answer " .. index .. ": " .. string.rep("Readable history. ", 70) })
	end
	local view = f.env.require("ui/chat/view").new(f.host)
	view.attach(session); Layout.settle(f.h, view, 2)
	return f, session, view
end

case("a small upward scroll releases follow and new replies stay below the reader", function()
	local f, session, view = setup()
	local scroll = view.scroll.instance
	local y = scroll.CanvasPosition.Y - 8
	Layout.scroll(f.h, view, y); Layout.settle(f.h, view, 0.3)
	check("eight pixels upward releases follow", not view.pinned and math.abs(scroll.CanvasPosition.Y - y) < 1)
	y = scroll.CanvasPosition.Y
	session.emit("assistant:text", { text = "New reply while reading" })
	Layout.settle(f.h, view, 0.4)
	check("incoming reply does not pull the reader down", not view.pinned and math.abs(scroll.CanvasPosition.Y - y) < 1)
	local latest = f.host:FindFirstChild("Latest", true)
	check("latest reports new unread dialogue", latest.Visible and f.h.textOf(latest):find("1 new message", 1, true) ~= nil)
	f.h.click(latest); Layout.settle(f.h, view, 0.3)
	check("Latest resumes following and clears the indicator", view.pinned and not latest.Visible)
	f.healthy(); view.destroy(); f.close()
end)

case("native tab and minimize round trips reuse content without history replay", function()
	local f, session, view = setup()
	Layout.scroll(f.h, view, 0); Layout.settle(f.h, view, 0.3)
	local first = view.rows[session.log[1].transcriptId]
	local renderer, created = first.handle, view.viewport.created
	local snapshot = session.transcript.snapshot
	local snapshots = 0
	session.transcript.snapshot = function() snapshots = snapshots + 1; return snapshot() end
	for index = 1, 3 do
		view.setVisible(false); f.h.settle(0.2)
		check("hidden content stays ready " .. index, renderer and first.handle == renderer and renderer.root.Parent ~= nil)
		view.setVisible(true)
		check("return is immediately ready without replay slices " .. index, not view.replaying and first.handle == renderer)
		Layout.settle(f.h, view, 0.2)
	end
	check("unchanged history is neither recopied nor redrawn", snapshots == 0 and view.viewport.created == created)
	f.healthy(); view.destroy(); f.close()
end)

case("a live preview survives hiding and catches up in its original renderer", function()
	local f, session, view = setup()
	session.busy = true
	session.emit("request:start", { provider = "Fixture", model = "model" })
	session.emit("assistant:preview", { streamId = "live", text = "Already readable" })
	Layout.settle(f.h, view, 0.3)
	local preview, renderer = view.preview.textHandle, view.preview.textHandle.handle
	view.setVisible(false)
	session.emit("assistant:preview", { streamId = "live", text = "Already readable with a new sentence" })
	f.h.settle(0.2)
	check("hiding preserves the preview's text tree", view.preview.textHandle == preview and preview.handle == renderer and renderer.root.Parent ~= nil)
	view.setVisible(true); Layout.settle(f.h, view, 0.2)
	check("return updates the original preview", view.preview.textHandle == preview and preview.handle == renderer
		and f.h.textOf(renderer.root):find("with a new sentence", 1, true) ~= nil)
	f.healthy(); view.destroy(); f.close()
end)

case("a conversation cleared while hidden cannot resurrect its previous content", function()
	local f, session, view = setup()
	local first = view.rows[session.log[1].transcriptId].root
	view.setVisible(false)
	session.clear()
	check("idle hidden conversation can be cleared", #session.log == 0)
	session.emit("user", { text = "A fresh conversation" })
	view.setVisible(true); Layout.settle(f.h, view, 0.5)
	check("the reset removes old rows before displaying new messages", not first.Parent
		and f.h.textOf(view.scroll.instance):find("A fresh conversation", 1, true) ~= nil
		and not f.h.textOf(view.scroll.instance):find("Question 1", 1, true))
	f.healthy(); view.destroy(); f.close()
end)

case("opening the steps leaves the conversation where it was", function()
	local f, session, view = setup()
	session.busy = true
	session.emit("tool:call", { id = "reading-call", name = "file_read", arguments = '{"path":"notes.txt"}' })
	Layout.settle(f.h, view, 0.3)
	local run = view.run
	local height, caret = run.root.Size.Y.Offset, run.root:FindFirstChild("IconChevron", true)
	check("work is one line that points to its steps", #run.steps == 1 and caret and caret.Rotation == -90)
	local modal = f.steps(run)
	check("a running step opens on the list", #f.stepRows(modal.card) == 1 and f.h.byName("WorkingMark", modal.card) ~= nil)
	check("opening keeps following the newest message", view.pinned and run.root.Size.Y.Offset == height)
	session.emit("tool:result", { id = "reading-call", name = "file_read", ok = true, text = "Saved notes", ms = 40 })
	session.emit("tool:call", { id = "reading-error", name = "file_read", arguments = "{}" })
	session.emit("tool:error", { id = "reading-error", name = "file_read", ok = false, text = "Missing file" })
	f.h.settle(0.3)
	local rows = f.stepRows(modal.card)
	check("an open list follows the work", #rows == 2 and f.h.byName("StepTitle", rows[1]).Text == "Read a file"
		and f.h.byName("StepState", rows[2]).Text == "Failed" and f.h.byName("WorkingMark", modal.card) == nil)
	check("the rail joins the first icon to the last", not f.h.byName("RailAbove", rows[1]).Visible and f.h.byName("RailBelow", rows[1]).Visible
		and f.h.byName("RailAbove", rows[2]).Visible and not f.h.byName("RailBelow", rows[2]).Visible)
	f.h.click(rows[1]); f.h.settle(0.3)
	check("a step opens its input and result", f.h.textOf(modal.card):find("notes.txt", 1, true) and f.h.textOf(modal.card):find("Saved notes", 1, true))
	f.h.click(f.h.byName("Back", modal.card)); f.h.settle(0.3)
	check("back returns to the list and leaves no way back", f.h.byName("Page1", modal.card).Visible and f.h.byName("Page2", modal.card) == nil
		and not f.h.byName("Back", modal.card).Visible)
	check("the line flags the failure and keeps its height", f.h.byName("RunFailures", run.root).Text == "1 failed"
		and run.root.Size.Y.Offset == height)
	f.healthy(); view.destroy()
	check("closing the conversation closes the steps", modal.closed)
	f.close()
end)

case("a long line of work opens on its newest steps", function()
	local f = F.ui(900, 650)
	local steps = f.env.require("ui/chat/steps")
	local run = f.env.require("ui/chat/message").toolRun(f.host, 1)
	for index = 1, 100 do
		run.finish(run.call({ name = "file_read", arguments = '{"path":"file-' .. index .. '.lua"}' }), { ok = true, text = "" })
	end
	run.complete()
	local modal = f.steps(run)
	local rows = f.stepRows(modal.card)
	check("only the newest page is drawn", #rows == steps.pageSize and f.h.textOf(rows[#rows]):find("file-100.lua", 1, true)
		and f.h.byName("RailAbove", rows[1]).Visible)
	f.h.click(f.h.byName("EarlierSteps", modal.card)); f.h.settle(0.2)
	f.h.click(f.h.byName("EarlierSteps", modal.card)); f.h.settle(0.2)
	rows = f.stepRows(modal.card)
	check("earlier steps join above, down to the first", #rows == 100 and f.h.textOf(rows[1]):find("file-1.lua", 1, true)
		and not f.h.byName("EarlierSteps", modal.card).Visible)
	f.healthy(); run.root:Destroy(); f.close()
end)

case("notices and running tasks have their place in the conversation", function()
	local f = F.ui(900, 650)
	local opened, running = 0, {}
	local session = f.env.require("agent/session").newThread()
	local view = f.env.require("ui/chat/view").new(f.host, { onTasks = function() opened = opened + 1 end,
		isTaskRunning = function(id) return running[id] == true end })
	view.attach(session); Layout.settle(f.h, view, 0.3)
	session.busy = true
	session.emit("user", { text = "Work with a helper" }); session.emit("turn:start")
	session.emit("request:retry", { provider = "Fixture", reason = "429", wait = 37, attempt = 1, attempts = 4 })
	check("a long wait says how long", f.h.textOf(view.run.root):find("Waiting 37s to retry Fixture", 1, true))
	session.emit("tool:call", { id = "dispatch", name = "dispatch_agent", arguments = "{}" })
	running.worker = true
	session.emit("subagent:start", { id = "worker", call = "dispatch", label = "Inspect" })
	session.emit("tool:result", { id = "dispatch", name = "dispatch_agent", ok = true, text = "Working in the background", ms = 4 })
	local modal = f.steps(view.run)
	local rows = f.stepRows(modal.card)
	check("a retry is a step that opens nothing", #rows == 2 and f.h.byName("Caret", rows[1]) == nil and not rows[1].Active)
	modal.close(); f.h.settle(0.3)
	session.emit("assistant:text", { text = "The helper is still looking.", final = true })
	session.emit("turn:end"); session.busy = false; session.emit("status", { text = "Ready" }); f.h.settle(0.3)
	local tasks = f.h.byName("RunningTasks", view.scroll.instance)
	check("a task that outlives the turn stays announced at the end", tasks and f.h.textOf(tasks):find("1 running task", 1, true)
		and tasks.LayoutOrder > view.agentHandle.root.LayoutOrder)
	f.h.click(f.h.byName("OpenTasks", tasks))
	check("the line leads to the tasks", opened == 1)
	view.refresh(); Layout.settle(f.h, view, 1)
	check("a reopened conversation still knows the task runs", view.agents.worker and view.agents.worker.live
		and f.h.byName("RunningTasks", view.scroll.instance) ~= nil)
	session.emit("subagent:done", { id = "worker", ok = true, text = "Found it", calls = 0, finishedCalls = 0, ms = 900 }); f.h.settle(0.3)
	check("the line leaves with the last task", f.h.byName("RunningTasks", view.scroll.instance) == nil and next(view.agents) == nil)
	f.healthy(); view.destroy(); f.close()
end)

case("search can reveal progress inside work that is still being restored", function()
	local f = F.ui(900, 650)
	local session = f.env.require("agent/session").newThread()
	for index = 1, 24 do session.emit("user", { text = "Older prompt " .. index }) end
	session.emit("user", { text = "Review the fixture" })
	session.emit("turn:start")
	session.emit("assistant:text", { text = "Checking the garden path.", final = false, intermediate = true })
	local id = session.log[#session.log].transcriptId
	session.emit("assistant:text", { text = "The path is clear.", final = false, intermediate = false })
	local replyId = session.log[#session.log].transcriptId
	session.emit("turn:end")
	local view = f.env.require("ui/chat/view").new(f.host)
	view.attach(session)
	check("search starts before the work update is restored", view.replaying and not view.rows[id])
	check("the retained progress match can be selected", view.jumpTo(id))
	Layout.settle(f.h, view, 0.7)
	local update = view.rows[id]
	check("progress is part of the conversation and does not resume follow", update and update.root.Name == "WorkUpdate"
		and update.root.Parent == view.scroll.instance and not view.pinned)
	check("a complete answer before a queued follow-up stays in the transcript", view.rows[replyId].root.Parent == view.scroll.instance)
	f.healthy(); view.destroy(); f.close()
end)

case("work after a question opens below the message that asked it", function()
	local f, session, view = setup()
	local function rows()
		local out = {}
		for _, node in ipairs(view.scroll.instance:GetChildren()) do
			if node.Name == "ToolRun" or node.Name == "Agent" or node.Name == "User" then out[#out + 1] = node end
		end
		table.sort(out, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
		local names = {}
		for index = math.max(1, #out - 4), #out do names[#names + 1] = out[index].Name end
		return table.concat(names, " "), out
	end
	session.busy = true
	session.emit("user", { text = "Rebuild the base" })
	session.emit("turn:start")
	session.emit("tool:call", { id = "look", name = "file_read", arguments = "{}" })
	session.emit("tool:result", { id = "look", name = "file_read", ok = true, text = "Two bases", ms = 5 })
	session.emit("assistant:text", { text = "I found two possible bases.", intermediate = false, final = false })
	session.emit("tool:call", { id = "ask", name = "ask_user", arguments = '{"question":"Which one?"}' })
	session.emit("status", { text = "Waiting for your answer" })
	Layout.settle(f.h, view, 0.3)
	local order, list = rows()
	check("the open question sits below its context", order:sub(-21) == "ToolRun Agent ToolRun")
	check("the waiting state is on the newest block", f.h.textOf(list[#list]):find("Waiting for your answer", 1, true) ~= nil)
	check("the finished block no longer looks active", f.h.byName("RunSummary", list[#list - 2]).Text == "Read a file"
		and f.h.byName("WorkingMark", list[#list - 2]) == nil)
	session.emit("tool:result", { id = "ask", name = "ask_user", ok = true, text = "The user answered: The left one", ms = 400000 })
	session.emit("assistant:reasoning", { text = "The left base is the target." })
	session.emit("tool:call", { id = "build", name = "file_read", arguments = "{}" })
	session.emit("tool:result", { id = "build", name = "file_read", ok = true, text = "Built", ms = 5 })
	session.emit("assistant:text", { text = "The left base is rebuilt.", intermediate = false, final = true })
	session.emit("status", { text = "Saving" })
	session.emit("turn:end", {}); session.busy = false; session.emit("status", { text = "Ready" })
	Layout.settle(f.h, view, 0.3)
	local expected = "User ToolRun Agent ToolRun Agent"
	check("the work after the answer separates the two replies", rows() == expected)
	local again = f.env.require("ui/chat/view").new(f.host)
	view.destroy(); view = again; view.attach(session); Layout.settle(f.h, view, 2)
	check("a reopened conversation keeps the same order", rows() == expected)
	f.healthy(); view.destroy(); f.close()
end)

case("a question nobody answered is not shown as done", function()
	local f, session, view = setup()
	local function answer(id, result)
		session.emit("tool:call", { id = id, name = "ask_user", arguments = '{"question":"Which one?"}' })
		session.emit("tool:result", { id = id, name = "ask_user", ok = true, text = result, ms = 5 })
	end
	answer("late", "Nobody answered within ten minutes. No answer or consent was given. Continue independent work.")
	answer("closed", "The user dismissed the question without answering. No answer or consent was given.")
	answer("answered", "The user answered: Left")
	local modal = f.steps(view.run)
	local rows = f.stepRows(modal.card)
	local late, closed, answered = f.h.textOf(rows[1]), f.h.textOf(rows[2]), f.h.textOf(rows[3])
	check("a timed-out question says so", late:find("No answer", 1, true) and not late:find("consent", 1, true))
	check("a closed question says so", closed:find("Dismissed", 1, true) and not closed:find("consent", 1, true))
	check("an answer is quoted", answered:find("You answered: Left", 1, true) and f.h.byName("StepState", rows[3]).Text == "")
	f.h.click(rows[1]); f.h.settle(0.3)
	check("its page keeps guidance for the model out", not f.h.textOf(f.h.byName("Page2", modal.card)):find("consent", 1, true))
	f.healthy(); view.destroy(); f.close()
end)

case("a sent message is as wide as the engine draws it", function()
	local f, session, view = setup()
	local host = f.h.Instance.new("Frame"); host.Size = f.h.sandbox.UDim2.fromOffset(700, 400);host.Parent = f.host
	local sent = f.env.require("ui/chat/message").user(host, "Can you find out why?", 1)
	f.h.settle(0.2)
	local bubble = f.h.byName("Bubble", sent.root)
	local before, vector = bubble.Size.X.Offset, f.h.sandbox.Vector2.new
	check("the measured width comes first", before > 0)
	sent.label.TextBounds = vector(90, 40); f.h.settle(0.1)
	check("wrapped text keeps its room", bubble.Size.X.Offset == before)
	sent.label.TextBounds = vector(90, 20); f.h.settle(0.1)
	local tight = bubble.Size.X.Offset
	check("one drawn line closes the bubble around it", tight < before and tight >= 90 and tight <= 90 + 40)
	f.healthy(); view.destroy(); f.close()
end)

case("completed call and child activity replay retains their original rows", function()
	local f, session, view = setup()
	session.busy = true
	session.emit("tool:call", { id = "dispatch", name = "dispatch_agent", arguments = "{}" })
	session.emit("subagent:start", { id = "worker", call = "dispatch", label = "Inspect", task = "Inspect the fixture" })
	session.emit("subagent:tool", { id = "worker", callId = "child-read", name = "file_read", arguments = "{}", index = 1 })
	session.emit("subagent:tool:done", { id = "worker", callId = "child-read", name = "file_read", ok = true, summary = "Found fixture", ms = 20 })
	local childResult = session.log[#session.log]
	session.emit("subagent:done", { id = "worker", ok = true, text = "Fixture report", calls = 1, finishedCalls = 1, ms = 30 })
	session.emit("tool:result", { id = "dispatch", name = "dispatch_agent", ok = true, text = "Fixture report", ms = 40 })
	local result = session.log[#session.log]
	session.busy = false
	local child, dispatch = view.rows[childResult.transcriptId], view.rows[result.transcriptId]
	check("both outcomes track their original steps", child and dispatch and dispatch.agent and child.parent == dispatch.agent
		and dispatch.agent.parent == dispatch)
	view.setVisible(false); view.setVisible(true); Layout.settle(f.h, view, 1)
	check("returning does not replay completed outcomes as new notices or agents", view.rows[childResult.transcriptId] == child and view.rows[result.transcriptId] == dispatch)
	check("one delegated task stays one step", #dispatch.run.steps == 1 and #dispatch.agent.steps == 1)
	f.healthy(); view.destroy(); f.close()
end)

suite.finish()
