-- The question being read, and the way to the others.
--
-- One slim bar above the transcript. It names the prompt the visible content
-- answers, steps between prompts and shows reading progress. It owns no history:
-- the view passes a small state and receives the reader's choices.
return function(env)
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local P = env.require("ui/primitives")
	local M = {}

	function M.new(parent, props)
		local control = math.max(theme.size.controlSmall, responsive.minTarget())
		local height = control + theme.space.xxs * 2
		local root = P.frame(parent, { name = "PromptNavigator", size = UDim2.new(1, 0, 0, height),
			bg = theme.color.canvas, visible = false, zIndex = theme.z.raised })
		local row = P.row(root, { name = "PromptControls", size = UDim2.fromScale(1, 1), gap = theme.space.xxs,
			padding = { left = theme.space.page - theme.space.sm, right = theme.space.page - theme.space.sm } })
		local current = P.rowButton(row, { name = "CurrentPrompt", size = UDim2.new(0, 0, 0, control), flex = "Fill",
			gap = theme.space.sm, padding = { x = theme.space.sm }, layoutOrder = 1,
			onClick = function() props.onCurrent() end })
		local count = P.text(current.row, { name = "PromptPosition", text = "", role = "caption", auto = "X",
			color = theme.color.textTertiary, size = UDim2.new(0, 0, 1, 0), layoutOrder = 1 })
		local label = P.text(current.row, { name = "PromptText", text = "", role = "small", truncate = true,
			color = theme.color.textSecondary, size = UDim2.new(0, 0, 1, 0), flex = "Fill", layoutOrder = 2 })
		local function action(name, icon, direction, order, onClick)
			local handle = P.iconButton(row, { name = name, icon = icon, iconDirection = direction,
				diameter = control, layoutOrder = order, onClick = onClick })
			handle.instance.LayoutOrder = order
			return handle
		end
		action("PreviousPrompt", "chevron", "up", 2, function() props.onStep(-1) end)
		action("NextPrompt", "chevron", "down", 3, function() props.onStep(1) end)
		action("PromptOutline", "bars", nil, 4, function() props.onOutline() end)
		-- The rule under the bar doubles as progress through the conversation.
		local track = P.frame(root, { name = "ReadingTrack", size = UDim2.new(1, 0, 0, theme.stroke.hair),
			anchor = Vector2.new(0, 1), position = UDim2.fromScale(0, 1), bg = theme.color.borderSubtle })
		local fill = P.frame(track, { name = "ReadingProgress", size = UDim2.fromScale(0, 1), bg = theme.color.border })

		local handle = { root = root, height = height, visible = false }
		local shown, progress = {}, nil
		function handle.setVisible(value)
			if handle.visible == value then return false end
			handle.visible = value; root.Visible = value
			return true
		end
		-- Runs on scroll ticks, so an unchanged value never reaches the engine.
		function handle.set(index, total, text, fraction)
			if shown.index ~= index or shown.total ~= total then
				count.Text = string.format("%d / %d", index, total)
			end
			if shown.text ~= text then label.Text = text end
			shown.index, shown.total, shown.text = index, total, text
			fraction = math.floor(math.max(0, math.min(1, fraction)) * 200 + 0.5) / 200
			if progress ~= fraction then progress = fraction; fill.Size = UDim2.fromScale(fraction, 1) end
		end
		return handle
	end
	return M
end
