-- Compound controls built from the primitives.
--
-- Each one owns its own state and exposes a handle, so a panel never reaches into
-- an instance to change what a control shows.
return function(env)
	local util = env.require("runtime/util")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")
	local dispose = env.require("runtime/dispose")
	local clock = env.require("runtime/clock")
	local P = env.require("ui/primitives")

	local C = {}

	-- An open arc with a solid leading cap stays visibly asymmetric at icon size.
	-- The inner rotor moves independently of the layout-owned slot.
	function C.spinner(parent, props)
		props = props or {}
		local size = props.diameter or theme.size.icon
		local holder = P.frame(parent, {
			name = "Spinner",
			size = UDim2.fromOffset(size, size),
			layoutOrder = props.layoutOrder,
			anchor = props.anchor,
			position = props.position,
		})
		local rotor = P.frame(holder, {
			name = "Rotor",
			size = UDim2.fromScale(1, 1),
			anchor = Vector2.new(0.5, 0.5),
			position = UDim2.fromScale(0.5, 0.5),
		})
		local tint = props.color or theme.color.accent
		local thickness = math.max(math.floor(size / 7 + 0.5), theme.stroke.focus)
		local radius = math.max((size - thickness) / 2 - theme.stroke.hair, thickness)
		local segments = 14
		local sweep = 245
		local step = sweep / (segments - 1)
		local length = radius * math.rad(step) + thickness / 2
		for index = 1, segments do
			local angle = -90 - sweep + (index - 1) * step
			P.frame(rotor, {
				name = "Arc" .. index,
				size = UDim2.fromOffset(length, thickness),
				bg = tint,
				bgTransparency = (1 - (index - 1) / (segments - 1)) * theme.opacity.dim,
				radius = theme.radius.pill,
				anchor = Vector2.new(0.5, 0.5),
				position = UDim2.new(0.5, math.cos(math.rad(angle)) * radius,
					0.5, math.sin(math.rad(angle)) * radius),
				rotation = angle + 90,
			})
		end
		P.frame(rotor, {
			name = "LeadingCap",
			size = UDim2.fromOffset(thickness, thickness),
			bg = tint,
			radius = theme.radius.pill,
			anchor = Vector2.new(0.5, 0.5),
			position = UDim2.new(0.5, 0, 0.5, -radius),
		})

		local stopSpin
		local function syncMotion()
			if responsive.reduceMotion then
				if stopSpin then stopSpin(); stopSpin = nil end
				rotor.Rotation = 0
			elseif not stopSpin then
				rotor.Rotation = 0
				local spin = env.tween:Create(rotor, theme.motion.spin, { Rotation = 360 })
				stopSpin = dispose.tween(spin, "spinner rotation")
				spin:Play()
			end
		end
		local stopPreference = dispose.add(responsive.changed:connect(syncMotion), "spinner motion preference")
		holder.Destroying:Connect(function()
			stopPreference()
			if stopSpin then stopSpin(); stopSpin = nil end
		end)
		syncMotion()
		return holder
	end

	-- Work in progress at the size of an icon: two pairs of dots walking around a small
	-- square. Every mark moves on one shared timer, which stops with the last of them.
	local RING = { { -1, -1 }, { 0, -1 }, { 1, -1 }, { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 } }
	local MARK_BEAT = 0.12
	local marks, stopMarks, beat = {}, nil, 0
	local function paintMark(dots)
		for index, dot in ipairs(dots) do
			-- Each pair is a leading dot, the one behind it, and a fading third.
			local behind = (beat - index) % 4
			dot.BackgroundTransparency = behind <= 1 and 0 or behind == 2 and theme.opacity.dim or 1
		end
	end
	function C.workingMark(parent, props)
		props = props or {}
		local size = props.diameter or theme.size.icon
		local holder = P.frame(parent, { name = "WorkingMark", size = UDim2.fromOffset(size, size), layoutOrder = props.layoutOrder })
		local diameter, dots = math.max(2, math.floor(size / 5 + 0.5)), {}
		for index, place in ipairs(RING) do
			dots[index] = P.frame(holder, { name = "Dot" .. index, size = UDim2.fromOffset(diameter, diameter),
				bg = props.color or theme.color.accent, radius = theme.radius.pill, anchor = Vector2.new(0.5, 0.5),
				position = UDim2.fromScale(0.5 + place[1] * 0.32, 0.5 + place[2] * 0.32) })
		end
		marks[holder] = dots
		paintMark(dots)
		stopMarks = stopMarks or clock.interval(MARK_BEAT, function()
			if responsive.reduceMotion then return end
			beat = (beat + 1) % 4
			for _, each in pairs(marks) do paintMark(each) end
		end)
		holder.Destroying:Connect(function()
			marks[holder] = nil
			if stopMarks and not next(marks) then stopMarks(); stopMarks = nil end
		end)
		return holder
	end

	function C.switch(parent, props)
		props = props or {}
		local width = theme.size.switchWide
		local height = theme.size.switch
		local inset = math.max(math.floor(height / 8), 2)
		local knobSize = height - inset * 2
		local button = Instance.new("TextButton", parent)
		button.Name = props.name or "Switch"
		button.Text = ""
		button.AutoButtonColor = false
		button.Size = UDim2.fromOffset(math.max(width, responsive.minTarget()), math.max(height, responsive.minTarget()))
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.Selectable = true
		button.LayoutOrder = props.layoutOrder or 0
		local rail = P.frame(button, {
			name = "Rail",
			size = UDim2.fromOffset(width, height),
			position = UDim2.fromScale(0.5, 0.5),
			anchor = Vector2.new(0.5, 0.5),
			bg = theme.color.surfaceActive,
			radius = theme.radius.pill,
		})
		local stroke = P.stroke(rail, theme.color.border)

		local knob = P.frame(rail, {
			name = "Knob",
			size = UDim2.fromOffset(knobSize, knobSize),
			position = UDim2.new(0, inset + knobSize / 2, 0.5, 0),
			anchor = Vector2.new(0.5, 0.5),
			bg = theme.color.textTertiary,
			radius = theme.radius.pill,
		})

		local handle = { value = props.value == true, enabled = props.enabled ~= false }

		local hovered, focused, pressed = false, false, false
		local function paint(animate)
			button:SetAttribute("UAIValue", handle.value)
			local motion = animate and (pressed and "press" or "hover") or "instant"
			P.animate(rail, motion, {
				BackgroundColor3 = not handle.enabled and theme.color.surfaceRaised
					or handle.value and ((hovered or pressed) and theme.color.accentHot or theme.color.accent)
					or ((hovered or pressed) and theme.color.surfaceHover or theme.color.surfaceActive),
			})
			P.animate(stroke, motion, {
				Color = focused and theme.color.solid or (handle.value and theme.color.accent or theme.color.borderStrong),
			})
			-- A fixed anchor prevents the thumb jumping before its position tween starts.
			P.animate(knob, motion, {
				Position = handle.value and UDim2.new(1, -(inset + knobSize / 2), 0.5, 0)
					or UDim2.new(0, inset + knobSize / 2, 0.5, 0),
				BackgroundColor3 = not handle.enabled and theme.color.textDisabled
					or handle.value and theme.color.onSolid or theme.color.textSecondary,
			})
		end
		button.MouseEnter:Connect(function() hovered = true; paint(true) end)
		button.MouseLeave:Connect(function() hovered = false; pressed = false; paint(true) end)
		button.MouseButton1Down:Connect(function() pressed = true; paint(true) end)
		button.MouseButton1Up:Connect(function() pressed = false; paint(true) end)
		button.SelectionGained:Connect(function() focused = true; paint(true) end)
		button.SelectionLost:Connect(function() focused = false; paint(true) end)

		function handle.set(value, silent)
			handle.value = value == true
			paint(true)
			if not silent and props.onChange then pcall(props.onChange, handle.value) end
		end

		function handle.setEnabled(value)
			handle.enabled = value ~= false
			button.Active, button.Selectable = handle.enabled, handle.enabled
			if not handle.enabled then hovered, focused, pressed = false, false, false end
			paint(false)
		end
		button.Activated:Connect(function() if handle.enabled then handle.set(not handle.value) end end)
		handle.setEnabled(handle.enabled)
		paint(false)
		handle.instance = button
		return handle
	end

	-- Track, fill and knob, dragged with either pointer or touch. The value is
	-- reported live while dragging and committed on release, so a setting that costs
	-- something to apply can wait for the commit.
	function C.slider(parent, props)
		props = props or {}
		-- `stops` names the allowed values instead of a range, and the knob then moves
		-- one stop per equal slice of the track. A token budget needs that: four
		-- thousand to a million as a linear range puts every value anyone actually
		-- picks inside the first three percent of the control, where one pixel is
		-- several thousand tokens and 24k cannot be told from 32k.
		local stops = props.stops
		if stops and #stops < 2 then stops = nil end
		local min = props.min or (stops and stops[1]) or 0
		local max = props.max or (stops and stops[#stops]) or 1
		local step = props.step
		local height = math.max(responsive.minTarget(), theme.size.controlSmall)

		local shell = P.frame(parent, {
			name = props.name or "Slider",
			size = UDim2.new(1, 0, 0, height),
			layoutOrder = props.layoutOrder,
			flex = props.flex,
		})
		local track = P.frame(shell, {
			name = "Track",
			size = UDim2.new(1, -theme.size.knob, 0, theme.size.track),
			position = UDim2.new(0, theme.size.knob / 2, 0.5, 0),
			anchor = Vector2.new(0, 0.5),
			bg = theme.color.surfaceActive,
			radius = theme.radius.pill,
		})
		local fill = P.frame(track, {
			name = "Fill",
			size = UDim2.fromScale(0, 1),
			bg = theme.color.accent,
			radius = theme.radius.pill,
		})
		local knob = P.frame(shell, {
			name = "Knob",
			size = UDim2.fromOffset(theme.size.knob, theme.size.knob),
			anchor = Vector2.new(0.5, 0.5),
			bg = theme.color.solid,
			radius = theme.radius.pill,
			zIndex = 3,
		})

		local handle = { value = util.clamp(props.value or min, min, max), instance = shell, enabled = props.enabled ~= false }

		local function nearestStop(value)
			local bestIndex, bestGap = 1, math.huge
			for index, candidate in ipairs(stops) do
				local gap = math.abs(candidate - value)
				if gap < bestGap then bestIndex, bestGap = index, gap end
			end
			return bestIndex
		end

		local function quantise(value)
			if stops then return stops[nearestStop(value)] end
			if step and step > 0 then
				value = min + math.floor(((value - min) / step) + 0.5) * step
			end
			return util.clamp(value, min, max)
		end

		local function alphaFor(value)
			if stops then return (nearestStop(value) - 1) / (#stops - 1) end
			return (max > min) and ((value - min) / (max - min)) or 0
		end

		local function paint()
			shell:SetAttribute("UAIValue", handle.value)
			local alpha = alphaFor(handle.value)
			fill.Size = UDim2.fromScale(alpha, 1)
			knob.Position = UDim2.new(alpha, theme.size.knob * (0.5 - alpha), 0.5, 0)
		end

		function handle.set(value, silent)
			handle.value = quantise(tonumber(value) or min)
			paint()
			if not silent and props.onChange then pcall(props.onChange, handle.value) end
		end

		local dragging = false
		local dragInput
		local dragOrigin, pendingTouch, inputConnection
		local alive = true

		local function fromInput(input)
			local origin = track.AbsolutePosition.X
			local span = math.max(track.AbsoluteSize.X, 1)
			local alpha = util.clamp((input.Position.X - origin) / span, 0, 1)
			if stops then
				local index = math.floor(alpha * (#stops - 1) + 0.5) + 1
				alpha = stops[math.max(1, math.min(#stops, index))]
			else alpha = quantise(min + alpha * (max - min)) end
			-- Most pointer moves stay within one step; those change nothing.
			if alpha ~= handle.value then handle.set(alpha) end
		end

		local hit = Instance.new("TextButton", shell)
		hit.Text = ""
		hit.BackgroundTransparency = 1
		hit.Size = UDim2.new(1, 0, 1, 0)
		hit.ZIndex = 4
		hit.AutoButtonColor = false
		hit.Selectable = true

		local hovered, focused = false, false
		local knobOutline = P.stroke(knob, theme.color.accent, theme.stroke.hair)
		knobOutline.Transparency = 1
		local function paintInteraction()
			if not alive then return end
			local diameter = theme.size.knob + ((dragging or hovered or focused) and theme.space.hair or 0)
			P.animate(knob, "press", { Size = UDim2.fromOffset(diameter, diameter),
				BackgroundColor3 = handle.enabled and theme.color.solid or theme.color.textDisabled })
			P.animate(knobOutline, "hover", { Transparency = (focused or dragging) and 0 or 1 })
			P.animate(fill, "hover", { BackgroundColor3 = not handle.enabled and theme.color.textDisabled
				or (hovered or dragging) and theme.color.accentHot or theme.color.accent })
		end
		hit.MouseEnter:Connect(function() hovered = true; paintInteraction() end)
		hit.MouseLeave:Connect(function() hovered = false; paintInteraction() end)
		hit.SelectionGained:Connect(function() focused = true; paintInteraction() end)
		hit.SelectionLost:Connect(function() focused = false; paintInteraction() end)
		local function clearDrag()
			dragging, pendingTouch = false, false
			dragInput, dragOrigin = nil, nil
			if inputConnection then inputConnection:Disconnect(); inputConnection = nil end
			paintInteraction()
		end
		local function insideVerticalScroll()
			local node = shell.Parent
			while node do
				if node:IsA("ScrollingFrame") and node.ScrollingEnabled
					and node.ScrollingDirection ~= Enum.ScrollingDirection.X then return true end
				node = node.Parent
			end
			return false
		end

		local function finishDrag(input)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
			if not alive or not dragInput then return end
			if kind ~= dragInput.UserInputType then return end
			if kind == Enum.UserInputType.Touch and input ~= dragInput then return end
			local cancelled = input.UserInputState == Enum.UserInputState.Cancel
			if pendingTouch then
				local delta = input.Position - dragOrigin
				cancelled = cancelled or (math.abs(delta.Y) >= theme.space.xs and math.abs(delta.Y) > math.abs(delta.X))
			end
			-- A tap chooses the touched value; a vertical page swipe never does.
			if pendingTouch and not cancelled then fromInput(input) end
			clearDrag()
			if alive and not cancelled and props.onCommit then pcall(props.onCommit, handle.value) end
		end
		hit.InputBegan:Connect(function(input)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
			if dragInput or not alive or not handle.enabled then return end
			dragInput, dragOrigin = input, input.Position
			pendingTouch = kind == Enum.UserInputType.Touch and insideVerticalScroll()
			dragging = not pendingTouch
			if input.Changed then
				inputConnection = input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
						finishDrag(input)
					end
				end)
			end
			if not pendingTouch then fromInput(input) end
			paintInteraction()
		end)
		hit.InputEnded:Connect(finishDrag)
		local stopMove = dispose.connection(env.uis.InputChanged:Connect(function(input)
			if not dragInput then return end
			local kind = input.UserInputType
			if dragInput.UserInputType == Enum.UserInputType.Touch then
				if input ~= dragInput then return end
			elseif kind ~= Enum.UserInputType.MouseMovement then
				return
			end
			if input.UserInputState == Enum.UserInputState.Cancel then clearDrag(); return end
			if pendingTouch then
				local delta = input.Position - dragOrigin
				local x, y = math.abs(delta.X), math.abs(delta.Y)
				if math.max(x, y) < theme.space.xs then return end
				if y > x then clearDrag(); return end
				pendingTouch, dragging = false, true
				paintInteraction()
			end
			fromInput(input)
		end), "slider drag")
		local stopRelease = dispose.connection(env.uis.InputEnded:Connect(finishDrag), "slider release")
		local stopFocus = dispose.connection(env.uis.WindowFocusReleased:Connect(clearDrag), "slider focus")
		function handle.stepBy(count)
			if not alive or not handle.enabled then return false end
			if type(count) ~= "number" or count ~= count or math.abs(count) == math.huge then return false end
			count = math.floor(count)
			local nextValue = stops and stops[math.max(1, math.min(#stops, nearestStop(handle.value) + count))]
				or handle.value + count * ((step and step > 0) and step or (max - min) / 100)
			nextValue = quantise(nextValue)
			if nextValue == handle.value then return false end
			handle.set(nextValue)
			if props.onCommit then pcall(props.onCommit, handle.value) end
			return true
		end
		function handle.setEnabled(value)
			handle.enabled = value ~= false
			hit.Active, hit.Selectable = handle.enabled, handle.enabled
			if not handle.enabled then focused, hovered = false, false; clearDrag() end
			paintInteraction()
		end
		-- Keyboard adjustment uses the same quantization and one commit as a drag.
		-- Up/Down remain available for moving to another control.
		local stopKeys = dispose.connection(env.uis.InputBegan:Connect(function(input)
			if not alive or not handle.enabled or dragging then return end
			local selected = focused or env.guisvc.SelectedObject == hit
			if not selected or env.uis:GetFocusedTextBox() then return end
			local ancestor = hit
			while ancestor do
				if ancestor:IsA("GuiObject") and not ancestor.Visible then return end
				ancestor = ancestor.Parent
			end
			local key = input.KeyCode
			if key == Enum.KeyCode.Left or key == Enum.KeyCode.DPadLeft then handle.stepBy(-1)
			elseif key == Enum.KeyCode.Right or key == Enum.KeyCode.DPadRight then handle.stepBy(1)
			elseif key == Enum.KeyCode.PageUp then handle.stepBy(10)
			elseif key == Enum.KeyCode.PageDown then handle.stepBy(-10)
			elseif key == Enum.KeyCode.Home or key == Enum.KeyCode.End then
				local value = key == Enum.KeyCode.Home and min or max
				if value ~= handle.value then
					handle.set(value)
					if props.onCommit then pcall(props.onCommit, handle.value) end
				end
			end
		end), "slider keys")
		shell.Destroying:Connect(function()
			alive = false
			clearDrag()
			stopMove()
			stopRelease()
			stopFocus()
			stopKeys()
		end)

		handle.value = quantise(handle.value)
		handle.setEnabled(handle.enabled)
		paint()
		return handle
	end

	-- Segmented control. Used for permission mode, density, log level: anywhere a
	-- dropdown would hide the options that matter.
	--
	-- The width is capped rather than left to fill the parent. Filling is right on a
	-- phone and absurd on a desktop: at 1920 a two-option control stretched across
	-- the whole window and rendered as two words nine hundred pixels apart, which
	-- reads as a layout fault rather than as something to press. The cap comes from
	-- the labels, because a fixed budget per segment either wastes half the control
	-- on "Log" or truncates "Auto (ask for dangerous)".
	local SEGMENT_MIN = 64
	local SEGMENT_CAP = 860

	-- Measure the selected font rather than estimating byte counts at one density.
	local function segmentedWidth(options)
		local widest = 0
		for _, option in ipairs(options or {}) do
			local text = language.text(tostring(option.label or option.value or option))
			widest = math.max(widest, SEGMENT_MIN, math.ceil(P.measureText(text, { role = "label" }).X) + theme.space.md * 2)
		end
		-- Fill gives each segment an equal share, so reserve the widest label in every
		-- share rather than summing unequal widths and truncating only the long label.
		local total = widest * #(options or {}) + theme.space.hair * 2 + math.max(#(options or {}) - 1, 0) * theme.space.hair
		return math.min(total, SEGMENT_CAP)
	end

	-- The width a segmented control wants, for a caller that has to state one because
	-- its own row is sizing itself to its contents. Exposed rather than left private
	-- so the header does not have to keep a remembered number in step with the labels.
	function C.segmentedWidth(options)
		return segmentedWidth(options)
	end

	function C.segmented(parent, props)
		props = props or {}
		-- Padding belongs outside the hit target: a 44px well with a 2px inset leaves
		-- only 40px for its buttons. Keep both scaled labels and the platform floor.
		local height = math.max(theme.size.tab,
			math.max(responsive.minTarget(), theme.text.label.height) + theme.space.hair * 2)
		local cap = segmentedWidth(props.options)
		-- An inset well: the container is a step *below* whatever it sits on, and the
		-- selected segment is a plain fill raised out of it. Neither has an outline;
		-- the only stroke a segment ever shows is keyboard focus. `fill` spreads the
		-- segments across the parent instead of stopping at their natural width.
		local row = P.row(parent, {
			name = props.name or "Segmented",
			-- An explicit width is an offset, because a scale width contributes
			-- nothing to a parent that is sizing itself to its contents.
			size = props.width and UDim2.fromOffset(props.width, height)
				or UDim2.new(1, 0, 0, height),
			maxSize = (not props.width and not props.fill) and Vector2.new(cap, math.huge) or nil,
			bg = theme.color.canvas,
			radius = theme.radius.md,
			gap = theme.space.hair,
			padding = theme.space.hair,
			layoutOrder = props.layoutOrder,
			stretch = true,
		})

		local handle = { value = props.value, buttons = {} }

		local function paint()
			for value, entry in pairs(handle.buttons) do
				local selected = value == handle.value
				local active = entry.hovered or entry.focused
				P.animate(entry.button, entry.pressed and "press" or "hover", {
					BackgroundColor3 = (selected or entry.pressed) and theme.color.surfaceActive or theme.color.surfaceHover,
					BackgroundTransparency = (selected or active or entry.pressed) and 0 or 1,
				})
				P.animate(entry.label, "hover", {
					TextColor3 = (selected or active) and theme.color.text or theme.color.textSecondary,
				})
				P.animate(entry.outline, "hover", {
					Transparency = entry.focused and 0 or 1,
				})
			end
		end

		local function choose(value)
			local from, to = handle.buttons[handle.value], handle.buttons[value]
			handle.value = value
			paint()
			if from and to then P.carry(from.button, to.button, theme.color.surfaceActive, theme.radius.sm) end
		end

		for index, option in ipairs(props.options or {}) do
			local value = option.value or option
			local button = Instance.new("TextButton", row)
			button.Name = "Segment_" .. tostring(value)
			button.Text = ""
			button.AutoButtonColor = false
			button.BackgroundColor3 = theme.color.surfaceActive
			button.BackgroundTransparency = 1
			button.BorderSizePixel = 0
			button.Size = UDim2.new(0, 0, 1, 0)
			button.LayoutOrder = index
			button.Selectable = true
			P.corner(button, theme.radius.sm)
			local flex = Instance.new("UIFlexItem", button)
			flex.FlexMode = Enum.UIFlexMode.Fill

			local text = option.label or tostring(value)
			local holder = button
			if option.icon then
				holder = P.row(button, { name = "SegmentBody", size = UDim2.fromScale(1, 1), gap = theme.space.xxs, alignX = "Center" })
			end
			local label = P.text(holder, {
				text = text,
				truncate = true,
				padding = { x = theme.space.xs },
				role = "label",
				color = value == props.value and theme.color.text or theme.color.textSecondary,
				align = "Center",
				size = UDim2.new(1, 0, 1, 0),
				layoutOrder = 2,
			})
			if option.icon then
				-- The icon gives way when the segment has no room for both: a cut-off
				-- label says less than one without a picture.
				local slot = P.frame(holder, { name = "SegmentIcon", size = UDim2.fromOffset(theme.size.icon, theme.size.icon), layoutOrder = 1 })
				env.require("ui/icons").draw(option.icon, slot, theme.size.icon, theme.color.textSecondary)
				local needed = math.ceil(P.measureText(text, { role = "label" }).X) + theme.size.icon + theme.space.xxs + theme.space.xs * 2
				local function fit()
					local room = button.AbsoluteSize.X
					local shown = room == 0 or room >= needed
					slot.Visible = shown
					label.AutomaticSize = shown and Enum.AutomaticSize.X or Enum.AutomaticSize.None
					label.Size = shown and UDim2.fromScale(0, 1) or UDim2.fromScale(1, 1)
				end
				button:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
				fit()
			end

			local outline = P.stroke(button, theme.color.accent)
			outline.Transparency = 1
			local entry = { button = button, label = label, outline = outline }
			handle.buttons[value] = entry
			button.MouseEnter:Connect(function() entry.hovered = true; paint() end)
			button.MouseLeave:Connect(function() entry.hovered = false; entry.pressed = false; paint() end)
			button.MouseButton1Down:Connect(function() entry.pressed = true; paint() end)
			button.MouseButton1Up:Connect(function() entry.pressed = false; paint() end)
			button.SelectionGained:Connect(function() entry.focused = true; paint() end)
			button.SelectionLost:Connect(function() entry.focused = false; entry.pressed = false; paint() end)
			button.Activated:Connect(function()
				choose(value)
				if props.onChange then pcall(props.onChange, value) end
			end)
		end

		handle.set = choose

		-- Equal shares, unless that would cut a long label beside short ones: then each
		-- segment starts from what its own words need and shares only what is left.
		local count = #(props.options or {})
		local function share()
			local room = (row.AbsoluteSize.X - theme.space.hair * (count + 1)) / math.max(count, 1)
			if room <= 0 then return end
			local needs, longest = {}, 0
			for value, entry in pairs(handle.buttons) do
				needs[value] = math.ceil(P.measureText(entry.label.Text, { role = "label" }).X) + theme.space.xs * 2 + theme.space.hair
				longest = math.max(longest, needs[value])
			end
			-- The label font can draw a little wider than it measures.
			for value, entry in pairs(handle.buttons) do
				entry.button.Size = UDim2.new(0, longest * 1.15 > room and needs[value] or 0, 1, 0)
			end
		end
		row:GetPropertyChangedSignal("AbsoluteSize"):Connect(share)
		share()

		paint()
		handle.instance = row
		return handle
	end

	function C.progress(parent, props)
		props = props or {}
		local track = P.frame(parent, {
			name = "Progress",
			size = UDim2.new(1, 0, 0, theme.size.track),
			bg = theme.color.surfaceActive,
			radius = theme.radius.pill,
			layoutOrder = props.layoutOrder,
			clip = true,
		})
		local fill = P.frame(track, {
			name = "Fill",
			size = UDim2.fromScale(util.clamp(props.value or 0, 0, 1), 1),
			bg = props.color or theme.color.accent,
			radius = theme.radius.pill,
		})
		local handle = { instance = track }
		function handle.set(value)
			P.animate(fill, "hover", {
				Size = UDim2.fromScale(util.clamp(value or 0, 0, 1), 1),
			})
		end
		return handle
	end

	function C.keyValue(parent, props)
		props = props or {}
		local keyWidth = props.keyWidth or theme.size.keyColumn
		local row, layout = P.row(parent, {
			name = "KeyValue",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.sm,
			alignY = "Top",
			layoutOrder = props.layoutOrder,
		})
		local key = P.text(row, {
			text = tostring(props.key or ""),
			role = "small",
			color = theme.color.textTertiary,
			size = nil,
			layoutOrder = 1,
			truncate = true,
		})
		key.Size = UDim2.new(0, keyWidth, 0, theme.text.small.height)
		local value = P.text(row, {
			text = tostring(props.value or ""),
			role = props.role or "small",
			color = props.color or theme.color.text,
			wrap = true,
			auto = "Y",
			layoutOrder = 2,
		})
		local stacked
		-- Stacked, a value sits under its own label. Space below the pair keeps it from
		-- reading as the heading of the next one.
		local below = Instance.new("UIPadding", row)
		local function fit()
			-- Use this row's width, not the screen breakpoint: a desktop sidebar or a
			-- narrow card can have less room than a phone's full-width panel.
			local narrow = row.AbsoluteSize.X < keyWidth * 2 + theme.space.sm
			if stacked == narrow then return end
			stacked = narrow
			layout.FillDirection = narrow and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
			layout.Padding = UDim.new(0, narrow and 0 or theme.space.sm)
			below.PaddingBottom = UDim.new(0, narrow and theme.space.sm or 0)
			key.AutomaticSize = narrow and Enum.AutomaticSize.Y or Enum.AutomaticSize.None
			key.TextWrapped = narrow
			key.TextTruncate = narrow and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd
			key.Size = narrow and UDim2.new(1, 0, 0, 0) or UDim2.fromOffset(keyWidth, theme.text.small.height)
			value.Size = UDim2.new(1, narrow and 0 or -(keyWidth + theme.space.sm), 0, 0)
		end
		row:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
		return row, value
	end

	return C
end
