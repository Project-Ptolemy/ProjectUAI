-- The settings dialog: a category list on the left, one pane on the right.
--
-- The same panes the Settings panel stacks, shown one at a time -- so this is a
-- different arrangement of the same settings rather than a second set. It opens from
-- the profile menu, from the sidebar's Settings row and from the shortcut, and every
-- entry point lands here on a named category.
return function(env)
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local overlay = env.require("ui/overlay")
	local P = env.require("ui/primitives")
	local panes = env.require("ui/settingspanes")
	local config = env.require("runtime/config")
	local searchUI = env.require("ui/settings_search")

	local M = {}

	function M.open(initial)
		local dialog = overlay.dialog({ name = "SettingsDialog", bg = theme.color.sidebar })
		if not dialog then return nil end

		-- Categories become a scrollable strip whenever the dialog is too narrow
		-- for both columns. Resizing only changes geometry, preserving live fields.
		local narrow = dialog.width < (theme.size.dialogNav * 3)
		local navWidth = narrow and dialog.width or theme.size.dialogNav
		-- The height of the collapsed category strip, and therefore the offset of
		-- everything under it. It was this same sum written out four times.
		local tabHeight = math.max(theme.size.controlLarge, responsive.minTarget(), theme.text.small.height + theme.space.xs * 2)
		local stripHeight = tabHeight + theme.space.xs * 2 + theme.size.scrollbar
		-- The corner the dialog's own close button occupies. Reserved rather than drawn
		-- under: with the strip spanning the full width, the button sat on top of the last
		-- category and nothing could reach it.
		local closeInset = dialog.closeInset or theme.space.xxl

		local navHolder = P.frame(dialog.card, {
			name = "DialogNav",
			size = narrow and UDim2.new(1, 0, 0, stripHeight)
				or UDim2.new(0, navWidth, 1, 0),
		})
		local nav = P.scroll(navHolder, {
			name = "Categories",
			size = UDim2.new(1, narrow and -closeInset or 0, 1, 0),
			gap = theme.space.hair,
			padding = {
				left = theme.space.xs,
				right = theme.space.xs,
				y = theme.space.xs,
			},
			horizontal = narrow,
			alignX = "Left",
		})

		-- The same two layers as the window: categories on the desk, the pane a card on it.
		local edge = theme.handheld and theme.space.xs or theme.space.sm
		local bodyHolder = P.frame(dialog.card, { name = "DialogBody", bg = theme.color.surface, radius = theme.radius.lg })
		P.stroke(bodyHolder, theme.color.borderSubtle)
		local function placeBody()
			bodyHolder.Position = narrow and UDim2.fromOffset(edge, stripHeight) or UDim2.fromOffset(navWidth, edge)
			bodyHolder.Size = narrow and UDim2.new(1, -edge * 2, 1, -stripHeight - edge) or UDim2.new(1, -navWidth - edge, 1, -edge * 2)
		end
		placeBody()
		local function bodyInset() return narrow and theme.space.lg or theme.space.xl end
		local searchHeight = math.max(theme.size.control, responsive.minTarget()) + theme.space.sm * 2
		local body = P.scroll(bodyHolder, {
			name = "PaneScroll",
			size = UDim2.new(1, 0, 1, -searchHeight),
			position = UDim2.fromOffset(0, searchHeight),
			gap = theme.space.md,
			-- The search bar above keeps clear of the close button, so the pane itself
			-- can use the same inset on both sides.
			padding = {
				left = bodyInset(),
				right = bodyInset(),
				top = theme.space.sm,
				bottom = theme.space.xl,
			},
		})

		local rows = {}
		local active = nil
		local cached = {}
		local search, searching, searchPosition = nil, false, nil
		local function revealCategory()
			local selected = rows[active]
			if dialog.closed or not selected or not selected.instance.Parent then return end
			local axis = narrow and "X" or "Y"
			local viewport = nav.instance.AbsoluteSize[axis]
			local length = selected.instance.AbsoluteSize[axis]
			if viewport <= 0 or length <= 0 then return end
			local position = nav.instance.CanvasPosition[axis]
			local start = selected.instance.AbsolutePosition[axis] - nav.instance.AbsolutePosition[axis]
			local target = position
			if start < theme.space.xs then
				target = position + start - theme.space.xs
			elseif start + length > viewport - theme.space.xs then
				target = position + start + length - viewport + theme.space.xs
			end
			if target ~= position then
				nav.instance.CanvasPosition = narrow and Vector2.new(math.max(0, target), 0)
					or Vector2.new(0, math.max(0, target))
			end
		end
		-- Keep native drafts when switching categories. External changes invalidate
		-- the saved view; only drafts still bound to the same value are restored.
		local function visitFields(column, callback)
			local function walk(parent, path)
				local counts = {}
				for _, child in ipairs(parent:GetChildren()) do
					local name = child.ClassName .. ":" .. child.Name
					counts[name] = (counts[name] or 0) + 1
					local key = path .. "/" .. name .. ":" .. counts[name]
					if child:IsA("TextBox") then callback(child, key) end
					walk(child, key)
				end
			end
			walk(column, "")
		end
		local function captureDrafts(column)
			local drafts = {}
			visitFields(column, function(field, key)
				local path = field:GetAttribute("UAIConfigPath")
				if not path or field:GetAttribute("UAIConfigValue") == tostring(config.get(path, "")) then
					drafts[key] = { text = field.Text, cursor = field.CursorPosition, selection = field.SelectionStart }
				end
			end)
			return drafts
		end
		local unsubscribe = panes.observeChanges(function()
			for _, entry in pairs(cached) do entry.dirty = true end
		end)
		dialog.card.Destroying:Connect(unsubscribe)

		local function select(id)
			if search and searching then search.setQuery("") end
			if dialog.closed or not panes.pane(id) or active == id then return end
			local first = active == nil
			if active and cached[active] then
				cached[active].position = body.instance.CanvasPosition
				cached[active].column.Visible = false
			end
			active = id
			for key, row in pairs(rows) do
				row.setSelected(key == id)
				P.animate(row.text, "hover", { TextColor3 = (key == id) and theme.color.text or theme.color.textSecondary })
			end
			local drafts, position
			if cached[id] and cached[id].dirty then
				drafts, position = captureDrafts(cached[id].column), cached[id].position
				cached[id].column:Destroy(); cached[id] = nil
			end
			if not cached[id] then
				local column = P.column(body.instance, { name = "Pane_" .. id,
					size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xl, layoutOrder = 1 })
				panes.render(id, column)
				cached[id] = { column = column, position = position or Vector2.new(0, 0) }
				if drafts then visitFields(column, function(field, key)
					local draft = drafts[key]
					if draft then field.Text, field.CursorPosition, field.SelectionStart = draft.text, draft.cursor, draft.selection end
				end) end
			end
			cached[id].column.Visible = true
			if not first then
				P.unveil(bodyHolder, theme.color.surface, { position = UDim2.fromOffset(0, searchHeight), size = UDim2.new(1, 0, 1, -searchHeight) })
				P.arrive(body.instance, theme.space.md)
			end
			body.instance.CanvasPosition = cached[id].position
			task.defer(function()
				if not dialog.closed and active == id then
					body.instance.CanvasPosition = cached[id].position
					revealCategory()
				end
			end)
		end

		local function reveal(category, path)
			if not panes.pane(category) then return false end
			select(category)
			task.defer(function()
				task.wait()
				if dialog.closed or active ~= category or not cached[category] then return end
				searchUI.reveal(body.instance, cached[category].column, path)
			end)
			return true
		end
		search = searchUI.new(bodyHolder, body.instance, {
			onQuery = function(value)
				if value and not searching then searchPosition = body.instance.CanvasPosition end
				local changed = searching ~= value
				searching = value
				if active and cached[active] then cached[active].column.Visible = not value end
				if changed or value then body.instance.CanvasPosition = value and Vector2.new(0, 0) or (searchPosition or Vector2.new(0, 0)) end
			end,
			onChoose = function(item) reveal(item.category, item.path) end,
		})

		local function renderNav()
			nav.clear()
			rows = {}
			local order = 0
			local function nextOrder()
				order = order + 1
				return order
			end

			if not narrow then
				P.text(nav.instance, {
					name = "SettingsTitle", text = "Settings", role = "title",
					size = UDim2.new(1, 0, 0, theme.text.title.height + theme.space.sm * 2),
					padding = { x = theme.space.sm, y = theme.space.sm },
					layoutOrder = nextOrder(),
				})
			end

			for _, section in ipairs(panes.sections()) do
				-- Section headings belong to the vertical list, not the tab strip.
				if not narrow then
					P.text(nav.instance, {
						name = "Section_" .. section.title, text = section.title, role = "caption",
						color = theme.color.textTertiary, truncate = true,
						size = UDim2.new(1, 0, 0, theme.text.caption.height + theme.space.md + theme.space.xxs),
						padding = { x = theme.space.sm, top = theme.space.md, bottom = theme.space.xxs }, layoutOrder = nextOrder(),
					})
				end
				for _, entry in ipairs(section.panes) do
					local row = P.rowButton(nav.instance, {
						name = "Category_" .. entry.id,
						size = narrow and UDim2.fromOffset(0, tabHeight) or nil,
						auto = narrow and "X" or nil,
						selected = active == entry.id,
						layoutOrder = nextOrder(),
						onClick = function() select(entry.id) end,
					})
					row.icon(entry.icon, 1, theme.color.textSecondary, theme.size.icon)
					if narrow then
						row.text = P.text(row.row, { name = "Label", text = entry.label, role = "small",
							auto = "X", truncate = true, maxSize = Vector2.new(theme.size.menuMin, math.huge),
							color = theme.color.textSecondary, layoutOrder = 2 })
					else
						row.text = row.label(entry.label, 2, theme.color.textSecondary, "small")
					end
					row.text.TextColor3 = active == entry.id and theme.color.text or theme.color.textSecondary
					rows[entry.id] = row
				end
			end
		end

		local function reflow()
			if dialog.closed then return end
			local width = dialog.card.AbsoluteSize.X
			if width <= 0 then width = dialog.width end
			local nextNarrow = width < theme.size.dialogNav * 3
			local changed = narrow ~= nextNarrow
			narrow = nextNarrow
			navWidth = theme.size.dialogNav
			navHolder.Size = narrow and UDim2.new(1, 0, 0, stripHeight) or UDim2.new(0, navWidth, 1, 0)
			nav.instance.Size = UDim2.new(1, narrow and -closeInset or 0, 1, 0)
			nav.layout.FillDirection = narrow and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
			nav.instance.AutomaticCanvasSize = narrow and Enum.AutomaticSize.X or Enum.AutomaticSize.Y
			nav.instance.ScrollingDirection = narrow and Enum.ScrollingDirection.X or Enum.ScrollingDirection.Y
			nav.instance.VerticalScrollBarInset = narrow and Enum.ScrollBarInset.None or Enum.ScrollBarInset.ScrollBar
			nav.instance.HorizontalScrollBarInset = narrow and Enum.ScrollBarInset.ScrollBar or Enum.ScrollBarInset.None
			placeBody()
			local bodyPadding = body.instance:FindFirstChildOfClass("UIPadding")
			local searchPadding = search.toolbar:FindFirstChildOfClass("UIPadding")
			bodyPadding.PaddingLeft, bodyPadding.PaddingRight = UDim.new(0, bodyInset()), UDim.new(0, bodyInset())
			searchPadding.PaddingLeft = UDim.new(0, bodyInset())
			searchPadding.PaddingRight = UDim.new(0, narrow and bodyInset() or closeInset)
			-- Beside the search field the close button shares its centre line. Above the
			-- category strip it keeps the dialog's corner.
			local close = dialog.card:FindFirstChild("DialogClose")
			if close then
				local size = close.Size.Y.Offset
				local top = narrow and theme.space.sm or math.floor(edge + (searchHeight - size) / 2)
				close.Position = UDim2.new(1, -theme.space.sm - (narrow and 0 or edge), 0, top)
			end
			if changed then
				nav.instance.CanvasPosition = Vector2.new(0, 0)
				renderNav()
			end
			task.defer(revealCategory)
		end
		renderNav()
		dialog.card:GetPropertyChangedSignal("AbsoluteSize"):Connect(reflow)
		reflow()

		select(panes.pane(initial) and initial or panes.PANES[1].id)

		dialog.select = select
		dialog.reveal = reveal
		dialog.search = search
		dialog.activeCategory = function() return active end
		return dialog
	end

	return M
end
