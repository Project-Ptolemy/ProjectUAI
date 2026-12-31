-- Long conversations: bounded scrolling, settled streaming, incremental saves and
-- pruning, prompt navigation, and the seasonal decoration that shares the window.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local Layout = require("chat_layout")
local suite = F.suite("Long conversations")
local case, check = suite.case, suite.check

local function named(root, name)
	local out = {}
	for _, node in ipairs(root:GetDescendants()) do if node.Name == name then out[#out + 1] = node end end
	return out
end

local function conversation(count, width, height)
	local f = F.ui(width or 900, height or 650)
	local session = f.env.require("agent/session").newThread()
	for index = 1, count do
		session.emit("user", { text = "Question " .. index })
		session.emit("assistant:text", { text = "Answer " .. index .. "\n\n" .. string.rep("Detail of the answer. ", 30) })
	end
	local view = f.env.require("ui/chat/view").new(f.host)
	view.attach(session); Layout.settle(f.h, view, 6)
	return f, session, view
end

case("settled parts of a growing reply parse exactly like the finished text", function()
	local f = F.new()
	local markdown = f.env.require("ui/markdown")
	local json = f.h.json
	local samples = {
		"# Title\n\nOne paragraph\nwrapped.\n\n- a\n- b\n\n  continued\n\n1. x\n2. y\n\n> quote\n\nEnd",
		"Text\n```lua\nlocal a = 1\n\nprint(a)\n```\nAfter\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nDone",
		"~~~~md\n```\nnot closed\n```\n~~~~\n\n---\n\nTail", "```lua\nunfinished\n\ncode",
		"- item\n\n```\nblock\n```\n\n- another\n\n\n\nlast line\n",
	}
	for number, text in ipairs(samples) do
		local state, blocks, from = markdown.newScan(), {}, 0
		local exact = true
		for length = 1, #text do
			local settled = markdown.settle(text:sub(1, length), state)
			if settled < from then exact = false end
			if settled > from then
				for _, block in ipairs(markdown.blocks(text:sub(from + 1, settled))) do blocks[#blocks + 1] = block end
				from = settled
			end
		end
		for _, block in ipairs(markdown.blocks(text:sub(from + 1))) do blocks[#blocks + 1] = block end
		check("sample " .. number .. " keeps every block", exact and json.encode(blocks) == json.encode(markdown.blocks(text)))
	end
	f.close()
end)

case("a streamed reply formats once and keeps those rows when it finishes", function()
	local f, _, view = conversation(1)
	local reply = f.env.require("ui/chat/message").agent(view.scroll.instance, "", 9000, "model", { viewport = view.viewport })
	view.toLatest(); Layout.settle(f.h, view, 3)
	local text = "First **paragraph**.\n\nSecond paragraph.\n\nThird is still"
	reply.stream(text); Layout.settle(f.h, view, 2)
	local column = named(reply.root, "LiveBlocks")[1]
	check("settled blocks sit above one live label", column and #named(reply.root, "StreamText") == 1)
	local first
	for _, child in ipairs(column:GetChildren()) do if child:IsA("GuiObject") and child.LayoutOrder == 1 then first = child end end
	local created = view.viewport.created
	for index = 1, 40 do reply.stream(text .. string.rep(" word", index)) end
	check("growing the open paragraph builds nothing new", view.viewport.created == created and first.Parent == column)
	reply.finish(text .. " going.", "model"); Layout.settle(f.h, view, 3)
	check("finishing keeps the rows already on screen", first.Parent == column and #named(reply.root, "StreamText") == 0)
	reply.stream("A different reply"); Layout.settle(f.h, view, 1)
	check("a replaced reply starts again", first.Parent ~= column and #named(reply.root, "StreamText") == 1)
	f.close()
end)

case("a streamed reply that changes under the reader still ends exact", function()
	local f, _, view = conversation(1)
	local function live()
		local reply = f.env.require("ui/chat/message").agent(view.scroll.instance, "", 9000, "model", { viewport = view.viewport })
		view.toLatest(); Layout.settle(f.h, view, 3)
		return reply
	end
	local reply = live()
	local text = "Intro\n\nA\n```lua\nx = 1\n\ny = 2\n```\n\nTail"
	reply.stream("Intro\n\none two three\nfour"); reply.stream(text)
	reply.finish(text, "model"); Layout.settle(f.h, view, 3)
	check("a replaced paragraph does not split the code after it", #named(reply.root, "Code") == 1
		and not named(reply.root, "Language")[1].Text:find("incomplete", 1, true))
	reply = live()
	reply.stream("Hi\n\n```lua\nlocal a = 1\n"); reply.stream("Hi\n\n```lua\nlocal a = 1\nlocal b\r\n```\n\nProse")
	check("a carriage return cannot hold later prose in the code window", not named(reply.root, "LiveCode")[1].Visible
		and named(reply.root, "StreamText")[1].Text:find("Prose", 1, true))
	f.close()
end)

case("code being written shows a bounded window on its newest lines", function()
	local f, _, view = conversation(1)
	local reply = f.env.require("ui/chat/message").agent(view.scroll.instance, "", 9000, "model", { viewport = view.viewport })
	view.toLatest(); Layout.settle(f.h, view, 3)
	local lines = { "Here:", "", "```lua" }
	for index = 1, 600 do lines[#lines + 1] = "local value" .. index .. " = " .. index end
	reply.stream(table.concat(lines, "\n")); Layout.settle(f.h, view, 1)
	local label = named(reply.root, "LiveCodeText")[1]
	local _, breaks = label.Text:gsub("\n", "\n")
	check("only the newest lines are drawn", breaks < 16 and label.Text:find("600", 1, true) and not label.Text:find("value100", 1, true))
	reply.stream("```\n" .. string.rep("x", 60000)); Layout.settle(f.h, view, 1)
	check("one enormous line stays bounded", #named(reply.root, "LiveCodeText")[1].Text <= 9000)
	reply.finish(table.concat(lines, "\n") .. "\n```", "model"); Layout.settle(f.h, view, 4)
	check("the finished block replaces the live window", #named(reply.root, "LiveCode") == 0 and #named(reply.root, "Code") == 1)
	f.close()
end)

case("a save encodes only what changed and matches a full encode", function()
	local f = F.new()
	local util, fragments = f.env.require("runtime/util"), f.env.require("runtime/json_fragments")
	local cache, items = fragments.new(), {}
	for index = 1, 50 do items[index] = { text = 'line "' .. index .. '" %1 \\ uaiRawJson1x', nested = { index } } end
	local function same() return f.h.json.encode(f.h.json.decode(util.encode({ list = cache.array(items, items), after = "%0" })))
		== f.h.json.encode(f.h.json.decode(util.encode({ list = items, after = "%0" }))) end
	check("the first save encodes everything", same() and cache.encoded == 50)
	check("an unchanged list is reused", same() and cache.reused == 50 and cache.encoded == 0)
	items[7].nested[1] = "edited"
	check("an in-place edit is found", same() and cache.encoded == 1)
	table.remove(items, 1); items[#items + 1] = { text = "new" }
	check("a removed and an added entry stay exact", same() and cache.encoded == 1)
	items = {}
	check("an empty list stays an array", util.encode({ list = cache.array(items, items) }) == '{"list":[]}')
	f.close()
end)

case("scrolling and history limits do not visit the whole conversation", function()
	local f, session, view = conversation(300)
	view.stepPrompt(-1); Layout.settle(f.h, view, 3)
	local rows = view.viewport.rows()
	check("rows are published in reading order", #rows > 300 and rows[1].top < rows[#rows].top)
	local revision = session.transcript.revision
	session.emit("assistant:text", { text = "one more" })
	local gone = session.transcript.removedSince(revision)
	check("the transcript names the few events that left", gone and #gone >= 1 and #gone < 8)
	check("a view that fell far behind is told to check everything", session.transcript.removedSince(revision - 1000) == nil)
	for id in pairs(view.rows) do if not session.transcript.get(id) then error("released event " .. id .. " kept its row") end end
	check("prompts leave with their history", session.transcript.get(view.prompts[1].id) ~= nil)
	check("mounted rows stay bounded", view.viewport.mounted < 60)
	f.close()
end)

case("the navigator names the prompt being read and steps between prompts", function()
	local f, session, view = conversation(12)
	local bar = named(f.host, "PromptNavigator")[1]
	local function position() return named(bar, "PromptPosition")[1].Text end
	check("it opens on the latest prompt", bar.Visible and position() == "12 / 12")
	local top = view.scroll.instance.Position.Y.Offset
	check("the transcript makes room for it", top > 0 and view.scroll.instance.Size.Y.Offset == -top)
	view.jumpToPrompt(view.prompts[5].id); Layout.settle(f.h, view, 4)
	check("a jump lands on its prompt", position() == "5 / 12" and named(bar, "PromptText")[1].Text == "Question 5" and not view.pinned)
	view.stepPrompt(-1); Layout.settle(f.h, view, 3); check("back goes to the previous prompt", position() == "4 / 12")
	view.stepPrompt(1); Layout.settle(f.h, view, 3); check("forward returns", position() == "5 / 12")
	session.emit("assistant:text", { text = "Arrived while reading" }); Layout.settle(f.h, view, 2)
	check("a reply that arrives elsewhere is marked once", #named(f.host, "UnreadMark") == 1 and position() == "5 / 12")
	session.emit("assistant:text", { text = "And another" }); Layout.settle(f.h, view, 2)
	check("later replies share the mark", #named(f.host, "UnreadMark") == 1)
	local first
	for _, event in ipairs(session.log) do if event.text == "Arrived while reading" then first = view.rows[event.transcriptId].root end end
	local mark = named(f.host, "UnreadMark")[1].LayoutOrder
	local between = 0
	for _, row in ipairs(view.scroll.instance:GetChildren()) do
		if row:IsA("GuiObject") and row.LayoutOrder >= mark and row.LayoutOrder < first.LayoutOrder then between = between + 1 end
	end
	check("the mark sits directly above the first unread reply", between == 1)
	view.toLatest(); Layout.settle(f.h, view, 2); check("latest returns to the end", view.pinned and position() == "12 / 12")
	session.emit("user", { text = "Next" }); Layout.settle(f.h, view, 2)
	check("a new prompt clears the mark", #named(f.host, "UnreadMark") == 0 and position() == "13 / 13")
	view.jumpToPrompt(view.prompts[4].id); Layout.settle(f.h, view, 3)
	session.emit("user", { text = "Sent after a jump" }); Layout.settle(f.h, view, 2)
	check("sending after a jump follows the new prompt", view.pinned and position() == "14 / 14")
	view.jumpToPrompt(view.prompts[14].id)
	view.scroll.instance:GetPropertyChangedSignal("CanvasPosition"):Fire()
	check("a deferred echo of our own scroll is not the reader", view.promptFocus == view.prompts[14].id and not view.pinned)
	f.h.settle(2); check("the jump highlight is temporary", #named(f.host, "JumpMark") == 0)
	f.close()
	local small, _, short = conversation(3, 700, 160)
	check("a short window keeps its lines", not named(small.host, "PromptNavigator")[1].Visible and short.scroll.instance.Position.Y.Offset == 0)
	small.close()
	local single = conversation(1)
	check("one prompt needs no navigator", not named(single.host, "PromptNavigator")[1].Visible)
	single.close()
end)

case("the outline lists, filters and jumps", function()
	local f, session, view = conversation(40)
	session.emit("user", { text = "Broken   request" }); session.emit("tool:result", { id = "t", name = "x", ok = false, text = "no" })
	session.emit("error", { text = "failed" }); Layout.settle(f.h, view, 2)
	local outline = f.env.require("runtime/conversation_outline")
	local entries = outline.build(session.log)
	local last = entries[#entries]
	check("a turn records its outcome", last.text == "Broken request" and last.status == "error" and last.failures == 1 and last.tools == 1)
	check("every word must match", #outline.filter(entries, "question 7") >= 1 and #outline.filter(entries, "question absent") == 0)
	session.emit("user", { text = "Styled" }); session.emit("assistant:text", { text = "It uses **Touched** in `Opener`.", final = true })
	f.h.settle(1)
	local modal = view.openOutline(); f.h.settle(1)
	local list = named(modal.content, "OutlineList")[1]
	check("a reply is shown without its Markdown marks", named(list, "PromptReply")[1].Text == "It uses Touched in Opener.")
	local function count() local n = 0; for _, child in ipairs(list:GetChildren()) do if child:IsA("GuiObject") then n = n + 1 end end; return n end
	check("newest prompts come first in pages", count() == 30)
	local target = view.prompts[20]
	local row = list:FindFirstChild("Prompt_" .. target.id)
	f.h.click(row); f.h.settle(1); Layout.settle(f.h, view, 4)
	check("choosing one closes the list and reads from there", modal.closed and named(f.host, "PromptText")[1].Text == target.text)
	f.close()
end)

case("each season has its own accent and greeting, and Standard keeps the coral identity", function()
	local f = F.ui(900, 650)
	local theme, config = f.env.require("ui/theme"), f.env.require("runtime/config")
	config.set("ui.seasonalThemes", false, { transient = true })
	local season = f.env.require("ui/season")
	local stroke = f.h.sandbox.Instance.new("UIStroke"); stroke.Parent = f.host
	check("the standard look has no decoration", theme.greeting == nil and season.motif(f.host) == nil and season.outline(stroke, stroke.Color) == nil)
	local accents = {}
	for _, name in ipairs(theme.SEASONS) do
		config.set("ui.theme", name, { transient = true })
		check(name .. " has its own accent and greeting", theme.greeting ~= nil and accents[tostring(theme.color.accent)] == nil)
		accents[tostring(theme.color.accent)] = true
		local layer = season.motif(f.host)
		local passive = layer.ClipsDescendants and season.outline(stroke, theme.color.border) ~= nil and stroke:FindFirstChildOfClass("UIGradient") ~= nil
		for _, node in ipairs(layer:GetDescendants()) do passive = passive and not node:IsA("GuiButton") end
		check(name .. " decoration is clipped and takes no input", passive)
		layer:Destroy(); stroke:ClearAllChildren()
	end
	config.set("ui.theme", "default", { transient = true })
	check("Standard keeps the coral identity", theme.color.accent == theme.ACCENTS.claude.base and theme.greeting == nil)
	f.close()
end)

suite.finish()
