-- Recycled Code rows keep interaction identity across live data refreshes.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local common = env.require("ui/code/common")
	local clock = env.require("runtime/clock")
	local icons = env.require("ui/icons")
	local instanceIcons = env.require("ui/instance_icons")
	local M = {}
	function M.new(parent, options)
		options = options or {}
		local scroll = P.scroll(parent, { name = options.name or "CodeList", size = options.size, position = options.position, gap = 0 })
		scroll.layout:Destroy(); scroll.instance.AutomaticCanvasSize = Enum.AutomaticSize.None
		local horizontal = options.horizontal or options.indent ~= nil
		if horizontal then scroll.instance.ScrollingDirection = Enum.ScrollingDirection.XY end
		if options.bg then scroll.instance.BackgroundColor3, scroll.instance.BackgroundTransparency = options.bg, 0 end
		local labelHeight, detailHeight = theme.textRole(options.role or "small").height, theme.text.caption.height
		local textHeight = options.detail and labelHeight + theme.space.xxs + detailHeight + theme.space.xs * 2 or labelHeight + theme.space.xxs * 2
		local rowHeight = math.max(options.rowHeight or common.pixels(options.detail and 50 or options.dense and 28 or 34), options.passive and 1 or responsive.minTarget(), textHeight)
		local chevronWidth = math.max(common.pixels(24), responsive.minTarget())
		-- The chevron glyph, not its larger hit target, sits on the text edge.
		local chevronLead = math.floor((chevronWidth - theme.size.icon) / 2)
		local iconAdvance = theme.size.icon + theme.space.xs
		-- Source lines run edge to edge; every other row is inset like a control.
		local flush = options.passive or options.role == "mono"
		local inset = flush and 0 or common.inset()
		local trim = flush and theme.size.scrollbar or inset * 2
		local hoverColor = options.hoverColor or theme.color.surfaceRaised
		local list = { root = scroll.instance, items = {}, rows = {}, selected = 1, visible = true, rowHeight = rowHeight }
		local alive, rendering, contentWidth, measurements = true, false, 0, {}
		local function indent(item) return math.max(0, options.indent and options.indent(item) or 0) * theme.space.lg end
		local function labelOf(item, index) return options.label and options.label(item, index) or item.label or tostring(item) end
		local function measureItems()
			contentWidth = 0; if not horizontal then return end
			local nextMeasurements = {}
			local function measure(text, role)
				local key = role .. ":" .. text
				local width = measurements[key] or P.measureText(text, { role = role }).X
				nextMeasurements[key] = width; return width
			end
			for index, item in ipairs(list.items) do
				local left = theme.space.sm + inset * 2 + indent(item) + (options.chevron and chevronWidth - chevronLead or 0) + ((options.icon or options.glyph) and iconAdvance or 0)
				local width = measure(labelOf(item, index), options.role or "small") + (options.meta and (options.metaWidth or common.pixels(60)) + theme.space.xs or 0)
				if options.detail then width = math.max(width, measure(options.detail(item, index) or "", "caption")) end
				contentWidth = math.max(contentWidth, left + width + theme.space.lg + theme.size.scrollbar)
			end
			measurements = nextMeasurements
		end
		local function key(item, index)
			return options.key and options.key(item, index) or item.id or item.instanceId or item.path or item.key or item.more or (tostring(index) .. ":" .. tostring(item.label))
		end
		-- Rebound rows are set directly. Only a pointer, focus or selection change on the
		-- same entry animates, and a rebind during that motion has to replace its tween.
		local function paint(row, animated)
			local item, target = row.item, row.button.instance
			local selected = item and item.selected
			local active = (row.hovered or row.focused) and not (item and item.inert)
			local background = item and (item.background or (options.background and options.background(item)))
			local color = selected and theme.color.surfaceSelected or active and hoverColor or background or hoverColor
			local transparency = (selected or active or background) and 0 or 1
			local now = clock.ms()
			if animated or now < (row.motionUntil or 0) then
				if animated then row.motionUntil = now + 250 end
				P.animate(target, animated and "hover" or "instant", { BackgroundColor3 = color, BackgroundTransparency = transparency })
			else target.BackgroundColor3, target.BackgroundTransparency = color, transparency end
			if row.focused and not row.outline and not flush then row.outline = P.stroke(target, theme.color.accent) end
			if row.outline then row.outline.Transparency = row.focused and 0 or 1 end
			row.wasSelected = selected == true
		end
		local function slotFill(slot)
			local mark = theme.size.icon + theme.space.xxs
			local fill = P.frame(slot, { name = "SlotFill", size = UDim2.fromOffset(mark, mark), anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5), radius = theme.radius.xs })
			fill.BackgroundColor3 = theme.color.surfaceActive
			local function show(visible) P.animate(fill, "hover", { BackgroundTransparency = visible and 0 or 1 }) end
			slot.MouseEnter:Connect(function() show(true) end)
			slot.MouseLeave:Connect(function() show(false) end)
			slot.SelectionGained:Connect(function() show(true) end)
			slot.SelectionLost:Connect(function() show(false) end)
		end
		local function paintGlyph(row, name, left)
			for key, glyph in pairs(row.glyphs) do glyph.Visible = key == name end
			if not name then return end
			local glyph = row.glyphs[name]
			if not glyph then
				glyph = P.frame(row.button.instance, { name = "RowGlyph", size = UDim2.fromOffset(theme.size.icon, theme.size.icon) })
				icons.draw(name, glyph, theme.size.icon, name == "folder" and theme.color.textSecondary or theme.color.textTertiary)
				row.glyphs[name] = glyph
			end
			glyph.Position = UDim2.fromOffset(left, math.floor((rowHeight - theme.size.icon) / 2))
		end
		local function activate(row)
			if row.pressed and row.pressed ~= row.key then row.pressed = nil; return end
			row.pressed = nil
			local item = row.item; if not item then return end
			list.selected, list.selectedKey = row.index, row.key
			local now = clock.ms()
			local double = row.lastKey == row.key and row.lastClick ~= nil and now - row.lastClick < 350
			row.lastClick, row.lastKey = now, row.key
			if double and options.onDoubleClick then
				row.lastClick = nil; options.onDoubleClick(item, row.index, row.button)
			elseif options.onSelect then options.onSelect(item, row.index, row.button) end
		end
		local function createRow()
			local row = { glyphs = {} }
			local button = Instance.new("TextButton", list.root)
			button.Name, button.Text, button.AutoButtonColor = "VirtualRow", "", false
			button.BackgroundTransparency, button.BorderSizePixel = 1, 0
			button.Active, button.Selectable, button.ClipsDescendants = not options.passive, not options.passive, true
			if not flush then P.corner(button, theme.radius.sm) end
			local label = P.text(button, { name = "Label", text = "", role = options.role or "small", truncate = not horizontal })
			label.Active = false
			row.button = { instance = button, label = label, setText = function(value) label.Text = tostring(value) end }
			if options.detail then row.detail = P.text(button, { name = "Detail", text = "", role = "caption", color = theme.color.textSecondary, truncate = true }); row.detail.Active = false end
			if options.meta then row.meta = P.text(button, { name = "Meta", text = "", role = "caption", color = theme.color.textTertiary, align = "Right", truncate = true }); row.meta.Active = false end
			if options.value then row.value = P.text(button, { name = "Value", text = "", role = "small", truncate = true }); row.value.Active = false end
			if options.icon then
				row.iconImage = Instance.new("ImageLabel", button)
				row.iconImage.Name, row.iconImage.BackgroundTransparency, row.iconImage.BorderSizePixel = "ClassIcon", 1, 0
				row.iconImage.Size, row.iconImage.ScaleType = UDim2.fromOffset(theme.size.icon, theme.size.icon), Enum.ScaleType.Fit
				row.iconImage.Active = false
			end
			if options.chevron then
				-- A sibling, not a nested button: expanding cannot also activate the row.
				local expand = Instance.new("TextButton", list.root)
				expand.Name, expand.Text, expand.AutoButtonColor = "ChevronSlot", "", false
				expand.BackgroundTransparency, expand.BorderSizePixel, expand.ZIndex = 1, 0, button.ZIndex + 2
				expand.Active, expand.Selectable = true, true
				slotFill(expand)
				row.chevronSlot, row.chevronIcon = expand, icons.draw("chevron", expand, theme.size.icon, theme.color.textSecondary)
				row.chevronIcon.AnchorPoint = Vector2.new(0.5, 0.5); row.chevronIcon.Position = UDim2.fromScale(0.5, 0.5)
				expand.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then row.expandPressed = row.key end
				end)
				expand.Activated:Connect(function()
					if row.expandPressed and row.expandPressed ~= row.key then row.expandPressed = nil; return end
					row.expandPressed = nil
					if row.item and options.onToggle then options.onToggle(row.item, row.index) end
				end)
			end
			if options.onClose then
				-- A sibling of the row, not a child of it, so removing an entry cannot
				-- also select it. Mirrors the chevron slot on the opposite edge.
				local close = Instance.new("TextButton", list.root)
				close.Name, close.Text, close.AutoButtonColor = "RowClose", "", false
				close.BackgroundTransparency, close.BorderSizePixel, close.ZIndex = 1, 0, button.ZIndex + 2
				close.Active, close.Selectable = true, true
				row.closeSlot = close
				slotFill(close)
				local glyph = icons.draw(options.closeIcon or "close", close, theme.size.icon, theme.color.textTertiary)
				glyph.AnchorPoint, glyph.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
				close.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then row.closePressed = row.key end
				end)
				close.Activated:Connect(function()
					if row.closePressed and row.closePressed ~= row.key then row.closePressed = nil; return end
					row.closePressed = nil
					if row.item and options.onClose then options.onClose(row.item, row.index, row.button) end
				end)
			end
			button.MouseEnter:Connect(function() row.hovered = not options.passive; paint(row, not options.passive) end)
			button.MouseLeave:Connect(function() row.hovered = false; paint(row, not options.passive) end)
			button.SelectionGained:Connect(function() row.focused = true; paint(row, true); if row.item and options.onFocus then options.onFocus(row.item) end end)
			button.SelectionLost:Connect(function() row.focused = false; paint(row, true) end)
			button.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then row.pressed = row.key end
			end)
			button.Activated:Connect(function() activate(row) end)
			button.MouseButton2Click:Connect(function()
				if row.item and options.onContextMenu then
					list.selected, list.selectedKey = row.index, row.key
					options.onContextMenu(row.item, row.index, row.button)
				end
			end)
			return row
		end
		local function render()
			if not alive or rendering or not list.visible then return end
			rendering = true
			local viewport = math.max(rowHeight, list.root.AbsoluteSize.Y)
			local maxY = math.max(0, #list.items * rowHeight - viewport)
			local canvasWidth = math.max(list.root.AbsoluteSize.X, contentWidth)
			list.root.CanvasSize = UDim2.fromOffset(horizontal and canvasWidth or 0, #list.items * rowHeight)
			local position = list.root.CanvasPosition
			local x, y = math.min(position.X, math.max(0, canvasWidth - list.root.AbsoluteSize.X)), math.min(position.Y, maxY)
			if position.X ~= x or position.Y ~= y then list.root.CanvasPosition = Vector2.new(x, y) end
			local first = math.max(1, math.floor(list.root.CanvasPosition.Y / rowHeight) + 1 - theme.size.codeOverscan)
			local count = math.min(160, math.ceil(viewport / rowHeight) + theme.size.codeOverscan * 2)
			for slot = 1, count do
				local row = list.rows[slot]
				if not row then row = createRow(); list.rows[slot] = row end
				local index = first + slot - 1; local item = list.items[index]
				local identity = item and key(item, index)
				local rebound = row.key ~= identity
				if rebound then row.lastClick, row.lastKey, row.hovered = nil, nil, false end
				row.item, row.index, row.key = item, index, identity
				row.button.instance.Visible = item ~= nil
				if row.chevronSlot then row.chevronSlot.Visible = false end
				if row.closeSlot then row.closeSlot.Visible = false end
				if item then
					local top = (index - 1) * rowHeight
					row.button.instance.Position, row.button.instance.Size = UDim2.fromOffset(inset, top), UDim2.fromOffset(canvasWidth - trim, rowHeight)
					row.button.instance.SelectionOrder = index
					local left = theme.space.sm + indent(item)
					local closeWidth = math.max(common.pixels(24), responsive.minTarget())
					local closing = row.closeSlot ~= nil and (options.closable == nil or options.closable(item) ~= false)
					local rightReserve = closing and closeWidth or 0
					if row.closeSlot then
						row.closeSlot.Visible = closing
						row.closeSlot.Position, row.closeSlot.Size = UDim2.fromOffset(inset + canvasWidth - trim - closeWidth, top), UDim2.fromOffset(closeWidth, rowHeight)
					end
					if row.chevronSlot then
						local state = options.chevron(item)
						row.chevronSlot.Visible = state ~= nil
						row.chevronSlot.Position, row.chevronSlot.Size = UDim2.fromOffset(inset + left - chevronLead, top), UDim2.fromOffset(chevronWidth, rowHeight)
						local rotation = state == "open" and 0 or -90
						if not rebound and row.chevronState ~= state then
							row.chevronUntil = clock.ms() + 250
							P.animate(row.chevronIcon, "hover", { Rotation = rotation })
						elseif row.chevronIcon.Rotation ~= rotation then
							if rebound and clock.ms() < (row.chevronUntil or 0) then P.animate(row.chevronIcon, "instant", { Rotation = rotation })
							elseif rebound then row.chevronIcon.Rotation = rotation end
						end
						row.chevronState = state
						-- A message row has no columns to line up with.
						if not item.flat then left = left + chevronWidth - chevronLead end
					end
					if options.glyph then
						paintGlyph(row, options.glyph(item), left)
						if not item.flat then left = left + iconAdvance end
					end
					if row.iconImage then
						local class = options.icon(item)
						row.iconImage.Visible = class ~= nil
						row.iconImage.Position = UDim2.fromOffset(left, math.floor((rowHeight - theme.size.icon) / 2))
						if class then instanceIcons.paint(row.iconImage, class) end
						if not item.flat then left = left + iconAdvance end
					end
					local metaWidth = row.meta and (options.metaWidth or common.pixels(60)) or 0
					local label = row.button.label
					label.RichText = options.richLabel ~= nil
					label.Text = options.richLabel and options.richLabel(item, index) or labelOf(item, index)
					label.TextColor3 = item.color or theme.color.text
					local textTop = row.detail and math.floor((rowHeight - labelHeight - detailHeight - theme.space.xxs) / 2) or 0
					label.Position = UDim2.fromOffset(left, textTop)
					label.Size = UDim2.new(1, -left - theme.space.sm - metaWidth - (row.meta and theme.space.xs or 0) - rightReserve, 0, row.detail and labelHeight or rowHeight)
					if row.value then
						label.Size = UDim2.new(0.43, -left - theme.space.xs, 1, 0)
						row.value.Text = options.value(item, index) or ""
						row.value.Position, row.value.Size = UDim2.new(0.43, theme.space.xs, 0, 0), UDim2.new(0.57, -theme.space.xs - theme.space.sm, 1, 0)
						row.value.TextColor3 = item.writable == false and theme.color.textSecondary or theme.color.text
					end
					if row.detail then
						row.detail.Text = options.detail(item, index) or ""
						row.detail.Position, row.detail.Size = UDim2.fromOffset(left, textTop + labelHeight + theme.space.xxs), UDim2.new(1, -left - theme.space.sm - rightReserve, 0, detailHeight)
					end
					if row.meta then
						row.meta.Text = options.meta(item, index) or ""
						row.meta.Position, row.meta.Size = UDim2.new(1, -metaWidth - theme.space.sm - rightReserve, 0, textTop), UDim2.fromOffset(metaWidth, row.detail and labelHeight or rowHeight)
					end
					paint(row, not rebound and row.wasSelected ~= (item.selected == true))
				end
			end
			for slot = count + 1, #list.rows do
				list.rows[slot].button.instance.Visible = false
				if list.rows[slot].chevronSlot then list.rows[slot].chevronSlot.Visible = false end
				if list.rows[slot].closeSlot then list.rows[slot].closeSlot.Visible = false end
			end
			rendering = false
		end
		-- A sentence in place of rows, on the same text edge.
		function list.setEmpty(text)
			if not alive then return end
			if text and not list.message then list.message = common.empty(list.root, { name = "ListEmpty", y = theme.space.xs }) end
			if list.message then list.message.Text, list.message.Visible = text or "", text ~= nil end
		end
		function list.setVisible(visible)
			if not alive then return end
			list.visible = visible == true
			list.root.Visible = list.visible
			if not list.visible then
				for _, row in ipairs(list.rows) do
					row.button.instance.Visible = false
					if row.chevronSlot then row.chevronSlot.Visible = false end
					if row.closeSlot then row.closeSlot.Visible = false end
				end
			else
				render()
			end
		end
		function list.set(items, preserve)
			if not alive then return end
			list.items = items or {}
			measureItems()
			list.selected = math.max(1, math.min(list.selected, #list.items))
			for index, item in ipairs(list.items) do if key(item, index) == list.selectedKey then list.selected = index; break end end
			if not preserve then list.root.CanvasPosition = Vector2.new(0, 0) end
			render()
		end
		function list.move(delta)
			if not alive or #list.items == 0 then return end
			list.selected = math.max(1, math.min(#list.items, list.selected + delta))
			local item = list.items[list.selected]; list.selectedKey = item and key(item, list.selected)
			local y = (list.selected - 1) * rowHeight
			if y < list.root.CanvasPosition.Y then list.root.CanvasPosition = Vector2.new(list.root.CanvasPosition.X, y)
			elseif y + rowHeight > list.root.CanvasPosition.Y + list.root.AbsoluteSize.Y then list.root.CanvasPosition = Vector2.new(list.root.CanvasPosition.X, math.max(0, y + rowHeight - list.root.AbsoluteSize.Y)) end
			render()
			for _, row in ipairs(list.rows) do if row.index == list.selected and row.item then pcall(function() env.services.GuiService.SelectedObject = row.button.instance end) end end
		end
		function list.activate()
			if not alive then return end
			local item = list.items[list.selected]
			if item and options.onSelect then options.onSelect(item, list.selected) end
		end
		function list.page(direction)
			list.move((direction == -1 and -1 or 1) * math.max(1, math.floor(list.root.AbsoluteSize.Y / rowHeight) - 1))
		end
		function list.edge(last)
			list.move((last and #list.items or 1) - list.selected)
		end
		function list.toggle(expand)
			if not alive then return end
			local item = list.items[list.selected]
			if not item or not options.onToggle or not options.chevron then return end
			local state = options.chevron(item)
			if state and (expand == nil or (expand and state == "closed") or (not expand and state == "open")) then options.onToggle(item, list.selected) end
		end
		function list.focusKey(identity)
			if not alive then return end
			for index, item in ipairs(list.items) do if key(item, index) == identity then list.selected = index; list.move(0); return end end
		end
		local moved = list.root:GetPropertyChangedSignal("CanvasPosition"):Connect(render)
		local resized = list.root:GetPropertyChangedSignal("AbsoluteSize"):Connect(render)
		list.root.Destroying:Connect(function()
			-- Native destruction fires before descendants are removed. Geometry
			-- changes during that removal must never create replacement rows.
			alive, list.visible = false, false
			moved:Disconnect(); resized:Disconnect()
			list.items, list.rows, measurements = {}, {}, {}
		end)
		list.render = render
		return list
	end
	return M
end
