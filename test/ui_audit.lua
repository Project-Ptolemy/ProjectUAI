-- Focused regressions for readable failures, approvals and optional highlighting.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local Layout = require("chat_layout")
local suite = F.suite("UI audit")
local case, check = suite.case, suite.check
local function has(value, needle) return tostring(value):find(needle, 1, true) ~= nil end

case("lexer failure preserves editable source, preview text and recovery", function()
	local f = F.ui()
	local lexer = f.env.require("runtime/code_lexer")
	local scan, richWindow = lexer.scan, lexer.richWindow
	lexer.scan = function() error("fixture lexer failure") end
	lexer.richWindow = function() error("fixture formatter failure") end
	local store = f.env.require("runtime/code_store")
	local doc = store.active()
	assert(store.update(doc.id, 'local x = "<tag>"\nreturn x'))
	local editor = f.env.require("ui/code/editor").new(f.host)
	editor.select(doc); f.h.settle(0.2)
	check("editor retains exact source", editor.box.Text == doc.source)
	check("plain editor text remains escaped", has(f.h.textOf(editor.root), "&lt;tag&gt;"))
	editor.box.Text = 'local x = "<changed>"\nreturn x'
	f.h.settle(0.2)
	check("typing still publishes the source", doc.source == editor.box.Text and has(f.h.textOf(editor.root), "&lt;changed&gt;"))
	local field = f.env.require("ui/primitives").field(f.host, { text = 'return "<preview>"', multiline = true, syntax = false })
	local preview = f.env.require("ui/code/syntax").attach(field.instance, "lua")
	f.h.settle(0.2)
	check("preview remains readable and escaped", has(f.h.textOf(field.shell), "&lt;preview&gt;"))
	lexer.scan, lexer.richWindow = scan, richWindow
	editor.box.Text = "local restored = 1\nreturn restored"; f.h.settle(0.2)
	check("highlighting recovers on the next edit", has(f.h.textOf(editor.root), "<font"))
	f.healthy(); preview.destroy(); editor.destroy(); f.close()
end)

case("permission arguments remain complete and every dismissal settles once", function()
	local f = F.ui()
	local sessions = f.env.require("agent/session")
	local session = sessions.newThread()
	local permissions = f.env.require("ui/panels/permission"); permissions.watch()
	local overlay = f.env.require("ui/overlay")
	local code = string.rep("print('review this line')\n", 100) .. "error('final_review_marker')"
	local answers = {}
	local function ask(id, args)
		sessions.anyEvent:fire(session, { kind = "permission:ask", id = id, name = "run_luau", risk = "danger", args = args,
			resolve = function(allowed) answers[#answers + 1] = { id = id, allowed = allowed } end })
	end
	ask("allow", { code = code, timeout = 10 }); ask("deny", {})
	f.h.click(f.h.byName("ReviewPermissionArguments", f.env.root))
	check("full argument viewer includes content after the former cap", has(f.h.textOf(overlay.open[#overlay.open].card), "final_review_marker"))
	check("reviewing does not decide", #answers == 0)
	overlay.open[#overlay.open].close(); f.h.settle(0.2)
	f.h.click(f.h.byName("PermissionAllow", f.env.root)); f.h.settle(0.2)
	check("Allow settles only the first request", #answers == 1 and answers[1].id == "allow" and answers[1].allowed)
	check("queued empty argument prompt is explicit", f.h.byName("NoArguments", f.env.root) ~= nil)
	f.h.click(f.h.byName("PermissionDeny", f.env.root)); f.h.settle(0.2)
	check("Deny settles the queued request once", #answers == 2 and answers[2].id == "deny" and not answers[2].allowed)
	check("decisions release all registered overlays", #overlay.open == 0 and not permissions.showing)
	ask("dismiss", {}); overlay.open[#overlay.open].close(); f.h.settle(0.2)
	check("close settles one refusal", #answers == 3 and answers[3].id == "dismiss" and not answers[3].allowed and not permissions.showing)
	f.healthy(); f.close()
end)

case("permission prompts leave with the calls they ask for", function()
	local f = F.ui()
	local session = f.env.require("agent/session").newThread()
	local prompts, permissions = f.env.require("ui/panels/permission"), f.env.require("agent/permissions")
	local overlay, clock = f.env.require("ui/overlay"), f.env.require("runtime/clock")
	prompts.watch(); permissions.setMode("ask"); f.h.settle(0.1)
	local results = {}
	local function call(name, tag)
		clock.spawn(function()
			local allowed, source = permissions.request({ name = name, risk = "write", group = "fs" }, { tag = tag }, { session = session, emit = session.emit })
			results[tag] = tostring(allowed) .. " " .. tostring(source)
		end)
	end
	local function modals() return #overlay.open end
	call("file_write", "a"); call("file_write", "b"); call("file_edit", "c"); f.h.settle(0.1)
	check("one prompt is shown and two wait", modals() == 1 and #prompts.queue == 2)
	permissions.denyAll("fixture", session); f.h.settle(0.5)
	check("stopping the turn closes them all", modals() == 0 and #prompts.queue == 0 and not prompts.showing)
	check("and nothing was refused in the user's name", results.a == "false cancelled" and results.c == "false cancelled")

	results = {}
	call("file_write", "a"); call("file_write", "b"); call("file_edit", "c"); f.h.settle(0.1)
	for _, entry in pairs(permissions.pending) do if entry.args.tag == "a" then entry.resolve(true, true); break end end
	f.h.settle(0.3)
	check("a remembered answer covers the same tool's other calls", results.a == "true remembered" and results.b == "true rule" and results.c == nil)
	check("a different tool still asks", modals() == 1 and prompts.showing and #prompts.queue == 0)
	permissions.setMode("full"); f.h.settle(0.3)
	check("a mode that allows it answers the last one", results.c == "true mode" and modals() == 0)

	permissions.setMode("ask"); permissions.clearRules()
	call("file_write", "d"); f.h.settle(0.1)
	f.env.require("runtime/config").changed:fire(nil); f.h.settle(0.2)
	check("an unrelated replacement leaves a prompt open", results.d == nil and modals() == 1)
	f.h.click(f.h.byName("PermissionAllow", f.env.root)); f.h.settle(0.3)
	check("pressing Allow still works", results.d == "true asked" and modals() == 0 and not prompts.showing)
	f.healthy(); f.close()
end)

case("failures flag Latest and reveal complete orphan results on demand", function()
	local f = F.ui()
	local session = f.env.require("agent/session").newThread()
	local view = f.env.require("ui/chat/view").new(f.host)
	view.attach(session); Layout.settle(f.h, view, 0.3)
	session.emit("user", { text = "Inspect this failure" }); Layout.settle(f.h, view, 0.2)
	view.pinned = false
	local detail = string.rep("traceback line\n", 30) .. "final_failure_marker"
	session.emit("tool:result", { id = "orphan", name = "run_luau", ok = false, text = detail, ms = 10 })
	f.h.settle(0.05)
	local event = session.log[#session.log]
	local row, run = view.rows[event.transcriptId], view.run
	check("orphan outcome retains a tracked tool row", row and row.finish and run.failures == 1)
	check("failure preserves disclosure choice", not run.rows.Visible)
	check("failure increments Latest", has(f.h.textOf(f.h.byName("Latest", f.host)), "1 failure"))
	local showFailures = f.h.byName("ShowFailures", run.root)
	local stroke = showFailures:FindFirstChildOfClass("UIStroke")
	check("failure action reads as a bordered button with a count", showFailures.Visible
		and showFailures.LayoutOrder == 3 and stroke ~= nil and stroke.Transparency == 0
		and f.h.textOf(showFailures) == "Show 1 failed call")
	f.h.click(showFailures); f.h.settle(0.1)
	check("one action opens the failure chain", run.rows.Visible and row.isOpen())
	check("revealed failures offer to hide", f.h.textOf(showFailures) == "Hide failures")
	check("failure body is not folded at twelve lines", has(f.h.byName("Source", row.root).Text, "final_failure_marker"))
	f.h.click(f.h.byName("Copy", row.root))
	check("failure decoration retains the entire original result", event.text:sub(1, #detail) == detail)
	check("Copy retains the complete displayed result", f.h.sandbox.__clipboard == event.text)
	f.h.click(f.h.byName("RunHeader", run.root)); f.h.settle(0.1)
	check("header collapse keeps failure button in sync", not run.rows.Visible and showFailures.Visible
		and f.h.textOf(showFailures) == "Show 1 failed call")
	f.h.click(showFailures); f.h.settle(0.1)
	check("failure button reopens after header collapse", run.rows.Visible and row.isOpen()
		and f.h.textOf(showFailures) == "Hide failures")
	f.h.click(showFailures); f.h.settle(0.1)
	check("failure button collapses revealed failures without hiding itself", not run.rows.Visible
		and showFailures.Visible and f.h.textOf(showFailures) == "Show 1 failed call")
	f.h.click(showFailures); f.h.settle(0.1)
	view.setVisible(false); view.setVisible(true); Layout.settle(f.h, view, 0.2)
	check("return preserves the result row and disclosure", view.rows[event.transcriptId] == row and row.isOpen())
	f.healthy(); view.destroy(); f.close()
end)

case("failure button counts live failures and tolerates absent beforeToggle", function()
	local f = F.ui()
	local message = f.env.require("ui/chat/message")
	local run = message.toolRun(f.host, 1, nil, {})
	local function addFailure(id, order)
		run.opened()
		local call = message.toolCall(run.rows, { id = id, name = "file_read", arguments = "{}" }, order, {})
		call.finish({ ok = false, text = "boom " .. id, ms = 1 })
		run.closed(false, call)
		return call
	end
	local first = addFailure("fail-a", 1)
	local second = addFailure("fail-b", 2)
	local showFailures = f.h.byName("ShowFailures", run.root)
	check("two failures pluralise the label without opening rows", run.failures == 2 and not run.rows.Visible
		and showFailures.Visible and f.h.textOf(showFailures) == "Show 2 failed calls")
	f.h.click(showFailures); f.h.settle(0.1)
	check("counted button opens every failed call", run.rows.Visible and first.isOpen() and second.isOpen()
		and f.h.textOf(showFailures) == "Hide failures")
	f.h.click(f.h.byName("ToolHeader", first.root)); f.h.settle(0.1)
	check("partially collapsed failures offer to show all again", not first.isOpen()
		and f.h.textOf(showFailures) == "Show 2 failed calls")
	f.h.click(showFailures); f.h.settle(0.1)
	check("clicking again restores every failed call without errors", first.isOpen() and second.isOpen()
		and f.h.textOf(showFailures) == "Hide failures" and #f.h.errors() == 0)
	first.root:Destroy()
	check("destroyed failure leaves remaining expanded failure coherent and keeps failure total", showFailures.Visible
		and f.h.textOf(showFailures) == "Hide failures" and run.failures == 2)
	f.h.click(showFailures); f.h.settle(0.05)
	check("collapsing after a removal exposes the updated live count", f.h.textOf(showFailures) == "Show 1 failed call")
	second.root:Destroy()
	check("removing all tracked failures hides the button", not showFailures.Visible and run.failures == 2)
	f.healthy(); run.root:Destroy(); f.close()
end)

case("output logs render literally even when the lexer fails", function()
	local f = F.ui()
	f.env.require("runtime/code_lexer").highlight = function() error("fixture lexer failure") end
	local runner = f.env.require("tools/code_runner")
	runner.runs[1] = { id = "fixture-run", name = "Fixture", revision = 1, status = "runtime_error", output = {}, result = { text = "<error>\ncomplete output" } }
	local output = f.env.require("ui/code/output").new(f.host)
	local label = f.h.byName("OutputText", output.root)
	check("output text is literal", not label.RichText and has(label.Text, "<error>\ncomplete output"))
	f.healthy(); output.destroy(); f.close()
end)

suite.finish()
