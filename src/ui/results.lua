-- The result list shared by every search dialog: one row shape, and one set of keys.
--
-- Commands, conversations and the outline each had their own rows, and only the
-- first could be used without a mouse. A row here is an icon, up to three lines and a
-- short fact at the far edge; Up and Down walk the rows and Enter takes one while the
-- search field keeps the keyboard.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local M = {}

	-- props: name, icon, iconColor, label, detail, snippet, fact, factColor,
	-- layoutOrder, onClick. Returns the row button.
	function M.row(parent, props)
		local row = P.rowButton(parent, { name = props.name, auto = "Y", size = UDim2.new(1, 0, 0, 0),
			padding = { x = theme.space.sm, y = theme.space.xs }, gap = theme.space.sm, radius = theme.radius.md,
			layoutOrder = props.layoutOrder, onClick = props.onClick })
		if props.icon then row.icon(props.icon, 1, props.iconColor or theme.color.textSecondary) end
		local lines = P.column(row.row, { name = "Lines", size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill",
			gap = theme.space.hair, layoutOrder = 2 })
		local function line(name, text, role, color, order)
			if not text or text == "" then return end
			P.text(lines, { name = name, text = text, raw = props.raw, role = role, color = color, wrap = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
		end
		line("ResultLabel", props.label, "small", theme.color.text, 1)
		line("ResultDetail", props.detail, "caption", theme.color.textTertiary, 2)
		line("ResultSnippet", props.snippet, "caption", theme.color.textSecondary, 3)
		if props.fact and props.fact ~= "" then
			local fact = P.text(row.row, { name = "ResultFact", text = props.fact, role = "caption", auto = "X", align = "Right",
				color = props.factColor or theme.color.textTertiary, layoutOrder = 3 })
			fact.Size = UDim2.fromOffset(0, theme.text.caption.height)
		end
		return row
	end

	-- Keyboard selection over the rows a dialog, or anything with its `scroll` and
	-- `scrim`, is showing. `field` is the search
	-- field; `choose(index)` opens one. Call `set(rows, index)` after every redraw and
	-- `take()` from the field's submit.
	function M.keys(modal, field, choose)
		local handle = { selected = 0, rows = {} }
		local function paint()
			for index, row in ipairs(handle.rows) do row.setSelected(index == handle.selected) end
		end
		local function reveal()
			local row, scroll = handle.rows[handle.selected], modal.scroll.instance
			if not row or not scroll:IsA("ScrollingFrame") then return end
			local height = scroll.AbsoluteSize.Y
			local top = row.instance.AbsolutePosition.Y - scroll.AbsolutePosition.Y
			local below = top + row.instance.AbsoluteSize.Y - height
			if height <= 0 then return end
			local shift = top < 0 and top or below > 0 and below or 0
			if shift ~= 0 then
				scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.CanvasPosition.Y + shift))
			end
		end
		function handle.set(rows, index)
			handle.rows = rows
			handle.selected = #rows > 0 and math.max(1, math.min(#rows, index or 1)) or 0
			paint()
		end
		function handle.step(offset)
			if #handle.rows == 0 then return end
			handle.selected = (handle.selected - 1 + offset) % #handle.rows + 1
			paint(); reveal()
		end
		function handle.take()
			if not modal.closed and handle.rows[handle.selected] then choose(handle.selected) end
		end
		local input = env.uis.InputBegan:Connect(function(event)
			if modal.closed or env.uis:GetFocusedTextBox() ~= field.instance then return end
			if event.KeyCode == Enum.KeyCode.Down then handle.step(1)
			elseif event.KeyCode == Enum.KeyCode.Up then handle.step(-1) end
		end)
		modal.scrim.Destroying:Connect(function() input:Disconnect() end)
		return handle
	end

	return M
end
