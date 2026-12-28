-- Small tool contracts: kept text, departed targets, depth-limited exports,
-- searches that skip files, readable pages and conversation lookups.
-- Synthetic data only; nothing outside the mock host is contacted.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Tool accuracy")
local case, check = suite.case, suite.check
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end

case("long text cut inside a character stays readable", function()
	local f = F.new(); local values, util = f.env.require("runtime/values"), f.env.require("runtime/util")
	local room = #values.node(("a"):rep(values.limits.bytes)).value
	for shift = 0, 3 do
		local text = ("a"):rep(shift) .. ("\240\159\152\128"):rep(math.ceil(room / 4) + 4)
		local node = values.node(text)
		check("utf8 at shift " .. shift, node.encoding == "utf8" and node.truncated and util.validUtf8(node.value))
		check("only the partial character is dropped", room - #node.value < 4 and text:sub(1, #node.value) == node.value)
	end
	local binary = values.node(("\255\128"):rep(values.limits.stringBytes))
	check("binary is still hex", binary.encoding == "hex" and #values.unhex(binary.value) == room)
	f.close()
end)

case("UDim2 values that are not finite survive a round trip", function()
	local f = F.new(); local values = f.env.require("runtime/values")
	local node = values.node(f.h.sandbox.UDim2.new(0 / 0, 0, math.huge, 2))
	for _, part in ipairs(node.components) do check("components can be stored", type(part) == "string" or values.finite(part)) end
	local ok, value = values.decodeNode(node, { allowSpecial = true })
	check("restored", ok and value.X.Scale ~= value.X.Scale and value.Y.Scale == math.huge and value.Y.Offset == 2)
	f.close()
end)

case("a Gravity target who left can be removed", function()
	local f = F.new(); local gravity = f.env.require("runtime/gravity")
	local gone = { Name = "Departed", DisplayName = "Gone", UserId = 77 }
	local context = { x1 = { Targets = { gone } } }
	gravity.current, gravity.valid, gravity.refresh = function() return context end, function() return true end, function() return "ok" end
	local result, why = gravity.target({ mode = "remove", player = "depart" })
	check("removed", result and result.player == "Departed" and #context.x1.Targets == 0 and context.x1.TgtActive == false and why == nil)
	result, why = gravity.target({ mode = "remove", player = "Departed" })
	check("an untargeted name is reported", result == nil and has(why, "not targeted"))
	check("adding still needs a present player", gravity.target({ mode = "add", player = "Departed" }) == nil)
	f.close()
end)

case("a pattern search without case keeps its character classes", function()
	local f = F.new(); local util, text = f.env.require("runtime/util"), f.env.require("runtime/code_text")
	check("classes and literals", util.lowerPattern("%SAb%%C%u[A-Z]") == "%Sab%%c%a[a-z]")
	local found = assert(text.search("AB 12", "%D+", { pattern = true, caseSensitive = false }))
	check("%D finds letters, not digits", found.total == 1 and found.items[1].first == 1 and found.items[1].last == 3)
	local folder = f.h.sandbox.Instance.new("Folder"); folder.Parent = f.h.services.Workspace
	for _, name in ipairs({ "Door12", "Gate" }) do local part = f.h.sandbox.Instance.new("Part"); part.Name = name; part.Parent = folder end
	local page = f.run(function() return f.env.require("runtime/explorer").query({ rootId = f.env.require("runtime/instance_refs").id(folder), name = "^%D+$", pattern = true }) end)
	check("the object search does too", #page.items == 1 and page.items[1].name == "Gate")
	f.close()
end)

case("the plugin store's web page is not saved as a plugin", function()
	local f = F.new()
	local caps, store, iy = f.env.require("runtime/caps"), f.env.require("runtime/iy_store"), f.env.require("runtime/iy")
	local files, asked, body = {}, nil, "\n<!DOCTYPE html><html></html>"
	f.loaded["net/http"] = { send = function(request)
		if has(request.url, "api.json") then return { ok = true, status = 200, body = f.h.json.encode({ plugins = {
			{ id = "1", name = "tool", author = "a", files = { { filename = "tool.iy", url = "/files/my tool.iy" } } } } }) } end
		asked = request.url
		return { ok = true, status = 200, body = body }
	end }
	iy.ensure = function() return true end
	iy.value = function() return function() end end
	caps.fn.isfile = function(path) return files[path] ~= nil end
	caps.fn.readfile = function(path) return files[path] end
	caps.fn.writefile = function(path, source) files[path] = source end
	local ok, why = store.install("tool")
	check("the page is refused", not ok and has(why, "web page") and next(files) == nil)
	check("the address is valid", asked == "https://iyplugins.pages.dev/files/my%20tool.iy")
	body = "return {}"
	check("a real plugin installs", store.install("tool") and files["tool.iy"] == body)
	f.close()
end)

case("nan and inf stay text when written as an attribute", function()
	local f = F.new(); local native = f.env.require("tools/instance_native")
	local part = f.h.sandbox.Instance.new("Part"); part.Parent = f.h.services.Workspace; part:SetAttribute("Label", "x")
	local id = f.env.require("runtime/instance_refs").id(part)
	for text, expected in pairs({ nan = "nan", inf = "inf", [" 4.5 "] = 4.5, ["true"] = true }) do
		local bound = assert(native.prepare.instance_attribute({ instance_id = id, name = "Label", value = text }))
		check(text, bound.operations[1].value.value == expected and not bound.operations[1].value.special)
	end
	f.close()
end)

case("a shallow export visits only the levels it needs", function()
	local f = F.new(); local sandbox = f.h.sandbox
	local root = sandbox.Instance.new("Folder"); root.Parent = f.h.services.Workspace
	local node = root
	for level = 1, 6 do local child = sandbox.Instance.new("Folder"); child.Name = "L" .. level; child.Parent = node; node = child end
	local scan, names = f.env.require("runtime/instance_scan"), {}
	local stats = scan.descendants(root, nil, function(item) names[#names + 1] = item.Name end, 3, nil, 3)
	check("depth stops the walk", table.concat(names, ",") == "L1,L2,L3" and stats.scanned == 3 and stats.complete)
	names = {}; stats = scan.descendants(root, nil, function(item) names[#names + 1] = item.Name end)
	check("no depth visits all", #names == 6 and stats.complete)
	f.close()
end)

case("numbers count once toward the inspection limit", function()
	local f = F.new(); local source = f.env.require("runtime/project_source")
	local rows = {}; for index = 1, 9000 do rows[index] = "123456.75" end
	local text = "local data = {" .. table.concat(rows, ",") .. "}\nlocal after = 0x1F\nlocal ok = require('child')\nfunction M.run() return 'a\\'b' end"
	local outline, why = f.run(function() return source.scan(text) end, 5)
	check("a data table can be inspected: " .. tostring(why), outline ~= nil)
	check("later names are found", outline.symbols[2].name == "after" and outline.symbols[4].name == "M.run" and outline.imports[1].id == "child" and outline.lines == 4)
	f.close()
end)

case("loop checkpoints ignore words inside strings and comments", function()
	local f = F.new(); local execution = f.env.require("tools/execution")
	local function marks(code)
		local out, name = execution.instrument(code)
		check("only markers are added", out:gsub(" " .. name .. "%(%);", "") == code)
		return select(2, out:gsub(name .. "%(%);", ""))
	end
	check("loops", marks("for i=1,10do end while true do break end repeat until true") == 3)
	check("strings and comments", marks([==[local a = 'do' local b = "\"do" --[[ do ]] local c = [=[ do ]] ]=] -- do
local d = t[1] do end]==]) == 1)
	check("interpolation", marks("local a = `x{ f({ 'do }' }) } do \\` do` do end") == 1)
	check("unfinished text", marks("do 'do") == 1 and marks("`{do") == 0 and marks("do\\") == 1)
	f.close()
end)

case("file search skips files without a match and still counts lines", function()
	local f = F.new(); f.tools({ "fs" })
	f.dispatch("file_write", { path = "a.lua", content = ("nothing\n"):rep(300) }, nil, 1)
	f.dispatch("file_write", { path = "b.lua", content = "one\r\ntwo Needle\r\nthree\nneedle" }, nil, 1)
	local result = f.dispatch("file_search", { query = "needle" }, nil, 2)
	check("matches", result.ok and #result.data.matches == 2 and result.data.matches[1].line == 2 and result.data.matches[2].line == 4)
	check("both files read, one walked", result.data.filesRead == 2 and result.data.scannedLines == 4 and result.data.complete)
	result = f.dispatch("file_search", { query = "Needle", case_sensitive = true }, nil, 2)
	check("case-sensitive", #result.data.matches == 1)
	f.close()
end)

case("web pages keep line breaks whatever the tag case", function()
	local f = F.new(); f.tools({ "web" })
	f.h.http.handler = function() return { StatusCode = 200, Headers = { ["content-type"] = "text/html" },
		Body = "<HTML><P>First</P><p>Second</p><div>Third</div><div>Fourth<BR>Fifth<br class='x'>Sixth</div><tr><td>A</td><td>B</td></tr><span>C</span></HTML>" } end
	local result = f.dispatch("web_read", { url = "https://page.fixture/" }, nil, 3)
	check("read", result.ok)
	local text = result.text:gsub("^[^\n]*\n", "")
	check("lines: " .. text, text == "First\n\nSecond\n\nThird\nFourth\nFifth\nSixth\nA B\nC")
	f.close()
end)

case("conversation tools skip internal threads and explain an empty page", function()
	local f = F.new(); f.tools({ "agentself" })
	local sessions = f.env.require("agent/session")
	local internal = sessions.create({ headless = true, title = "Shared title" })
	local visible = sessions.create({ title = "Shared title" })
	internal.title, visible.title = "Shared title", "Shared title"
	visible.ctx.messages = { { role = "user", content = "An opening request" } }
	local list = sessions.list; sessions.list = function() return { internal, visible } end
	local read = f.dispatch("conversation_read", { id = " Shared title " }, nil, 2)
	check("the visible thread is read: " .. read.text, read.ok and has(read.text, visible.id))
	local past = f.dispatch("conversation_list", { offset = 40 }, nil, 2)
	check("past the end: " .. past.text, has(past.text, "Offset 40 is past the end"))
	sessions.list = list; f.close()
end)
suite.finish()
