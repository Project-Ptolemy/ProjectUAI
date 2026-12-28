-- Time a conversation spends waiting for its user to answer a question or a
-- permission prompt. The turn's time budget is for work, so the loop leaves this out.
return function(env)
	local clock = env.require("runtime/clock")
	local M = {}
	local waits = setmetatable({}, { __mode = "k" })

	-- Prompts can overlap; the time is counted once from the first to the last.
	-- Returns the release function, which is safe to call more than once.
	function M.begin(session)
		if type(session) ~= "table" then return function() end end
		local wait = waits[session]
		if not wait then wait = { open = 0, total = 0 }; waits[session] = wait end
		if wait.open == 0 then wait.since = clock.ms() end
		wait.open = wait.open + 1
		local released = false
		return function()
			if released then return end
			released = true
			wait.open = wait.open - 1
			if wait.open == 0 then wait.total = wait.total + clock.since(wait.since) end
		end
	end

	function M.total(session)
		local wait = waits[session]
		if not wait then return 0 end
		return wait.total + (wait.open > 0 and clock.since(wait.since) or 0)
	end

	-- A new turn starts from zero; a prompt left over from an old one cannot count.
	function M.reset(session) waits[session] = nil end

	return M
end
