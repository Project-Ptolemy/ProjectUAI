-- Ask, then leave through the bootstrap's own exit so nothing outlives the window.
return function(env)
	local config = env.require("runtime/config")
	local dispose = env.require("runtime/dispose")
	local overlay = env.require("ui/overlay")
	local M = {}

	function M.confirm()
		return overlay.confirm({
			title = "Unload UAI?",
			description = "Stops the current turn, drains every timer and input handler, "
				.. "saves your settings and removes the interface. Run the loader again to come back.",
			confirmText = "Unload",
			danger = true,
			onConfirm = function()
				local globals = (type(getgenv) == "function") and getgenv() or nil
				local live = globals and globals.UAI
				local exit = env.exitClient or (live and live.destroy)
				if type(exit) == "function" then
					local finished, why = exit()
					if finished == false then overlay.toast(why or "UAI could not finish unloading. Try again.", "warn", 5) end
				else
					if config.vaultStatus().busy then overlay.toast("Finish or cancel credential storage before unloading UAI.", "warn", 5); return end
					dispose.drain()
					pcall(function() env.require("ui/app").screen:Destroy() end)
				end
			end,
		})
	end

	return M
end
