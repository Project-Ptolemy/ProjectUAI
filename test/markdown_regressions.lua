-- Focused inline-markdown regressions; no Roblox client or network needed.
local colour = { ToHex = function() return "CCAABB" end }
local theme = { color = { accentHot = colour, textTertiary = colour }, codeFontEnumName = "Code" }
local markdown = assert(loadfile("src/ui/markdown.lua"))()({
	require = function(id)
		if id == "ui/theme" then return theme end
		if id == "runtime/util" then return assert(loadfile("src/runtime/util.lua"))()({}) end
		error("unexpected dependency: " .. tostring(id))
	end,
})
local checked = 0
local function check(label, source, expected)
	local actual = markdown.inline(source)
	assert(actual == expected, label .. "\nexpected: " .. expected .. "\nactual: " .. actual)
	checked = checked + 1
end

check("snake-case identifier", "foo_bar_baz", "foo_bar_baz")
check("double-underscore identifier", "foo__bar__baz", "foo__bar__baz")
check("triple-underscore identifier", "foo___bar___baz", "foo___bar___baz")
check("leading identifier underscores", "__init__method", "__init__method")
check("numeric identifier boundaries", "version_2_beta", "version_2_beta")
check("ordinary emphasis", "Read _this_ now.", "Read <i>this</i> now.")
check("start and end boundaries", "_this_", "<i>this</i>")
check("adjacent emphasis", "_one_ _two_ _three_", "<i>one</i> <i>two</i> <i>three</i>")
check("punctuation boundaries", "(_yes_), _indeed_!", "(<i>yes</i>), <i>indeed</i>!")
check("bold underscores", "__strong__", "<b>strong</b>")
check("bold italic underscores", "___both___", "<b><i>both</i></b>")
check("mixed identifier and emphasis", "foo_bar _yes_", "foo_bar <i>yes</i>")
check("asterisk emphasis unchanged", "*yes* **strong**", "<i>yes</i> <b>strong</b>")
check("nested emphasis", "**strong _inside_**", "<b>strong <i>inside</i></b>")
check("escaped rich text", "_a < b & c_", "<i>a &lt; b &amp; c</i>")
local tick = string.char(96)
check("inline code stays literal", tick .. "foo_bar_baz * _" .. tick,
	'<font color="#CCAABB"><font face="Code">foo_bar_baz * _</font></font>')
check("escaped inline code", tick .. "<value>&" .. tick,
	'<font color="#CCAABB"><font face="Code">&lt;value&gt;&amp;</font></font>')
check("links keep identifiers", "[snake_case_name](https://example.test/foo_bar_baz)",
	'<b>snake_case_name</b> <font color="#CCAABB">https://example.test/foo_bar_baz</font>')
check("backslash escapes are literal", "\\*not emphasis\\* \\_plain\\_ \\| \\\\ \\<tag>",
	"*not emphasis* _plain_ | \\ &lt;tag&gt;")
check("multiple backticks protect pipes and emphasis", "``a ` | **b**``",
	'<font color="#CCAABB"><font face="Code">a ` | **b**</font></font>')
check("code delimiters match the entire run", "``a ` b``",
	'<font color="#CCAABB"><font face="Code">a ` b</font></font>')
check("unmatched code runs stay visible", "before ``a | b` after", "before ``a | b` after")
check("code span edge-space normalisation", "`` `a` ``",
	'<font color="#CCAABB"><font face="Code">`a`</font></font>')
check("code span all-space content survives", "`   `",
	'<font color="#CCAABB"><font face="Code">   </font></font>')
check("backslashes do not escape code closers", "`a\\` tail",
	'<font color="#CCAABB"><font face="Code">a\\</font></font> tail')
check("escaped first tick leaves a shorter opener", "\\``a|b`",
	'`<font color="#CCAABB"><font face="Code">a|b</font></font>')
check("non-ASCII and markup stay visible", "**東京 café 😀** <font size=\"99\">&lt;b&gt;</font>",
	'<b>東京 café 😀</b> &lt;font size=&quot;99&quot;&gt;&amp;lt;b&amp;gt;&lt;/font&gt;')
check("literal placeholder cannot consume content", "\1CODE1\1 `kept`",
	'\1CODE1\1 <font color="#CCAABB"><font face="Code">kept</font></font>')
check("new placeholder cannot be forged", "\1\1\1\1\1 `safe` \1\1\1\1\1",
	'\1\1\1\1\1 <font color="#CCAABB"><font face="Code">safe</font></font> \1\1\1\1\1')
theme.codeFontEnumName = "RobotoMono"
check("code font follows theme", "`café | 東京`",
	'<font color="#CCAABB"><font face="RobotoMono">café | 東京</font></font>')
local escape, escapedCalls = markdown.escape, 0
markdown.escape = function(value) escapedCalls = escapedCalls + 1; return escape(value) end
local long = string.rep("A long café paragraph keeps <markup> & quoted words. ", 1200)
check("long ordinary prose remains exact", long, escape(long))
assert(escapedCalls == 1, "ordinary prose must escape a span once, not every byte")
escapedCalls = 0
check("long prose preserves inline code and escaped punctuation", long .. " `kept <value>` \\*literal\\* tail",
	escape(long) .. ' <font color="#CCAABB"><font face="RobotoMono">kept &lt;value&gt;</font></font> *literal* tail')
assert(escapedCalls <= 8, "ordinary spans must stay bounded around code/escape markers")
markdown.escape = escape
check("spaced asterisks are arithmetic", "2 * 3 * 4 and 2 ** 3 ** 4", "2 * 3 * 4 and 2 ** 3 ** 4")
check("emphasis next to arithmetic still works", "**Total:** 2 * 3 = *six*", "<b>Total:</b> 2 * 3 = <i>six</i>")
check("overlapping markers never cross tags", "**a _b** c_", "**a _b** c_")
check("a bare address is shown once", "[https://a.test](https://a.test)", "<b>https://a.test</b>")
check("images keep their label", "![map](https://a.test/m.png)",
	'<b>map</b> <font color="#CCAABB">https://a.test/m.png</font>')
check("a blank to fill in keeps its underscores", "Name: ______ and ____ done", "Name: ______ and ____ done")
check("two short blanks stay blanks", "___ and ___ or __ and __", "___ and ___ or __ and __")
check("a blank does not disturb emphasis beside it", "______ __bold__ _it_", "______ <b>bold</b> <i>it</i>")
check("break tags become line breaks", "one<br>two<br/>three", "one\ntwo\nthree")

local function items(source)
	local out = {}
	for _, block in ipairs(markdown.blocks(source)) do
		for _, item in ipairs(block.items or {}) do out[#out + 1] = item.depth .. ":" .. (item.marker or "-") .. item.text end
		if not block.items then out[#out + 1] = block.kind .. ":" .. tostring(block.text) end
	end
	return table.concat(out, "|")
end
local function blocks(label, source, expected)
	local actual = items(source)
	assert(actual == expected, label .. "\nexpected: " .. expected .. "\nactual: " .. actual)
	checked = checked + 1
end
blocks("two-space nesting", "- a\n  - b\n    - c\n- d", "0:-a|1:-b|2:-c|0:-d")
blocks("four-space nesting is one level", "1. a\n    - b\n    - c\n2. d", "0:1.a|1:-b|1:-c|0:2.d")
blocks("a dedent returns to its parent", "- a\n    - b\n  - c\n- d", "0:-a|1:-b|1:-c|0:-d")
blocks("an indented line continues its item", "- **Shop**\n  Sells eggs.\n- Dock", "0:-**Shop**\nSells eggs.|0:-Dock")
blocks("an unindented line ends the list", "- a\nDone.", "0:-a|text:Done.")
blocks("closing heading marks are not text", "## Title ##", "heading:Title")
blocks("a heading keeps a sharp sign", "# About C#", "heading:About C#")
blocks("a fence in a list sheds the list's indent", "1. Run:\n   ```lua\n   if a then\n     b()\n   end\n   ```",
	"0:1.Run:|code:if a then\n  b()\nend")
blocks("code fenced on one line stays in the text", "```print(1)```\nDone.", "text:```print(1)```\nDone.")
for source, expected in pairs({
	["[Lua](https://en.wikipedia.org/wiki/Lua_(language)) now"] = "Lua https://en.wikipedia.org/wiki/Lua_(language) now",
	["([a](https://a.b/c))"] = "(a https://a.b/c)",
}) do
	local shown = markdown.inline(source):gsub("<[^>]*>", "")
	assert(shown == expected, "brackets in and around an address\nactual: " .. shown); checked = checked + 1
end
print("markdown regressions: " .. checked .. " passed")
