return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local M = {}
	-- One key as it looks on the keyboard, so a chord reads as separate presses.
	local function keycap(parent, text, order)
		local cap = P.row(parent, { name = "Key", auto = "XY", size = UDim2.new(0, 0, 0, 0), alignX = "Center",
			bg = theme.color.surfaceOverlay, radius = theme.radius.sm, padding = { x = theme.space.xs, y = theme.space.hair }, layoutOrder = order })
		P.stroke(cap, theme.color.border)
		P.text(cap, { text = text, role = "caption", color = theme.color.text, auto = "X",
			size = UDim2.fromOffset(0, theme.text.caption.height) })
	end
	function M.open()
		local modal = overlay.modal({ title = "Keyboard shortcuts", width = theme.size.modal,
			description = "These work while the UAI window is open and you are not typing. Ctrl+Shift+U also opens it." })
		if not modal then return nil end
		local function add(entry, index)
			local row = P.row(modal.content, { name = "Shortcut_" .. entry.id, size = UDim2.new(1, 0, 0, 0), auto = "Y",
				gap = theme.space.lg, padding = { y = theme.space.hair }, layoutOrder = index })
			P.text(row, { text = entry.label, role = "small", auto = "Y", wrap = true, flex = "Fill",
				size = UDim2.new(0, 0, 0, 0), layoutOrder = 1 })
			local keys = P.row(row, { name = "Keys", auto = "XY", size = UDim2.new(0, 0, 0, 0), gap = theme.space.xxs, layoutOrder = 2 })
			local position = 0
			for key in entry.display:gmatch("[^+]+") do
				position = position + 1
				keycap(keys, key, position)
			end
		end
		local shortcuts = env.require("runtime/shortcuts")
		for index, entry in ipairs(shortcuts.items) do add(entry, index) end
		P.text(modal.content, { name = "WritingKeys", text = "While you write a message", role = "label", color = theme.color.textSecondary,
			auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), layoutOrder = 50 })
		for index, entry in ipairs(shortcuts.writing) do add(entry, 50 + index) end
		P.text(modal.content, { text = "In menus and search dialogs, Up and Down choose and Enter opens. Quick chat has its own key in Settings > Window.",
			role = "caption", auto = "Y", wrap = true, color = theme.color.textTertiary,
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 100 })
		P.button(modal.footer, { text = "Close", variant = "ghost", size = "sm", onClick = modal.close })
		return modal
	end
	return M
end
