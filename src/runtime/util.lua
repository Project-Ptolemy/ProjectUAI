-- Small, dependency-free helpers shared by every layer. Nothing here may
-- require another module: this is the bottom of the tree.
return function(env)
	local M = {}

	-- Strings ---------------------------------------------------------------

	function M.trim(text)
		text = tostring(text or "")
		-- Finds each end directly. The usual `^%s*(.-)%s*$` retries the end at every
		-- character, and a long run of spaces inside a file or a reply froze the client.
		local first = text:find("%S")
		return first and text:match(".*%S", first) or ""
	end

	function M.startsWith(text, prefix)
		return tostring(text):sub(1, #prefix) == prefix
	end

	function M.endsWith(text, suffix)
		return suffix == "" or tostring(text):sub(-#suffix) == suffix
	end

	-- Makes a literal safe to drop into a Lua pattern. Forgetting this is the
	-- classic source of "why does searching for a dot match everything".
	function M.escapePattern(text)
		return (tostring(text):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%1"))
	end

	-- A Lua pattern for text that was lowercased first. Lowering the whole pattern
	-- would turn a class into its opposite: "%S" into "%s".
	function M.lowerPattern(pattern)
		return (tostring(pattern):gsub("[\195-\225][\128-\191]+", M.lower):gsub("(%%?)(.)", function(escape, char)
			if escape == "" then return char:lower() end
			return escape .. (char == "u" and "a" or char == "U" and "A" or char)
		end))
	end

	-- Whether Lua can run this pattern. Matching it against an empty string is not
	-- enough: "a[" fails only once the text contains an "a".
	function M.validPattern(pattern)
		local at, open, captures = pattern:sub(1, 1) == "^" and 2 or 1, {}, {}
		local function class()
			at = at + 1
			if pattern:sub(at, at) == "^" then at = at + 1 end
			repeat
				if at > #pattern then return false end
				at = at + (pattern:sub(at, at) == "%" and 2 or 1)
			until pattern:sub(at, at) == "]"
			at = at + 1
			return true
		end
		while at <= #pattern do
			local char, after = pattern:sub(at, at), pattern:sub(at + 1, at + 1)
			if char == "%" then
				if after == "" then return false
				elseif after == "b" then
					if at + 3 > #pattern then return false end
					at = at + 4
				elseif after == "f" then
					at = at + 2
					if pattern:sub(at, at) ~= "[" or not class() then return false end
				elseif after:find("%d") then
					if captures[tonumber(after)] ~= true then return false end
					at = at + 2
				else at = at + 2 end
			elseif char == "[" then
				if not class() then return false end
			elseif char == "(" then
				if #captures >= 32 then return false end
				captures[#captures + 1] = false
				open[#open + 1] = #captures
				at = at + 1
			elseif char == ")" then
				if #open == 0 then return false end
				captures[table.remove(open)] = true
				at = at + 1
			else at = at + 1 end
		end
		return #open == 0
	end

	-- Lower case for searching. string.lower only knows A to Z, so names and translated
	-- labels with accented Latin or Cyrillic letters would match one case only. The
	-- result has the length of the text, which keeps positions found in it valid.
	local LOWER, UPPER = {}, {}
	do
		local function put(code, to)
			local function char(value)
				if value < 0x800 then return string.char(192 + math.floor(value / 64), 128 + value % 64) end
				return string.char(224 + math.floor(value / 4096), 128 + math.floor(value / 64) % 64, 128 + value % 64)
			end
			LOWER[char(code)], UPPER[char(to)] = char(to), char(code)
		end
		for code = 0xC0, 0xDE do if code ~= 0xD7 then put(code, code + 32) end end
		-- Upper and lower case alternate here. The gaps are letters without a pair.
		for _, range in ipairs({ { 0x100, 0x12E }, { 0x132, 0x136 }, { 0x139, 0x147 }, { 0x14A, 0x176 }, { 0x179, 0x17D },
			{ 0x1A0, 0x1A0 }, { 0x1AF, 0x1AF }, { 0x1E00, 0x1E94 }, { 0x1EA0, 0x1EFE } }) do
			for code = range[1], range[2], 2 do put(code, code + 1) end
		end
		for code = 0x400, 0x40F do put(code, code + 80) end
		for code = 0x410, 0x42F do put(code, code + 32) end
	end
	function M.lower(text)
		text = text:lower()
		if not text:find("[\195-\225]") then return text end
		return (text:gsub("[\195-\209][\128-\191]", LOWER):gsub("\225[\184-\187][\128-\191]", LOWER))
	end
	function M.upper(text)
		return (text:upper():gsub("[\195-\209][\128-\191]", UPPER):gsub("\225[\184-\187][\128-\191]", UPPER))
	end

	-- Whether a search finds this text: the phrase as typed, or each of its words
	-- somewhere. Someone who asks for "door key" also means "the key to the door".
	function M.matches(text, query)
		query = M.lower(M.trim(query))
		if query == "" then return true end
		text = M.lower(tostring(text or ""))
		if text:find(query, 1, true) then return true end
		if not query:find("%s") then return false end
		for word in query:gmatch("%S+") do
			if not text:find(word, 1, true) then return false end
		end
		return true
	end

	function M.split(text, separator)
		local out = {}
		local pattern = "([^" .. M.escapePattern(separator) .. "]+)"
		for piece in tostring(text):gmatch(pattern) do out[#out + 1] = piece end
		return out
	end

	function M.lines(text)
		local out = {}
		for line in (tostring(text) .. "\n"):gmatch("(.-)\n") do out[#out + 1] = line end
		if out[#out] == "" then table.remove(out) end
		return out
	end

	-- UTF-8 -----------------------------------------------------------------

	-- Written by hand because the LuaJIT the test suite runs under has no `utf8` library,
	-- and a helper this far down the tree has to work in both. The client's own library
	-- only speeds up the valid case (`nativeLength` below).
	--
	-- Why any of this exists: HttpService:JSONEncode raises "Can't convert to JSON" the
	-- moment a single string anywhere in the payload is not valid UTF-8. It is a C
	-- function, so the error carries no position and no clue. Three separate things in
	-- here used to produce such bytes -- an HTML entity above 127 decoded with
	-- string.char, a percent-escape decoded the same way, and every cut in truncate and
	-- ellipsis, which index in bytes and will happily bisect an em dash. Any one of them
	-- poisons the conversation *permanently*, because the tool result is appended to the
	-- message history and every following request re-encodes the whole history.
	--
	-- U+FFFD written as its three bytes so this file stays ASCII.
	local REPLACEMENT = "\239\191\189"
	-- Requests and checkpoints repeatedly encode the same immutable history.
	-- Retain bounded repair outcomes so long Unicode strings are not rescanned
	-- for each wrapper, state pulse, retry and save. Small identity/key strings
	-- never enter this cache; both original and changed bytes count toward it.
	-- Two generations hold them: a conversation longer than either one still hits
	-- every time, where evicting the oldest entry would always miss the next string.
	local TEXT_CACHE_BYTES, TEXT_CACHE_ITEMS, TEXT_CACHE_MIN = 2 * 1024 * 1024, 1024, 256
	local textCache, textCacheOld, textCacheCount, textCacheBytes = {}, {}, 0, 0
	local function remember(source, entry)
		if textCacheCount >= TEXT_CACHE_ITEMS or textCacheBytes + entry.bytes > TEXT_CACHE_BYTES then
			textCacheOld, textCache, textCacheCount, textCacheBytes = textCache, {}, 0, 0
		end
		textCache[source] = entry
		textCacheCount, textCacheBytes = textCacheCount + 1, textCacheBytes + entry.bytes
	end
	local function cacheText(source, text, changed)
		local bytes = #source + (changed and #text or 0)
		if #source >= TEXT_CACHE_MIN and bytes <= TEXT_CACHE_BYTES then
			remember(source, { text = text, changed = changed, bytes = bytes })
		end
		return text, changed
	end

	-- Valid lead bytes and their sequence lengths, per RFC 3629. 0xC0, 0xC1 and
	-- anything above 0xF4 are never legal leads, and a bare 0x80..0xBF is a
	-- continuation with nothing in front of it.
	local function sequenceWidth(byte)
		if byte < 0x80 then return 1 end
		if byte >= 0xC2 and byte <= 0xDF then return 2 end
		if byte >= 0xE0 and byte <= 0xEF then return 3 end
		if byte >= 0xF0 and byte <= 0xF4 then return 4 end
		return 0
	end

	-- The second byte is the one with a narrowed range: it is what rejects overlong
	-- encodings, the UTF-16 surrogate block, and codepoints past U+10FFFF.
	local function secondRange(lead)
		if lead == 0xE0 then return 0xA0, 0xBF end
		if lead == 0xED then return 0x80, 0x9F end
		if lead == 0xF0 then return 0x90, 0xBF end
		if lead == 0xF4 then return 0x80, 0x8F end
		return 0x80, 0xBF
	end

	local function widthAt(text, index, size)
		local byte = text:byte(index)
		if not byte then return 0 end
		local width = sequenceWidth(byte)
		if width == 0 then return 0 end
		if width == 1 then return 1 end
		if index + width - 1 > size then return 0 end
		local low, high = secondRange(byte)
		local second = text:byte(index + 1)
		if not second or second < low or second > high then return 0 end
		for offset = 2, width - 1 do
			local continuation = text:byte(index + offset)
			if not continuation or continuation < 0x80 or continuation > 0xBF then return 0 end
		end
		return width
	end

	-- Luau's own scanner is many times faster, and it answers for the valid case. It is
	-- used only after it has refused what this module refuses: a stray continuation, an
	-- overlong form, a surrogate, a cut character and a codepoint past U+10FFFF.
	local nativeLength = type(utf8) == "table" and type(utf8.len) == "function" and utf8.len or nil
	if nativeLength then
		local ok, strict = pcall(function()
			for _, bad in ipairs({ "a\128", "\192\128", "\224\128\128", "\237\160\128", "\226\130", "\244\144\128\128", "\255" }) do
				if nativeLength(bad) then return false end
			end
			return nativeLength("") == 0 and nativeLength("a\226\130\172\240\159\152\128") == 3
		end)
		if not ok or not strict then nativeLength = nil end
	end

	function M.validUtf8(text)
		text = tostring(text or "")
		if nativeLength and nativeLength(text) then return true end
		local size = #text
		-- The native pattern scan skips ordinary source/prose runs in one call.
		local index = text:find("[\128-\255]")
		while index do
			local width = widthAt(text, index, size)
			if width == 0 then return false, index end
			index = text:find("[\128-\255]", index + width)
		end
		return true
	end

	-- Returns the repaired string and whether anything had to change. The valid case --
	-- which is nearly every string -- allocates nothing and returns the original.
	function M.sanitise(text)
		text = tostring(text or "")
		local cached = textCache[text]
		if not cached then
			cached = textCacheOld[text]
			if cached then remember(text, cached) end
		end
		if cached then return cached.text, cached.changed end
		if nativeLength and nativeLength(text) then return cacheText(text, text, false) end
		local size = #text
		local index = text:find("[\128-\255]")
		local start = 1
		local out = nil
		while index do
			local width = widthAt(text, index, size)
			if width == 0 then
				out = out or {}
				if start < index then out[#out + 1] = text:sub(start, index - 1) end
				out[#out + 1] = REPLACEMENT
				start, width = index + 1, 1
			end
			index = text:find("[\128-\255]", index + width)
		end
		if not out then return cacheText(text, text, false) end
		if start <= size then out[#out + 1] = text:sub(start) end
		return cacheText(text, table.concat(out), true)
	end
	function M.clearTextCache()
		textCache, textCacheOld, textCacheCount, textCacheBytes = {}, {}, 0, 0
	end

	-- 32-bit DJB2, continued from `value` when given. Four bytes fit in a double
	-- between reductions, so a large source costs a quarter of the steps.
	function M.checksum(text, value)
		value = value or 5381
		local size = #text
		local whole = size - size % 4
		for index = 1, whole, 4 do
			local a, b, c, d = text:byte(index, index + 3)
			value = (value * 1185921 + a * 35937 + b * 1089 + c * 33 + d) % 4294967296
		end
		for index = whole + 1, size do value = (value * 33 + text:byte(index)) % 4294967296 end
		return value
	end

	-- The largest cut point at or below `index` that does not land inside a character.
	-- A cut at `index` keeps text:sub(1, index), which is legal exactly when the byte
	-- after it is not a continuation byte.
	local function cutBefore(text, index)
		if index >= #text then return #text end
		if index < 1 then return 0 end
		local floor = math.max(index - 3, 0)
		while index > floor do
			local byte = text:byte(index + 1)
			if not byte or byte < 0x80 or byte >= 0xC0 then return index end
			index = index - 1
		end
		return index
	end

	-- The same, for a tail slice: shrinks `tail` until text:sub(-tail) starts on a lead
	-- byte.
	local function cutAfter(text, tail)
		local size = #text
		if tail >= size then return size end
		if tail < 1 then return 0 end
		local floor = math.max(tail - 3, 0)
		while tail > floor do
			local byte = text:byte(size - tail + 1)
			if not byte or byte < 0x80 or byte >= 0xC0 then return tail end
			tail = tail - 1
		end
		return tail
	end

	-- Keeps both ends of an over-long value. A tool result that is cut off at the
	-- front loses the summary line and one cut off at the back loses the verdict,
	-- so the middle is what goes.
	--
	-- Both cuts land on a character boundary. They did not, and a limit that happened
	-- to fall inside a curly quote produced a string JSONEncode would not accept --
	-- which killed the turn several seconds later, in the provider adapter, with an
	-- error naming neither this function nor the tool whose output it had cut.
	function M.truncate(text, limit, note)
		text = tostring(text or "")
		if #text <= limit then return text, false end
		local head = math.floor(limit * 0.7)
		local tail = limit - head - 40
		if tail < 40 then
			return text:sub(1, cutBefore(text, limit)) .. "\n... [truncated]", true
		end
		head = cutBefore(text, head)
		tail = cutAfter(text, tail)
		return string.format(
			"%s\n... [%d characters omitted%s] ...\n%s",
			text:sub(1, head), #text - head - tail, note and (", " .. note) or "", text:sub(-tail)
		), true
	end

	function M.ellipsis(text, limit)
		text = tostring(text or ""):gsub("%s+", " ")
		if #text <= limit then return text end
		return text:sub(1, cutBefore(text, math.max(limit - 3, 1))) .. "..."
	end

	function M.indent(text, prefix)
		local out = {}
		for _, line in ipairs(M.lines(text)) do out[#out + 1] = prefix .. line end
		return table.concat(out, "\n")
	end

	function M.pluralise(count, word)
		local many = word
		if count ~= 1 then
			if word:match("child$") then many = word .. "ren"
			elseif word:match("[^aeiou]y$") then many = word:sub(1, -2) .. "ies"
			else many = word .. "s" end
		end
		return tostring(count) .. " " .. many
	end

	function M.urlEncode(text)
		return (tostring(text):gsub("[^%w%-_%.~]", function(c)
			return string.format("%%%02X", string.byte(c))
		end))
	end

	function M.urlDecode(text)
		-- Sanitised on the way out. A percent-escaped UTF-8 URL decodes back to valid
		-- UTF-8, but a Latin-1 escaped one -- %E9 for an accented e -- decodes to a
		-- single byte that is not a legal character on its own, and DuckDuckGo's
		-- redirect parameter is percent-escaped by whoever published the link.
		return (M.sanitise(tostring(text):gsub("%%(%x%x)", function(hex)
			return string.char(tonumber(hex, 16))
		end)))
	end

	-- One codepoint as UTF-8 bytes. Hand-rolled for the same reason as the validator
	-- above: `utf8.char` is not there under LuaJIT.
	function M.utf8Char(code)
		code = tonumber(code)
		if not code or code < 0 or code > 0x10FFFF then return "" end
		-- The surrogate block is not a character and encoding it produces bytes
		-- JSONEncode refuses.
		if code >= 0xD800 and code <= 0xDFFF then return "" end
		if code < 0x80 then return string.char(code) end
		if code < 0x800 then
			return string.char(0xC0 + math.floor(code / 0x40), 0x80 + (code % 0x40))
		end
		if code < 0x10000 then
			return string.char(
				0xE0 + math.floor(code / 0x1000),
				0x80 + (math.floor(code / 0x40) % 0x40),
				0x80 + (code % 0x40))
		end
		return string.char(
			0xF0 + math.floor(code / 0x40000),
			0x80 + (math.floor(code / 0x1000) % 0x40),
			0x80 + (math.floor(code / 0x40) % 0x40),
			0x80 + (code % 0x40))
	end

	local ENTITIES = { lt = "<", gt = ">", quot = '"', apos = "'", ndash = 0x2013, mdash = 0x2014,
		lsquo = 0x2018, rsquo = 0x2019, sbquo = 0x201A, ldquo = 0x201C, rdquo = 0x201D, bdquo = 0x201E,
		bull = 0x2022, hellip = 0x2026, prime = 0x2032, Prime = 0x2033, lsaquo = 0x2039, rsaquo = 0x203A,
		euro = 0x20AC, trade = 0x2122, larr = 0x2190, uarr = 0x2191, rarr = 0x2192, darr = 0x2193, harr = 0x2194,
		minus = 0x2212, infin = 0x221E, asymp = 0x2248, ne = 0x2260, le = 0x2264, ge = 0x2265, check = 0x2713,
		OElig = 0x152, oelig = 0x153, Scaron = 0x160, scaron = 0x161, ensp = " ", emsp = " ", thinsp = " ",
		zwnj = "", zwj = "" }
	-- The Latin-1 names in code order from U+00A0, which is how the standard lists them.
	local latin = 0xA0
	for name in ([[nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr
		deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest
		Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml
		ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig
		agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml
		eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml]]):gmatch("%w+") do
		ENTITIES[name], latin = latin, latin + 1
	end
	-- A plain space wraps, and a soft hyphen only marks where a word may break.
	ENTITIES.nbsp, ENTITIES.shy = " ", ""
	function M.htmlEntities(text)
		return (tostring(text)
			:gsub("&(%a%w*);", function(name)
				local value = ENTITIES[name]
				return type(value) == "number" and M.utf8Char(value) or value
			end)
			-- Both numeric forms, encoded properly. This was `string.char(code)` under a
			-- `code < 256` guard, which is exactly backwards: 128..255 became a single
			-- raw byte -- never valid UTF-8 on its own, and `&#160;` alone was enough to
			-- take down every subsequent request in the conversation -- while anything
			-- above 255, such as a curly apostrophe, was silently deleted.
			:gsub("&#[xX](%x+);", function(hex) return M.utf8Char(tonumber(hex, 16)) end)
			:gsub("&#(%d+);", function(digits) return M.utf8Char(tonumber(digits)) end)
			-- Last, or a page explaining "&amp;lt;" would lose what it is explaining.
			:gsub("&amp;", "&"))
	end

	-- Tables ----------------------------------------------------------------

	function M.copy(source)
		local out = {}
		for key, value in pairs(source or {}) do out[key] = value end
		return out
	end

	function M.deepCopy(source, depth)
		depth = (depth or 0) + 1
		if depth > 32 or type(source) ~= "table" then return source end
		local out = {}
		for key, value in pairs(source) do out[key] = M.deepCopy(value, depth) end
		return out
	end

	-- Right wins, and nested tables merge rather than replace, which is what a
	-- persisted config layered over defaults needs. JSON cannot tell an empty list
	-- from an empty object, so an empty table replaces a list but leaves an object's
	-- defaults alone.
	function M.merge(base, override)
		local out = M.deepCopy(base)
		for key, value in pairs(override or {}) do
			if type(value) == "table" and type(out[key]) == "table"
				and not (M.isArray(value) and (next(value) ~= nil or M.isArray(out[key]))) then
				out[key] = M.merge(out[key], value)
			else
				out[key] = M.deepCopy(value)
			end
		end
		return out
	end

	function M.isArray(value)
		if type(value) ~= "table" then return false end
		local count = 0
		for key in pairs(value) do
			if type(key) ~= "number" then return false end
			count = count + 1
		end
		return count == #value
	end

	function M.keys(source, sorted)
		local out = {}
		for key in pairs(source or {}) do out[#out + 1] = key end
		if sorted then
			table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
		end
		return out
	end

	function M.count(source)
		local n = 0
		for _ in pairs(source or {}) do n = n + 1 end
		return n
	end

	function M.map(list, fn)
		local out = {}
		for index, value in ipairs(list or {}) do out[index] = fn(value, index) end
		return out
	end

	function M.filter(list, fn)
		local out = {}
		for index, value in ipairs(list or {}) do
			if fn(value, index) then out[#out + 1] = value end
		end
		return out
	end

	function M.find(list, fn)
		for index, value in ipairs(list or {}) do
			if fn(value, index) then return value, index end
		end
		return nil
	end

	function M.slice(list, from, to)
		local out = {}
		for index = math.max(from or 1, 1), math.min(to or #list, #list) do
			out[#out + 1] = list[index]
		end
		return out
	end

	function M.reverse(list)
		local out = {}
		for index = #list, 1, -1 do out[#out + 1] = list[index] end
		return out
	end

	function M.concatKeys(source, separator)
		local parts = {}
		for _, key in ipairs(M.keys(source, true)) do
			parts[#parts + 1] = tostring(key) .. "=" .. tostring(source[key])
		end
		return table.concat(parts, separator or ", ")
	end

	-- Numbers ---------------------------------------------------------------

	function M.clamp(value, low, high)
		if value < low then return low end
		if value > high then return high end
		return value
	end

	function M.round(value, places)
		local factor = 10 ^ (places or 0)
		return math.floor(value * factor + 0.5) / factor
	end

	function M.lerp(from, to, alpha)
		return from + (to - from) * alpha
	end

	-- A provider or a saved file can supply NaN or an infinity, and "%d" raises on both.
	local function finite(value)
		local number = tonumber(value) or 0
		if number ~= number or number == math.huge or number == -math.huge then return 0 end
		return number
	end

	function M.formatNumber(value)
		value = finite(value)
		local text = string.format("%d", math.floor(value))
		local sign, digits = text:match("^(%-?)(%d+)$")
		local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
		return sign .. grouped
	end

	-- Grouped digits are right for a count someone might read out -- five thousand
	-- messages -- and wrong for one they only need the magnitude of: a billion tokens
	-- as thirteen characters of digits is a number nobody parses at a glance, and it
	-- is what a fixed-width tile has to fit.
	function M.formatCompact(value)
		local number = finite(value)
		local sign = ""
		if number < 0 then
			sign = "-"
			number = -number
		end
		local function trim(text)
			return (text:gsub("%.0$", ""))
		end
		-- The thresholds sit at the value that rounds up, so 999,960 is "1M", not "1000K".
		if number >= 999950000 then
			return sign .. trim(string.format("%.1f", number / 1000000000)) .. "B"
		end
		if number >= 999950 then
			return sign .. trim(string.format("%.1f", number / 1000000)) .. "M"
		end
		if number >= 10000 then
			return sign .. trim(string.format("%.1f", number / 1000)) .. "K"
		end
		return sign .. M.formatNumber(number)
	end

	function M.formatDuration(ms)
		ms = math.max(0, finite(ms))
		if ms < 1000 then return string.format("%dms", math.floor(ms)) end
		if ms < 59950 then return string.format("%.1fs", ms / 1000) end
		ms = math.max(ms, 60000)
		if ms >= 86400000 then return string.format("%dd %dh", math.floor(ms / 86400000), math.floor((ms % 86400000) / 3600000)) end
		if ms >= 3600000 then return string.format("%dh %dm", math.floor(ms / 3600000), math.floor((ms % 3600000) / 60000)) end
		return string.format("%dm %ds", math.floor(ms / 60000), math.floor((ms % 60000) / 1000))
	end

	function M.uid(prefix)
		M.__counter = (M.__counter or 0) + 1
		return (prefix or "id") .. "_" .. tostring(M.__counter) .. "_" ..
			string.format("%x", math.floor((tonumber(tostring(os.time())) or 0) % 65536))
	end

	-- JSON ------------------------------------------------------------------

	-- JSONEncode turns an empty table into `[]`, which is correct for an empty
	-- list and wrong for an empty object -- and every OpenAI-compatible gateway
	-- rejects `"properties": []`. Rather than patching known key names out of the
	-- finished string, an intentionally empty object is marked here and the marker
	-- is swapped for `{}` after encoding.
	-- The token is deliberately alphanumeric: it is substituted out of the encoded
	-- string with gsub, and a '-' or ':' in it would be read as pattern syntax.
	local EMPTY_MARK = "__uai_empty_object"
	local EMPTY_TOKEN = "uai0e4b1c9fEMPTYOBJECT"

	function M.emptyObject()
		return { [EMPTY_MARK] = true }
	end

	function M.isEmptyObject(value)
		return type(value) == "table" and value[EMPTY_MARK] == true
	end

	-- JSON that is already encoded, spliced into the next M.encode unchanged. Only
	-- text produced by M.encode belongs here; it is never validated again.
	local RawJson = {}
	local rawSerial = 0
	function M.rawJson(text) return setmetatable({ text = text }, RawJson) end

	-- The one place every outbound value passes through, and therefore the one place
	-- worth scrubbing at.
	--
	-- JSONEncode raises on four kinds of value, and the walker used to hand all four
	-- straight to it: a string that is not valid UTF-8, a NaN or an infinity, a
	-- function/userdata/thread, and a table key that is neither string nor number. The
	-- first is the one that actually happened -- a web search's scraped snippet -- and
	-- because the offending string was already in the message history by then, the
	-- retry, the retry's retry and every later turn all died at the same line with the
	-- same positionless error.
	--
	-- Strings are handled *before* the depth bail-out below, or a string nested deeper
	-- than the limit would slip past unscrubbed.
	local function prepare(value, depth, raw)
		local kind = type(value)
		if kind == "string" then return (M.sanitise(value)) end
		if kind == "number" then
			-- NaN is the only value not equal to itself; the infinities compare equal to
			-- math.huge. All three encode as bare NaN/Infinity tokens, which is not JSON.
			if value ~= value then return 0 end
			if value == math.huge or value == -math.huge then return 0 end
			return value
		end
		if kind == "function" or kind == "userdata" or kind == "thread" then
			-- Replaced rather than dropped: dropping a value leaves a hole in an array and
			-- silently loses a field from an object, and this is a bug worth being able to
			-- see in the payload.
			return "<" .. kind .. ">"
		end
		depth = (depth or 0) + 1
		if depth > 48 or kind ~= "table" then return value end
		if M.isEmptyObject(value) then return EMPTY_TOKEN end
		if raw and getmetatable(value) == RawJson then
			raw[#raw + 1] = value.text
			return raw.token .. tostring(#raw)
		end
		local out = {}
		for key, item in pairs(value) do
			local keyKind = type(key)
			if keyKind == "string" then
				out[(M.sanitise(key))] = prepare(item, depth, raw)
			elseif keyKind == "number" then
				out[key] = prepare(item, depth, raw)
			end
		end
		return out
	end

	function M.encode(value)
		-- Fresh per call, so text in the payload cannot name a splice point.
		rawSerial = rawSerial + 1
		local raw = {}
		raw.token = "uaiRawJson" .. tostring(rawSerial) .. "x" .. tostring(raw):gsub("%W", "") .. "x"
		local body = env.hs:JSONEncode(prepare(value, 0, raw))
		body = body:gsub('"' .. EMPTY_TOKEN .. '"', "{}")
		if #raw == 0 then return body end
		return (body:gsub('"' .. raw.token .. '(%d+)"', function(index) return raw[tonumber(index)] end))
	end

	-- Never throws. Callers get nil plus the reason, because a malformed body from
	-- a third-party gateway is an expected condition, not a bug.
	function M.decode(text)
		if type(text) ~= "string" or text == "" then return nil, "empty body" end
		local ok, result = pcall(function() return env.hs:JSONDecode(text) end)
		if not ok then return nil, tostring(result) end
		return result
	end

	-- Settings are read by dotted path on every loop step and most redraws, nearly
	-- always with the same few hundred names, so each is split once.
	local paths, pathCount = {}, 0
	local function pathParts(path)
		local parts = paths[path]
		if parts then return parts end
		parts = M.split(path, ".")
		if type(path) == "string" then
			if pathCount >= 1024 then paths, pathCount = {}, 0 end
			paths[path], pathCount = parts, pathCount + 1
		end
		return parts
	end

	-- Best-effort read of a value at a dotted path: get(cfg, "ui.window.width").
	function M.get(source, path, fallback)
		local node = source
		for _, part in ipairs(pathParts(path)) do
			if type(node) ~= "table" then return fallback end
			node = node[part]
		end
		if node == nil then return fallback end
		return node
	end

	function M.set(source, path, value)
		local parts = pathParts(path)
		local node = source
		for index = 1, #parts - 1 do
			local key = parts[index]
			if type(node[key]) ~= "table" then node[key] = {} end
			node = node[key]
		end
		node[parts[#parts]] = value
		return source
	end

	return M
end
