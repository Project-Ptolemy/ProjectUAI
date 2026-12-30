-- Closed traces retain source without sending it through native TextLabel layout.
-- Mock checks bound assignment/ownership work, not native Roblox performance.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Reasoning retention")
local case, check = suite.case, suite.check

case("touch reasoning defers closed work and bounds formatting and native layout", function()
	local f = F.ui(390, 844)
	f.h.services.UserInputService.TouchEnabled = true
	f.h.services.UserInputService.MouseEnabled = false
	local responsive = f.env.require("ui/responsive")
	responsive.refresh("fixture touch")
	local markdown = f.env.require("ui/markdown")
	local inline, plain = markdown.inline, markdown.plain
	local formatted, largestFormat, largestPlain = 0, 0, 0
	markdown.inline = function(value)
		formatted = formatted + 1; largestFormat = math.max(largestFormat, #value)
		return inline(value)
	end
	markdown.plain = function(value) largestPlain = math.max(largestPlain, #value); return plain(value) end
	local source = ("**Observed** caf\195\169 evidence. "):rep(9000)
	local run = f.env.require("ui/chat/message").toolRun(f.host, 1)
	local step = run.think()
	for index = 1, 20 do run.setThought(step, source .. tostring(index), false) end
	f.h.setViewport(844, 390); responsive.refresh("fixture rotation"); f.h.settle(0.3)
	check("closed updates and rotation format nothing and reach no native label", formatted == 0
		and f.h.byName("ThoughtText", f.env.root) == nil and #f.h.textOf(run.root) < 200)
	-- A second step keeps the list in front of the trace.
	run.finish(run.call({ name = "file_read", arguments = "{}" }), { ok = true, text = "" }); run.complete()
	local modal = f.steps(run)
	local row = f.stepRows(modal.card)[1]
	check("the list shows a short start of the trace", formatted == 0 and #f.h.byName("StepDetail", row).Text < 700 and largestPlain <= 600)
	f.h.click(row); f.h.settle(0.3)
	local body = f.h.byName("ThoughtText", modal.card)
	local rendered = body.Text
	check("opening shows both ends of a labelled excerpt with valid UTF-8 and inline emphasis", rendered:find("<b>Observed</b>", 1, true)
		and rendered:find("characters omitted", 1, true) and rendered:sub(-2) == "20"
		and #rendered <= 32768 and f.env.require("runtime/util").validUtf8(rendered)
		and f.h.byName("ThoughtExtent", modal.card).Text == "Excerpt")
	check("formatting receives only a bounded presentation", formatted == 1 and largestFormat <= 8192)
	local largest = 0
	body:GetPropertyChangedSignal("Text"):Connect(function() largest = math.max(largest, #body.Text) end)
	run.setThought(step, source .. "next 10", true); f.h.settle(0.3)
	check("an open page formats the latest source once", formatted == 2 and body.Text:sub(-7) == "next 10" and largest <= 32768)
	f.h.click(f.h.byName("Back", modal.card)); f.h.settle(0.3)
	check("leaving the page releases its native text", f.h.byName("ThoughtText", modal.card) == nil)
	run.setThought(step, source .. "next 11", true); f.h.settle(0.3)
	check("updates behind the list format nothing", formatted == 2)
	markdown.inline, markdown.plain = inline, plain
	run.root:Destroy(); f.healthy(); f.close()
end)

case("touch reasoning falls back before oversized RichText enters native layout", function()
	local f = F.ui(390, 844)
	f.h.services.UserInputService.TouchEnabled = true; f.h.services.UserInputService.MouseEnabled = false
	f.env.require("ui/responsive").refresh("fixture touch")
	local source = ("`a` "):rep(4000) .. "latest tail"
	local markdown, util = f.env.require("ui/markdown"), f.env.require("runtime/util")
	local shown = util.truncate(source, 8192)
	check("real inline formatting expands the bounded code spans beyond the native rich limit", #shown <= 8192
		and #markdown.inline(shown) > 32768)
	local thought = f.env.require("ui/chat/message").thought(f.host, source, false, 1)
	check("a touch trace uses bounded raw text without malformed RichText", thought.body.Text == shown
		and not thought.body.RichText and f.h.byName("ThoughtExtent", thought.root).Text == "Excerpt")
	thought.setText("**Short** reasoning")
	check("short updates restore normal formatted reasoning and visible extent", thought.body.RichText
		and thought.body.Text == "<b>Short</b> reasoning" and f.h.byName("ThoughtExtent", thought.root).Text ~= "Excerpt")
	thought.root:Destroy(); f.healthy(); f.close()
end)

case("desktop reasoning keeps its complete trace while touch transitions update the excerpt", function()
	local f = F.ui(1280, 720)
	local responsive = f.env.require("ui/responsive")
	responsive.refresh("fixture desktop")
	local source = ("Desktop source. "):rep(4000) .. "final tail"
	local thought = f.env.require("ui/chat/message").thought(f.host, source, false, 1)
	check("desktop opening preserves complete native text", thought.body.Text == source
		and f.h.byName("ThoughtExtent", thought.root).Text ~= "Excerpt")
	f.h.services.UserInputService.TouchEnabled = true
	responsive.refresh("fixture desktop touchscreen")
	check("a pointer desktop retains the complete trace", thought.body.Text == source)
	f.h.services.UserInputService.MouseEnabled = false
	responsive.refresh("fixture touch-only tablet")
	check("touch-only input immediately bounds an open trace", #thought.body.Text <= 32768
		and thought.body.Text:find("characters omitted", 1, true)
		and f.h.byName("ThoughtExtent", thought.root).Text == "Excerpt")
	f.h.services.UserInputService.TouchEnabled = false; f.h.services.UserInputService.MouseEnabled = true
	responsive.refresh("fixture desktop restored")
	check("returning to pointer input restores original presentation", thought.body.Text == source
		and f.h.byName("ThoughtExtent", thought.root).Text ~= "Excerpt")
	thought.root:Destroy(); f.healthy(); f.close()
end)

case("touch previews and expanded excerpts retain exact provider text outside presentation", function()
	local f = F.ui(390, 844)
	f.h.services.UserInputService.TouchEnabled = true; f.h.services.UserInputService.MouseEnabled = false
	f.env.require("ui/responsive").refresh("fixture touch")
	local source = ("Original provider reasoning. "):rep(3000)
	local session = f.env.require("agent/session").newThread()
	local context = session.ctx
	context.pushAssistant({ content = "Answer", reasoning = source })
	local view = f.env.require("ui/chat/view").new(f.host)
	view.attach(session); f.h.settle(0.2); session.busy = true
	session.emit("assistant:preview", { streamId = "retention", reasoning = source, text = "", model = "fixture" })
	local thought = view.preview.thought
	check("preview retains exact text in the session and draws none of it", session.livePreview.reasoning == source
		and f.h.byName("ThoughtText", f.env.root) == nil)
	session.emit("assistant:reasoning", { streamId = "retention", text = source })
	session.emit("assistant:complete", { streamId = "retention" })
	check("durable reconciliation keeps the same step", view.run.thought == thought and #view.run.steps == 1 and thought.truncated)
	check("presentation does not clip model context or persisted reasoning", context.messages[1].reasoning == source
		and context.serialise().messages[1].reasoning == source)
	local modal = f.steps(view.run)
	local body = f.h.byName("ThoughtText", modal.card)
	check("the bounded retained excerpt is readable on demand", body.Text:find("characters omitted", 1, true) and #body.Text <= 32768
		and f.h.byName("ThoughtExtent", modal.card).Text == "Excerpt")
	check("reading the excerpt still leaves original context and persistence untouched", context.messages[1].reasoning == source
		and context.serialise().messages[1].reasoning == source)
	view.destroy(); f.healthy(); f.close()
end)

suite.finish()
