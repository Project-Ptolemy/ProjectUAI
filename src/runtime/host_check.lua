-- Whether this host is good enough, and what is lost where it is not.
--
-- `runtime/caps` records which functions exist. This turns that into consequences a
-- person can act on: the function's name, what stops working without it and whether
-- that is worth changing host for. It reads capabilities only and calls none of them.
return function(env)
	local caps = env.require("runtime/caps")
	local config = env.require("runtime/config")
	local M = {}
	local fn = caps.fn

	-- `core` breaks everyday use, `major` removes whole features, `minor` is an
	-- inconvenience that is listed but never worth interrupting anyone for.
	local FEATURES = {
		{ name = "request", tier = "core", ok = caps.http == "executor",
			effect = "Some AI providers cannot be reached." },
		{ name = "loadstring", tier = "core", ok = caps.exec,
			effect = "The agent cannot run or test scripts." },
		{ name = "readfile and writefile", tier = "core", ok = caps.fs,
			effect = "Conversations, settings and scripts are lost when you leave." },
		{ name = "hookfunction", tier = "major", ok = fn.hookfunction ~= nil,
			effect = "Network capture cannot start, and Remote spy misses direct calls." },
		{ name = "hookmetamethod", tier = "major", ok = fn.hookmetamethod ~= nil and fn.getnamecallmethod ~= nil,
			effect = "Remote spy misses ordinary calls such as remote:FireServer()." },
		{ name = "getconnections", tier = "major", ok = fn.getconnections ~= nil,
			effect = "The agent cannot see what is listening to an event." },
		{ name = "decompile", tier = "major", ok = fn.decompile ~= nil or (fn.getscriptbytecode ~= nil and fn.request ~= nil),
			effect = "The agent cannot read the source of game scripts." },
		{ name = "setclipboard", tier = "minor", ok = caps.clipboard,
			effect = "Text has to be selected and copied by hand." },
	}

	-- { weak, executor, missing = { { name, effect, tier } }, signature }
	function M.assess()
		local missing, serious = {}, {}
		for _, feature in ipairs(FEATURES) do
			if not feature.ok then
				missing[#missing + 1] = { name = feature.name, effect = feature.effect, tier = feature.tier }
				if feature.tier ~= "minor" then serious[#serious + 1] = feature.name end
			end
		end
		-- Studio is a development environment; there is no other host to switch to.
		return { weak = #serious > 0 and not caps.studio, executor = caps.executor, missing = missing, serious = serious,
			signature = caps.executor .. "|" .. table.concat(serious, ",") }
	end

	-- What to show for this launch: "full" the first time, "brief" afterwards, or nil.
	-- A different host, or one that lost a function, counts as the first time again.
	function M.pending(result)
		result = result or M.assess()
		if not result.weak then return nil end
		if config.get("ui.hostNotice.muted", "") == result.signature then return nil end
		return config.get("ui.hostNotice.seen", "") == result.signature and "brief" or "full"
	end
	function M.markSeen(result) config.set("ui.hostNotice.seen", result.signature, { quiet = true }) end
	function M.mute(result) config.set("ui.hostNotice.muted", result.signature, { quiet = true }) end

	-- One line for the agent, so it plans around a gap instead of discovering it.
	function M.describe()
		local names = {}
		for _, item in ipairs(M.assess().missing) do names[#names + 1] = item.name end
		return #names > 0 and "Host lacks: " .. table.concat(names, ", ") .. "." or nil
	end
	return M
end
