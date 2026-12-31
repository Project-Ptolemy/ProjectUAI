-- The window shell: chrome, drag, resize, snap, maximise, and the three layout
-- modes it has to be able to become.
--
-- On a phone it is a movable sheet that lifts above the on-screen keyboard. On a
-- small viewport it is a compact panel. On a desktop it is a
-- floating window whose geometry is remembered. On a console it is a large centred
-- panel with no drag, because there is no pointer to drag with.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local dispose = env.require("runtime/dispose")
	local P = env.require("ui/primitives")

	local DRAG_SLOP = 6
	local SNAP_MARGIN = 18
	local RESIZE_GRIP = 18
	local DOUBLE_CLICK_MS = 350

	local M = {}

	function M.new(parent, props)
		props = props or {}
		local mobile = responsive.isMobile()
		local minWidth = props.minWidth or 320
		local minHeight = mobile and math.min(props.minHeight or 280, 200) or (props.minHeight or 280)
		local function geometryKey()
			-- Auto keeps its orientation-specific placement. Explicit handheld modes
			-- remember their own geometry without replacing Auto or desktop settings.
			if mobile then
				local key = responsive.orientation == "portrait" and "ui.mobileSheet" or "ui.mobilePanel"
				if responsive.isSquare() then return key .. ".layouts.square" end
				if config.get("ui.layout", "auto") ~= "auto" then key = key .. ".layouts." .. responsive.mode end
				return key
			end
			if responsive.mode == "sheet" then return "ui.mobileSheet" end
			if responsive.mode == "panel" then return "ui.mobilePanel" end
			return "ui.window"
		end

		-- Draw the transcript directly on every device. A large CanvasGroup must
		-- reallocate an offscreen texture during resize; its failure/quality limits
		-- should never decide whether a long conversation remains readable.
		local root = Instance.new("Frame", parent)
		root.Name = props.name or "Window"
		-- The desk the page card lies on, and the sidebar's own background.
		root.BackgroundColor3 = theme.color.sidebar
		env.require("ui/season").wash(root, theme.color.sidebar)
		root.BorderSizePixel = 0
		root.Visible = false
		root.Active = true
		root.ZIndex = theme.z.raised
		root.ClipsDescendants = true
		P.corner(root, theme.radius.xl)
		local outline = P.stroke(root, theme.color.border)
		env.require("ui/season").outline(outline, theme.color.border)

		-- Showing and hiding slide past the bottom edge. There is no scale or group
		-- fade, so native text, selection and input geometry stay at their actual size.

		local handle = {
			root = root,
			mobile = mobile,
			visible = false,
			maximised = config.get(geometryKey() .. ".maximised", false) == true,
		}
		local layoutMode = responsive.mode
		local layoutKey = geometryKey()

		-- Everything this window leaves running outside its own instance tree, released
		-- together by handle.destroy.
		--
		-- A rebuild destroys the window and builds another, and the app now rebuilds for a
		-- sidebar toggle as well as for a mode or token change. Each of the three
		-- subscriptions below used to outlive its window: two InputChanged handlers
		-- registered with the global disposer and never unregistered, and a
		-- responsive.changed handler whose unsubscribe was discarded outright -- so after
		-- five rebuilds five dead handlers were still laying out five destroyed windows on
		-- every viewport change.
		local releases = {}
		local destroyed = false
		local dragConnection, resizeConnection
		local stopGestures = function() end

		-- Motion --------------------------------------------------------------

		-- The geometry a running move ends at. Anything that reads or changes the
		-- window's place lands it first, so a half-finished frame is never saved,
		-- dragged or resized from.
		local landing
		local function land()
			P.rest(root)
			if landing then root.Position, root.Size = landing.position, landing.size end
			landing = nil
		end
		-- Plays from an earlier rectangle to the geometry the window has just been
		-- given. The two may use different anchors, so the start is restated in the
		-- final one.
		local function moveFrom(position, size, anchor)
			local final = { position = root.Position, size = root.Size }
			local _, area = responsive.parentGeometry(parent)
			local function start(axis)
				local corner = position[axis].Scale * area[axis] + position[axis].Offset - anchor[axis] * size[axis].Offset
				return corner - final.position[axis].Scale * area[axis] + root.AnchorPoint[axis] * size[axis].Offset
			end
			landing = final
			root.Position = UDim2.new(final.position.X.Scale, start("X"), final.position.Y.Scale, start("Y"))
			root.Size = size
			P.animate(root, "slide", { Position = final.position, Size = final.size }, function()
				if landing == final then landing = nil end
			end)
		end

		-- Geometry ------------------------------------------------------------

		local function saveGeometry()
			if destroyed or not handle.visible or handle.maximised or responsive.mode == "tv"
				or responsive.keyboardHeight > 0 then return end
			land()
			local key = geometryKey()
			config.set(key .. ".width", math.floor(root.Size.X.Offset), { quiet = true })
			config.set(key .. ".height", math.floor(root.Size.Y.Offset), { quiet = true })
			config.set(key .. ".x", math.floor(root.Position.X.Offset), { quiet = true })
			config.set(key .. ".y", math.floor(root.Position.Y.Offset), { quiet = true })
			config.set(key .. ".placed", true, { quiet = true })
		end
		-- Config already debounces disk writes. Record the release now so a keyboard
		-- or viewport event cannot restore stale geometry before a second timer fires.
		local persistGeometry = saveGeometry

		-- A size that leaves the window on whole pixels when it is centred.
		--
		-- The same texture problem as the scale, from the other direction: this window is
		-- centred with a 0.5 anchor, so its left edge lands at (available - width) / 2 --
		-- a half pixel whenever that difference is odd. Roblox then draws the group's
		-- texture at a half-pixel offset and resamples it, and the whole interface goes
		-- soft. Nothing about the window changed to cause it, which is what makes it
		-- baffling from the outside: one pixel of viewport, one drag of the resize grip
		-- or a restored size with the wrong parity is enough, and it stays that way.
		--
		-- So a centred dimension is nudged by one pixel to keep the space around it even.
		-- Nobody can see the pixel; everybody can see the blur.
		local function centred(available, wanted, floor)
			local value = math.floor(wanted)
			if (math.floor(available) - value) % 2 ~= 0 then
				if value - 1 >= (floor or 1) then value = value - 1 else value = value + 1 end
			end
			return value
		end
		handle.centred = centred

		-- Applies the layout for the current mode. Called on open, on a mode change,
		-- and when the on-screen keyboard appears.
		function handle.layout(reason)
			if destroyed then return end
			stopGestures()
			land()
			-- Landing ends an exit too, so the exit can no longer hide the window itself.
			if not handle.visible then root.Visible = false end
			local geometry = responsive.geometry()
			local mode = responsive.mode
			if layoutMode ~= mode or layoutKey ~= geometryKey() then
				layoutMode = mode
				layoutKey = geometryKey()
				handle.maximised = config.get(geometryKey() .. ".maximised", false) == true
			end
			local viewport = responsive.viewport
			-- Opening clear of Roblox's own top buttons keeps the tabs and menu
			-- reachable. With the keyboard up, the remaining height matters more.
			local bounds = responsive.usableRect(parent, theme.space.sm,
				not responsive.isMobile() or responsive.keyboardHeight == 0)
			-- Beside those buttons there is nothing to stay clear of.
			local layout = config.get("ui.layout", "auto")
			if responsive.isPhoneLandscape() and not handle.maximised
				and (layout == "auto" or layout == "panel" and responsive.isRoomy()) then
				bounds = responsive.usableRect(parent, theme.space.sm, false)
			end
			local _, parentSize = responsive.parentGeometry(parent)
			local availableY = parentSize.Y > 0 and parentSize.Y or viewport.Y
			local availableX = parentSize.X > 0 and parentSize.X or viewport.X

			if (mobile or mode == "sheet" or mode == "panel") and handle.maximised then
				root.AnchorPoint = Vector2.new(0, 0)
				root.Size = UDim2.fromOffset(math.floor(bounds.width), math.floor(bounds.height))
				root.Position = UDim2.fromOffset(math.floor(bounds.x), math.floor(bounds.y))
			elseif mobile or mode == "sheet" or mode == "panel" then
				local key = geometryKey()
				local placed = config.get(key .. ".placed", false)
				local maxPanelWidth = bounds.width
				local maxPanelHeight = bounds.height
				local defaultWidth = math.min(geometry.width, maxPanelWidth)
				local defaultHeight = math.min(geometry.height, maxPanelHeight)
				if mobile and config.get("ui.layout", "auto") == "auto" and responsive.keyboardHeight == 0
					and not responsive.isPhoneLandscape() then
					defaultHeight = math.min(defaultHeight, math.floor(maxPanelHeight * 0.92))
				end
				local width = defaultWidth
				local height = defaultHeight
				if placed then
					width = util.clamp(config.get(key .. ".width", defaultWidth), math.min(minWidth, maxPanelWidth), maxPanelWidth)
					height = util.clamp(config.get(key .. ".height", defaultHeight), math.min(minHeight, maxPanelHeight), maxPanelHeight)
				end
				root.AnchorPoint = Vector2.new(0, 0)
				root.Size = UDim2.fromOffset(math.floor(width), math.floor(height))
				local defaultX = bounds.x + bounds.width - width
				local defaultY = bounds.y
				if geometry.anchored == "bottom" then
					defaultX = bounds.x + (bounds.width - width) / 2
					defaultY = bounds.y + bounds.height - height
				elseif geometry.anchored == "center" then
					defaultX = bounds.x + (bounds.width - width) / 2
					defaultY = bounds.y + (bounds.height - height) / 2
					-- Full height reaches the band Roblox's own buttons sit in.
					if responsive.isPhoneLandscape() and config.get("ui.layout", "auto") == "auto" then
						defaultX = math.max(defaultX, math.min(responsive.topbarLeft + theme.space.sm, bounds.x + bounds.width - width))
					end
				elseif responsive.isMobile() then defaultY = bounds.y + (bounds.height - height) / 2 end
				if placed then
					root.Position = UDim2.fromOffset(
						math.floor(config.get(key .. ".x", defaultX)),
						math.floor(config.get(key .. ".y", defaultY)))
					handle.clampIntoView()
				else
					root.Position = UDim2.fromOffset(math.floor(defaultX), math.floor(defaultY))
				end
			elseif mode == "tv" then
				root.AnchorPoint = Vector2.new(0.5, 0.5)
				root.Size = UDim2.fromOffset(
					centred(availableX, math.min(geometry.width, bounds.width)),
					centred(availableY, math.min(geometry.height, bounds.height)))
				root.Position = UDim2.new(0.5, math.floor(bounds.x + bounds.width / 2 - availableX / 2),
					0.5, math.floor(bounds.y + bounds.height / 2 - availableY / 2))
			elseif handle.maximised then
				root.AnchorPoint = Vector2.new(0, 0)
				root.Size = UDim2.fromOffset(math.floor(bounds.width), math.floor(bounds.height))
				root.Position = UDim2.fromOffset(math.floor(bounds.x), math.floor(bounds.y))
			else
				local width = util.clamp(config.get("ui.window.width", 0), 0, viewport.X - theme.space.md * 2)
				local height = util.clamp(config.get("ui.window.height", 0), 0, viewport.Y - theme.space.md * 2)
				if width < minWidth then width = geometry.width end
				if height < minHeight then height = geometry.height end
				root.AnchorPoint = Vector2.new(0.5, 0.5)
				root.Size = UDim2.fromOffset(
					centred(availableX, math.min(width, bounds.width)),
					centred(availableY, math.min(height, bounds.height)))
				if config.get("ui.window.placed", false) then
					root.Position = UDim2.new(0.5, config.get("ui.window.x", 0), 0.5, config.get("ui.window.y", 0))
					handle.clampIntoView()
				else
					root.Position = UDim2.new(0.5, math.floor(bounds.x + bounds.width / 2 - availableX / 2),
						0.5, math.floor(bounds.y + bounds.height / 2 - availableY / 2))
				end
			end

			if handle.onLayout then pcall(handle.onLayout, mode, reason) end
		end

		-- Keep the complete surface reachable, including its composer and footer,
		-- after moving between viewports or opening the on-screen keyboard.
		function handle.clampIntoView()
			if responsive.mode == "tv" then return end
			local size = root.Size
			local bounds = responsive.usableRect(parent, theme.space.xs, false)
			local _, parentSize = responsive.parentGeometry(parent)
			-- Clamp the top-left edge in parent coordinates, then preserve the existing
			-- anchor/scale. A sheet, panel and centred desktop window use different anchors.
			local baseX = root.Position.X.Scale * parentSize.X - size.X.Offset * root.AnchorPoint.X
			local baseY = root.Position.Y.Scale * parentSize.Y - size.Y.Offset * root.AnchorPoint.Y
			local minX, minY = bounds.x - baseX, bounds.y - baseY
			local maxX = math.max(minX, bounds.x + bounds.width - size.X.Offset - baseX)
			local maxY = math.max(minY, bounds.y + bounds.height - size.Y.Offset - baseY)
			root.Position = UDim2.new(
				root.Position.X.Scale, math.floor(util.clamp(root.Position.X.Offset, minX, maxX)),
				root.Position.Y.Scale, math.floor(util.clamp(root.Position.Y.Offset, minY, maxY)))
		end

		function handle.setMinWidth(width)
			minWidth = width
			if landing then land() end
			local bounds = responsive.usableRect(parent, theme.space.sm, false)
			local wanted = math.min(minWidth, bounds.width)
			if root.Size.X.Offset < wanted then
				root.Size = UDim2.fromOffset(math.floor(wanted), root.Size.Y.Offset)
				handle.clampIntoView()
				saveGeometry()
			end
		end

		-- Chrome --------------------------------------------------------------

		-- Both title lines and the ordinary window controls share the same header.
		local headerHeight = math.max(theme.size.header, responsive.minTarget() + theme.space.sm,
			math.ceil(theme.text.bodyStrong.size * theme.line.tight)
				+ math.ceil(theme.text.caption.size * theme.line.tight) + theme.space.hair + theme.space.xxs * 2)
		handle.headerHeight = headerHeight

		-- The header is a transparent top bar across the active pane that provides
		-- the drag handle and holds window controls.
		handle.header = P.row(root, {
			name = "Header",
			size = UDim2.new(1, 0, 0, headerHeight),
			gap = theme.space.sm,
			padding = { x = theme.space.md },
			zIndex = theme.z.header,
		})
		handle.header.BackgroundTransparency = 1
		handle.header.Active = true

		handle.body = P.frame(root, {
			name = "Body",
			size = UDim2.fromScale(1, 1),
			position = UDim2.new(0, 0, 0, 0),
		})

		-- Drag ----------------------------------------------------------------

		-- Bound to the header only. Making the whole surface a drag handle -- which
		-- Frame.Draggable did -- means the transcript cannot be dragged to scroll and
		-- text cannot be swiped to select, because both gestures move the window.
		local dragging, moved, origin, startPosition = false, false, nil, nil
		local dragInput, resizeInput

		local function draggableNow()
			return (responsive.mode == "window" or responsive.mode == "panel" or responsive.mode == "sheet") and not handle.maximised
		end

		local function overHeaderControl(input)
			for _, child in ipairs(handle.header:GetDescendants()) do
				if child:IsA("GuiButton") or child:IsA("TextBox") then
					local shown, ancestor = true, child
					while ancestor and ancestor ~= handle.header do
						if ancestor:IsA("GuiObject") and not ancestor.Visible then shown = false; break end
						ancestor = ancestor.Parent
					end
					local point, size = child.AbsolutePosition, child.AbsoluteSize
					if shown and input.Position.X >= point.X and input.Position.X < point.X + size.X
						and input.Position.Y >= point.Y and input.Position.Y < point.Y + size.Y then return true end
				end
			end
			return false
		end

		-- Two quick clicks on the empty part of the header maximise and restore, as every
		-- desktop window does. Touch keeps the button: a double tap there is too easy.
		local lastClick, lastClickAt = nil, 0
		local function doubleClick(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1 or responsive.mode == "tv" then return false end
			local now, point, previous = clock.ms(), input.Position, lastClick
			local again = previous ~= nil and now - lastClickAt <= DOUBLE_CLICK_MS
				and math.abs(point.X - previous.X) <= DRAG_SLOP and math.abs(point.Y - previous.Y) <= DRAG_SLOP
			lastClick, lastClickAt = not again and point or nil, now
			return again
		end

		handle.header.InputBegan:Connect(function(input)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
			if handle.visible and not resizeInput and not overHeaderControl(input) and doubleClick(input) then
				stopGestures()
				handle.toggleMaximised()
				return
			end
			if not draggableNow() or dragging or resizeInput or not handle.visible then return end
			if overHeaderControl(input) then return end
			dragging, moved = true, false
			dragInput = input
			origin = input.Position
			land()
			startPosition = root.Position
			dragConnection = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
					dragging = false
					dragInput = nil
					if dragConnection then dragConnection:Disconnect(); dragConnection = nil end
					if moved and input.UserInputState == Enum.UserInputState.End then
						local from = root.Position
						handle.snap()
						persistGeometry()
						if from ~= root.Position then moveFrom(from, root.Size, root.AnchorPoint) end
					end
				end
			end)
		end)

		releases[#releases + 1] = dispose.connection(env.uis.InputChanged:Connect(function(input)
			if not dragging or not startPosition then return end
			local kind = input.UserInputType
			if dragInput and dragInput.UserInputType == Enum.UserInputType.Touch then
				if input ~= dragInput then return end
			elseif kind ~= Enum.UserInputType.MouseMovement then return end
			local delta = input.Position - origin
			if math.abs(delta.X) > DRAG_SLOP or math.abs(delta.Y) > DRAG_SLOP then moved = true end
			if not moved then return end
			root.Position = UDim2.new(
				startPosition.X.Scale, math.floor(startPosition.X.Offset + delta.X),
				startPosition.Y.Scale, math.floor(startPosition.Y.Offset + delta.Y))
			handle.clampIntoView()
		end))

		-- Snapping to an edge is what makes a floating window feel placed rather than
		-- dropped. Only the near edge snaps, and only within a small margin.
		function handle.snap()
			if not draggableNow() then return end
			local _, viewport = responsive.parentGeometry(parent)
			local bounds = responsive.usableRect(parent, theme.space.sm, false)
			local size = root.AbsoluteSize
			if mobile or responsive.mode == "panel" or responsive.mode == "sheet" then
				local x, y = root.Position.X.Offset, root.Position.Y.Offset
				local leftGap = x - bounds.x
				local rightGap = bounds.x + bounds.width - (x + size.X)
				local topGap = y - bounds.y
				local bottomGap = bounds.y + bounds.height - (y + size.Y)

				if leftGap < SNAP_MARGIN then x = bounds.x end
				if rightGap < SNAP_MARGIN then x = bounds.x + bounds.width - size.X end
				if topGap < SNAP_MARGIN then y = bounds.y end
				if bottomGap < SNAP_MARGIN then y = bounds.y + bounds.height - size.Y end

				root.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
				return
			end
			local x, y = root.Position.X.Offset, root.Position.Y.Offset
			local halfViewportX, halfViewportY = viewport.X * 0.5, viewport.Y * 0.5
			local leftGap = (x - size.X * 0.5) + halfViewportX - bounds.x
			local rightGap = bounds.x + bounds.width - halfViewportX - (x + size.X * 0.5)
			local topGap = (y - size.Y * 0.5) + halfViewportY - bounds.y
			local bottomGap = bounds.y + bounds.height - halfViewportY - (y + size.Y * 0.5)

			if leftGap < SNAP_MARGIN then x = x - leftGap end
			if rightGap < SNAP_MARGIN then x = x + rightGap end
			if topGap < SNAP_MARGIN then y = y - topGap end
			if bottomGap < SNAP_MARGIN then y = y + bottomGap end

			-- Keep the snapped position on whole pixels throughout the move.
			root.Position = UDim2.new(0.5, math.floor(x), 0.5, math.floor(y))
		end

		-- Resize --------------------------------------------------------------

		local grip = Instance.new("TextButton", root)
		grip.Name = "ResizeGrip"
		grip.Text = ""
		grip.AutoButtonColor = false
		grip.BackgroundTransparency = 1
		grip.AnchorPoint = Vector2.new(1, 1)
		grip.Position = UDim2.fromScale(1, 1)
		local scaledGrip = math.max(1, math.floor(RESIZE_GRIP * theme.metricScale + 0.5))
		local gripSize = responsive.touch and math.max(scaledGrip, responsive.minTarget()) or scaledGrip
		grip.Size = UDim2.fromOffset(gripSize, gripSize)
		grip.ZIndex = theme.z.header + 2
		grip.Selectable = false
		handle.resizeGrip = grip

		local function updateGrip()
			local currentGripSize = responsive.touch and math.max(scaledGrip, responsive.minTarget()) or scaledGrip
			grip.Size = UDim2.fromOffset(currentGripSize, currentGripSize)
			grip.Visible = draggableNow()
		end

		-- A corner hatch at the bottom-right, on every device: resize is a corner
		-- grip on the panel exactly as it is on the desktop window.
		for index = 1, 2 do
			local line = P.frame(grip, {
				name = "Grip" .. index,
				size = UDim2.fromOffset(math.floor((index * 5 + 1) * theme.metricScale + 0.5), theme.stroke.hair),
				anchor = Vector2.new(1, 1),
				position = UDim2.new(1, -theme.space.xxs, 1, -index * theme.space.xxs),
				bg = theme.color.borderStrong,
				radius = theme.radius.pill,
			})
			line.Rotation = -45
		end

		local resizing, resizeOrigin, startSize = false, nil, nil
		stopGestures = function()
			dragging, resizing = false, false
			dragInput, resizeInput = nil, nil
			if dragConnection then dragConnection:Disconnect(); dragConnection = nil end
			if resizeConnection then resizeConnection:Disconnect(); resizeConnection = nil end
		end
		releases[#releases + 1] = dispose.connection(env.uis.WindowFocusReleased:Connect(stopGestures), "window focus")

		grip.InputBegan:Connect(function(input)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
			if not draggableNow() or resizing or dragging or not handle.visible then return end
			resizing = true
			resizeInput = input
			resizeOrigin = input.Position
			-- A size set in this frame has not reached AbsoluteSize yet.
			local settled = landing and landing.size
			land()
			startSize = settled and Vector2.new(settled.X.Offset, settled.Y.Offset) or root.AbsoluteSize
			resizeConnection = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
					resizing = false
					resizeInput = nil
					if resizeConnection then resizeConnection:Disconnect(); resizeConnection = nil end
					if input.UserInputState == Enum.UserInputState.End then persistGeometry() end
					if handle.onLayout then pcall(handle.onLayout, responsive.mode, "resize") end
				end
			end)
		end)

		releases[#releases + 1] = dispose.connection(env.uis.InputChanged:Connect(function(input)
			if not resizing or not startSize then return end
			local kind = input.UserInputType
			if resizeInput and resizeInput.UserInputType == Enum.UserInputType.Touch then
				if input ~= resizeInput then return end
			elseif kind ~= Enum.UserInputType.MouseMovement then return end
			local delta = input.Position - resizeOrigin
			local _, viewport = responsive.parentGeometry(parent)
			local bounds = responsive.usableRect(parent, theme.space.sm, false)
			if mobile or responsive.mode == "panel" or responsive.mode == "sheet" then
				local maxWidth = bounds.width
				local maxHeight = bounds.height
				root.Size = UDim2.fromOffset(
					math.floor(util.clamp(startSize.X + delta.X, math.min(minWidth, maxWidth), maxWidth)),
					math.floor(util.clamp(startSize.Y + delta.Y, math.min(minHeight, maxHeight), maxHeight)))
				handle.clampIntoView()
			else
				-- Through `centred` for the same reason the layout is: the window is centred
				-- while it is being resized, so a width one pixel out of parity puts the
				-- group's texture on a half pixel and softens every glyph in it. Dragging the
				-- grip was the easiest way to land there.
				root.Size = UDim2.fromOffset(
					centred(viewport.X,
						util.clamp(startSize.X + delta.X * 2, math.min(minWidth, bounds.width), bounds.width)),
					centred(viewport.Y,
						util.clamp(startSize.Y + delta.Y * 2, math.min(minHeight, bounds.height), bounds.height)))
				handle.clampIntoView()
			end
		end))

		function handle.setMaximised(value)
			if value == true and not handle.maximised then saveGeometry() end
			handle.maximised = value == true
			-- Quiet, like every other geometry write here: this is a record of where
			-- the window is, not a setting anything else derives from, and a noisy
			-- write used to reach the theme's config subscription and rebuild the
			-- entire interface a fifth of a second after the maximise animation.
			config.set(geometryKey() .. ".maximised", handle.maximised, { quiet = true })
			updateGrip()
			land()
			local position, size, anchor = root.Position, root.Size, root.AnchorPoint
			handle.layout("maximise")
			if handle.visible then moveFrom(position, size, anchor) end
		end

		function handle.toggleMaximised()
			handle.setMaximised(not handle.maximised)
		end

		-- Visibility ----------------------------------------------------------

		-- A first-person game locks the mouse to the middle of the screen. Opening over
		-- one frees it until the window closes; Roblox does that for a visible Modal
		-- button. Any other game keeps its own mouse behavior.
		local release = Instance.new("TextButton", root)
		release.Name = "MouseRelease"
		release.Text = ""
		release.AutoButtonColor = false
		release.BackgroundTransparency = 1
		release.Selectable = false
		release.Size = UDim2.fromOffset(1, 1)
		release.Modal = false
		local function mouseLocked()
			local ok, locked = pcall(function() return env.uis.MouseBehavior == Enum.MouseBehavior.LockCenter end)
			return ok and locked and not mobile
		end

		function handle.show()
			if destroyed or handle.visible then return end
			-- Reopened while it was still leaving: turn round where it is.
			local leaving = root.Visible and root.Position.Y.Offset
			handle.visible = true
			release.Modal = mouseLocked()
			local placed, why = pcall(handle.layout, "show")
			-- Without a place it stays closed, and says so, rather than count as open unseen.
			if not placed then handle.visible, release.Modal = false, false; error(why, 0) end
			root.Visible = true
			-- The slide is decoration. If it cannot start, the window is simply in place.
			if not pcall(P.arrive, root, leaving and leaving - root.Position.Y.Offset or responsive.viewport.Y, 0, "windowEnter") then P.rest(root) end
			if handle.onShow then pcall(handle.onShow) end
		end

		function handle.hide()
			if not handle.visible then return end
			handle.visible = false
			release.Modal = false
			stopGestures()
			-- Hidden editors must stop receiving native typing and gamepad actions.
			local focused = env.uis:GetFocusedTextBox()
			if focused and focused:IsDescendantOf(root) then focused:ReleaseFocus() end
			local selected = env.guisvc.SelectedObject
			if selected and selected:IsDescendantOf(root) then env.guisvc.SelectedObject = nil end
			land()
			P.depart(root, responsive.viewport.Y, function()
				if not handle.visible then root.Visible = false end
			end, "windowExit")
			if handle.onHide then pcall(handle.onHide) end
		end

		function handle.toggle()
			if handle.visible then handle.hide() else handle.show() end
		end

		-- Everything this window leaves running outside its own tree, released together.
		local function cleanup()
			if destroyed then return end
			destroyed = true
			stopGestures()
			for _, release in ipairs(releases) do pcall(release) end
			releases = {}
			handle.visible = false
		end
		root.Destroying:Connect(cleanup)
		function handle.destroy()
			cleanup()
			pcall(function() root:Destroy() end)
		end

		-- Re-layout on every viewport change. Continuous changes only move and
		-- resize; a mode change is what asks the contents to rebuild, and that is
		-- signalled separately by responsive.modeChanged.
		releases[#releases + 1] = responsive.changed:connect(function(info)
			if not handle.visible then return end
			updateGrip()
			handle.layout(info and info.reason or "viewport")
		end)

		updateGrip()
		handle.outline = outline
		return handle
	end

	return M
end
