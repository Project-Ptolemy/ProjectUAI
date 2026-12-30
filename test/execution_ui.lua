-- Regression checks for the real in-game transcript; no image rendering.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h = require("env").new()
local handle = assert(h.boot())
require("password_fixture")(h, handle)
h.settle(1)
local view = handle.app.chatPanel.view
local checks = 0
local function check(label, condition)
	assert(condition, label)
	checks = checks + 1
end
local function has(root, text) return h.textOf(root):gsub("<[^>]+>", ""):find(text, 1, true) ~= nil end
view.render({ kind = "user", text = "Review execution status" })
view.render({ kind = "tool:call", id = "a", name = "run_luau", arguments = h.json.encode({ code = "return 42" }) })
view.render({ kind = "tool:call", id = "b", name = "file_read", arguments = h.json.encode({ path = "b.lua" }) })
local a, b = view.tools.a, view.tools.b
local run = view.run
local lines = #view.scroll.instance:GetDescendants()
check("work is one line", #run.steps == 2 and #h.allByName("ToolRun", view.scroll.instance) == 1)
check("closed work does not construct input or output code", not h.byName("Code", run.root) and not h.byName("Step"))
h.click(h.byName("RunHeader", run.root)); h.settle(0.3)
local open = handle.env.require("ui/overlay").open
local modal = open[#open]
local function rows()
	local out = h.allByName("Step", h.byName("Page1", modal.card))
	table.sort(out, function(left, right) return left.LayoutOrder < right.LayoutOrder end)
	return out
end
local function page(step)
	h.click(rows()[step]); h.settle(0.3)
	return h.byName("Page2", modal.card)
end
local function back() h.click(h.byName("Back", modal.card)); h.settle(0.3) end
view.render({ kind = "tool:progress", id = "a", text = "ONLY_A_PROGRESS" }); h.settle(0.3)
check("progress targets its own step", has(rows()[1], "ONLY_A_PROGRESS") and not has(rows()[2], "ONLY_A_PROGRESS"))
view.render({ kind = "tool:progress", text = "AMBIGUOUS_PROGRESS" }); h.settle(0.3)
check("ambiguous progress does not overwrite parallel tools", not has(modal.card, "AMBIGUOUS_PROGRESS"))
view.render({ kind = "tool:error", id = "a", name = "run_luau", ok = false, text = "Stopped.", data = { status = "aborted" }, ms = 50 }); h.settle(0.3)
check("cancellation has its own status", h.byName("StepState", rows()[1]).Text == "Stopped" and has(run.root, "1 failed"))
check("cancellation details are available on demand", has(page(1), "Stopped") and h.byName("Source", modal.card) ~= nil)
back()
view.render({ kind = "tool:progress", text = "ONLY_B_PROGRESS" }); h.settle(0.3)
check("legacy progress still works for a single call", has(rows()[2], "ONLY_B_PROGRESS") and b.progress == "ONLY_B_PROGRESS")
local detail = page(2)
check("a running step says so on its page", has(detail, "Running") and has(detail, "ONLY_B_PROGRESS"))
view.render({ kind = "tool:error", id = "b", name = "file_read", ok = false, text = "Timed out.", error = "timeout", ms = 1000 }); h.settle(0.3)
check("an open page receives the outcome", detail.Parent and has(detail, "Timed out") and not has(detail, "Running")
	and h.byName("ResultText", detail) ~= nil)
back()
check("timeout has its own status", h.byName("StepState", rows()[2]).Text == "Timed out" and a.result and b.result)
view.render({ kind = "tool:call", id = "edit", name = "file_edit", arguments = h.json.encode({ path = "code.lua", old_text = "return 1", new_text = "return 2" }) }); h.settle(0.3)
check("exact edit code is deferred until requested", #rows() == 3 and not h.byName("Listing", modal.card))
local listing = h.byName("Listing", page(3))
check("exact edits show both versions", listing and has(listing, "Before") and has(listing, "After"))
check("both code listings preserve their content", has(listing, "return 1") and has(listing, "return 2"))
view.render({ kind = "tool:result", id = "edit", name = "file_edit", ok = true, text = "Replaced one occurrence.", ms = 10 })
h.settle(0.3)
check("finished steps add nothing to the transcript", #view.scroll.instance:GetDescendants() <= lines + 8)
check("all rows settle", next(view.tools) == nil)
check("no asynchronous UI errors", #h.errors() == 0)
check("no property type errors", #h.instanceState.typeErrors == 0)
print(string.format("Execution UI: %d checks passed", checks))
