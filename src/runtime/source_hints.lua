-- Where something is in a source, in words a reader can act on: the lines an error names,
-- the places an exact edit matches, and why one matched nothing. Hints only ever add to a
-- message; they never decide whether an edit applies or a script runs.
return function(env)
	local util = env.require("runtime/util")
	local codeText = env.require("runtime/code_text")
	local M = { MAX_BYTES = 1024 * 1024, WIDTH = 160 }

	local function shown(line) return util.ellipsis(util.trim(line), M.WIDTH) end

	function M.lineAt(source, offset)
		local _, count = source:sub(1, offset - 1):gsub("\n", "")
		return count + 1
	end
	function M.line(source, number)
		local first, after = codeText.lineRange(source, number, 1)
		if not first or first > #source then return nil end
		return (source:sub(first, after - 1):gsub("\r?\n$", ""))
	end

	-- Numbers of the source lines that `message` names for the chunk `name`. A compiler also
	-- points at the line an unclosed block was opened on.
	function M.named(message, name, blocks)
		local found, seen = {}, {}
		local function add(number)
			number = tonumber(number)
			if number and not seen[number] then seen[number] = true; found[#found + 1] = number end
		end
		for number in message:gmatch(util.escapePattern(name) .. "[\"']?%]?:(%d+)") do add(number) end
		-- Some hosts leave the chunk's name out of a compile error.
		if blocks and #found == 0 then add(message:match("^%s*:?(%d+):")) end
		if blocks then for number in message:gmatch("at line (%d+)") do add(number) end end
		return found
	end
	-- Those lines as text below a message: "  12 | local part = model.Head".
	function M.quote(source, numbers, limit, label)
		local rows = {}
		for _, number in ipairs(numbers) do
			if #rows >= (limit or 3) then break end
			local line = M.line(source, number)
			if line and util.trim(line) ~= "" then rows[#rows + 1] = string.format("\n  %s%d | %s", label or "", number, shown(line)) end
		end
		return table.concat(rows)
	end

	-- The lines on which `wanted` starts, as "3, 18 and 40".
	function M.places(source, wanted, limit)
		local lines, at, line, counted, tries = {}, 1, 1, 1, 0
		while #lines <= (limit or 5) and tries < 10000 do
			tries = tries + 1
			local first = source:find(wanted, at, true)
			if not first then break end
			local _, passed = source:sub(counted, first - 1):gsub("\n", "")
			line, counted, at = line + passed, first, first + 1
			if lines[#lines] ~= line then lines[#lines + 1] = line end
		end
		local more = #lines > (limit or 5)
		if more then lines[#lines] = nil end
		if #lines == 1 and not more then return "both on line " .. lines[1] end
		return "lines " .. table.concat(lines, ", ", 1, #lines - (more and 0 or 1)) .. " and " .. (more and "more" or lines[#lines])
	end

	-- A file with Windows line ends holds the same lines as text typed with plain ones.
	function M.fit(source, wanted, replacement)
		if wanted:find("\r", 1, true) or not wanted:find("\n", 1, true) or not source:find("\r\n", 1, true) then return wanted, replacement end
		if source:find(wanted, 1, true) then return wanted, replacement end
		local other = wanted:gsub("\n", "\r\n")
		if not source:find(other, 1, true) then return wanted, replacement end
		return other, (replacement:gsub("\r\n", "\n"):gsub("\n", "\r\n"))
	end

	-- Why exact text was not found, or "" when nothing similar is there.
	function M.missing(source, wanted)
		if #source > M.MAX_BYTES then return "" end
		local function split(text)
			local raw, plain = {}, {}
			for line in (text .. "\n"):gmatch("(.-)\r?\n") do raw[#raw + 1] = line; plain[#plain + 1] = util.trim(line) end
			return raw, plain
		end
		local _, want = split(wanted)
		while want[1] == "" do table.remove(want, 1) end
		while want[#want] == "" do table.remove(want) end
		if #want == 0 then return "" end
		local raw, have = split(source)
		local best, length = nil, 0
		for at = 1, #have do
			if have[at] == want[1] then
				local run = 1
				while run < #want and have[at + run] == want[run + 1] do run = run + 1 end
				if run > length then best, length = at, run end
				if run == #want then break end
			end
		end
		if not best then return "" end
		if length == #want then
			local last = best + length - 1
			local body = table.concat(raw, "\n", best, math.min(last, best + 11))
			if #body > 1200 or last > best + 11 then body = nil end
			return string.format(" %s the same except for spaces, tabs or blank ends%s", last == best and "Line " .. best .. " is" or "Lines " .. best .. "-" .. last .. " are",
				body and "; copy the text exactly:\n" .. body or ".")
		end
		local at = best + length
		return string.format(" It matches from line %d, but line %d is `%s` where old_text has `%s`.", best, at,
			have[at] and shown(have[at]) or "past the end of the file", shown(want[length + 1]))
	end
	return M
end
