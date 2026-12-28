-- The answers a reply is asking for, read from its last lines. Pure and careful:
-- a missed suggestion costs nothing, a wrong one puts words in someone's mouth.
return function(env)
	local util = env.require("runtime/util")
	local M = { limit = 5 }
	local OFFERS = { "do you want me to ", "would you like me to ", "want me to ", "should i ", "shall i " }
	local CHOICES = { "which", "choose", "pick ", "prefer", "option", "what would you like" }

	local function clean(value)
		value = util.trim(value:gsub("%*%*", ""):gsub("`", ""))
		return value
	end
	local function capital(value) return (value:gsub("^%l", string.upper)) end
	-- "Use tweens: smoother but slower" is answered with "Use tweens".
	local function head(value)
		-- Longer than any label or answer made from it.
		value = clean(value):sub(1, 400)
		local first = value:match("^(.-):%s") or value:match("^(.-)%s+%-%s") or value:match("^(.-)%s+\226\128[\147\148]%s") or value
		return util.trim(first:gsub("[%.%?;:]+$", ""))
	end
	local function asksToChoose(line)
		if not line or not line:find("?", 1, true) then return false end
		local lower = line:lower()
		for _, word in ipairs(CHOICES) do if lower:find(word, 1, true) then return true end end
		return false
	end

	local function listed(lines)
		local last = #lines
		local after = not lines[last]:match("^%s*%(?%w[%.%)]%s+%S") and lines[last] or nil
		if after then last = last - 1 end
		local items, first = {}, last
		while first >= 1 do
			local marker, body = lines[first]:match("^%s*%(?(%w)[%.%)]%s+(%S.*)$")
			if not marker then break end
			table.insert(items, 1, { marker = marker, body = body })
			first = first - 1
		end
		if #items < 2 or #items > M.limit then return nil end
		if not asksToChoose(after) and not (after == nil and asksToChoose(lines[first])) then return nil end
		-- Only a real sequence is a set of options: 1, 2, 3 or A, B, C.
		local base = items[1].marker:upper()
		if base ~= "1" and base ~= "A" then return nil end
		local out = {}
		for index, item in ipairs(items) do
			if item.marker:upper():byte() ~= base:byte() + index - 1 then return nil end
			local label = head(item.body)
			if label == "" then return nil end
			out[index] = { label = item.marker .. ". " .. util.ellipsis(label, 44),
				send = item.marker .. ". " .. util.ellipsis(label, 200) }
		end
		return out
	end

	local function offered(line)
		if clean(line):sub(-1) ~= "?" then return nil end
		-- The final sentence only. A question earlier in the paragraph was rhetorical.
		local sentence = clean(line:match("[%.%!%?:]%s+([^%?]-%?)%s*$") or line)
		local again = sentence:match("^.*[%.%!:]%s+(.-)$")
		sentence = again or sentence
		if sentence:sub(-1) ~= "?" then return nil end
		local lower = sentence:lower()
		for _, prefix in ipairs(OFFERS) do
			if lower:sub(1, #prefix) == prefix then
				local rest = sentence:sub(#prefix + 1, -2)
				local _, splits = (" " .. rest:lower()):gsub(" or ", "")
				if splits == 0 then return { { label = "Yes, go ahead", send = "Yes, go ahead." } } end
				if splits > 1 then return nil end
				local at = rest:lower():find(" or ", 1, true)
				if not at then return nil end
				local left, right = rest:sub(1, at - 1):gsub(",%s*$", ""), rest:sub(at + 4)
				if right:lower() == "not" then return { { label = "Yes, go ahead", send = "Yes, go ahead." } } end
				if #left > 48 or #right > 48 or left == "" or right == "" then return nil end
				return { { label = capital(left), send = capital(left) }, { label = capital(right), send = capital(right) } }
			end
		end
		return nil
	end

	function M.parse(text)
		text = tostring(text or "")
		if #text > 65536 then text = text:sub(-65536) end
		local _, fences = ("\n" .. text):gsub("\n[ \t\r]*```", "")
		if fences % 2 == 1 then return {} end
		local lines = {}
		for _, line in ipairs(util.lines(text)) do if util.trim(line) ~= "" then lines[#lines + 1] = line end end
		if #lines == 0 or lines[#lines]:match("^%s*```") then return {} end
		return listed(lines) or offered(lines[#lines]) or {}
	end
	return M
end
