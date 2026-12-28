-- When the Discord invitation and the donation reminder may appear on their own.
-- Independent of presentation, so a headless client never mounts UI for it.
--
-- Both keep coming back: there is no permanent dismissal. "Not now" waits one normal
-- interval and acting on a prompt earns a much longer pause. Whatever is due, two
-- prompts are never closer together than a day.
return function(env)
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local M = { invite = env.require("runtime/support").invite }
	local DAY = 24 * 60 * 60 * 1000
	local SPACING = DAY
	local KINDS = {
		discord = { path = "ui.communityInvite", every = 5 * DAY, rest = 30 * DAY },
		donate = { path = "ui.donationPrompt", every = 3 * DAY, rest = 14 * DAY },
	}

	-- A time saved by a wrong device clock must not silence a prompt for years.
	local function saved(kind, field, ahead)
		local value = tonumber(config.get(KINDS[kind].path .. "." .. field, 0)) or 0
		if value ~= value or value < 0 or value > clock.ms() + (ahead or 0) then return 0 end
		return value
	end

	-- "Don't show again" from before this cadence becomes one more quiet week.
	local function migrate()
		if config.get("ui.communityInvite.disabled", false) ~= true then return end
		config.set("ui.communityInvite.snoozedUntil", clock.ms() + 7 * DAY)
		config.set("ui.communityInvite.disabled", false)
	end

	function M.due(kind)
		kind = kind or "discord"
		migrate()
		local now = clock.ms()
		if now < saved(kind, "snoozedUntil", KINDS[kind].rest) then return false end
		for other in pairs(KINDS) do
			local last = saved(other, "lastShown")
			if last > 0 and now - last < (other == kind and KINDS[kind].every or SPACING) then return false end
		end
		return true
	end

	-- The prompt to show now, if any: the one that has waited longest. A new install
	-- meets the invitation first and the donation reminder on a later day.
	function M.next()
		local discord, donate = M.due("discord"), M.due("donate")
		if discord and donate then return saved("donate", "lastShown") < saved("discord", "lastShown") and "donate" or "discord" end
		return discord and "discord" or donate and "donate" or nil
	end

	function M.markShown(kind)
		config.set(KINDS[kind or "discord"].path .. ".lastShown", clock.ms())
	end

	-- After the user acted on a prompt.
	function M.rest(kind)
		config.set(KINDS[kind].path .. ".snoozedUntil", clock.ms() + KINDS[kind].rest)
	end

	return M
end
