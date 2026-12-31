-- JSON-schema validation, argument coercion, and repair of malformed tool
-- arguments.
--
-- Models emit arguments as a JSON string, and that string is sometimes wrong: cut
-- off mid-object when the completion hit its token limit, wrapped in a code
-- fence, carrying a trailing comma, or using a number where the schema says
-- string. Rejecting those outright wastes a whole turn, so each is repaired where
-- the repair is unambiguous and reported where it is not.
return function(env)
	local util = env.require("runtime/util")

	local M = {}
	local MAX_DEPTH, MAX_VALUES, MAX_ERRORS = 32, 8192, 16

	-- Repair -----------------------------------------------------------------

	-- Repair JSON punctuation and literals, never the source code or file contents
	-- inside a quoted argument. An invalid outer object must not rewrite its data.
	local function outsideStrings(text, transform, inside)
		local parts, at = {}, 1
		while at <= #text do
			local quote = text:find('"', at, true)
			if not quote then parts[#parts + 1] = transform(text:sub(at)); break end
			parts[#parts + 1] = transform(text:sub(at, quote - 1))
			local finish = quote + 1
			while true do
				local found = text:find('["\\]', finish)
				if not found then finish = #text + 1; break end
				if text:sub(found, found) == '"' then finish = found + 1; break end
				finish = found + 2
			end
			local quoted = text:sub(quote, finish - 1)
			parts[#parts + 1] = inside and inside(quoted) or quoted
			at = finish
		end
		return table.concat(parts)
	end

	-- Walks the text tracking string state, so a brace inside a string literal
	-- does not count towards the balance. Also returns the end of a complete outer
	-- object/array; an inner edit's closing brace must never hide an unfinished tail.
	local function scanBalance(text)
		local stack, inString, index = {}, false, 0
		while true do
			index = text:find(inString and '["\\]' or '["{}%[%]]', index + 1)
			if not index then break end
			local char = text:sub(index, index)
			if inString then
				-- An escape also covers the character after it.
				if char == "\\" then index = index + 1 else inString = false end
			else
				if char == '"' then
					inString = true
				elseif char == "{" or char == "[" then
					stack[#stack + 1] = char
				elseif char == "}" or char == "]" then
					local opener = table.remove(stack)
					if opener ~= (char == "}" and "{" or "[") then return nil, false end
					if #stack == 0 then return "", false, index end
				end
			end
		end
		local closers = {}
		for index = #stack, 1, -1 do
			closers[#closers + 1] = (stack[index] == "{") and "}" or "]"
		end
		return table.concat(closers), inString
	end

	function M.repairJson(raw, opts)
		local text = util.trim(raw)
		if text == "" then return {}, "empty arguments treated as {}" end

		-- Fenced output happens when a model narrates its tool call.
		text = text:gsub("^```%a*%s*", ""):gsub("```%s*$", "")
		text = util.trim(text)

		local direct = util.decode(text)
		if type(direct) == "table" then return direct, nil end

		-- Prose around the object is common. Only strip after its matching closer;
		-- the last brace in truncated source may belong to a string or an inner edit.
		local first = text:find("[%{%[]")
		if first then
			local candidate = text:sub(first)
			local _, _, last = scanBalance(candidate)
			if last then
				local slice = candidate:sub(1, last)
				local attempt = util.decode(slice)
				if type(attempt) == "table" then return attempt, "stripped text around the JSON object" end
				text = slice
			else
				text = candidate
			end
		end

		local noTrailing = outsideStrings(text, function(part) return (part:gsub(",%s*([%}%]])", "%1")) end)
		local attempt = util.decode(noTrailing)
		if type(attempt) == "table" then return attempt, "removed a trailing comma" end
		text = noTrailing

		-- Python-flavoured literals show up from some fine-tunes.
		local pythonic = outsideStrings(text, function(part)
			return (part:gsub("%f[%w_]None%f[^%w_]", "null")
				:gsub("%f[%w_]True%f[^%w_]", "true")
				:gsub("%f[%w_]False%f[^%w_]", "false"))
		end)
		if pythonic ~= text then
			attempt = util.decode(pythonic)
			if type(attempt) == "table" then return attempt, "converted Python literals" end
			text = pythonic
		end

		-- Code written with real line breaks and tabs inside the quotes. Escaping them
		-- keeps every character the model wrote.
		if text:find("[%z\1-\31]") then
			local escaped = outsideStrings(text, function(part) return part end, function(part)
				return (part:gsub("[%z\1-\31]", function(char)
					return char == "\n" and "\\n" or char == "\r" and "\\r" or char == "\t" and "\\t" or string.format("\\u%04x", char:byte())
				end))
			end)
			if escaped ~= text then
				attempt = util.decode(escaped)
				if type(attempt) == "table" then return attempt, "escaped line breaks inside quoted text" end
				text = escaped
			end
		end

		local closers, openString = scanBalance(text)
		if openString then return nil, "arguments ended inside a string; send the complete JSON object" end
		if closers == nil then return nil, "arguments contain mismatched JSON brackets" end
		if closers ~= "" then
			if opts and opts.allowTruncated == false then
				return nil, "arguments were cut off; send complete JSON with smaller writes or edit batches"
			end
			local patched = text
			-- A truncated object usually ends mid-value; dropping the dangling
			-- key-value pair is more likely to parse than closing around it.
			local candidates = {
				patched .. closers,
				(patched:gsub(",%s*\"[^\"]*\"%s*:%s*$", "") .. closers),
				(patched:gsub(",[^,]*$", "") .. closers),
			}
			for _, candidate in ipairs(candidates) do
				local repaired = util.decode(candidate)
				if type(repaired) == "table" then
					return repaired, "completed a truncated JSON object"
				end
			end
		end

		return nil, "arguments were not valid JSON"
	end

	-- Validation -------------------------------------------------------------

	local function typeOf(value)
		if type(value) == "table" then
			return util.isArray(value) and "array" or "object"
		end
		return type(value)
	end

	-- Coercion is one-directional and lossless-ish: a model that answers "5" for a
	-- number, or 5 for a string, meant the obvious thing. Anything ambiguous is a
	-- validation error instead.
	local function coerce(value, wanted)
		local actual = typeOf(value)
		if wanted == nil or wanted == actual then return value, false end
		if wanted == "number" or wanted == "integer" then
			local number = tonumber(value)
			if number == nil then return value, false end
			return number, true
		end
		if wanted == "string" then
			if actual == "number" or actual == "boolean" then return tostring(value), true end
			return value, false
		end
		if wanted == "boolean" then
			if value == "true" or value == 1 then return true, true end
			if value == "false" or value == 0 then return false, true end
			return value, false
		end
		-- A list or object sent as its own JSON text is that list or object.
		if (wanted == "array" or wanted == "object") and actual == "string" and value:find("^%s*[%[{]") then
			local decoded = util.decode(value)
			if type(decoded) == "table" and (typeOf(decoded) == wanted or next(decoded) == nil) then return decoded, true end
		end
		if wanted == "array" and actual ~= "table" then
			return { value }, true
		end
		if wanted == "object" and actual == "array" and #value == 0 then
			return {}, true
		end
		return value, false
	end

	local function validationError(out, message)
		if #out.errors < MAX_ERRORS then out.errors[#out.errors + 1] = message end
		if #out.errors >= MAX_ERRORS then out.stopped = true end
	end

	local function plainKey(key) return (key:lower():gsub("[_%-%s]", "")) end

	-- Reads instanceId as instance_id: the same letters under one undeclared name,
	-- where the declared one is absent. Anything else undeclared is kept in place and
	-- listed, because dropping it unsaid leaves the caller sure it was applied.
	local function settleKeys(properties, value, path, out)
		local strays = {}
		for key in pairs(value) do
			if type(key) == "string" and properties[key] == nil then strays[#strays + 1] = key end
		end
		if #strays == 0 then return end
		table.sort(strays)
		for _, key in ipairs(strays) do
			local match
			for name in pairs(properties) do
				if type(name) == "string" and plainKey(name) == plainKey(key) then match = name; break end
			end
			if match and value[match] == nil then
				value[match], value[key] = value[key], nil
				out.coercions[#out.coercions + 1] = path .. "." .. key
			else
				out.unknown[#out.unknown + 1] = path == "arguments" and key or (path:gsub("^arguments%.", "") .. "." .. key)
			end
		end
	end

	local function checkValue(schema, value, path, out, depth)
		if out.stopped then return value end
		out.values = out.values + 1
		if depth > MAX_DEPTH or out.values > MAX_VALUES then
			validationError(out, "arguments exceed the validation size/depth limit")
			out.stopped = true
			return value
		end
		if #out.errors >= MAX_ERRORS then
			out.stopped = true
			return value
		end
		if type(schema) ~= "table" then return value end
		local wanted = schema.type
		if type(wanted) == "table" then
			-- Preserve an already valid union member. Choosing its first type
			-- alone silently converted SDK tools' number/string/boolean unions.
			local actual, choices = typeOf(value), wanted
			wanted = choices[1]
			for _, choice in ipairs(choices) do
				if choice == actual or (choice == "integer" and actual == "number" and value == math.floor(value)) then
					wanted = choice; break
				end
			end
		end

		local coerced, didCoerce = coerce(value, wanted)
		if didCoerce then out.coercions[#out.coercions + 1] = path end
		value = coerced

		local actual = typeOf(value)
		-- An empty Lua table is both an empty array and an empty object, and a model
		-- that sends `[]` for a tool with no arguments is common enough that
		-- rejecting it would waste a turn on nothing.
		if wanted == "object" and actual == "array" and next(value) == nil then
			actual = "object"
		end
		if wanted and actual ~= wanted then
			if not (wanted == "integer" and actual == "number") then
				validationError(out, string.format("%s should be %s, got %s", path, wanted, actual))
				return value
			end
		end

		if schema.enum then
			local allowed, near = false, {}
			for _, option in ipairs(schema.enum) do
				if option == value then allowed = true
				elseif type(option) == "string" and type(value) == "string" and plainKey(option) == plainKey(value) then near[#near + 1] = option end
			end
			-- "get" for GET is the same choice when no other option reads alike.
			if not allowed and #near == 1 then
				value = near[1]
				if not didCoerce then out.coercions[#out.coercions + 1] = path end
			elseif not allowed then
				validationError(out, string.format("%s must be one of: %s",
					path, table.concat(util.map(schema.enum, tostring), ", ")))
			end
		end

		if wanted == "number" or wanted == "integer" then
			if value ~= value or value == math.huge or value == -math.huge then
				validationError(out, path .. " must be a finite number")
				return value
			end
			if wanted == "integer" and value ~= math.floor(value) then
				validationError(out, path .. " must be a whole number")
			end
			if schema.minimum and value < schema.minimum then
				validationError(out, string.format("%s must be at least %s", path, tostring(schema.minimum)))
			end
			if schema.maximum and value > schema.maximum then
				validationError(out, string.format("%s must be at most %s", path, tostring(schema.maximum)))
			end
		end

		if wanted == "string" and schema.maxLength and #value > schema.maxLength then
			validationError(out, string.format("%s is longer than %d characters", path, schema.maxLength))
		end
		if wanted == "string" and schema.minLength and #value < schema.minLength then
			validationError(out, string.format("%s must contain at least %d characters", path, schema.minLength))
		end

		if actual == "object" and type(schema.properties) == "table" then
			-- A blank field list says nothing about what is accepted, so it is left open.
			-- The marked empty object is a tool that takes no arguments.
			local none = util.isEmptyObject(schema.properties)
			if not schema.additionalProperties and next(schema.properties) ~= nil and (depth == 0 or not none) then
				settleKeys(none and {} or schema.properties, value, path, out)
			end
			for _, key in ipairs(schema.required or {}) do
				if #out.errors >= MAX_ERRORS then out.stopped = true; break end
				if value[key] == nil then
					validationError(out, string.format("%s is required", path .. "." .. key))
				end
			end
			for key, child in pairs(schema.properties) do
				if out.stopped then break end
				if value[key] ~= nil then
					value[key] = checkValue(child, value[key], path .. "." .. key, out, depth + 1)
				end
			end
		end

		if actual == "array" then
			if schema.minItems and #value < schema.minItems then
				validationError(out, string.format("%s needs at least %d item(s)", path, schema.minItems))
			end
			if schema.maxItems and #value > schema.maxItems then
				validationError(out, string.format("%s allows at most %d item(s)", path, schema.maxItems))
				return value
			end
			if type(schema.items) == "table" then
				for index, item in ipairs(value) do
					if out.stopped then break end
					value[index] = checkValue(schema.items, item, string.format("%s[%d]", path, index), out, depth + 1)
				end
			end
		end

		return value
	end

	-- Returns coerced, errors, notes and undeclared names. The caller decides whether
	-- a non-empty error list is fatal; for a tool call it is, and the message goes
	-- back to the model as a tool error so it can correct itself on the next turn.
	function M.validate(schema, value)
		local out = { errors = {}, coercions = {}, unknown = {}, values = 0 }
		local coerced = checkValue(schema or {}, value, "arguments", out, 0)
		return coerced, out.errors, out.coercions, out.unknown
	end

	-- One sentence naming arguments the schema does not have, or nil.
	function M.unknownNote(schema, unknown)
		if not unknown or #unknown == 0 then return nil end
		local shown = {}
		for index = 1, math.min(#unknown, 6) do shown[index] = util.ellipsis(unknown[index], 60) end
		local properties = type(schema) == "table" and schema.properties
		local names = type(properties) == "table" and not util.isEmptyObject(properties) and util.keys(properties, true) or {}
		return string.format("Ignored unknown argument%s %s. %s", #unknown == 1 and "" or "s", table.concat(shown, ", "),
			#names > 0 and ("Accepted: " .. table.concat(names, ", ") .. ".") or "This tool takes no arguments.")
	end

	-- Human-readable parameter list, for the tools panel.
	function M.describe(schema)
		if type(schema) ~= "table" or type(schema.properties) ~= "table" then return "no parameters" end
		-- A schema marked as an intentionally empty object has no fields; the marker
		-- is a wire-encoding detail and must not be rendered as one.
		if util.isEmptyObject(schema.properties) then return "no parameters" end
		local required = {}
		for _, key in ipairs(schema.required or {}) do required[key] = true end
		local parts = {}
		for _, key in ipairs(util.keys(schema.properties, true)) do
			local field = schema.properties[key]
			parts[#parts + 1] = string.format("%s%s: %s", key, required[key] and "" or "?",
				(type(field) == "table" and field.type) or "any")
		end
		if #parts == 0 then return "no parameters" end
		return table.concat(parts, ", ")
	end

	return M
end
