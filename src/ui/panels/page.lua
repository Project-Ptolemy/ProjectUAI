-- The parts every panel page shares: its header, its empty state and its list.
--
-- A page is a line saying what it is for, then the content; the window header above
-- it already carries its name. A page the header does not name brings a title. The
-- panels used to build that opening themselves and no two agreed on the type size or
-- the inset, so moving between them read as moving between applications.
return function(env)
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")

	local P = env.require("ui/primitives")
	local icons = env.require("ui/icons")

	local M = {}

	-- The inset of a scrolling page, one value on every side.
	function M.padding()
		return theme.space.lg
	end

	-- props: name, title (optional), titleName, caption, captionName, layoutOrder. Returns
	-- { root, title, caption }.
	function M.header(parent, props)
		local root = P.column(parent, {
			name = props.name or "PageHeader",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xxs,
			layoutOrder = props.layoutOrder,
		})
		local title = props.title and P.text(root, {
			name = props.titleName or "PageTitle",
			text = tostring(props.title),
			role = "title",
			wrap = true,
			auto = "Y",
			layoutOrder = 1,
		}) or nil
		local caption
		-- On a phone held sideways that sentence costs two of the ten rows there are.
		if props.caption and not (props.optional and responsive.isShort()) then
			caption = P.text(root, {
				name = props.captionName or "PageCaption",
				text = tostring(props.caption),
				role = "small",
				color = theme.color.textSecondary,
				wrap = true,
				auto = "Y",
				maxSize = Vector2.new(theme.size.reading, math.huge),
				layoutOrder = 2,
			})
		end
		-- An empty heading would still cost the page the gap that follows it.
		root.Visible = title ~= nil or caption ~= nil
		return { root = root, title = title, caption = caption }
	end

	-- One plain sentence where the content would be, and at most one way forward.
	-- A page that has never held anything also brings an `icon` and a `title`, set in
	-- the middle so it reads as waiting rather than broken. A search without a match
	-- stays a plain line under its field.
	-- props: name, icon, title, text, layoutOrder, action, actionName, onAction.
	function M.empty(parent, props)
		local root = P.column(parent, {
			name = props.name or "Empty",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = props.icon and theme.space.xs or theme.space.md,
			alignX = props.icon and "Center" or nil,
			padding = props.icon and { x = theme.space.lg, y = theme.space.xxl } or nil,
			layoutOrder = props.layoutOrder,
		})
		if props.icon then
			local tile = P.frame(root, { name = "EmptyIcon", size = UDim2.fromOffset(theme.size.control, theme.size.control),
				bg = theme.color.surfaceRaised, radius = theme.radius.lg, layoutOrder = -1 })
			local glyph = P.frame(tile, { size = UDim2.fromOffset(theme.size.iconLarge, theme.size.iconLarge),
				anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5) })
			icons.draw(props.icon, glyph, theme.size.iconLarge, theme.color.textSecondary)
		end
		if props.title then
			P.text(root, { name = "EmptyTitle", text = props.title, role = "bodyStrong", align = props.icon and "Center" or nil,
				wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 0 })
		end
		P.text(root, {
			name = "EmptyText",
			text = tostring(props.text or ""),
			role = "small",
			color = theme.color.textSecondary,
			align = props.icon and "Center" or nil,
			maxSize = props.icon and Vector2.new(theme.size.readingNarrow, math.huge) or nil,
			wrap = true,
			auto = "Y",
			layoutOrder = 1,
		})
		if props.action then
			P.button(root, {
				name = props.actionName or "EmptyAction",
				text = props.action,
				variant = "secondary",
				size = "sm",
				layoutOrder = 2,
				onClick = props.onAction,
			})
		end
		return root
	end

	-- A single surface that holds rows, instead of one bordered card per row. Add
	-- rows in order through `row`, which draws the hairline between two of them.
	function M.list(parent, props)
		props = props or {}
		local root = P.column(parent, {
			name = props.name or "List",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.none,
			bg = theme.color.surfaceRaised,
			radius = theme.radius.lg,
			padding = theme.space.xxs,
			layoutOrder = props.layoutOrder,
		})
		P.stroke(root, theme.color.borderSubtle)
		local handle = { root = root, count = 0 }
		-- Calls `build(parent, layoutOrder)`, with a rule above every row but the first.
		function handle.row(build)
			handle.count = handle.count + 1
			if handle.count > 1 then
				local rule = P.frame(root, {
					name = "Rule",
					size = UDim2.new(1, 0, 0, theme.stroke.hair),
					padding = { x = theme.space.md },
					layoutOrder = handle.count * 2 - 1,
				})
				P.divider(rule, {}).Size = UDim2.fromScale(1, 1)
			end
			return build(root, handle.count * 2)
		end
		return handle
	end

	return M
end
