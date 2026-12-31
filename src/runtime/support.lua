-- Shared support copy, independent of configuration, logging and presentation.
return function(env)
	local util = env.require("runtime/util")
	local M = { invite = "https://discord.gg/9xYyyYuKap" }

	local function freeUsageCode(value)
		local lower = tostring(value or ""):lower()
		return lower == "freeusagelimiterror" or lower == "ratelimit.freeusagelimiterror"
	end
	local function freeUsageMessage(value)
		return tostring(value or ""):lower():find("free usage limit reached. free models work in opencode", 1, true) ~= nil
	end
	local function freeUsageText(value)
		local lower = tostring(value or ""):lower()
		return lower:find("freeusagelimiterror", 1, true) ~= nil
			or freeUsageMessage(value)
	end

	-- OpenCode's own terms for its free models, and what works over an API instead.
	local FREE_CHAT = "OpenCode keeps its free Chat models for OpenCode itself, so other apps can be refused at any time. "
		.. "For free models by API, use Kilo Code: it needs no key, account or bridge. "
		.. "Paid Zen and Go models work here with your own OpenCode key. "

	-- Whether a failure is OpenCode declining a free model rather than a broken setup.
	function M.opencodeFreeRefusal(message)
		local lower = tostring(message or ""):lower()
		return freeUsageText(message) or lower:find("freetiererror", 1, true) ~= nil
			or lower:find("can only be used from within opencode", 1, true) ~= nil
			or lower:find("does not verify public free chat access", 1, true) ~= nil
	end

	-- Callers decode complete JSON before applying this retry policy. Ordinary
	-- rate limits, completion text and partial SSE frames cannot establish it.
	function M.isOpencodeFreeUsage(payload)
		if type(payload) ~= "table" then return false end
		local failure = payload.error
		if failure == nil then
			if payload.type ~= "error" and not freeUsageCode(payload.type)
				and not freeUsageCode(payload.name) and not freeUsageCode(payload.code) then return false end
			failure = payload
		end
		if type(failure) == "string" then return freeUsageCode(failure) or freeUsageMessage(failure) end
		if type(failure) ~= "table" then return false end
		return freeUsageCode(failure.type) or freeUsageCode(failure.name) or freeUsageCode(failure.code)
			or freeUsageMessage(failure.message)
	end

	function M.opencodeProblem(message)
		local lower = tostring(message or ""):lower()
		if freeUsageText(message) then return "free-usage" end
		if lower:find("go model requires global regions", 1, true) then return "region" end
		if lower:find("active opencode go subscription is required", 1, true) then return "subscription" end
		if lower:find("opencode proxy endpoint", 1, true) and (lower:find("deprecated", 1, true)
			or lower:find("retired", 1, true)) then return "retired" end
	end

	-- The words in an error field. Gateways put an object, a list, or a whole JSON
	-- reply where the message text belongs. Only fields that explain are read:
	-- `input` and the like can hold the entire prompt.
	local WORDS = { "message", "msg", "detail", "error", "errors", "reason", "description", "title", "type", "code" }
	function M.reason(value, depth)
		depth = depth or 0
		if type(value) == "string" then
			local text = value:match("^%s*(.-)%s*$")
			if depth < 4 and text:find("^[%[{]") then
				local decoded = util.decode(text)
				local inner = type(decoded) == "table" and M.reason(decoded, depth + 1)
				if inner then return inner end
			end
			return text ~= "" and text or nil
		end
		if type(value) == "number" then return tostring(value) end
		if type(value) ~= "table" or depth > 4 then return nil end
		if value[1] ~= nil then
			local parts = {}
			for index = 1, math.min(#value, 8) do
				local text = M.reason(value[index], depth + 1)
				if text then parts[#parts + 1] = text end
			end
			return #parts > 0 and table.concat(parts, "; ") or nil
		end
		for _, key in ipairs(WORDS) do
			local text = M.reason(value[key], depth + 1)
			if text then
				-- FastAPI and Pydantic name the field that was refused.
				local location = {}
				for _, part in ipairs(type(value.loc) == "table" and value.loc or {}) do
					if type(part) == "string" or type(part) == "number" then location[#location + 1] = tostring(part) end
				end
				return (#location > 0 and table.concat(location, ".") .. ": " or "") .. text
			end
		end
	end

	-- Ends a provider's own words as a sentence, so advice can follow it.
	function M.sentence(text, advice)
		text = tostring(text or ""):match("^.*[^%s%.]") or ""
		return text .. (text:find("[!?]$") and " " or ". ") .. (advice or "")
	end

	function M.error(message)
		local text = tostring(message or "An unexpected error occurred")
		-- Cancellation is a control signal used verbatim throughout the runtime.
		if text == "aborted" then return text end
		local lower = text:lower()
		local problem = M.opencodeProblem(text)
		if problem == "free-usage" and not lower:find("opencode refused this direct free-model request", 1, true) then
			text = M.sentence(text, M.opencodeFreeUsage())
		elseif problem == "region" and not lower:find("review this privacy choice", 1, true) then
			text = M.sentence(text) .. "In the OpenCode workspace that owns this key, this model requires Privacy regions set to Global. "
				.. "Review this privacy choice in OpenCode before changing it."
		elseif problem == "subscription" and not lower:find("check the key's workspace", 1, true) then
			text = M.sentence(text) .. "Check the key's workspace and its Go subscription in OpenCode. "
				.. "If it is already active, report this refusal to OpenCode support. A public model list does not confirm subscription access."
		elseif problem == "retired" and not lower:find("a 410 does not validate", 1, true) then
			text = M.sentence(text) .. "Select OpenCode Go for a Go subscription or OpenCode Zen for Zen access. "
				.. "A 410 does not validate your key or subscription."
		elseif not problem and not lower:find("requires the uai relay app", 1, true)
			and not lower:find("keeps its free chat models for opencode itself", 1, true) and (lower:find("freetiererror", 1, true)
			or lower:find("can only be used from within opencode", 1, true)) then
			text = M.sentence(text, M.opencode())
		end
		if text:find(M.invite, 1, true) then return text end
		return text .. "\nHelp and updates: " .. M.invite
	end

	-- The transcript offers help as a button, so its text drops the repeated invite
	-- line and the relay's internal transport status.
	function M.plain(message)
		local text = tostring(message or "")
		local at = text:find("\nHelp and updates: " .. M.invite, 1, true)
		if at then text = text:sub(1, at - 1) end
		local status = text:find("%(599%)%s*$")
		return status and (text:sub(1, status - 1):match("^.*%S") or "") or text
	end

	function M.opencodeFreeUsage()
		return "OpenCode refused this direct free-model request. " .. FREE_CHAT
			.. "The installed CLI can still have access through the optional installed OpenCode tunnel. Changing keys may not restore it."
	end

	function M.opencode()
		return FREE_CHAT .. "An installed OpenCode CLI has a separate model catalog through the optional desktop bridge."
	end

	return M
end
