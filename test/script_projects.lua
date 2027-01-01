-- Focused native script-project workflows; no network, desktop or live game.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Script projects")
local check = suite.check
local function fixture()
	local f = F.new(); f.tools({ "coding", "script" })
	f.ctx = { env = f.env, session = {}, aborted = function() return false end }
	function f.call(name, args) return f.dispatch(name, args, f.ctx, 1) end
	function f.write(path, text) assert(f.env.require("runtime/fsx").write(path, text, { scope = "files" })) end
	function f.read(path) return f.h.files["UAI/files/" .. path] end
	function f.hash(text) return f.env.require("runtime/project_source").hash(text) end
	function f.start()
		local staged = f.call("project_scaffold", { directory = "Example" }); assert(staged.ok, staged.text)
		local applied = f.call("project_patch_apply", { patch_id = staged.data.patchId }); assert(applied.ok, applied.text)
		return staged.data.patchId
	end
	return f
end

suite.case("scaffold, map, review, apply, compile, build and test a complete project", function()
	local f = fixture()
	local staged = f.call("project_scaffold", { directory = "Example" })
	check("stage does not write", staged.ok and f.read("Example/main.lua") == nil)
	local id = staged.data.patchId
	local preview = f.call("project_patch_read", { patch_id = id, path = "Example/main.lua", section = "after" })
	check("preview contains actual source", preview.ok and preview.text:find('require("settings")', 1, true))
	check("apply creates files", f.call("project_patch_apply", { patch_id = id }).ok and f.read("Example/uai.project.json"))
	check("one-shot apply", not f.call("project_patch_apply", { patch_id = id }).ok)
	local map = f.call("project_map", { manifest = "files/Example/uai.project.json" })
	check("map has hashes and imports", map.ok and #map.data.items == 3 and map.data.items[1].hash and #map.data.items[1].imports == 1)
	local analyzed = f.call("script_analyze", { manifest = "Example/uai.project.json" })
	check("analysis reports real coverage", analyzed.ok and analyzed.data.errors == 0 and analyzed.data.compilerAvailable and analyzed.data.typeChecked == false)
	local built = f.call("project_build", { manifest = "Example/uai.project.json", output = "Example/dist.lua" })
	check("build exports source and locations", built.ok and f.read("Example/dist.lua") and #built.data.locations == 3)
	local fn = assert(f.h.sandbox.loadstring(f.read("Example/dist.lua")))
	local value = fn()
	check("export runs independently", value.name == "My script" and value.enabled == true)
	local tested = f.call("script_test", { manifest = "Example/uai.project.json" })
	check("behavioral tests run", tested.ok and tested.data.passed == 1 and tested.data.failed == 0 and tested.data.sourcesCurrent)
	local reb = f.call("project_build", { manifest = "Example/uai.project.json", output = "Example/dist.lua", expected_hash = built.data.hash })
	check("build is deterministic", reb.ok and reb.data.hash == built.data.hash)
	f.healthy(); f.close()
end)

suite.case("multi-file exact patches preserve bytes and support conditional restore", function()
	local f = fixture(); f.write("a.lua", "return 1\n"); f.write("b.lua", "return 2\n")
	local staged = f.call("project_patch", { operations = {
		{ path = "a.lua", expected_hash = f.hash("return 1\n"), edits = { { old_text = "1", new_text = "3" } } },
		{ path = "b.lua", expected_hash = f.hash("return 2\n"), content = "return 4\n" },
		{ path = "empty.lua", create = true, content = "" },
	} })
	check("stage keeps originals", staged.ok and f.read("a.lua") == "return 1\n")
	local id = staged.data.patchId
	local diff = f.call("project_patch_read", { patch_id = id, path = "a.lua", section = "diff" })
	check("diff describes source changes", diff.ok and diff.data.added == 1 and diff.data.removed == 1)
	check("diff shows the lines", diff.text:find("- 1 | return 1\n+ 1 | return 3", 1, true))
	check("apply changes all three", f.call("project_patch_apply", { patch_id = id }).ok and f.read("a.lua") == "return 3\n" and f.read("b.lua") == "return 4\n" and f.read("empty.lua") == "")
	check("restore recovers originals and removes created file", f.call("project_patch_restore", { patch_id = id }).ok and f.read("a.lua") == "return 1\n" and f.read("b.lua") == "return 2\n" and f.read("empty.lua") == nil)
	f.healthy(); f.close()
end)

suite.case("a diff holds the change, wherever it is", function()
	local f, rows = fixture(), {}
	for index = 1, 900 do rows[index] = "local v" .. index .. " = " .. index end
	local source = table.concat(rows, "\n"); f.write("long.lua", source)
	local staged = f.call("project_patch", { operations = { { path = "long.lua", expected_hash = f.hash(source), edits = {
		{ old_text = "local v5 = 5\n", new_text = "" }, { old_text = "local v800 = 800", new_text = "local v800 = 0" } } } } })
	local diff = f.call("project_patch_read", { patch_id = staged.data.patchId, path = "long.lua", section = "diff" })
	check("one page holds both changes", diff.ok and diff.data.eof and diff.data.changes == 2 and #diff.text < 700)
	check("with their lines and context", diff.text:find("- 5 | local v5 = 5", 1, true) and diff.text:find("- 800 | local v800 = 800\n+ 799 | local v800 = 0", 1, true)
		and diff.text:find("  2 | local v2 = 2", 1, true) and not diff.text:find("v400", 1, true))
	local lines = f.call("project_patch_read", { patch_id = staged.data.patchId, path = "long.lua", section = "after", start = 799, count = 1 })
	check("the result reads by line", lines.ok and lines.text:find("\nlocal v800 = 0\n", 1, true) and lines.data.lastLine == 799)
	f.close()
end)

suite.case("edits of a proposal can replace all and explain a miss", function()
	local f = fixture(); local source = "speed = 1\nprint(speed)\n"; f.write("a.lua", source)
	local function stage(edit) return f.call("project_patch", { operations = { { path = "a.lua", expected_hash = f.hash(source), edits = { edit } } } }) end
	local many = stage({ old_text = "speed", new_text = "pace%1" })
	check("a repeated match names its edit and lines", not many.ok and many.text:find("a.lua: edit 1: old_text matches more than once (lines 1 and 2)", 1, true))
	local all = stage({ old_text = "speed", new_text = "pace%1", replace_all = true })
	check("replace_all changes each one literally", all.ok and f.call("project_patch_apply", { patch_id = all.data.patchId }).ok and f.read("a.lua") == "pace%1 = 1\nprint(pace%1)\n")
	f.write("a.lua", source)
	check("a miss says how the line differs", stage({ old_text = "  speed = 1\n  print(pace)", new_text = "" }).text:find("line 2 is `print(speed)` where old_text has `print(pace)`", 1, true))
	f.close()
end)

suite.case("failed tests name the project's own lines", function()
	local f = fixture(); f.start()
	local manifest = f.h.json.decode(f.read("Example/uai.project.json"))
	local id = manifest.tests[1]; local path = "Example/" .. manifest.modules[id]
	f.write(path, 'local settings = require("settings")\nreturn {\n\tcrashes = function(t)\n\t\tlocal missing = settings.nothing\n\t\treturn missing.field\n\tend,\n\tdiffers = function(t)\n\t\tt.same({ a = { b = 1 } }, { a = { b = 2 } })\n\tend,\n'
		.. '\textra = function(t) t.same({ 1, 2 }, { 1 }) end,\n\tpasses = function(t)\n\t\tt.same({ 1, { x = "y" } }, { 1, { x = "y" } })\n\t\tt.near(0.1 + 0.2, 0.3)\n\t\tt.near(5, 6, 1)\n\tend,\n\tfar = function(t) t.near(5, 6) end,\n}')
	local tested = f.call("script_test", { manifest = "Example/uai.project.json", modules = { id } })
	local errors = {}
	for _, case in ipairs(tested.data.cases) do errors[case.name] = case.error or "" end
	check("equal contents and close numbers pass", tested.data.passed == 1 and errors.passes == "" and tested.data.failed == 4)
	check("an error names the file, its line and its text", errors.crashes:find("files/" .. path .. ":5:", 1, true) and errors.crashes:find("\n  5 | return missing.field", 1, true))
	check("a difference names the field", errors.differs:find("files/" .. path .. ":8: value.a.b: expected 2, got 1", 1, true))
	check("an extra entry is a difference", errors.extra:find("value.2: unexpected 2", 1, true))
	check("numbers too far apart fail", errors.far:find("Expected 6 within 0.001, got 5", 1, true))
	check("no generated lines remain", not (errors.crashes .. errors.differs):find("UAI run_luau", 1, true))
	f.healthy(); f.close()
end)

suite.case("stale and ambiguous changes cause zero writes", function()
	local f = fixture(); f.write("a.lua", "return 1"); f.write("b.lua", "return 2")
	local staged = f.call("project_patch", { operations = {
		{ path = "a.lua", expected_hash = f.hash("return 1"), content = "return 3" },
		{ path = "b.lua", expected_hash = f.hash("return 2"), content = "return 4" },
	} })
	check("proposal staged", staged.ok)
	f.write("b.lua", "external")
	check("preflight checks all files", not f.call("project_patch_apply", { patch_id = staged.data.patchId }).ok and f.read("a.lua") == "return 1" and f.read("b.lua") == "external")
	f.write("repeat.lua", "x x")
	check("ambiguous edit refused", not f.call("project_patch", { operations = { { path = "repeat.lua", expected_hash = f.hash("x x"), edits = { { old_text = "x", new_text = "y" } } } } }).ok)
	check("stale replacement hash refused", not f.call("project_patch", { operations = { { path = "a.lua", expected_hash = "wrong", content = "lost" } } }).ok)
	f.close()
end)

suite.case("proposals are conversation-owned and expire", function()
	local f = fixture()
	local staged = f.call("project_scaffold", { directory = "Example" }); local id = staged.data.patchId
	local other = f.dispatch("project_patch_read", { patch_id = id }, { session = {}, aborted = function() return false end })
	check("another conversation cannot inspect", not other.ok)
	local item = assert(f.env.require("runtime/project_patch").get(id, f.ctx)); item.expires = -1
	check("expired proposal cannot apply", not f.call("project_patch_apply", { patch_id = id }).ok and f.read("Example/main.lua") == nil)
	f.close()
end)

suite.case("permission revocation and cancellation block mutations", function()
	local f = fixture(); local staged = f.call("project_scaffold", { directory = "Example" })
	local registry = f.registry; registry.setGroupEnabled("coding", false)
	check("disabled coding group blocks apply", not f.call("project_patch_apply", { patch_id = staged.data.patchId }).ok and f.read("Example/main.lua") == nil)
	registry.setGroupEnabled("coding", true)
	f.ctx.aborted = function() return true end
	check("cancelled call writes nothing", not f.call("project_patch_apply", { patch_id = staged.data.patchId }).ok and f.read("Example/main.lua") == nil)
	f.close()
end)

suite.case("partial host failure retains recovery source without claiming atomicity", function()
	local f = fixture(); f.write("a.lua", "a"); f.write("b.lua", "b")
	local staged = f.call("project_patch", { operations = {
		{ path = "a.lua", expected_hash = f.hash("a"), content = "new-a" },
		{ path = "b.lua", expected_hash = f.hash("b"), content = "new-b" },
	} })
	local caps = f.env.require("runtime/caps"); local write = caps.fn.writefile
	caps.fn.writefile = function(path, content) if path == "UAI/files/b.lua" then return false end; return write(path, content) end
	local applied = f.call("project_patch_apply", { patch_id = staged.data.patchId })
	check("partial failure is explicit", not applied.ok and applied.data.status == "partial" and applied.data.atomic == false and f.read("a.lua") == "new-a" and f.read("b.lua") == "b")
	caps.fn.writefile = write
	check("untouched plus applied versions can restore", f.call("project_patch_restore", { patch_id = staged.data.patchId }).ok and f.read("a.lua") == "a" and f.read("b.lua") == "b")
	f.close()
end)

suite.case("read-back mismatch and external edits never get blindly restored", function()
	local f = fixture(); f.write("a.lua", "original")
	local staged = f.call("project_patch", { operations = { { path = "a.lua", expected_hash = f.hash("original"), content = "replacement" } } })
	local caps = f.env.require("runtime/caps"); local write = caps.fn.writefile
	caps.fn.writefile = function(path) return write(path, "partial") end
	local applied = f.call("project_patch_apply", { patch_id = staged.data.patchId })
	check("unverified bytes fail", not applied.ok and applied.data.status == "partial" and f.read("a.lua") == "partial")
	caps.fn.writefile = write
	check("unknown partial bytes prevent restore", not f.call("project_patch_restore", { patch_id = staged.data.patchId }).ok and f.read("a.lua") == "partial")
	local original = f.call("project_patch_read", { patch_id = staged.data.patchId, path = "a.lua", section = "before" })
	check("original bytes remain inspectable", original.ok and original.text:find("original", 1, true))
	f.close()
end)

suite.case("patches cannot clobber unsaved editor documents", function()
	local f = fixture(); f.write("a.lua", "return 1")
	local store, files = f.env.require("runtime/code_store"), f.env.require("runtime/code_files")
	local doc = assert(store.create("a.lua", "return 9", {}))
	files.bindings[doc.id] = { path = "files/a.lua", base = "return 1" }
	local staged = f.call("project_patch", { operations = { { path = "a.lua", expected_hash = f.hash("return 1"), content = "return 2" } } })
	check("dirty draft blocks apply", not f.call("project_patch_apply", { patch_id = staged.data.patchId }).ok and f.read("a.lua") == "return 1" and doc.source == "return 9")
	f.close()
end)

suite.case("path traversal, aliases, directories and oversized sources are rejected", function()
	local f = fixture()
	for _, path in ipairs({ "../config.json", "pastes/a.lua", "C:/a.lua", "x/../a.lua", "NUL.lua" }) do
		check("invalid path rejected " .. path, not f.call("project_patch", { operations = { { path = path, create = true, content = "" } } }).ok)
	end
	check("case alias rejected", not f.call("project_patch", { operations = { { path = "a.lua", create = true, content = "" }, { path = "A.lua", create = true, content = "" } } }).ok)
	check("parent/child destinations rejected", not f.call("project_patch", { operations = { { path = "a", create = true, content = "" }, { path = "a/b.lua", create = true, content = "" } } }).ok)
	check("oversized source rejected", not f.call("project_patch", { operations = { { path = "a.lua", create = true, content = string.rep("x", 256001) } } }).ok)
	check("binary source rejected", not f.call("project_patch", { operations = { { path = "a.lua", create = true, content = "a\0b" } } }).ok)
	f.close()
end)

suite.case("lexical maps skip strings/comments and retain source locations", function()
	local f = fixture()
	local scan = f.run(function() return f.env.require("runtime/project_source").scan('-- require("fake")\nlocal text = [[require("fake2")]]\nlocal settings = require("settings")\nfunction M.run() return text end\n', f.ctx) end)
	check("only real literal require is listed", #scan.imports == 1 and scan.imports[1].id == "settings" and scan.imports[1].line == 3)
	check("qualified function and locals are outlined", scan.symbols[#scan.symbols].name == "M.run" and scan.symbols[#scan.symbols].line == 4)
	f.close()
end)

suite.case("analysis reports syntax, missing imports and cycles without executing", function()
	local f = fixture(); f.start()
	f.write("Example/main.lua", '_G.projectWasExecuted = true\nlocal missing = require("missing")\nreturn missing')
	local missing = f.call("script_analyze", { manifest = "Example/uai.project.json" })
	check("missing dependency diagnosed without effects", not missing.ok and missing.data.diagnostics[1].code == "missing_module" and not f.h.sandbox._G.projectWasExecuted)
	check("bad project does not build", not f.call("project_build", { manifest = "Example/uai.project.json", output = "out.lua" }).ok and f.read("out.lua") == nil)
	f.write("Example/main.lua", 'return require("settings")'); f.write("Example/settings.lua", 'return require("main")')
	local cycle = f.call("script_analyze", { manifest = "Example/uai.project.json" })
	check("cycle diagnosed", not cycle.ok and cycle.data.errors > 0)
	f.write("broken.lua", "local =")
	local broken = f.call("script_analyze", { path = "broken.lua" })
	check("compiler reports source syntax", not broken.ok and broken.data.diagnostics[1].code == "syntax" and broken.data.hash and broken.data.diagnostics[1].text == "local =")
	f.close()
end)

suite.case("analysis adds likely faults as advice and still passes", function()
	local f = fixture(); f.start()
	f.write("Example/main.lua", 'local settings = require("settings")\nif settings.enabled or true then settings.name = "changed" end\nreturn settings')
	local analyzed = f.call("script_analyze", { manifest = "Example/uai.project.json" })
	check("a project with likely faults has no error or warning", analyzed.ok and analyzed.data.errors == 0 and analyzed.data.warnings == 0)
	check("advice names the file and its line", analyzed.text:find("files/Example/main.lua\nWorth fixing in this source (advice only, nothing is blocked):\n- line 2: `or true`", 1, true))
	check("other files stay out of it", not analyzed.text:find("settings.lua", 1, true))
	check("one saved file gets the same advice", f.call("script_analyze", { path = "Example/main.lua" }).text:find("- line 2: `or true`", 1, true))
	check("the project still builds", f.call("project_build", { manifest = "Example/uai.project.json", output = "Example/dist.lua" }).ok)
	f.write("Example/main.lua", 'local settings = require("settings")\nreturn fixtures.name or settings')
	check("the fixtures a module receives are known", not f.call("script_analyze", { path = "Example/main.lua" }).text:find("Worth fixing", 1, true))
	f.write("Example/main.lua", 'if workspace or true then return require("missing") end')
	check("errors come without advice", not f.call("script_analyze", { manifest = "Example/uai.project.json" }).text:find("Worth fixing", 1, true))
	f.healthy(); f.close()
end)

suite.case("compiler absence is explicit and build cannot overwrite inputs", function()
	local f = fixture(); f.start()
	check("source output rejected", not f.call("project_build", { manifest = "Example/uai.project.json", output = "Example/main.lua" }).ok)
	local caps = f.env.require("runtime/caps"); caps.fn.loadstring = nil
	local analyzed = f.call("script_analyze", { path = "Example/main.lua" })
	check("analysis does not claim type/compiler success", analyzed.data.compilerAvailable == false and analyzed.data.typeChecked == false)
	check("build fails without compiler", not f.call("project_build", { manifest = "Example/uai.project.json", output = "Example/out.lua" }).ok and f.read("Example/out.lua") == nil)
	f.close()
end)

suite.case("tests return failures, fixtures and fresh module state", function()
	local f = fixture(); f.start()
	f.write("Example/settings.lua", "return { count = 0 }")
	f.write("Example/tests/settings.lua", [[local settings = require("settings")
return {
	a = function(t, fixtures) settings.count = 1; fixtures.number = 9; t.truthy(true) end,
	b = function(t, fixtures) t.equal(settings.count, 0); t.equal(fixtures.number, 4); t.raises(function() error("expected") end, "expected") end,
	c = function(t) t.equal(1, 2, "deliberate failure") end,
}
]])
	local tested = f.call("script_test", { manifest = "Example/uai.project.json", fixtures = { number = 4 } })
	check("fresh caches/fixtures and failed assertions", not tested.ok and tested.data.passed == 2 and tested.data.failed == 1)
	check("failure has named case and error", tested.data.cases[3].name == "c" and tested.data.cases[3].error:find("deliberate failure", 1, true))
	f.healthy(); f.close()
end)

suite.case("invalid test exports do not discard results from other modules", function()
	local f = fixture(); f.start()
	local manifest = f.h.json.decode(f.read("Example/uai.project.json"))
	manifest.modules["tests/more"] = "tests/more.lua"; manifest.tests = { "tests/settings", "tests/more" }
	f.write("Example/uai.project.json", f.h.json.encode(manifest))
	f.write("Example/tests/settings.lua", "return { invalid = 42 }")
	f.write("Example/tests/more.lua", "return { works = function(t) t.truthy(true) end }")
	local tested = f.call("script_test", { manifest = "Example/uai.project.json" })
	check("discovery failure and later success are both retained", not tested.ok and tested.data.failed == 1 and tested.data.passed == 1 and tested.data.total == 2)
	check("invalid export is attributed to its module", tested.data.cases[1].module == "tests/settings" and tested.data.cases[1].name == "discovery")
	f.healthy(); f.close()
end)

suite.case("test case limits preserve partial reports and cannot claim success", function()
	local f = fixture(); f.start()
	local manifest = f.h.json.decode(f.read("Example/uai.project.json"))
	manifest.modules["tests/more"] = "tests/more.lua"; manifest.tests = { "tests/settings", "tests/more" }
	f.write("Example/uai.project.json", f.h.json.encode(manifest))
	local function cases(count)
		return "local tests = {}\nfor i=1," .. count .. " do tests[string.format('case%03d',i)] = function(t) _G.projectCases = (_G.projectCases or 0) + 1; t.truthy(true) end end\nreturn tests"
	end
	f.write("Example/tests/settings.lua", cases(60)); f.write("Example/tests/more.lua", cases(60))
	local limited = f.call("script_test", { manifest = "Example/uai.project.json" })
	check("only 100 cases execute", f.h.sandbox.projectCases == 100)
	check("partial passing run remains a failure with an explanation", not limited.ok and limited.text:find("100 passed, 0 failed", 1, true) and limited.text:find("remaining cases were not executed", 1, true))
	f.h.sandbox.projectCases = 0; f.write("Example/tests/more.lua", cases(40))
	local complete = f.call("script_test", { manifest = "Example/uai.project.json" })
	check("exactly 100 declared cases can succeed", complete.ok and f.h.sandbox.projectCases == 100)
	f.healthy(); f.close()
end)

suite.case("test preparation binds source across approval", function()
	local f = fixture(); f.start()
	local tool = f.registry.get("script_test")
	local prepared = f.run(function() return tool.prepare({ manifest = "Example/uai.project.json" }, f.ctx) end)
	f.write("Example/main.lua", "error('changed after approval')")
	local result = f.run(function() return tool.run({ manifest = "Example/uai.project.json" }, f.ctx, prepared) end)
	check("changed approved source is not run", not result.ok and result.text:find("changed", 1, true))
	f.close()
end)

suite.case("main and subagent prompts explain the project workflow and limits", function()
	local f = fixture(); local prompt = f.env.require("agent/prompt")
	for _, text in ipairs({ prompt.build(), prompt.subagent("Build a script") }) do
		check("project workflow is present", text:find("project_scaffold", 1, true) and text:find("project_patch_read", 1, true) and text:find("script_test", 1, true))
		local normalized = text:gsub("%s+", " ")
		check("review build inspection and affected tests remain ordered", normalized:find("Review inputs, project_build, inspect output, script_test affected cases", 1, true))
		check("native tests state their shared-state scope", normalized:find("Tests share native state", 1, true))
		check("mock checks state unavailable rendering input and server coverage", normalized:find("mocks do not prove rendering/input/server behavior", 1, true))
		check("static analysis states its syntax and type limits", normalized:find("script_analyze checks syntax/literal dependencies, not types", 1, true))
	end
	f.close()
end)

suite.finish()
