-- Bounded line LCS after stripping common edges. A range too large for that is split at
-- lines both versions hold exactly once; one without such lines is an exact replacement.
return function(env)
	local lexer = env.require("runtime/code_lexer")
	local util = env.require("runtime/util")
	local M = { CELLS = 100000, TOTAL_CELLS = 400000, MAX_DEPTH = 8 }
	-- Pairs of lines that occur once on each side, in an order both sides share.
	local function anchors(a, b, firstA, lastA, firstB, lastB)
		local function once(lines, first, last)
			local at = {}
			for index = first, last do local text = lines[index]; at[text] = at[text] == nil and index or false end
			return at
		end
		local inA, inB = once(a, firstA, lastA), once(b, firstB, lastB)
		-- The longest run of pairs that rises on both sides; `ends` holds its best last pair by length.
		local ends = {}
		for index = firstA, lastA do
			local other = inA[a[index]] and inB[a[index]]
			if other then
				local low, high = 1, #ends + 1
				while low < high do
					local middle = math.floor((low + high) / 2)
					if ends[middle].b < other then low = middle + 1 else high = middle end
				end
				ends[low] = { a = index, b = other, before = ends[low - 1] }
			end
		end
		local found, item = {}, ends[#ends]
		for index = #ends, 1, -1 do found[index] = item; item = item.before end
		return found
	end
	function M.nextHunk(current, direction, count)
		if count < 1 then return 0 end
		if not current or current < 1 then return direction < 0 and count or 1 end
		return (current - 1 + (direction < 0 and -1 or 1)) % count + 1
	end
	function M.describe(comparison)
		local lines = { "+" .. comparison.added .. " / -" .. comparison.removed .. " lines; " .. util.pluralise(#comparison.hunks, "change region") }
		local shown = 0
		for _, row in ipairs(comparison.rows) do
			if row.kind ~= "same" then
				if shown >= 200 then lines[#lines + 1] = "Additional changed lines omitted; inspect the full comparison."; break end
				lines[#lines + 1] = (row.kind == "add" and "+ " or "- ") .. tostring(row.newLine or row.oldLine) .. ": " .. util.ellipsis(row.text, 240)
				shown = shown + 1
			end
		end
		if shown == 0 then lines[#lines + 1] = "Source is unchanged." end
		return table.concat(lines, "\n")
	end
	-- Only what changed, with a few lines around it, so a change deep in a long file reads
	-- as quickly as one at its start.
	function M.changes(comparison, context)
		context = context or 3
		local parts, written = {}, 0
		for _, hunk in ipairs(comparison.hunks) do
			local first, last = math.max(written + 1, hunk.first - context), math.min(#comparison.rows, hunk.last + context)
			if first > written + 1 then parts[#parts + 1] = "..." end
			for index = first, last do
				local row = comparison.rows[index]
				parts[#parts + 1] = (row.kind == "add" and "+ " or row.kind == "remove" and "- " or "  ") .. tostring(row.newLine or row.oldLine) .. " | " .. row.text
			end
			written = math.max(written, last)
		end
		if written < #comparison.rows then parts[#parts + 1] = "..." end
		return #comparison.hunks > 0 and table.concat(parts, "\n") or "Source is unchanged."
	end
	function M.compare(before, after)
		local result = { before = before, after = after, rows = {}, hunks = {}, added = 0, removed = 0, replacement = false }
		if before == after then return result end
		local a, b = lexer.lines(before), lexer.lines(after)
		local cells = 0
		local function row(kind, old, new, text)
			result.rows[#result.rows + 1] = { kind = kind, oldLine = old, newLine = new, text = text }
			if kind == "add" then result.added = result.added + 1 elseif kind == "remove" then result.removed = result.removed + 1 end
		end
		local function lcs(firstA, lastA, firstB, lastB)
			local dp = {}; dp[lastA + 1] = {}
			for i = lastA, firstA, -1 do
				dp[i] = {}
				for j = lastB, firstB, -1 do
					dp[i][j] = a[i] == b[j] and ((dp[i + 1][j + 1] or 0) + 1) or math.max(dp[i + 1][j] or 0, dp[i][j + 1] or 0)
				end
			end
			local i, j = firstA, firstB
			while i <= lastA or j <= lastB do
				if i <= lastA and j <= lastB and a[i] == b[j] then row("same", i, j, a[i]); i, j = i + 1, j + 1
				elseif i <= lastA and (j > lastB or (dp[i + 1][j] or 0) >= (dp[i][j + 1] or 0)) then row("remove", i, nil, a[i]); i = i + 1
				else row("add", nil, j, b[j]); j = j + 1 end
			end
		end
		local function range(firstA, lastA, firstB, lastB, depth)
			while firstA <= lastA and firstB <= lastB and a[firstA] == b[firstB] do
				row("same", firstA, firstB, a[firstA]); firstA, firstB = firstA + 1, firstB + 1
			end
			local tail = 0
			while lastA >= firstA and lastB >= firstB and a[lastA] == b[lastB] do lastA, lastB, tail = lastA - 1, lastB - 1, tail + 1 end
			local size = (lastA - firstA + 1) * (lastB - firstB + 1)
			if size <= M.CELLS and cells + size <= M.TOTAL_CELLS then
				cells = cells + size; lcs(firstA, lastA, firstB, lastB)
			else
				local found = depth < M.MAX_DEPTH and anchors(a, b, firstA, lastA, firstB, lastB) or {}
				if #found == 0 then
					result.replacement = result.replacement or depth == 0
					for i = firstA, lastA do row("remove", i, nil, a[i]) end
					for j = firstB, lastB do row("add", nil, j, b[j]) end
				else
					for _, pair in ipairs(found) do
						range(firstA, pair.a - 1, firstB, pair.b - 1, depth + 1)
						row("same", pair.a, pair.b, a[pair.a]); firstA, firstB = pair.a + 1, pair.b + 1
					end
					range(firstA, lastA, firstB, lastB, depth + 1)
				end
			end
			for offset = 1, tail do row("same", lastA + offset, lastB + offset, a[lastA + offset]) end
		end
		range(1, #a, 1, #b, 0)
		local hunk
		for index, item in ipairs(result.rows) do
			if item.kind == "same" then hunk = nil
			else
				if not hunk then hunk = { first = index, last = index }; result.hunks[#result.hunks + 1] = hunk end
				hunk.last = index
			end
		end
		return result
	end
	return M
end
