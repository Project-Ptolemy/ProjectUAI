-- Tells someone on a weak host what is missing and that another host would fix it.
--
-- `runtime/host_check` decides whether there is anything to say. This owns when it is
-- said: never over the tutorial, another dialog, typing or a running request.
return function(env)
	local clock = env.require("runtime/clock")
	local hostCheck = env.require("runtime/host_check")
	local tutorial = env.require("ui/tutorial")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local P = env.require("ui/primitives")
	local M = {}
	local RETRY = 3
	local current

	function M.open()
		if current and not current.closed then return current end
		local result = hostCheck.assess()
		local named = result.executor ~= "unknown" and result.executor or "This host"
		local modal = overlay.modal({
			title = result.weak and "Your host is weak" or "Your host is ready",
			description = result.weak
				and named .. " is missing functions Project UAI needs. Switch to a host that has them to get every feature."
				or named .. " has every function Project UAI relies on.",
			width = theme.size.modalWide,
			onClose = function() current = nil end,
		})
		if not modal then return nil end
		current = modal
		if result.weak then hostCheck.markSeen(result) end
		for index, item in ipairs(result.missing) do
			local row = P.row(modal.content, { name = "MissingFeature", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				gap = theme.space.sm, alignY = "Top", layoutOrder = index })
			-- The dot is centred on the name beside it, whatever the row's height.
			local mark = P.frame(row, { name = "Mark", size = UDim2.fromOffset(theme.size.icon, theme.text.mono.height), layoutOrder = 1 })
			local dot = P.statusDot(mark, { diameter = theme.size.dot, color = item.tier == "minor" and theme.color.textTertiary or theme.color.warn })
			dot.AnchorPoint, dot.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			local words = P.column(row, { size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill", gap = theme.space.hair, layoutOrder = 2 })
			P.text(words, { name = "FeatureName", text = item.name, role = "mono", wrap = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
			P.text(words, { name = "FeatureEffect", text = item.effect, role = "small", color = theme.color.textSecondary,
				wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		end
		if result.weak then
			P.button(modal.footer, { name = "MuteHostNotice", text = "Don't remind me", variant = "ghost", size = "sm", layoutOrder = 1,
				onClick = function() hostCheck.mute(result); modal.close() end })
		end
		P.button(modal.footer, { name = "CloseHostNotice", text = result.weak and "Continue anyway" or "Close", variant = "primary", size = "sm",
			layoutOrder = 2, onClick = function() modal.close() end })
		return modal
	end

	-- Offers the notice once per launch. Returns its canceller.
	function M.watch(app)
		if not hostCheck.pending() or not app or not app.screen then return function() end end
		local alive, waiting, destroyed = true, nil, nil
		local function cancel()
			alive = false
			if waiting then pcall(task.cancel, waiting); waiting = nil end
			if destroyed then destroyed:Disconnect(); destroyed = nil end
		end
		local function attempt()
			waiting = nil
			if not alive then return end
			local ok, focused = pcall(function() return env.uis:GetFocusedTextBox() end)
			if not tutorial.seen() or app.screen.Enabled == false or not app.window or not app.window.visible
				or #overlay.open > 0 or not ok or focused or env.require("agent/session").busyCount() > 0 then
				waiting = clock.delay(RETRY, attempt)
				return
			end
			local kind = hostCheck.pending()
			cancel()
			if kind == "full" then M.open()
			elseif kind == "brief" then
				local names = hostCheck.assess().serious
				overlay.toast("Missing " .. table.concat(names, ", ") .. ". Switch host to use every feature.", "info", 8,
					{ title = "Your host is weak", actionText = "Details", onActivate = function() M.open() end })
			end
		end
		destroyed = app.screen.Destroying:Connect(cancel)
		waiting = clock.delay(RETRY, attempt)
		return cancel
	end
	return M
end
