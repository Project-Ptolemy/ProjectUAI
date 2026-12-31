return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local common = env.require("ui/code/common")
	local icons = env.require("ui/icons")
	local M = {}
	function M.new(parent, options)
		options = options or {}
		local scroll = P.scroll(parent, { name = options.name or "CodeTabs", size = options.size, position = options.position, horizontal = true, gap = 0, bar = 2 })
		scroll.layout:Destroy(); scroll.instance.AutomaticCanvasSize = Enum.AutomaticSize.None
		local root, cells = scroll.instance, {}
		local handle = { root = root, items = {} }
		local selected, selectedBefore, layingOut
		local function reveal(cell, target)
			if not cell.x then return end
			local padding, viewport = common.inset(), root.AbsoluteSize.X
			local at, width = cell.x, cell.width
			if width + padding * 2 > viewport then
				width = target.AbsoluteSize.X
				if target == cell.close then at = at + cell.width - width end
			end
			local left = root.CanvasPosition.X
			if at < left + padding then left = at - padding
			elseif at + width > left + viewport - padding then left = at + width + padding - viewport end
			root.CanvasPosition = Vector2.new(math.max(0, math.min(left, root.CanvasSize.X.Offset - viewport)), 0)
		end
		-- Selection is one signal, a neutral fill with brighter text. Repaint only on a
		-- real change: the workspace re-sends its tabs on every edit.
		local function paint(cell, animated)
			local active = cell.item.id == selected and not cell.item.action
			local state = active and "active" or cell.hovered and "hover" or "rest"
			if cell.state == state then return end
			cell.state = state
			local fill = { BackgroundColor3 = active and theme.color.surfaceSelected or theme.color.surfaceRaised, BackgroundTransparency = state == "rest" and 1 or 0 }
			local label = { TextColor3 = state == "rest" and theme.color.textSecondary or theme.color.text }
			local motion = animated and "hover" or "instant"
			P.animate(cell.root, motion, fill); P.animate(cell.label, motion, label)
			P.animate(cell.outline, motion, { Transparency = cell.focused and 0 or 1 })
		end
		local function focus(cell, focused)
			cell.focused, cell.hovered, cell.state = focused, focused, nil
			paint(cell, true)
		end
		local function create(item)
			local holder = P.frame(root, { name = "Tab", radius = theme.radius.sm })
			local button = Instance.new("TextButton", holder)
			button.Name, button.Text, button.AutoButtonColor = "TabButton", "", false
			button.Active, button.Selectable, button.BorderSizePixel = true, true, 0
			button.Size, button.BackgroundTransparency = UDim2.fromScale(1, 1), 1
			local cell = { root = holder, button = button, item = item }
			holder.BackgroundTransparency = 1
			cell.outline = P.stroke(holder, theme.color.accent)
			cell.outline.Transparency = 1
			cell.label = P.text(button, { name = "TabLabel", text = item.label, role = "small", truncate = true, color = theme.color.textSecondary,
				face = options.primary and theme.text.label.face or nil })
			cell.label.Active = false
			if item.icon then
				cell.icon = P.frame(button, { name = "TabIcon", size = UDim2.fromOffset(theme.size.icon, theme.size.icon), anchor = Vector2.new(0, 0.5), position = UDim2.new(0, theme.space.sm, 0.5, 0) })
				icons.draw(item.icon, cell.icon, theme.size.icon, theme.color.textSecondary)
			end
			button.MouseEnter:Connect(function() cell.hovered = true; paint(cell, true) end)
			button.MouseLeave:Connect(function() cell.hovered = false; paint(cell, true) end)
			button.SelectionGained:Connect(function() focus(cell, true); reveal(cell, button) end)
			button.SelectionLost:Connect(function() focus(cell, false) end)
			button.Activated:Connect(function() if options.onSelect then options.onSelect(cell.item.id, cell.item) end end)
			button.MouseButton2Click:Connect(function() if options.onContextMenu then options.onContextMenu(cell.item.id, cell.item, cell.button) end end)
			if options.onClose then
				local close = Instance.new("TextButton", holder)
				close.Name, close.Text, close.AutoButtonColor = "CloseTab", "", false
				close.BackgroundTransparency, close.BorderSizePixel, close.ZIndex = 1, 0, button.ZIndex + 1
				close.Active, close.Selectable = true, true
				local mark = theme.size.icon + theme.space.xxs
				local fill = P.frame(close, { name = "CloseFill", size = UDim2.fromOffset(mark, mark), anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5), radius = theme.radius.xs })
				fill.BackgroundColor3 = theme.color.surfaceActive
				local glyph = icons.draw("close", close, theme.size.icon, theme.color.textSecondary)
				glyph.AnchorPoint, glyph.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
				local function paintClose(hovered)
					P.animate(fill, "hover", { BackgroundTransparency = hovered and 0 or 1 })
				end
				close.MouseEnter:Connect(function() paintClose(true) end)
				close.MouseLeave:Connect(function() paintClose(false) end)
				close.SelectionLost:Connect(function() paintClose(false) end)
				local target = common.controlHeight()
				close.Position, close.Size = UDim2.new(1, -target, 0, 0), UDim2.new(0, target, 1, 0)
				close.Activated:Connect(function() options.onClose(cell.item.id, cell.item) end)
				cell.close = close
				close.SelectionGained:Connect(function() paintClose(true); reveal(cell, close) end)
			end
			return cell
		end
		local function layout(revealSelected)
			if layingOut then return end; layingOut = true
			local padding, gap = common.inset(), theme.space.xxs
			local x, selectedCell = padding, nil
			local pictured = theme.size.icon + theme.space.sm * 2
			local function place(index, item, iconOnly, reserve)
				local cell = cells[item.id]
				local close = cell.close and item.closable ~= false
				local target = common.controlHeight()
				local left = theme.space.sm + (cell.icon and theme.size.icon + theme.space.xxs or 0)
				local right = close and target or theme.space.sm
				local minimum = math.max(target, left + common.pixels(36) + right)
				local maximum = math.max(minimum, math.min(options.maxWidth or common.pixels(200), root.AbsoluteSize.X - padding * 2 - reserve))
				local width = math.max(minimum, math.min(maximum, math.ceil(P.measureText(item.label, { role = "small" }).X) + left + right + theme.space.xs))
				-- An action with a picture gives up its word before the strip cuts it in half.
				if iconOnly then width = math.max(target, pictured) end
				cell.label.Visible = not iconOnly
				cell.root.Position, cell.root.Size = UDim2.fromOffset(x, theme.space.xxs), UDim2.new(0, width, 1, -theme.space.xxs * 2)
				cell.button.SelectionOrder = index
				cell.label.Position, cell.label.Size = UDim2.fromOffset(left, 0), UDim2.new(1, -left - (close and 0 or right), 1, 0)
				cell.label.TextXAlignment = (close or cell.icon) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
				if cell.close then
					cell.close.Visible = close
					cell.close.Position, cell.close.Size = UDim2.new(1, -target, 0, 0), UDim2.new(0, target, 1, 0)
					cell.button.Size = UDim2.new(1, close and -target or 0, 1, 0)
				end
				cell.x, cell.width = x, width
				if item.id == selected then selectedCell = cell end
				x = x + width + gap
			end
			local function run(iconOnly)
				x = padding
				for index, item in ipairs(handle.items) do
					local action = item.action and item.icon ~= nil
					-- One open script leaves the action beside it in view.
					place(index, item, iconOnly and action, iconOnly and not action and #handle.items == 2 and math.max(common.controlHeight(), pictured) + gap or 0)
				end
				return x - gap + padding
			end
			if run(false) > root.AbsoluteSize.X and root.AbsoluteSize.X > 0 then run(true) end
			x = x - (#handle.items > 0 and gap or 0) + padding
			root.CanvasSize = UDim2.fromOffset(x, 0)
			local left = math.min(root.CanvasPosition.X, math.max(0, x - root.AbsoluteSize.X))
			root.CanvasPosition = Vector2.new(left, 0)
			if revealSelected and selectedCell then reveal(selectedCell, selectedCell.button) end
			layingOut = false
		end
		function handle.set(items, active)
			handle.items, selected = items, active
			local present = {}
			for _, item in ipairs(items) do
				local cell = cells[item.id]; local existed = cell ~= nil
				if not cell then cell = create(item); cells[item.id] = cell end
				cell.item, cell.label.Text, present[item.id] = item, item.label, true
				paint(cell, existed)
			end
			for id, cell in pairs(cells) do if not present[id] then cell.root:Destroy(); cells[id] = nil end end
			layout(selected ~= selectedBefore); selectedBefore = selected
		end
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() layout(true) end)
		handle.cells, handle.layout = cells, layout
		return handle
	end
	return M
end
