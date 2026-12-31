-- The rows a settings surface is made of.
--
-- There are two of those surfaces now -- the Settings panel and the settings dialog
-- the sidebar opens -- and they have to agree about what a toggle looks like, how a
-- token budget is expressed as a track, and which config path a control writes. So
-- the rows live here and both surfaces call them, rather than the dialog growing a
-- second, subtly different set.
--
-- Every builder takes the config path it writes and nothing else about where the
-- value goes: the row reads the current value itself and writes it back itself, which
-- is why none of these return a handle to be wired up afterwards.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")

	local R = {}
	local function identify(row, path, label)
		if path then row:SetAttribute("UAISettingPath", path) end
		if label then row:SetAttribute("UAISettingLabel", label) end
		return row
	end

	-- One control column for every row: a slider, a menu and a set of segments all
	-- start and end on the same two lines.
	local function controlWidth() return theme.size.menu + theme.space.xxl end

	-- Flat sections separate their rows with a hairline instead of sitting in a card.
	-- The line belongs to the row below it, so the first row has none and a row that
	-- is hidden takes its line with it.
	local flatSections = setmetatable({}, { __mode = "k" })
	local function lineAbove(parent, layoutOrder)
		if not flatSections[parent] then return nil end
		for _, child in ipairs(parent:GetChildren()) do
			if child:IsA("GuiObject") then
				return P.divider(parent, { color = theme.color.borderSubtle, layoutOrder = layoutOrder })
			end
		end
		return nil
	end
	local function follow(line, row)
		if not line then return row end
		row:GetPropertyChangedSignal("Visible"):Connect(function() line.Visible = row.Visible end)
		row.Destroying:Connect(function() line:Destroy() end)
		return row
	end

	-- The label and its help, in the one arrangement every row uses.
	local function describe(parent, label, hint)
		P.text(parent, { text = label, role = "small", color = theme.color.text, wrap = true, auto = "Y", layoutOrder = 1 })
		if hint then
			P.text(parent, { text = hint, role = "caption", color = theme.color.textTertiary, wrap = true, auto = "Y", layoutOrder = 2 })
		end
	end

	-- A heading with an optional description, followed by the card its rows go in.
	-- `grouped = true` rules its rows apart with hairlines; `flat = true` does that
	-- without a card, so the rows sit directly on the page.
	--
	-- Both go inside one wrapper with a tight gap between them, so the heading is
	-- visibly closer to the card it labels than to whatever is above it. As two loose
	-- siblings the two distances were the same number -- the parent's gap -- and a
	-- column of sections read as an alternating stack with no grouping in it.
	function R.section(parent, props)
		props = props or {}
		local group = P.column(parent, {
			name = props.name and (props.name .. "Group") or "Group",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xs,
			layoutOrder = props.layoutOrder,
		})
		if props.flat or props.grouped then
			local headed = props.title or props.description
			if headed then
				local heading = P.column(group, { name = "SectionHeading", size = UDim2.new(1, 0, 0, 0), auto = "Y",
					gap = theme.space.hair, padding = { bottom = theme.space.xs }, layoutOrder = 1 })
				if props.title then
					P.text(heading, { text = props.title, role = "bodyStrong", wrap = true, auto = "Y", layoutOrder = 1 })
				end
				if props.description then R.paragraph(heading, props.description, { layoutOrder = 2 }) end
			end
			local rows = P.column(group, { name = props.name or "Rows", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				gap = theme.space.md, layoutOrder = 2,
				bg = props.grouped and theme.color.surfaceRaised or nil,
				radius = props.grouped and theme.radius.lg or nil,
				padding = props.grouped and { x = theme.space.lg, y = theme.space.md } or nil })
			if props.grouped then P.stroke(rows, theme.color.borderSubtle) end
			flatSections[rows] = true
			return rows
		end
		P.sectionHeader(group, {
			title = props.title,
			description = props.description,
			layoutOrder = 1,
		})
		return P.card(group, {
			name = props.name,
			layoutOrder = 2,
			gap = theme.space.md,
			padding = theme.space.md,
		})
	end

	function R.paragraph(parent, text, props)
		props = props or {}
		local label = P.text(parent, {
			name = props.name,
			text = tostring(text or ""),
			role = props.role or "caption",
			color = props.color or theme.color.textTertiary,
			wrap = true,
			auto = "Y",
			layoutOrder = props.layoutOrder,
		})
		label.Size = UDim2.new(1, 0, 0, 0)
		return label
	end

	function R.toggle(parent, props)
		local initial = props.value
		if initial == nil then initial = config.get(props.path, false) == true end
		local line = lineAbove(parent, props.layoutOrder)
		local row = follow(line, P.row(parent, {
			name = props.name,
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.lg,
			layoutOrder = props.layoutOrder,
		}))
		local text = P.column(row, {
			size = UDim2.new(0, 0, 0, 0), auto = "Y", flex = "Fill", gap = theme.space.hair, layoutOrder = 1,
		})
		identify(row, props.path, props.label)
		describe(text, props.label, props.hint)
		local switch = C.switch(row, {
			value = initial,
			onChange = function(value)
				if props.path then config.set(props.path, value) end
				if props.onChange then pcall(props.onChange, value) end
			end,
		})
		switch.instance.LayoutOrder = 2
		return switch
	end

	-- A million in a 66px monospace field is a wall of zeroes, and the exact digit
	-- is never what the reader is checking at that size.
	local function formatCount(number)
		number = math.floor(number)
		if number >= 1000000 and number % 100000 == 0 then
			local millions = number / 1000000
			return (millions % 1 == 0) and string.format("%dM", millions) or string.format("%.1fM", millions)
		end
		if number >= 1000 and number % 1000 == 0 then return string.format("%dk", number / 1000) end
		return tostring(number)
	end

	R.formatCount = formatCount

	-- A slider with its reading beside it. The reading reserves the widest value it
	-- can show, so the track keeps its length while it is being dragged.
	local function scale(slot, samples)
		local widest = 0
		for _, sample in ipairs(samples) do
			widest = math.max(widest, math.ceil(P.measureText(sample, { role = "small" }).X))
		end
		local row = P.row(slot, { name = "Scale", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm })
		local track = P.frame(row, { name = "ScaleTrack", size = UDim2.new(1, -(widest + theme.space.sm), 0, 0), auto = "Y", layoutOrder = 1 })
		local value = P.text(row, {
			name = "Reading",
			text = "",
			role = "small",
			color = theme.color.textSecondary,
			align = "Right",
			size = UDim2.fromOffset(widest, theme.text.small.height),
			layoutOrder = 2,
		})
		return track, value
	end

	-- `min` may be a list of allowed values rather than a bound. Every row that
	-- counts tokens uses one: the range those rows have to cover is three orders of
	-- magnitude, and a linear track across it cannot resolve the low end where the
	-- useful settings are.
	--
	-- `unless` names a switch that lifts this limit. While it is on the row says so,
	-- rather than showing a number nothing reads.
	function R.number(parent, label, hint, path, min, max, step, unless)
		local stops
		if type(min) == "table" then
			stops, min, max, step = min, min[1], min[#min], nil
		end
		local function display(number)
			return (step and step < 1) and string.format("%.2f", number) or formatCount(number)
		end
		local slot, row = R.setting(parent, { label = label, hint = hint, path = path })
		local track, value = scale(slot, { display(min), display(max), "0000", unless and language.text("None") or "" })
		value.Text = display(tonumber(config.get(path, min)) or min)
		local slider = C.slider(track, {
			-- Named after the setting it writes, so the tree says which slider is
			-- which -- eight of them called "Slider" is unreadable from a dump and
			-- unreachable from a test.
			name = "Slider_" .. tostring(path),
			min = min,
			max = max,
			step = step,
			stops = stops,
			value = tonumber(config.get(path, min)) or min,
			onChange = function(number)
				value.Text = display(number)
			end,
			onCommit = function(number)
				config.set(path, (step and step < 1) and util.round(number, 2) or math.floor(number))
			end,
		})
		if unless then
			local function sync()
				local lifted = config.get(unless, false) == true
				slider.setEnabled(not lifted)
				value.Text = lifted and language.text("None") or display(slider.value)
				value.TextColor3 = lifted and theme.color.textTertiary or theme.color.textSecondary
			end
			sync()
			row.Destroying:Connect(config.changed:connect(function(changed)
				if changed == nil or changed == unless or unless:sub(1, #changed + 1) == changed .. "." then sync() end
			end))
		end
		return row
	end

	-- A row whose stops are words rather than numbers.
	--
	-- A track is still the right control when the values are not numeric: the stops
	-- are ordered and the reader is picking a position on a scale, which a row of
	-- buttons states less clearly. What the two ends mean belongs in the hint.
	function R.choice(parent, label, hint, path, values, labels)
		local index, stored = 1, tostring(config.get(path, values[1]))
		for position, value in ipairs(values) do
			if tostring(value) == stored then index = position end
		end
		local stops = {}
		for position = 1, #values do stops[position] = position end

		local slot, row = R.setting(parent, { label = label, hint = hint, path = path })
		local shown = {}
		for position, text in ipairs(labels) do shown[position] = language.text(text) end
		local track, value = scale(slot, shown)
		value.Text = language.text(labels[index])
		C.slider(track, {
			name = "Slider_" .. tostring(path),
			stops = stops,
			value = index,
			onChange = function(number)
				value.Text = language.text(labels[math.floor(number)] or value.Text)
			end,
			onCommit = function(number)
				local position = math.max(math.min(math.floor(number), #values), 1)
				value.Text = language.text(labels[position])
				config.set(path, values[position])
			end,
		})
		return row
	end

	-- Label and description on the left, one control on the right. The dialog's
	-- appearance pane is a column of these.
	--
	-- The right-hand slot states a width. It used to size itself to its contents,
	-- which for a segmented control -- whose own width is a scale when it is not given
	-- one -- resolved to zero: three controls in that pane were invisible and
	-- unclickable, and nothing about the props said so.
	function R.setting(parent, props)
		-- Controls keep their preferred width until the label needs its own line.
		local width = props.width or controlWidth()
		local gap = theme.space.lg
		local line = lineAbove(parent, props.layoutOrder)
		local row, layout = P.row(parent, {
			name = props.name,
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			alignY = "Center",
			gap = gap,
			layoutOrder = props.layoutOrder,
		})
		follow(line, row)
		local left = P.column(row, {
			size = UDim2.new(1, -(width + gap), 0, 0),
			auto = "Y",
			gap = theme.space.hair,
			layoutOrder = 1,
		})
		identify(row, props.path, props.label)
		describe(left, props.label, props.hint)
		local right = P.frame(row, {
			name = "Control",
			size = UDim2.fromOffset(width, 0),
			auto = "Y",
			layoutOrder = 2,
		})
		-- Reflow from the actual pane width, including a resized desktop window.
		local function reflow()
			local room = row.AbsoluteSize.X
			if room <= 0 then return end
			local stacked = room < width + theme.size.menuMin + gap
			layout.FillDirection = stacked and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
			layout.VerticalAlignment = stacked and Enum.VerticalAlignment.Top or Enum.VerticalAlignment.Center
			layout.Padding = UDim.new(0, stacked and theme.space.xs or gap)
			left.Size = UDim2.new(1, stacked and 0 or -(width + gap), 0, 0)
			right.Size = UDim2.new(stacked and 1 or 0, stacked and 0 or math.min(width, room), 0, 0)
		end
		row:GetPropertyChangedSignal("AbsoluteSize"):Connect(reflow)
		reflow()
		return right, row
	end

	-- A setting row whose control is a segmented picker over a config path.
	function R.segmented(parent, props)
		local width = math.max(controlWidth(), C.segmentedWidth(props.options))
		local slot = R.setting(parent, {
			name = props.name,
			path = props.path,
			label = props.label,
			hint = props.hint,
			width = width,
			layoutOrder = props.layoutOrder,
		})
		local control = C.segmented(slot, {
			name = props.name and ("Segmented_" .. props.name) or nil,
			options = props.options,
			fill = true,
			value = (props.value ~= nil) and props.value or config.get(props.path, props.options[1].value),
			onChange = function(value)
				if props.path then config.set(props.path, value) end
				if props.onChange then pcall(props.onChange, value) end
			end,
		})
		return control
	end

	-- A setting row whose control is a menu rather than a row of segments.
	--
	-- Segments stop working somewhere around four options. The interface font list is
	-- eight families wide, and eight segments in a 530px pane give each label sixty
	-- pixels -- which "Titillium Web" does not fit into, and C.segmented neither
	-- truncates nor clips, so the labels would simply run into each other. Same
	-- decision, a control that does not have to show every option at once.
	function R.select(parent, props)
		local options = props.options or {}
		local current = (props.value ~= nil) and props.value
			or config.get(props.path, options[1] and options[1].value)

		local function labelFor(value)
			for _, option in ipairs(options) do
				if option.value == value then return option.label or tostring(value) end
			end
			return tostring(value)
		end

		local slot = R.setting(parent, {
			name = props.name,
			path = props.path,
			label = props.label,
			hint = props.hint,
			width = props.width,
			layoutOrder = props.layoutOrder,
		})

		local control
		control = P.rowButton(slot, {
			name = props.name and ("Select_" .. props.name) or "Select",
			height = math.max(theme.size.control, responsive.minTarget()),
			radius = theme.radius.md,
			stroke = true,
			strokeColor = theme.color.border,
			padding = { x = theme.space.sm },
			onClick = function(handle)
				local menuOptions = {}
				for _, option in ipairs(options) do
					menuOptions[#menuOptions + 1] = {
						label = option.label or tostring(option.value),
						value = option.value,
						detail = option.detail,
						selected = option.value == current,
						free = option.free,
					}
				end
				env.require("ui/overlay").menu({
					target = handle.instance,
					width = math.max(props.menuWidth or theme.size.menuWide,
						math.floor(handle.instance.AbsoluteSize.X)),
					options = menuOptions,
					searchable = props.searchable,
					searchPlaceholder = props.searchPlaceholder,
					onSelect = function(value)
						current = value
						control.text.Text = language.text(labelFor(value))
						if props.path then config.set(props.path, value) end
						if props.onChange then pcall(props.onChange, value) end
					end,
				})
			end,
		})
		control.text = control.label(labelFor(current), 1, theme.color.text, "small")
		if props.path then
			local disconnect = config.changed:connect(function(path)
				if path == nil or path == props.path or util.startsWith(props.path, tostring(path) .. ".") then
					current = config.get(props.path, options[1] and options[1].value)
					control.text.Text = language.text(labelFor(current))
				end
			end)
			control.instance.Destroying:Connect(disconnect)
		end
		local caret = P.frame(control.row, {
			name = "Caret",
			size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
			layoutOrder = 2,
		})
		env.require("ui/icons").chevron(caret, theme.size.icon, theme.color.textTertiary, "down")
		return control
	end

	-- Keep a field's label and help together inside the surrounding row rhythm.
	local function fieldGroup(parent, props)
		local line = lineAbove(parent, props.layoutOrder)
		local group = follow(line, P.column(parent, {
			name = props.name and (props.name .. "Group") or "FieldGroup",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xs,
			layoutOrder = props.layoutOrder,
		}))
		if props.label then
			P.text(group, { text = props.label, role = "small", wrap = true, auto = "Y", layoutOrder = 1 })
		end
		identify(group, props.path, props.label)
		return group
	end

	-- Write on blur: typing a port should not restart the bridge per keystroke.
	-- validate(transformedValue) may return false, message to keep the saved
	-- setting and show inline feedback while retaining the entered text.
	function R.field(parent, props)
		local group = fieldGroup(parent, props)
		local field, problem
		field = P.field(group, {
			name = props.name,
			text = tostring(props.value ~= nil and props.value or config.get(props.path, "")),
			placeholder = props.placeholder,
			size = props.size,
			layoutOrder = 2,
			onBlur = function(text)
				local clean = util.trim(text)
				if props.transform then clean = props.transform(clean) end
				if props.validate then
					local accepted, why = props.validate(clean)
					if accepted == false then
						problem.Text, problem.Visible = tostring(why or "Review this value before saving."), true
						return
					end
					problem.Visible = false
				end
				if props.path then
					config.set(props.path, clean)
					field.instance:SetAttribute("UAIConfigValue", tostring(config.get(props.path, "")))
				end
				if props.onChange then pcall(props.onChange, clean) end
			end,
		})
		if props.path then
			field.instance:SetAttribute("UAIConfigPath", props.path)
			field.instance:SetAttribute("UAIConfigValue", tostring(config.get(props.path, "")))
		end
		if props.validate then
			problem = R.paragraph(group, "", { name = props.name and (props.name .. "Problem"), color = theme.color.danger, layoutOrder = 3 })
			problem.Visible = false
		end
		if props.hint then R.paragraph(group, props.hint, { layoutOrder = props.validate and 4 or 3 }) end
		return field
	end

	-- A multiline field bound to a config path, written on blur. Not folded into
	-- R.field behind a `multiline` prop: a textarea is a different control -- taller,
	-- top-aligned, Enter inserts a newline -- and every caller so far wants exactly
	-- one of the two. The custom instructions box is the first textarea in the client.
	function R.textarea(parent, props)
		local group = fieldGroup(parent, props)
		local field
		field = P.field(group, {
			name = props.name,
			multiline = true,
			height = props.height or theme.size.controlLarge * 2,
			text = tostring(props.value ~= nil and props.value or config.get(props.path, "")),
			placeholder = props.placeholder,
			layoutOrder = 2,
			-- Written on blur rather than per keystroke, same as R.field: the value is
			-- read by the next request, not this frame.
			onBlur = function(text)
				if props.path then
					config.set(props.path, tostring(text or ""))
					field.instance:SetAttribute("UAIConfigValue", tostring(config.get(props.path, "")))
				end
				if props.onChange then pcall(props.onChange, tostring(text or "")) end
			end,
		})
		if props.path then
			field.instance:SetAttribute("UAIConfigPath", props.path)
			field.instance:SetAttribute("UAIConfigValue", tostring(config.get(props.path, "")))
		end
		if props.hint then R.paragraph(group, props.hint, { layoutOrder = 3 }) end
		return field
	end

	-- A row of buttons. Actions rather than settings: a reset, a clear, an unload.
	function R.actions(parent, list, props)
		props = props or {}
		local row = P.row(parent, {
			name = props.name or "Actions",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			wrap = true,
			gap = theme.space.sm,
			layoutOrder = props.layoutOrder,
		})
		local limits = {}
		for index, entry in ipairs(list) do
			local button = P.button(row, {
				name = entry.name,
				text = entry.text,
				variant = entry.variant or "secondary",
				size = "sm",
				layoutOrder = index,
				onClick = entry.onClick,
			})
			button.instance.LayoutOrder = index
			-- Wrapping moves a whole button; it cannot make one long action fit.
			-- Bound the intrinsic label itself so its button shrinks with the pane.
			if button.label then
				button.label.TextTruncate = Enum.TextTruncate.AtEnd
				limits[#limits + 1] = Instance.new("UISizeConstraint", button.label)
			end
		end
		local function fit()
			local width = row.AbsoluteSize.X
			if width <= 0 then return end
			for _, limit in ipairs(limits) do
				limit.MaxSize = Vector2.new(math.max(width - theme.space.md * 2, 0), math.huge)
			end
		end
		row:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
		return row
	end

	-- Key/value facts. Read-only by definition: these are things the client observed,
	-- not things it can be told.
	function R.facts(parent, list, props)
		props = props or {}
		local box = P.frame(parent, {
			name = props.name or "Facts",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			layoutOrder = props.layoutOrder,
		})
		local column = P.column(box, {
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xxs,
		})
		-- One label column for the group, as wide as its longest label up to a limit.
		local language, keyWidth = env.require("ui/language"), theme.size.keyColumn
		for _, entry in ipairs(list) do
			keyWidth = math.max(keyWidth, math.ceil(P.measureText(language.text(tostring(entry.key or "")), { role = "small" }).X) + 2)
		end
		keyWidth = math.min(keyWidth, math.floor(theme.size.keyColumn * 1.6))
		for index, entry in ipairs(list) do
			C.keyValue(column, {
				keyWidth = keyWidth,
				key = entry.key,
				value = entry.value,
				layoutOrder = index,
				color = entry.tone and theme.toneColor(entry.tone) or theme.color.text,
			})
		end
		return box
	end

	return R
end
