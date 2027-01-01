-- Keeps one named profile current: restores it once, then writes again shortly
-- after a saved value or the appearance changes.
return function(env)
	local C = env.require("core")
	local config = env.require("config")
	local M = {}
	function M.StopAutoSave(window)
		local entry = window._autosave
		if entry then entry.flush(); entry.stop() end
		return entry ~= nil
	end
	function M.AutoSave(window, name, options)
		options = options or {}
		if type(options) ~= "table" then return false, "AutoSave options must be a table" end
		if options.Load ~= nil and type(options.Load) ~= "boolean" then return false, "AutoSave Load must be a boolean" end
		if options.OnError ~= nil and type(options.OnError) ~= "function" then return false, "AutoSave OnError must be a function" end
		local named, why = pcall(config.pathFor, window, name)
		if not named then return false, tostring(why) end
		if type(env.globals.writefile or writefile) ~= "function" or type(env.globals.readfile or readfile) ~= "function" then
			return false, "This host does not provide writefile and readfile"
		end
		M.StopAutoSave(window)
		local restored, skipped = 0, {}
		if options.Load ~= false then
			local listed, names = window:ListConfigs()
			-- A host that cannot list files is asked for the profile directly.
			local present = not listed
			if listed then for _, item in ipairs(names) do if item == name then present = true; break end end end
			if present then
				-- A choice that no longer exists, such as a player who left, must not
				-- cost the player every other setting.
				local ok, count, rest = window:LoadConfig(name, { Silent = options.Silent ~= false, SkipInvalid = true })
				if not window.Alive then return false, "Window is destroyed" end
				if ok then restored, skipped = count, rest
				elseif listed then return false, count end
			end
		end
		local seconds = C.number(options.Delay, 1, 0, 60)
		local entry, cancel, failed = { name = name }, nil, nil
		local _, last = pcall(window.ExportConfig, window)
		local function write()
			cancel = nil
			local ready, json = pcall(window.ExportConfig, window)
			if ready and json == last then return end
			local ok, result = window:SaveConfig(name)
			if ok then last, failed = ready and json or nil, nil; return end
			-- Say once what went wrong, not after every change.
			if failed == result then return end
			failed = result
			if options.OnError then C.call(window, options.OnError, result) else warn("UI LIB AutoSave: " .. tostring(result)) end
		end
		function entry.schedule()
			if cancel then cancel() end
			cancel = window._scope:Delay(seconds, write)
		end
		function entry.flush() if cancel then cancel(); write() end end
		function entry.stop()
			if cancel then cancel(); cancel = nil end
			if window._autosave == entry then window._autosave = nil end
		end
		window._autosave = entry
		return true, restored, skipped
	end
	return M
end
