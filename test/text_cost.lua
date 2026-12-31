-- Text a model, page or file can contain must not cost quadratic time to clean or
-- draw. Work is compared between two lengths, so the machine's speed does not matter.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Text cost")
local case, check = suite.case, suite.check

case("trim matches the plain definition", function()
	local f = F.new(); local util = f.env.require("runtime/util")
	math.randomseed(7)
	local set = { " ", "\n", "\t", "\r", "a", "%", "-", "\195\169", "\0" }
	for _ = 1, 20000 do
		local parts = {}; for index = 1, math.random(0, 8) do parts[index] = set[math.random(#set)] end
		local text = table.concat(parts)
		assert(util.trim(text) == text:match("^%s*(.-)%s*$"), string.format("%q", text))
	end
	check("nothing is lost inside the text", util.trim(" a  b ") == "a  b")
	check("other values read as text", util.trim(nil) == "" and util.trim(5) == "5" and util.trim("  ") == "")
	f.close()
end)

case("awkward runs stay linear", function()
	local f = F.new(); local e = f.env
	local util, markdown = e.require("runtime/util"), e.require("ui/markdown")
	local support, replies = e.require("runtime/support"), e.require("runtime/reply_options")
	local function lua(text) return markdown.highlight(text, "lua") end
	local function json(text) return markdown.highlight(text, "json") end
	local cases = {
		{ "trim", util.trim, " " }, { "inline brackets", markdown.inline, "[" }, { "plain brackets", markdown.plain, "[" },
		{ "unfinished links", markdown.inline, "[a](" }, { "plain links", markdown.plain, "[a](" },
		{ "plain spaces", markdown.plain, " " }, { "Luau digits", lua, "0" }, { "JSON digits", json, "7" },
		{ "error spaces", support.plain, " " }, { "advice spaces", support.sentence, " " },
		{ "log words", e.require("runtime/log").redact, "a_" }, { "log hex", e.require("runtime/log").redact, "0f" },
		{ "reply lines", replies.parse, "\n" }, { "reply sentences", replies.parse, "! " },
	}
	local function cost(fn, unit, size)
		local text, best = "a" .. unit:rep(math.floor(size / #unit)) .. "a", math.huge
		for _ = 1, 3 do local began = os.clock(); fn(text); best = math.min(best, os.clock() - began) end
		return best
	end
	for _, entry in ipairs(cases) do
		-- Quadratic work would take about 64 times as long; the floor hides timer noise.
		local small, large = cost(entry[2], entry[3], 3500), cost(entry[2], entry[3], 28000)
		check(entry[1] .. string.format(" (%.2f ms, %.2f ms)", small * 1000, large * 1000), large < math.max(small, 0.001) * 30)
	end
	f.close()
end)

case("broken web pages stay linear", function()
	local f = F.new(); local e = f.env
	local body, read = nil, nil
	e.require("net/http").send = function()
		return { ok = true, status = 200, body = body, headers = { ["content-type"] = "text/html" } }
	end
	for _, tool in ipairs(e.require("tools/web")) do if tool.name == "web_read" then read = tool end end
	local function page(html) body = html; return read.run({ url = "https://a.example" }, {}) end
	for _, unit in ipairs({ "<a ", "<br ", "<!--", "<script>", "<style>", "<pre>", "<svg>", "<title>", "<a href=x>" }) do
		local function cost(size)
			local html, best = "<html>" .. unit:rep(math.floor(size / #unit)), math.huge
			for _ = 1, 3 do local began = os.clock(); page(html); best = math.min(best, os.clock() - began) end
			return best
		end
		local small, large = cost(10000), cost(80000)
		check("unclosed " .. unit .. string.format(" (%.2f ms, %.2f ms)", small * 1000, large * 1000), large < math.max(small, 0.001) * 30)
	end
	local result = page("<title>First</title><SCRIPT>no()</script ><!-- no --><p>One<br/>two</p><pre a=1>x\n  y</pre><b>end</b>")
	check("a proper page reads as before", result.data.title == "First" and result.text:find("One\ntwo", 1, true)
		and result.text:find("x\n  y", 1, true) and result.text:find("end", 1, true) and not result.text:find("no", 1, true))
	f.close()
end)

case("the rewritten patterns keep their results", function()
	local f = F.new(); local e = f.env
	local markdown, lexer = e.require("ui/markdown"), e.require("runtime/code_lexer")
	check("links keep their label and address", markdown.plain("see [the docs](https://a.example/x) now") == "see the docs now")
	check("trailing spaces leave a line", markdown.plain("a  \t\nb") == "a\nb")
	local function numbers(line)
		local out = {}
		for _, span in ipairs((lexer.line(line))) do if span.kind == "number" then out[#out + 1] = line:sub(span.first, span.last) end end
		return table.concat(out, " ")
	end
	check("numbers are read whole", numbers("0xFFp2 0b101 1_000.5e-3 .5 12. 3") == "0xFFp2 0b101 1_000.5e-3 .5 12. 3")
	check("a concatenation is not a decimal point", numbers("1..2") == "1 2" or numbers("1..2") == "1 .2")
	check("an exponent may follow a bare fraction", numbers(".9E1") == ".9E1")
	check("the relay status is dropped with its spaces", e.require("runtime/support").plain("  Timed out  (599) ") == "  Timed out")
	f.close()
end)
suite.finish()
