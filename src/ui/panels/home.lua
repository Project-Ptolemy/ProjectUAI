-- The home card: the greeting, the activity summary and the contribution grid.
--
-- Every number on this surface is read from agent/stats, which counts what the
-- client actually observed. There are no placeholders here and no sample data: a
-- figure with nothing behind it is rendered as a zero and the card says why, because
-- an invented number on a dashboard is worse than an empty one -- it cannot be told
-- from a real one.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")
	local icons = env.require("ui/icons")
	local overlay = env.require("ui/overlay")
	local P = env.require("ui/primitives")
	local stats = env.require("agent/stats")

	local M = {}

	local function levelColour(level)
		if level >= 4 then return theme.color.activityBlueDark end
		if level >= 3 then return theme.color.activityBlue end
		if level >= 2 then return theme.color.activityBlueLight end
		if level >= 1 then return theme.color.accentMuted end
		return theme.color.activityCell
	end

	-- The four sentences a cell can say, all of them about a real day.
	local function describeCell(cell, todayKey)
		local when = clock.describeDay(cell.key, todayKey)
		if not cell.active then
			return when .. ": nothing recorded", "info"
		end
		local parts = {}
		if cell.messages > 0 then parts[#parts + 1] = util.pluralise(cell.messages, "message") end
		if cell.requests > 0 then parts[#parts + 1] = util.pluralise(cell.requests, "request") end
		if cell.tokens > 0 then parts[#parts + 1] = util.formatCompact(cell.tokens) .. " tokens" end
		return when .. ": " .. table.concat(parts, ", "), "good"
	end

	-- One metric. The tile shows the short form; the exact figure and what it counts
	-- live in the Usage pane, which is where the click goes.
	local function tile(parent, spec, order)
		local holder = P.rowButton(parent, {
			name = "Metric_" .. tostring(spec.key),
			vertical = true,
			size = UDim2.fromOffset(0, theme.size.statTile),
			height = theme.size.statTile,
			bg = theme.color.surfaceRaised,
			radius = theme.radius.none,
			gap = theme.space.hair,
			padding = { x = theme.space.sm, y = theme.space.xs },
			alignY = "Center",
			layoutOrder = order,
			onClick = function()
				env.require("ui/app").showSettingsDialog("usage")
			end,
		})
		P.text(holder.row, {
			name = "Title",
			text = spec.label,
			role = "caption",
			color = theme.color.textTertiary,
			truncate = true,
			size = UDim2.new(1, 0, 0, theme.text.caption.height),
			layoutOrder = 1,
		})
		P.text(holder.row, {
			name = "Value",
			text = spec.value,
			role = "title",
			color = spec.tone or theme.color.text,
			truncate = true,
			size = UDim2.new(1, 0, 0, theme.text.title.height),
			layoutOrder = 2,
		})
		return holder
	end

	-- A small pill that is either the selected one or not. Used for both the tab pair
	-- and the range triple, because they are the same control with different contents.
	local function pill(parent, label, selected, order, onClick)
		local handle = P.rowButton(parent, {
			name = "Pill_" .. tostring(label),
			auto = "X",
			height = math.max(theme.size.chip, responsive.minTarget()),
			size = UDim2.fromOffset(0, math.max(theme.size.chip, responsive.minTarget())),
			bgSelected = theme.color.surfaceActive,
			radius = theme.radius.sm,
			padding = { x = theme.space.sm },
			selected = selected,
			layoutOrder = order,
			onClick = onClick,
		})
		handle.text = P.text(handle.row, {
			text = label,
			role = "caption",
			color = selected and theme.color.text or theme.color.textTertiary,
			auto = "X",
			layoutOrder = 1,
		})
		return handle
	end

	-- The eight figures the overview shows, in the order the reference client puts
	-- them in. Each one names the window it was computed over, because "4 active days"
	-- means something different under All than under 7d.
	local function overviewTiles(window)
		local model = window.topModel
		local modelName = "--"
		if model then modelName = model.id end
		local peak = "--"
		if window.peakHour then peak = clock.describeHour(window.peakHour) end
		return {
			{ key = "sessions", label = "Sessions", value = util.formatNumber(window.sessions) },
			{ key = "messages", label = "Messages", value = util.formatNumber(window.messages) },
			{ key = "tokens", label = "Total tokens", value = util.formatCompact(window.tokens) },
			{ key = "days", label = "Active days", value = util.formatNumber(window.activeDays) },
			{ key = "streak", label = "Current streak", value = tostring(window.currentStreak) .. "d" },
			{ key = "longest", label = "Longest streak", value = tostring(window.longestStreak) .. "d" },
			{ key = "peak", label = "Peak hour", value = peak },
			{ key = "model", label = "Favorite model", value = modelName },
		}
	end

	local function buildOverview(parent, window)
		local box = P.frame(parent, {
			name = "MetricsBox",
			size = UDim2.new(1, 0, 0, 0),
			bg = theme.color.surfaceOverlay,
			radius = theme.radius.md,
			layoutOrder = 1,
		})

		local specs = overviewTiles(window)
		local tiles, minWidth = {}, 0
		for index, spec in ipairs(specs) do
			tiles[index] = tile(box, spec, index).instance
			minWidth = math.max(minWidth, P.measureText(spec.label, { role = "caption" }).X + theme.space.sm * 2)
		end
		local function fitTiles()
			local gap = theme.space.hair
			local width = math.max(1, box.AbsoluteSize.X - gap * 2)
			local perRow = width >= minWidth * 4 + gap * 3 and 4 or (width >= minWidth * 2 + gap and 2 or 1)
			local height = math.max(theme.size.statTile, theme.text.caption.height + theme.text.title.height + gap + theme.space.xs * 2)
			local cellWidth = math.max(1, (width - gap * (perRow - 1)) / perRow)
			for index, entry in ipairs(tiles) do
				entry.Size = UDim2.fromOffset(cellWidth, height)
				entry.Position = UDim2.fromOffset(gap + ((index - 1) % perRow) * (cellWidth + gap),
					gap + math.floor((index - 1) / perRow) * (height + gap))
			end
			box.Size = UDim2.new(1, 0, 0, math.ceil(#tiles / perRow) * (height + gap) + gap)
		end
		box:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitTiles)
		fitTiles()
		return box
	end

	local function buildModels(parent, window)
		local box = P.column(parent, {
			name = "ModelsBox",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.hair,
			bg = theme.color.surfaceOverlay,
			radius = theme.radius.md,
			padding = theme.space.hair,
			layoutOrder = 1,
		})

		if #window.models == 0 then
			local empty = P.text(box, {
				name = "NoModels",
				text = "No requests recorded in this window. A model appears here once it has answered something.",
				role = "caption",
				color = theme.color.textTertiary,
				wrap = true,
				auto = "Y",
				padding = { x = theme.space.sm, y = theme.space.sm },
				layoutOrder = 1,
			})
			empty.Size = UDim2.new(1, 0, 0, 0)
			return box
		end

		for index, row in ipairs(window.models) do
			local entry = P.column(box, {
				name = "Model_" .. tostring(index),
				size = UDim2.new(1, 0, 0, 0),
				auto = "Y",
				bg = theme.color.surfaceRaised,
				gap = theme.space.hair,
				padding = { x = theme.space.sm, y = theme.space.xs },
				layoutOrder = index,
			})
			local head = P.row(entry, {
				size = UDim2.new(1, 0, 0, theme.text.small.height),
				gap = theme.space.xs,
				layoutOrder = 1,
			})
			P.text(head, {
				name = "Id",
				text = row.id,
				role = "small",
				color = theme.color.text,
				truncate = true,
				size = UDim2.new(0, 0, 0, theme.text.small.height),
				flex = "Fill",
				layoutOrder = 1,
			})
			P.text(head, {
				name = "Share",
				text = string.format("%d%%", math.floor((row.share or 0) * 100 + 0.5)),
				role = "monoSmall",
				color = theme.color.textSecondary,
				align = "Right",
				auto = "X",
				layoutOrder = 2,
			})

			local track = P.frame(entry, {
				name = "Bar",
				size = UDim2.new(1, 0, 0, theme.size.track),
				bg = theme.color.surfaceActive,
				radius = theme.radius.pill,
				layoutOrder = 2,
			})
			P.frame(track, {
				name = "Fill",
				size = UDim2.fromScale(util.clamp(row.share or 0, 0, 1), 1),
				bg = theme.color.accent,
				radius = theme.radius.pill,
			})

			local facts = { util.formatCompact(row.tokens) .. " tokens",
				util.pluralise(row.requests, "request") }
			local cost = env.require("agent/usage").formatCost(row.cost)
			if cost ~= "" then facts[#facts + 1] = cost .. " known est." end
			if (row.unpriced or 0) > 0 then facts[#facts + 1] = util.pluralise(row.unpriced, "request") .. " with unknown cost" end
			local detail = P.text(entry, {
				name = "Detail",
				text = table.concat(facts, "  ") .. (window.estimated and "  (some estimated)" or ""),
				role = "caption",
				color = theme.color.textTertiary,
				wrap = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0),
				layoutOrder = 3,
			})
			detail.Name = "Detail"
		end
		return box
	end

	local function buildHeatmap(parent, order)
		local map = stats.heatmap(26)
		local todayKey = clock.dayKey()
		local holder = P.column(parent, {
			name = "Heatmap",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			bg = theme.color.surfaceOverlay,
			radius = theme.radius.md,
			padding = theme.space.sm,
			gap = theme.space.hair,
			layoutOrder = order,
		})

		-- Rows are weekdays and columns are weeks, which is the arrangement that makes
		-- a habit visible: a column is a week of work, a row is "every Tuesday".
		for weekday = 1, 7 do
			local row = P.row(holder, {
				name = "Week_" .. clock.weekdayName(weekday),
				size = UDim2.new(1, 0, 0, theme.size.cell),
				maxSize = Vector2.new(#map.columns * theme.size.cell + (#map.columns - 1) * theme.space.hair, math.huge),
				gap = theme.space.hair,
				layoutOrder = weekday,
			})
			for column = 1, #map.columns do
				local cell = map.columns[column][weekday]
				local button = P.rowButton(row, {
					name = "Cell_" .. cell.key,
					size = UDim2.fromOffset(theme.size.cell, theme.size.cell),
					height = theme.size.cell,
					bg = cell.future and theme.color.surfaceOverlay or levelColour(cell.level),
					bgHover = theme.color.solid,
					radius = theme.radius.xs,
					padding = theme.space.none,
					layoutOrder = column,
					onClick = function()
						if cell.future then
							overlay.toast(clock.describeDay(cell.key, todayKey) .. " is still to come", "info", 2)
							return
						end
						local text, tone = describeCell(cell, todayKey)
						overlay.toast(text, tone, 2.5)
					end,
				})
				-- A cell is eleven pixels square: the hit-target floor would make it a
				-- button the size of the whole row, so this one control opts out and the
				-- grid stays a grid.
				button.instance.Size = UDim2.new(1 / #map.columns,
				-theme.space.hair * (#map.columns - 1) / #map.columns, 0, theme.size.cell)
			end
		end
		return holder
	end

	-- The card, and the greeting above it. `order` is the layout order inside whatever
	-- column it is being dropped into -- the transcript, in practice.
	function M.card(parent, order, props)
		props = props or {}
		local name = "there"
		local okName, display = pcall(function()
			return env.plr and env.plr.DisplayName
		end)
		if okName and type(display) == "string" and util.trim(display) ~= "" then
			name = display
		elseif env.plr and type(env.plr.Name) == "string" and env.plr.Name ~= "" then
			name = env.plr.Name
		end

		local holder = P.column(parent, {
			name = "Home",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			alignX = "Center",
			gap = theme.space.lg,
			padding = not props.dock and { top = theme.space.xl, bottom = theme.space.lg } or nil,
			layoutOrder = order,
		})
		-- With the message box in the middle of the page, everything after the greeting
		-- belongs below that box.
		local below = holder
		if props.dock then
			below = P.column(props.dock, { name = "HomeBelow", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				alignX = "Center", gap = theme.space.lg })
			local shelf = below
			holder.Destroying:Connect(function() shelf:Destroy() end)
		end

		local greeting = P.column(holder, {
			name = "Greeting",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			alignX = "Center",
			gap = theme.space.sm,
			layoutOrder = 1,
		})
		local hero = P.frame(greeting, { name = "HomeHero", layoutOrder = 1, maxSize = Vector2.new(theme.size.statCard, math.huge),
			size = UDim2.new(1, 0, 0, theme.size.controlLarge * (theme.motif and 2.6 or 1)) })
		env.require("ui/season").motif(hero)
		local brandSlot = P.frame(hero, {
			name = "HomeBrand",
			size = UDim2.fromOffset(theme.size.controlLarge, theme.size.controlLarge),
			anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5), zIndex = 2,
		})
		icons.brand(brandSlot, theme.size.controlLarge)
		-- The header carries the mark on a phone; held sideways, the lists need its room.
		hero.Visible = theme.motif ~= nil or not env.require("ui/responsive").isShort()
		if theme.greeting then
			local season = env.require("ui/season")
			local line = P.row(greeting, { name = "SeasonLine", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				alignX = "Center", gap = theme.space.xs, layoutOrder = 3 })
			for side = 1, 3, 2 do
				season.sign(P.frame(line, { name = "SeasonSign", size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
					layoutOrder = side }), theme.size.icon)
			end
			P.text(line, { name = "SeasonGreeting", text = theme.greeting, role = "label", color = theme.color.accent,
				auto = "X", size = UDim2.fromOffset(0, theme.text.label.height), layoutOrder = 2 })
		end
		local title = P.text(greeting, {
			name = "GreetingText",
			text = language.format("What will we create, %s?", name),
			role = "display",
			color = theme.color.text,
			align = "Center",
			wrap = true,
			auto = "Y",
			layoutOrder = 2,
		})
		env.require("ui/season").shine(title)
		if props.dock then
			-- The page places the message box right under this, so its height is worked out
			-- here instead of read back after the engine has laid it out.
			local line = language.format("What will we create, %s?", name)
			local function fitGreeting()
				local width = holder.AbsoluteSize.X > 0 and holder.AbsoluteSize.X or parent.AbsoluteSize.X
				local height = hero.Size.Y.Offset + theme.space.sm
					+ math.max(theme.text.display.height, math.ceil(P.measureText(line, { role = "display", width = math.max(1, width) }).Y))
				if theme.greeting then height = height + theme.space.sm + math.max(theme.text.label.height, theme.size.icon) end
				holder.AutomaticSize = Enum.AutomaticSize.None
				holder.Size = UDim2.new(1, 0, 0, height)
			end
			local lastWidth = -1
			holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
				if holder.AbsoluteSize.X == lastWidth then return end
				lastWidth = holder.AbsoluteSize.X
				fitGreeting()
			end)
			fitGreeting()
		end
		-- The composer below already says when no provider is set up, and holds the one
		-- button that fixes it, so this page does not repeat it.
		-- What to start with and what was open last, as two plain lists: side by side where
		-- there is room, one after the other where there is not.
		local lists, listLayout = P.row(below, { name = "HomeLists", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			alignX = "Left", alignY = "Top", gap = theme.space.xl, layoutOrder = 2 })
		local starters, details, labelWidth, detailWidth = nil, {}, 0, 0
		if props.onInsert then
			starters = P.column(lists, { name = "PromptStarters", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				gap = theme.space.hair, layoutOrder = 1 })
			local head = P.row(starters, { name = "StartHead", size = UDim2.new(1, 0, 0, theme.size.controlSmall),
				padding = { left = theme.space.sm }, layoutOrder = 0 })
			P.text(head, { text = "Start with", role = "label", color = theme.color.textTertiary,
				size = UDim2.new(1, 0, 0, theme.text.label.height) })
			for index, entry in ipairs(env.require("ui/chat/prompts").items) do
				local row = P.rowButton(starters, { name = "Starter_" .. entry.id, height = theme.size.row,
					padding = { x = theme.space.sm }, gap = theme.space.sm, radius = theme.radius.md, layoutOrder = index,
					onClick = function() props.onInsert(entry.text) end })
				row.icon(entry.icon, 1, theme.color.textTertiary)
				row.label(entry.label, 2, theme.color.text, "small")
				details[index] = P.text(row.row, { name = "Detail", text = entry.detail, role = "caption", auto = "X",
					color = theme.color.textTertiary, size = UDim2.fromOffset(0, theme.text.caption.height), layoutOrder = 3 })
				labelWidth = math.max(labelWidth, P.measureText(entry.label, { role = "small" }).X + theme.size.icon + theme.space.sm * 4)
				detailWidth = math.max(detailWidth, P.measureText(entry.detail, { role = "caption" }).X)
			end
		end
		local recents = env.require("ui/conversation_resume").build(lists, 2)
		local function fitLists()
			local room = lists.AbsoluteSize.X
			local both = starters ~= nil and recents.Visible
			local beside = both and room >= theme.size.promptColumns + theme.space.xl
			listLayout.FillDirection = beside and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
			listLayout.Padding = UDim.new(0, beside and theme.space.xl or theme.space.md)
			local size = beside and UDim2.new(0.5, -theme.space.xl / 2, 0, 0) or UDim2.new(1, 0, 0, 0)
			recents.Size = size
			if starters then starters.Size = size end
			-- A list that has the whole width also says what each one does.
			for _, detail in ipairs(details) do detail.Visible = not beside and room >= labelWidth + detailWidth end
		end
		lists:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitLists)
		recents:GetPropertyChangedSignal("Visible"):Connect(fitLists)
		fitLists()

		if config.get("ui.showActivity", true) ~= true then return holder end

		local card = P.column(below, {
			name = "ActivityCard",
			-- Fills the column up to the card's own width, rather than being a fixed
			-- 560 that overflows a phone.
			size = UDim2.new(1, 0, 0, 0),
			maxSize = Vector2.new(theme.size.statCard, math.huge),
			auto = "Y",
			bg = theme.color.surfaceRaised,
			radius = theme.radius.lg,
			gap = theme.space.md,
			padding = theme.space.lg,
			layoutOrder = 6,
		})
		card.Visible = false
		-- Folded away, the figures and the grid's 182 cells are not built, and a turn
		-- that changes them does no work here. Opening the card draws what is current.
		local cardOpen, stale = false, true
		local render
		P.button(below, {
			name = "ToggleActivity", text = "Your activity", icon = "chevron", iconDirection = "down",
			variant = "ghost", size = "sm", layoutOrder = 5,
			onClick = function(button)
				local shown = not cardOpen
				cardOpen = shown
				if shown and stale then render() end
				P.fold(card, shown)
				button.setText(shown and "Hide activity" or "Your activity")
				local chevron = button.instance:FindFirstChild("IconSlot", true)
				if chevron then P.animate(chevron, "slide", { Rotation = shown and 180 or 0 }) end
			end,
		})

		local state = {
			tab = "overview",
			range = config.get("ui.activityRange", "all"),
		}
		local body = nil

		render = function()
			stale = not cardOpen
			if stale then return end
			if body then pcall(function() body:Destroy() end) end
			body = P.column(card, {
				name = "ActivityBody",
				size = UDim2.new(1, 0, 0, 0),
				auto = "Y",
				gap = theme.space.md,
				layoutOrder = 2,
			})

			local window = stats.window(state.range)
			if state.tab == "models" then
				buildModels(body, window)
			else
				buildOverview(body, window)
			end
			buildHeatmap(body, 2)

			local footer = stats.comparison(window.tokens)
			if not footer then
				if window.messages == 0 and window.requests == 0 then
					footer = "Your activity will appear here as you work. Every figure comes from this client's recorded usage."
				else
					footer = string.format("%s in, %s out across %s.",
						util.formatCompact(window.tokensIn), util.formatCompact(window.tokensOut),
						util.pluralise(window.requests, "request"))
				end
			end
			local note = P.text(body, {
				name = "Comparison",
				text = footer,
				role = "caption",
				color = theme.color.textTertiary,
				wrap = true,
				auto = "Y",
				layoutOrder = 3,
			})
			note.Size = UDim2.new(1, 0, 0, 0)
		end

		local header = P.row(card, {
			name = "CardHeader",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			wrap = true,
			gap = theme.space.xs,
			layoutOrder = 1,
		})

		local tabs, ranges = {}, {}

		local function repaint()
			for value, handle in pairs(tabs) do
				handle.setSelected(value == state.tab)
				P.animate(handle.text, "hover", { TextColor3 = (value == state.tab) and theme.color.text or theme.color.textTertiary })
			end
			for value, handle in pairs(ranges) do
				handle.setSelected(value == state.range)
				P.animate(handle.text, "hover", { TextColor3 = (value == state.range) and theme.color.text or theme.color.textTertiary })
			end
		end

		local tabRow = P.row(header, {
			name = "Tabs",
			size = UDim2.fromOffset(0, math.max(theme.size.chip, responsive.minTarget())),
			auto = "X",
			gap = theme.space.hair,
			layoutOrder = 1,
		})
		for index, entry in ipairs({ { value = "overview", label = "Overview" }, { value = "models", label = "Models" } }) do
			local handle = pill(tabRow, entry.label, entry.value == state.tab, index, function()
				state.tab = entry.value
				repaint()
				render()
			end)
			tabs[entry.value] = handle
		end

		P.spacer(header, { grow = true, layoutOrder = 2 })

		local rangeRow = P.row(header, {
			name = "Ranges",
			size = UDim2.fromOffset(0, math.max(theme.size.chip, responsive.minTarget())),
			auto = "X",
			gap = theme.space.hair,
			layoutOrder = 3,
		})
		for index, entry in ipairs(stats.RANGES) do
			local handle = pill(rangeRow, entry.label, entry.value == state.range, index, function()
				state.range = entry.value
				config.set("ui.activityRange", entry.value, { quiet = true })
				repaint()
				render()
			end)
			ranges[entry.value] = handle
		end

		render()
		repaint()

		-- The card is built once per transcript, and a turn that finishes while it is on
		-- screen changes every number on it. Debounced because a turn records a message,
		-- a request and a tool result within the same few frames, and rebuilding the
		-- grid three times for one turn is three times the work for one result.
		local refresh, cancelRefresh = clock.debounce(function()
			if not card.Parent then return end
			render()
		end, theme.motion.slow)
		local unsubscribe = stats.changed:connect(refresh)
		card.Destroying:Connect(function()
			cancelRefresh()
			pcall(unsubscribe)
		end)

		return holder
	end

	return M
end
