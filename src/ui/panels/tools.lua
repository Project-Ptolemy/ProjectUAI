-- The Tools catalog stays browsable while individual parameter and permission controls load on demand.
return function(env)
	local util = env.require("runtime/util")
	local caps = env.require("runtime/caps")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local icons = env.require("ui/icons")
	local registry = env.require("agent/registry")
	local permissions = env.require("agent/permissions")
	local schema = env.require("agent/schema")
	local search = env.require("runtime/search")

	local M = {}

	local RULE_OPTIONS = {
		{ value = "default", label = "Default" },
		{ value = "allow", label = "Allow" },
		{ value = "ask", label = "Ask" },
		{ value = "deny", label = "Deny" },
	}

	local RISK_TONES = { read = "info", write = "warn", danger = "bad" }
	local GROUP_LABELS = registry.GROUP_LABELS

	local function disclosure(parent, order)
		local slot = P.frame(parent, {
			size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
			layoutOrder = order,
		})
		return icons.chevron(slot, theme.size.icon, theme.color.textSecondary, "right")
	end

	local function toolRow(parent, tool, order, expanded)
		local missing = registry.missingCapability(tool)
		local description = tostring(tool.description)
		local card = P.card(parent, {
			name = tool.name,
			layoutOrder = order,
			gap = 0,
			padding = 0,
			bg = theme.color.surface,
			radius = theme.radius.md,
		})
		local setOpen
		local button = P.rowButton(card, {
			name = "ToolDetailsToggle",
			vertical = true,
			auto = "Y",
			size = UDim2.new(1, 0, 0, responsive.minTarget()),
			gap = theme.space.xxs,
			padding = { x = theme.space.md, y = theme.space.sm },
			layoutOrder = 1,
			onClick = function() setOpen(not expanded[tool.name], true) end,
		})
		local top = P.row(button.row, {
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xs,
			layoutOrder = 1,
		})
		P.text(top, {
			text = tool.name,
			role = "monoSmall",
			color = missing and theme.color.textSecondary or theme.color.text,
			wrap = true,
			auto = "Y",
			size = UDim2.new(0, 0, 0, 0),
			flex = "Fill",
			layoutOrder = 1,
		})
		P.badge(top, { text = tool.risk, tone = RISK_TONES[tool.risk] or "warn", layoutOrder = 2 })
		if missing then P.badge(top, { text = "Unavailable", tone = "warn", layoutOrder = 3 }) end
		local chevron = disclosure(top, 4)
		local preview = P.text(button.row, {
			text = description:match("^[^\r\n]+") or "",
			role = "caption",
			color = theme.color.textTertiary,
			truncate = true,
			size = UDim2.new(1, 0, 0, theme.text.caption.height + theme.space.hair),
			layoutOrder = 2,
		})

		local details
		local function populateDetails()
			details = P.column(card, {
				name = "ToolDetails",
				size = UDim2.new(1, 0, 0, 0),
				auto = "Y",
				padding = { x = theme.space.md, bottom = theme.space.md },
				gap = theme.space.sm,
				layoutOrder = 2,
			})
			P.divider(details, { layoutOrder = 1 })
			P.text(details, { text = description, role = "small", color = theme.color.textSecondary,
				auto = "Y", wrap = true, layoutOrder = 2 })
			P.text(details, { name = "ParametersTitle", text = "Parameters", role = "label", layoutOrder = 3 })
			local parameters = P.column(details, {
				name = "Parameters",
				size = UDim2.new(1, 0, 0, 0),
				auto = "Y",
				bg = theme.color.canvas,
				radius = theme.radius.sm,
				padding = theme.space.sm,
				layoutOrder = 4,
			})
			P.text(parameters, { text = schema.describe(tool.parameters), role = "caption",
				color = theme.color.textTertiary, wrap = true, auto = "Y" })
			if missing then
				P.text(details, { text = caps.reason(missing), role = "caption", color = theme.color.warn,
					wrap = true, auto = "Y", layoutOrder = 5 })
			else
				P.text(details, { name = "PermissionTitle", text = "Permission rule", role = "label", layoutOrder = 5 })
				C.segmented(details, {
					options = RULE_OPTIONS,
					value = permissions.ruleFor(tool.name) or "default",
					layoutOrder = 6,
					onChange = function(value) permissions.setRule(tool.name, value) end,
				})
			end
			local examples = registry.examples(tool)
			if examples ~= "" then
				P.text(details, { name = "ToolExamples", text = "Examples\n" .. examples, role = "caption",
					auto = "Y", wrap = true, layoutOrder = 7 })
				P.button(details, { name = "CopyToolExample", text = "Copy examples", size = "sm",
					variant = "ghost", layoutOrder = 8, onClick = function()
						local ok, why = env.require("runtime/clipboard").write(examples)
						env.require("ui/overlay").toast(ok and "Examples copied" or why, ok and "good" or "warn")
					end })
			end
		end
		setOpen = function(open, animate)
			if open and not details then populateDetails() end
			if details then details.Visible = open end
			expanded[tool.name] = open
			preview.Visible = not open
			local rotation = open and 0 or -90
			if animate then P.animate(chevron, "hover", { Rotation = rotation }) else chevron.Rotation = rotation end
		end
		setOpen(expanded[tool.name] == true)
	end

	function M.new(parent)
		local panel = {}
		local filter, expanded, groupExpanded, searchExpanded = "", {}, {}, {}
		local column = P.column(parent, { name = "ToolsPanel", size = UDim2.fromScale(1, 1), gap = 0 })
		local head = P.column(column, {
			name = "ToolCatalogHeader",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xs,
			padding = { x = theme.space.lg, top = theme.space.lg, bottom = theme.space.md },
			layoutOrder = 1,
		})
		P.text(head, { text = "Tool catalog", role = "display", auto = "Y", wrap = true, layoutOrder = 1 })
		local stats = registry.stats()
		if #stats.unavailable > 0 then
			P.text(head, {
				text = string.format("%d unavailable on this host · %s", #stats.unavailable, caps.summary()),
				role = "caption", color = theme.color.textTertiary, wrap = true, auto = "Y", layoutOrder = 2,
			})
		end
		local scroll, results

		local function drawGroup(group, tools, order, states, defaultOpen)
			local card = P.card(scroll.instance, {
				name = "Group_" .. group,
				layoutOrder = order,
				gap = 0,
				padding = 0,
				bg = theme.color.surfaceRaised,
				radius = theme.radius.md,
			})
			local header = P.row(card, { auto = "Y", size = UDim2.new(1, 0, 0, 0),
				gap = theme.space.xs, padding = { right = theme.space.sm }, layoutOrder = 1 })
			local setOpen
			local open = states[group]
			if open == nil then open = defaultOpen end
			local button = P.rowButton(header, {
				name = "ToolGroupToggle",
				auto = "Y",
				size = UDim2.fromOffset(0, responsive.minTarget()),
				flex = "Fill",
				padding = { x = theme.space.sm, y = theme.space.sm },
				gap = theme.space.sm,
				layoutOrder = 1,
				onClick = function() states[group] = not open; setOpen(states[group], true) end,
			})
			local chevron = disclosure(button.row, 1)
			local labels = P.column(button.row, { size = UDim2.new(0, 0, 0, 0), auto = "Y",
				flex = "Fill", gap = 0, layoutOrder = 2 })
			P.text(labels, { text = GROUP_LABELS[group] or group, role = "bodyStrong",
				wrap = true, auto = "Y", layoutOrder = 1 })
			local note = P.text(labels, { role = "caption", color = theme.color.textTertiary,
				wrap = true, auto = "Y", layoutOrder = 2 })
			local function describeGroup(enabled)
				note.Text = util.pluralise(#tools, "tool") .. (enabled and "" or " · Disabled for the agent")
			end
			local enabled = registry.groupEnabled(group)
			describeGroup(enabled)
			C.switch(header, {
				name = "ToolGroupAccess",
				value = enabled,
				layoutOrder = 2,
				onChange = function(value) registry.setGroupEnabled(group, value); describeGroup(value) end,
			})

			local list
			setOpen = function(value, animate)
				open = value
				if open and not list then
					list = P.column(card, { size = UDim2.new(1, 0, 0, 0), auto = "Y", layoutOrder = 2,
						gap = theme.space.xs, padding = { x = theme.space.sm, top = theme.space.xs, bottom = theme.space.sm } })
					for index, tool in ipairs(tools) do toolRow(list, tool, index, expanded) end
				end
				if list then list.Visible = open end
				local rotation = open and 0 or -90
				if animate then P.animate(chevron, "hover", { Rotation = rotation }) else chevron.Rotation = rotation end
			end
			setOpen(open)
		end

		local function rebuild()
			if not column.Parent or not scroll then return end
			local scrollPosition = scroll.instance.CanvasPosition
			scroll.clear()
			local match, grouped, matched = search.compile(filter), {}, 0
			for _, tool in ipairs(registry.list()) do
				if match(tool.name, tool.description, tool.group, GROUP_LABELS[tool.group], tool.risk) then
					matched = matched + 1
					grouped[tool.group] = grouped[tool.group] or {}
					table.insert(grouped[tool.group], tool)
				end
			end
			local order = util.keys(grouped)
			table.sort(order, function(a, b)
				local first, second = GROUP_LABELS[a] or a, GROUP_LABELS[b] or b
				return first == second and a < b or first < second
			end)
			local label = filter == "" and "tool" or "matching tool"
			results.Text = util.pluralise(matched, label)
			if #order > 0 then results.Text = results.Text .. " · " .. util.pluralise(#order, "group") end
			if #order == 0 then
				C.emptyState(scroll.instance, {
					icon = "search",
					title = "No matching tools",
					description = "Search by tool name, group or capability.",
					layoutOrder = 1,
				})
				return
			end
			local searching = filter ~= ""
			local states = searching and searchExpanded or groupExpanded
			for index, group in ipairs(order) do
				drawGroup(group, grouped[group], index, states, searching or #order == 1)
			end
			scroll.instance.CanvasPosition = scrollPosition
		end

		P.field(head, {
			name = "ToolSearch",
			placeholder = 'Search words, "phrases", or -exclude',
			layoutOrder = 3,
			onChange = function(value)
				local nextFilter = util.trim(value)
				if nextFilter == filter then return end
				filter, searchExpanded = nextFilter, {}
				rebuild()
				if scroll then scroll.instance.CanvasPosition = Vector2.new(0, 0) end
			end,
		})
		local toolbar = P.row(head, { auto = "Y", size = UDim2.new(1, 0, 0, 0), wrap = true,
			gap = theme.space.xs, layoutOrder = 4 })
		results = P.text(toolbar, { name = "ToolSearchCount", text = "", role = "small",
			color = theme.color.textSecondary, auto = "X", layoutOrder = 1 })
		P.spacer(toolbar, { grow = true, layoutOrder = 2 })
		P.button(toolbar, { name = "ManageChatLoops", text = "Chat loops & quiz scores", variant = "ghost", size = "sm",
			layoutOrder = 3, onClick = function(button) env.require("ui/chat/loops").open(button.instance) end })

		P.divider(column, { layoutOrder = 2 })
		local holder = P.frame(column, { name = "ToolListHolder", size = UDim2.new(1, 0, 0, 0),
			flex = "Fill", layoutOrder = 3 })
		scroll = P.scroll(holder, {
			name = "ToolList",
			size = UDim2.fromScale(1, 1),
			gap = theme.space.sm,
			padding = { x = theme.space.lg, top = theme.space.md, bottom = theme.space.xl },
		})

		rebuild()
		panel.refresh = rebuild
		panel.unsubscribe = permissions.changed:connect(rebuild)
		column.Destroying:Connect(function() pcall(panel.unsubscribe) end)
		return panel
	end

	return M
end
