-- Tool calls as they go back to a provider.
--
-- A model can write a call no API would accept: arguments cut in half, a name with
-- control text in it, one id used twice. The call fails once, but it stays in the
-- history, and strict providers then refuse every later request of that
-- conversation. Sound calls are never touched, so they replay verbatim.
return function(env)
	local util = env.require("runtime/util")
	local M = {}

	local function isObject(text)
		return type(text) == "string" and util.trim(text):sub(1, 1) == "{" and type(util.decode(text)) == "table"
	end

	-- Once per reply, before anything refers to its calls.
	function M.settle(result)
		local calls = result.toolCalls or {}
		local renamed, seen = {}, {}
		for index, call in ipairs(calls) do
			if type(call.id) ~= "string" or call.id == "" or seen[call.id] then
				call.id = util.uid("call")
				renamed[index] = call.id
			end
			seen[call.id] = true
			local fn = type(call["function"]) == "table" and call["function"] or call
			if not isObject(fn.arguments) then
				-- What the tool was given after formatting repairs, or nothing.
				local args = type(fn.arguments) == "string" and env.require("agent/schema").repairJson(fn.arguments, { allowTruncated = false })
				local usable = type(args) == "table" and next(args) ~= nil and not util.isArray(args)
				call.wireArguments = usable and util.encode(args) or "{}"
			end
		end
		-- A provider's own copy of the reply names the same calls in the same order.
		if next(renamed) then
			for _, copy in ipairs({ { result.raw, "tool_use", "id" }, { result.responsesItems, "function_call", "call_id" } }) do
				local own = {}
				for _, block in ipairs(type(copy[1]) == "table" and copy[1] or {}) do
					if type(block) == "table" and block.type == copy[2] then own[#own + 1] = block end
				end
				if #own == #calls then
					for index, id in pairs(renamed) do own[index][copy[3]] = id end
				end
			end
		end
		return result
	end

	function M.arguments(call)
		local fn = type(call["function"]) == "table" and call["function"] or call
		local text = call.wireArguments or fn.arguments or "{}"
		-- Conversations saved before the check above can still hold a cut-off call.
		if type(text) == "string" and not text:find("^%s*{.*}%s*$") then return "{}" end
		return text
	end

	function M.name(name)
		name = tostring(name or "")
		if name:find("^[%w_%-%.:]+$") and #name <= 128 then return name end
		name = name:gsub("[^%w_%-%.:]+", "_"):sub(1, 64)
		return name ~= "" and name or "unnamed_tool"
	end

	return M
end
