return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local M = {}
	function M.open()
		local modal = overlay.modal({ title = "Keyboard shortcuts", width = theme.size.modal,
			description = "These work while the UAI window is open and you are not typing." })
		if not modal then return nil end
		for index, entry in ipairs(env.require("runtime/shortcuts").items) do
			local row = P.row(modal.content, { name = "Shortcut_" .. entry.id, size = UDim2.new(1, 0, 0, 0), auto = "Y",
				gap = theme.space.lg, padding = { y = theme.space.hair }, layoutOrder = index })
			P.text(row, { text = entry.label, role = "small", auto = "Y", wrap = true, flex = "Fill",
				size = UDim2.new(0, 0, 0, 0), layoutOrder = 1 })
			P.text(row, { name = "Keys", text = entry.display, role = "small", color = theme.color.textSecondary,
				align = "Right", auto = "X", layoutOrder = 2 })
		end
		P.text(modal.content, { text = "In command search, use Up/Down to choose and Enter to open. On touch devices, tap a result.",
			role = "caption", auto = "Y", wrap = true, color = theme.color.textTertiary,
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 100 })
		P.button(modal.footer, { text = "Close", variant = "ghost", size = "sm", onClick = modal.close })
		return modal
	end
	return M
end
