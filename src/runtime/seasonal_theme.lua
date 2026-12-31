-- Theme names and the annual local-date schedule; no presentation or saved-state changes.
return function(env)
	local M = {}
	-- Every value `ui.theme` accepts, in the order of the year. Everything that checks or
	-- offers a theme reads this list.
	M.names = { "default", "pitch", "newyear", "lunar", "valentine", "patrick", "easter", "earthday", "spring", "pride",
		"summer", "peace", "autumn", "halloween", "diwali", "christmas", "winter" }
	M.valid = {}
	for _, name in ipairs(M.names) do M.valid[name] = true end

	-- Lunar New Year and Diwali follow the moon. A year outside these lists has no
	-- automatic date for them; both can still be picked.
	local LUNAR = { [2026] = { 2, 17 }, [2027] = { 2, 6 }, [2028] = { 1, 26 }, [2029] = { 2, 13 }, [2030] = { 2, 3 },
		[2031] = { 1, 23 }, [2032] = { 2, 11 }, [2033] = { 1, 31 }, [2034] = { 2, 19 }, [2035] = { 2, 8 } }
	local DIWALI = { [2026] = { 11, 8 }, [2027] = { 10, 29 }, [2028] = { 10, 17 }, [2029] = { 11, 5 }, [2030] = { 10, 26 },
		[2031] = { 11, 14 }, [2032] = { 11, 2 }, [2033] = { 10, 22 }, [2034] = { 11, 10 }, [2035] = { 10, 30 } }

	-- Easter Sunday in the Gregorian calendar.
	local function easter(year)
		local floor = math.floor
		local a, b, c = year % 19, floor(year / 100), year % 100
		local h = (19 * a + b - floor(b / 4) - floor((b - floor((b + 8) / 25) + 1) / 3) + 15) % 30
		local l = (32 + 2 * (b % 4) + 2 * floor(c / 4) - h - c % 4) % 7
		local n = h + l - 7 * floor((a + 11 * h + 22 * l) / 451) + 114
		return { floor(n / 31), n % 31 + 1 }
	end
	-- Whether a date is `start` or one of the `extra` days after it.
	local function within(month, day, start, extra)
		if not start then return false end
		local length = start[1] == 1 and 31 or start[1] == 2 and 28 or 31
		local offset = month == start[1] and day - start[2] or month == start[1] + 1 and day + length - start[2] or -1
		return offset >= 0 and offset <= extra
	end

	function M.forDate(month, day, year)
		if type(month) ~= "number" or type(day) ~= "number"
			or month % 1 ~= 0 or day % 1 ~= 0 or day < 1 or day > 31 then return nil end
		if type(year) == "number" and year % 1 == 0 and year > 1582 then
			if within(month, day, DIWALI[year], 0) then return "diwali" end
			if within(month, day, easter(year), 0) then return "easter" end
		else year = nil end
		if month == 2 and day == 14 then return "valentine" end
		if month == 3 and day == 17 then return "patrick" end
		if month == 4 and day == 22 then return "earthday" end
		if month == 6 and day <= 30 then return "pride" end
		if month == 9 and day == 21 then return "peace" end
		if (month == 10 and day >= 30) or (month == 11 and day <= 2) then return "halloween" end
		if month == 12 and day >= 20 and day <= 26 then return "christmas" end
		if (month == 12 and day == 31) or (month == 1 and day <= 2) then return "newyear" end
		if year and within(month, day, LUNAR[year], 2) then return "lunar" end
		return nil
	end

	function M.current()
		-- Read the host's current local calendar each time, including DST changes.
		local ok, date = pcall(function() return DateTime.now():ToLocalTime() end)
		if ok and type(date) == "table" and type(date.Month) == "number" and type(date.Day) == "number" then
			return M.forDate(date.Month, date.Day, date.Year)
		end
		-- The formatter gives no year here, so only the fixed dates are followed.
		local formatted, text = pcall(function() return DateTime.now():FormatLocalTime("MM-dd", "en-us") end)
		if formatted and type(text) == "string" then
			local month, day = text:match("^(%d%d)%-(%d%d)$")
			if month then return M.forDate(tonumber(month), tonumber(day)) end
		end
		-- Without a usable local-calendar API, preserve the saved appearance.
		return nil
	end

	function M.resolve(manual, automatic)
		if manual ~= "default" and M.valid[manual] then return manual end
		return automatic ~= false and M.current() or "default"
	end

	return M
end
