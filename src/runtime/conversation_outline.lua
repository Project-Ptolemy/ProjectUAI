-- One entry per prompt, with what its turn produced. Pure over retained events.
return function(env)
	local util = env.require("runtime/util")
	local promptText = env.require("runtime/prompt_text")
	local M = { textBytes = 240 }
	local function line(text)
		return (util.trim(util.ellipsis(tostring(text or ""), M.textBytes):gsub("%s+", " ")))
	end
	M.line = line
	-- A prompt sent with files is named by its question, not by the file contents.
	function M.prompt(text) return line(promptText.title(text)) end
	-- When a prompt was sent: the time alone today, with its date otherwise, and the year for an old one.
	function M.when(at)
		if not tonumber(at) or at <= 0 then return nil end
		local ok, value = pcall(function()
			local seconds = math.floor(at / 1000)
			local today = os.date("%Y-%m-%d", seconds) == os.date("%Y-%m-%d")
			local old = os.time() - seconds >= env.require("runtime/clock").YEAR_AFTER_DAYS * 86400
			return os.date(today and "%I:%M %p" or old and "%b %d, %Y" or "%b %d, %I:%M %p", seconds)
		end)
		return ok and type(value) == "string" and value or nil
	end
	function M.build(events)
		local out, current = {}, nil
		for _, event in ipairs(events or {}) do
			if event.kind == "user" then
				current = { id = event.transcriptId, index = #out + 1, at = event.at, text = M.prompt(event.text),
					reply = "", tools = 0, failures = 0, status = "open" }
				out[#out + 1] = current
			elseif current then
				if event.kind == "assistant:text" then
					-- The final answer describes a turn better than its progress notes.
					if event.intermediate ~= true or current.reply == "" then current.reply = line(event.text) end
					if event.intermediate ~= true then current.status = "answered" end
				elseif event.kind == "tool:result" or event.kind == "tool:error" then
					current.tools = current.tools + 1
					if event.kind == "tool:error" or event.ok == false then current.failures = current.failures + 1 end
				elseif event.kind == "error" then current.status = "error"
				elseif event.kind == "abort" then current.status = "stopped" end
			end
		end
		return out
	end
	-- Every word must appear in the prompt or its reply, ignoring case.
	function M.filter(entries, query)
		local words = {}
		for word in util.lower(tostring(query or "")):gmatch("%S+") do words[#words + 1] = word end
		if #words == 0 then return entries end
		local out = {}
		for _, entry in ipairs(entries) do
			local body, matched = util.lower(entry.text .. " " .. entry.reply), true
			for _, word in ipairs(words) do if not body:find(word, 1, true) then matched = false; break end end
			if matched then out[#out + 1] = entry end
		end
		return out
	end
	return M
end
