-- Layout and interaction primitives.
--
-- Everything visible is built from these, and they all take the same shape of
-- props table, so a panel reads as a description of what it is rather than a
-- hundred lines of instance plumbing. Three rules are enforced here rather than
-- left to each caller: nothing is positioned by hand-computed offsets, every
-- interactive element has a full state set, and every hit target respects the
-- platform minimum.
return function(env)
	local util = env.require("runtime/util")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")

	local P = {}

	-- Shared helpers ---------------------------------------------------------

	-- One current transition per element and kind. Repeated hover/focus changes
	-- retarget from the rendered value instead of leaving competing tweens behind,
	-- while a row that is sliding into place can still answer the pointer.
	local transitions = setmetatable({}, { __mode = "k" })
	local function kindOf(goals)
		return (goals.Position or goals.Size or goals.Scale) and "geometry" or "paint"
	end
	local function release(state, playing)
		if state.finished then state.finished:Disconnect() end
		local previous = state.tween
		state.finished, state.tween = nil, nil
		if previous and playing then previous:Cancel() end
	end

	function P.animate(instance, motion, goals, onComplete)
		local kinds = transitions[instance]
		if not kinds then
			kinds = {}
			transitions[instance] = kinds
			instance.Destroying:Connect(function()
				for _, state in pairs(kinds) do state.dead = true; release(state, true) end
				transitions[instance] = nil
			end)
		end
		local kind = kindOf(goals)
		local state = kinds[kind] or {}
		kinds[kind] = state
		release(state, true)
		if responsive.reduceMotion then
			for property, value in pairs(goals) do instance[property] = value end
			if onComplete then onComplete() end
			return nil
		end
		local tween = env.tween:Create(instance, theme.tween(motion), goals)
		state.tween = tween
		state.finished = tween.Completed:Connect(function(playback)
			if state.dead or state.tween ~= tween then return end
			release(state, false)
			if playback ~= Enum.PlaybackState.Cancelled and onComplete then onComplete() end
		end)
		tween:Play()
		return tween
	end

	-- Entrances and exits --------------------------------------------------------
	--
	-- Every surface moves with these, so a window, a page and a row share one pace.
	-- They change position, or the height of a clipped column, and fade by drawing the
	-- background over the content and clearing it. That needs no offscreen texture, so
	-- text stays sharp and a long transcript costs nothing extra. Text is never scaled
	-- except on small controls, and no layout is measured again on every frame.

	-- Where a moving frame belongs. A second move starts from there, not midway.
	local homes = setmetatable({}, { __mode = "k" })
	function P.rest(instance)
		local kinds = transitions[instance]
		if kinds and kinds.geometry then release(kinds.geometry, true) end
		if homes[instance] then instance.Position = homes[instance]; homes[instance] = nil end
	end
	function P.arrive(instance, y, x, motion)
		P.rest(instance)
		local home = instance.Position
		homes[instance] = home
		instance.Position = home + UDim2.fromOffset(x or 0, y or theme.space.sm)
		P.animate(instance, motion or "enter", { Position = home }, function() homes[instance] = nil end)
	end
	function P.depart(instance, y, done, motion)
		P.rest(instance)
		local home = instance.Position
		homes[instance] = home
		P.animate(instance, motion or "exit", { Position = home + UDim2.fromOffset(0, y) }, function()
			homes[instance] = nil
			instance.Position = home
			if done then done() end
		end)
	end

	-- Fades content in from its own background. `parent` must be a plain frame: a list
	-- layout would give the cover a row of its own. It never takes input.
	function P.unveil(parent, color, props)
		local old = parent:FindFirstChild("Veil")
		if old then old:Destroy() end
		if responsive.reduceMotion then return end
		local veil = Instance.new("Frame", parent)
		veil.Name, veil.BorderSizePixel, veil.BackgroundColor3 = "Veil", 0, color
		veil.Active, veil.Selectable, veil.ZIndex = false, false, theme.z.raised + 1
		veil.Position = props and props.position or UDim2.fromOffset(0, 0)
		veil.Size = props and props.size or UDim2.fromScale(1, 1)
		if props and props.radius then P.corner(veil, props.radius) end
		P.animate(veil, "enter", { BackgroundTransparency = 1 }, function() veil:Destroy() end)
	end

	-- Glides what sits in `container` into place, `y` pixels from where it rests. It
	-- moves the container's padding, so a card keeps the position its layout computes.
	function P.glide(container, y, motion, leaving)
		local pad = container:FindFirstChild("Glide") or Instance.new("UIPadding", container)
		pad.Name = "Glide"
		local function at(offset) return { PaddingTop = UDim.new(0, offset), PaddingBottom = UDim.new(0, -offset) } end
		if not leaving then for property, value in pairs(at(y)) do pad[property] = value end end
		P.animate(pad, motion or "enter", at(leaving and y or 0))
	end

	-- Carries a selected fill from one control to its neighbour. The mark starts over
	-- `from`, drawn inside `to` and beneath its label, and is gone once it has landed.
	function P.carry(from, to, color, radius)
		if responsive.reduceMotion or from == to or not from.Parent then return end
		local offset, size = from.AbsolutePosition - to.AbsolutePosition, from.AbsoluteSize
		if size.X <= 0 or to.AbsoluteSize.X <= 0 then return end
		local mark = Instance.new("Frame", to)
		mark.Name, mark.BorderSizePixel, mark.BackgroundColor3 = "Carried", 0, color
		mark.Active, mark.ZIndex = false, 0
		mark.Position, mark.Size = UDim2.fromOffset(offset.X, offset.Y), UDim2.fromOffset(size.X, size.Y)
		P.corner(mark, radius)
		P.animate(mark, "enter", { Position = UDim2.fromOffset(0, 0), Size = UDim2.fromScale(1, 1) }, function() mark:Destroy() end)
	end

	-- A small control that appears on its own, such as a suggested reply.
	function P.pop(instance)
		local scale = instance:FindFirstChild("PopScale") or Instance.new("UIScale", instance)
		scale.Name, scale.Scale = "PopScale", 0.94
		P.animate(scale, "enter", { Scale = 1 })
	end

	-- Opens or closes a column whose height comes from its contents. The column takes
	-- its automatic height back afterwards, so later content is never cut off.
	local folding = setmetatable({}, { __mode = "k" })
	local function contentHeight(frame)
		local layout = frame:FindFirstChildOfClass("UIListLayout")
		local pad = frame:FindFirstChildOfClass("UIPadding")
		local height = layout and layout.AbsoluteContentSize.Y or 0
		if height > 0 and pad then height = height + pad.PaddingTop.Offset + pad.PaddingBottom.Offset end
		return height
	end
	function P.setFolded(frame, folded)
		local state = folding[frame]
		if state then
			folding[frame] = nil
			P.rest(frame)
			frame.ClipsDescendants, frame.AutomaticSize, frame.Size = state.clip, Enum.AutomaticSize.Y, state.size
		end
		frame.Visible = not folded
	end
	function P.fold(frame, open, done)
		P.setFolded(frame, false)
		local function finish()
			P.setFolded(frame, not open)
			if done then done() end
		end
		if responsive.reduceMotion then finish(); return end
		local state = { clip = frame.ClipsDescendants, size = frame.Size }
		folding[frame] = state
		local width = frame.Size.X
		local function sized(height) return UDim2.new(width.Scale, width.Offset, 0, height) end
		local start = open and 0 or frame.AbsoluteSize.Y
		frame.ClipsDescendants, frame.AutomaticSize, frame.Size = true, Enum.AutomaticSize.None, sized(start)
		if not open then P.animate(frame, "exit", { Size = sized(0) }, finish); return end
		-- New content is laid out on the next frame; only then is its height known.
		env.require("runtime/clock").delay(0, function()
			if folding[frame] ~= state or not frame.Parent then return end
			local height = contentHeight(frame)
			if height <= 0 then finish() else P.animate(frame, "enter", { Size = sized(height) }, finish) end
		end)
	end

	function P.corner(instance, radius)
		local corner = Instance.new("UICorner", instance)
		corner.CornerRadius = UDim.new(0, radius == nil and theme.radius.md or radius)
		return corner
	end

	function P.stroke(instance, colour, thickness)
		local stroke = Instance.new("UIStroke", instance)
		stroke.Color = colour or theme.color.borderSubtle
		stroke.Thickness = thickness or theme.stroke.hair
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		return stroke
	end

	function P.freeModelOutline(background)
		return (background or theme.color.surface):Lerp(theme.color.success, 0.45)
	end

	function P.pad(instance, spec)
		local padding = Instance.new("UIPadding", instance)
		if type(spec) == "number" then
			padding.PaddingTop = UDim.new(0, spec)
			padding.PaddingBottom = UDim.new(0, spec)
			padding.PaddingLeft = UDim.new(0, spec)
			padding.PaddingRight = UDim.new(0, spec)
		elseif type(spec) == "table" then
			local x = spec.x or spec.horizontal
			local y = spec.y or spec.vertical
			padding.PaddingTop = UDim.new(0, spec.top or y or 0)
			padding.PaddingBottom = UDim.new(0, spec.bottom or y or 0)
			padding.PaddingLeft = UDim.new(0, spec.left or x or 0)
			padding.PaddingRight = UDim.new(0, spec.right or x or 0)
		end
		return padding
	end

	local AUTO = {
		X = Enum.AutomaticSize.X,
		Y = Enum.AutomaticSize.Y,
		XY = Enum.AutomaticSize.XY,
	}

	-- Applies the props every visual element shares. Kept in one place so adding a
	-- shared concern (a token, an accessibility flag) is one edit.
	local function base(instance, props)
		props = props or {}
		if props.name then instance.Name = props.name end
		instance.BorderSizePixel = 0
		if props.size then instance.Size = props.size end
		if props.position then instance.Position = props.position end
		if props.anchor then instance.AnchorPoint = props.anchor end
		if props.auto then instance.AutomaticSize = AUTO[props.auto] or Enum.AutomaticSize.None end
		if props.zIndex then instance.ZIndex = props.zIndex end
		if props.layoutOrder then instance.LayoutOrder = props.layoutOrder end
		if props.clip ~= nil then instance.ClipsDescendants = props.clip == true end
		if props.visible ~= nil then instance.Visible = props.visible == true end
		if props.rotation then instance.Rotation = props.rotation end

		if props.bg then
			instance.BackgroundColor3 = props.bg
			instance.BackgroundTransparency = props.bgTransparency or 0
		else
			instance.BackgroundTransparency = 1
		end
		if props.radius ~= nil then P.corner(instance, props.radius) end
		if props.stroke then P.stroke(instance, props.strokeColor, props.strokeWidth) end
		if props.padding then P.pad(instance, props.padding) end
		if props.minSize or props.maxSize then
			local constraint = Instance.new("UISizeConstraint", instance)
			if props.minSize then constraint.MinSize = props.minSize end
			if props.maxSize then constraint.MaxSize = props.maxSize end
		end
		if props.aspect then
			Instance.new("UIAspectRatioConstraint", instance).AspectRatio = props.aspect
		end
		if props.flex then
			local item = Instance.new("UIFlexItem", instance)
			item.FlexMode = Enum.UIFlexMode[props.flex] or Enum.UIFlexMode.Fill
		end
		return instance
	end

	function P.frame(parent, props)
		local frame = Instance.new("Frame", parent)
		return base(frame, props)
	end

	-- Bounded overlay cards can fade as one surface without scaling their layout.
	-- Keep long-lived windows and transcripts on P.frame.
	function P.group(parent, props)
		return base(Instance.new("CanvasGroup", parent), props)
	end

	local function stack(parent, props, direction)
		props = props or {}
		local frame = P.frame(parent, props)
		local layout = Instance.new("UIListLayout", frame)
		layout.FillDirection = direction
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, props.gap or theme.space.sm)
		layout.HorizontalAlignment = Enum.HorizontalAlignment[props.alignX or "Left"]
		layout.VerticalAlignment = Enum.VerticalAlignment[props.alignY or "Top"]
		if props.wrap then layout.Wraps = true end
		if props.stretch then layout.ItemLineAlignment = Enum.ItemLineAlignment.Stretch end
		return frame, layout
	end

	function P.column(parent, props)
		return stack(parent, props, Enum.FillDirection.Vertical)
	end

	function P.row(parent, props)
		props = props or {}
		props.alignY = props.alignY or "Center"
		return stack(parent, props, Enum.FillDirection.Horizontal)
	end

	-- A gap, or -- with `grow` -- whatever is left over on the line.
	--
	-- A growing spacer starts at nothing. UIFlexItem.Grow only ever hands out the
	-- space a line has left, and it never shrinks a child below its own size, so a
	-- spacer that began at full width left nothing over and pushed every sibling
	-- after it past the parent's edge. That is how a profile row loses its chevron
	-- and a card header loses its right-hand pills.
	function P.spacer(parent, props)
		props = props or {}
		local size = props.size
		if not size then
			if props.grow then
				size = UDim2.fromOffset(0, 0)
			else
				size = UDim2.new(1, 0, 0, props.height or theme.space.sm)
			end
		end
		local frame = P.frame(parent, {
			name = "Spacer",
			size = size,
			layoutOrder = props.layoutOrder,
		})
		if props.grow then
			local item = Instance.new("UIFlexItem", frame)
			item.FlexMode = Enum.UIFlexMode.Grow
		end
		return frame
	end

	function P.divider(parent, props)
		props = props or {}
		return P.frame(parent, {
			name = "Divider",
			size = props.vertical and UDim2.new(0, 1, 1, 0) or UDim2.new(1, 0, 0, 1),
			bg = props.color or theme.color.borderSubtle,
			layoutOrder = props.layoutOrder,
		})
	end

	-- Text -------------------------------------------------------------------

	-- `size` is the UDim2 every element shares; the font size comes from the role,
	-- or from `textSize` when one label genuinely has to differ. Overloading `size`
	-- for both would assign a number to Size, which Roblox rejects outright.
	--
	-- Two font properties, applied in order. `Font` is the legacy enum and always
	-- takes; `FontFace` is the modern family-plus-weight pair and is layered over it
	-- only when the theme resolved one, so a client without the newer type stack keeps
	-- rendering rather than being assigned nil. Assigning Font *after* FontFace would
	-- undo it -- the two are the same underlying property with different resolutions --
	-- which is why the order here is not arbitrary.
	local function applyFont(label, role, props)
		label.Font = props.font or role.font
		local face = props.face or (not props.font and role.face)
		if face then pcall(function() label.FontFace = face end) end
	end

	-- Synchronous measurement for control widths. GetTextSize is the legacy fallback;
	-- byte counts overestimate UTF-8 and cannot distinguish a W from an i.
	function P.measureText(text, props)
		props = props or {}
		local role = theme.textRole(props.role or "body")
		local size = props.textSize or role.size
		local value = tostring(text or "")
		local width = props.width and math.max(1, props.width) or math.huge
		local ok, bounds = pcall(function()
			return env.services.TextService:GetTextSize(value, size, props.font or role.font,
				Vector2.new(width, math.huge))
		end)
		if ok and bounds then
			return Vector2.new(bounds.X, math.ceil(bounds.Y * (props.line or role.line or 1)))
		end
		local longest, lines = 0, 0
		for line in (value .. "\n"):gmatch("(.-)\n") do
			local _, characters = line:gsub("[^\128-\191]", "")
			longest = math.max(longest, characters * size)
			lines = lines + math.max(1, math.ceil(characters * size / width))
		end
		return Vector2.new(math.min(width, longest), lines * (role.height or size))
	end

	function P.text(parent, props)
		props = props or {}
		local role = theme.textRole(props.role or "body")
		local label = Instance.new("TextLabel", parent)
		base(label, props)
		-- Rich text is content, never a label of the interface.
		local shown = tostring(props.text or "")
		label.Text = (props.raw or props.rich) and shown or language.text(shown)
		label.TextColor3 = props.color or theme.color.text
		applyFont(label, role, props)
		label.TextSize = props.textSize or role.size
		label.LineHeight = props.line or role.line
		label.TextXAlignment = Enum.TextXAlignment[props.align or "Left"]
		label.TextYAlignment = Enum.TextYAlignment[props.alignY or "Center"]
		label.TextWrapped = props.wrap == true
		label.RichText = props.rich == true
		if props.transparency then label.TextTransparency = props.transparency end
		if props.truncate then label.TextTruncate = Enum.TextTruncate.AtEnd end
		-- A label with no explicit size collapses to nothing inside a list layout,
		-- which is the single most common way an interface silently loses text.
		-- `auto` only covers the axes it names, so it does not save us here: with
		-- `auto = "Y"` the width is still ours to set, and a zero-width label does
		-- not vanish so much as wrap to one character per line -- the same bug
		-- wearing a costume that reads as a rendering glitch instead of a layout one.
		-- The caller owns the width only when `auto` includes X.
		if not props.size then
			if props.auto == "XY" then
				label.Size = UDim2.fromOffset(0, 0)
			elseif props.auto == "X" then
				-- Width from the text, height from the role. A zero on both axes is what
				-- `auto = "X"` used to produce, and AutomaticSize.X grows the width only --
				-- so the label came out one rendered line wide and no pixels tall, which
				-- is a label that is not there at all. Twenty-odd call sites papered over
				-- it by assigning Size on the next line; the ones that forgot simply
				-- vanished.
				label.Size = UDim2.fromOffset(0, math.max(role.height or role.size,
					math.ceil((props.textSize or role.size) * (props.line or role.line))))
			elseif props.auto == "Y" then
				label.Size = UDim2.new(1, 0, 0, 0)
			else
				-- One rendered line plus a little slack. Sized from the role's line
				-- height, not its font size: at a 1.5 line height the two differ by
				-- seven pixels and the descenders go missing.
				local single = props.textSize and math.ceil(props.textSize * (props.line or role.line))
					or role.height or (role.size + 4)
				label.Size = UDim2.new(1, 0, 0, single + 4)
			end
		end
		return label
	end

	-- A heading with an optional trailing description, which is the pattern every
	-- settings group uses.
	--
	-- Sentence case, not upper. Small-caps headings were doing the work of separating
	-- groups, and spacing does that better: SHOUTED LABELS every hundred pixels are
	-- what makes an interface read as a control panel rather than as a page.
	function P.sectionHeader(parent, props)
		local holder = P.column(parent, {
			name = "Section",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.hair,
			layoutOrder = props.layoutOrder,
		})
		P.text(holder, {
			text = tostring(props.title or ""),
			role = "heading",
			color = theme.color.text,
			auto = "Y",
			wrap = true,
		})
		if props.description then
			P.text(holder, {
				text = props.description,
				role = "caption",
				color = theme.color.textTertiary,
				wrap = true,
				auto = "Y",
			})
		end
		return holder
	end

	-- Interaction ------------------------------------------------------------

	-- Button variants.
	--
	-- `primary` is the accent fill: send, save, confirm. There is one per view at most,
	-- which is what keeps it readable as the thing to press.
	local VARIANTS = {
		accent = function()
			return {
				bg = theme.color.accent, bgHover = theme.color.accentHot, bgPress = theme.color.accent,
				text = theme.color.textOnAccent, stroke = nil, font = "bodyStrong",
			}
		end,
		-- The accent as a tint: the one action a pane leads with, without shouting.
		tinted = function()
			return {
				bg = theme.color.accentSurface, bgHover = theme.color.accentMuted, bgPress = theme.color.accentMuted,
				text = theme.color.accentHot, stroke = theme.color.accentBorder, font = "bodyStrong",
			}
		end,
		-- One step above a card with a hairline, so it reads as a key to press.
		secondary = function()
			return {
				bg = theme.color.surfaceOverlay, bgHover = theme.color.surfaceActive, bgPress = theme.color.border,
				text = theme.color.text, stroke = theme.color.borderSubtle, font = "bodyStrong",
			}
		end,
		ghost = function()
			return {
				bg = nil, bgHover = theme.color.surfaceHover, bgPress = theme.color.surfaceActive,
				text = theme.color.textSecondary, stroke = nil, font = "body",
			}
		end,
		-- A quiet title/dropdown: no border at rest, full-strength text, hover fill. Used
		-- for the primary picker in a toolbar, where a bordered box would be one too many
		-- rectangles but the label still has to read as the loudest thing on the strip.
		soft = function()
			return {
				bg = nil, bgHover = theme.color.surfaceHover, bgPress = theme.color.surfaceActive,
				text = theme.color.text, stroke = nil, font = "bodyStrong",
			}
		end,
		-- Code actions follow the selected code palette, including its light surface.
		code = function()
			return {
				bg = nil,
				bgHover = theme.mix(theme.color.codeSurface, theme.color.codeText, 0.08),
				bgPress = theme.mix(theme.color.codeSurface, theme.color.codeText, 0.14),
				text = theme.color.codeGutter, textHover = theme.color.codeText,
				textPress = theme.color.codeText, focus = theme.color.codeText,
				stroke = nil, font = "small",
			}
		end,
		-- Text and outline only until it is pressed. A pre-filled danger button reads
		-- as already-dangerous and gets clicked past; the fill arriving on hover is the
		-- moment it is worth noticing.
		danger = function()
			return {
				bg = nil, bgHover = theme.color.dangerSurface, bgPress = theme.color.danger,
				text = theme.color.danger, textHover = theme.color.danger, textPress = theme.color.onSolid,
				stroke = theme.color.dangerBorder, font = "bodyStrong",
			}
		end,
	}

	VARIANTS.primary = VARIANTS.accent
	local HEIGHTS = { sm = "controlSmall", md = "control", lg = "controlLarge" }

	-- One button implementation with a full state set: rest, hover, press, focus,
	-- disabled and loading. Roblox gives none of that, and a project that hand-rolls
	-- it per call site ends up with buttons that behave differently from each other.
	function P.button(parent, props)
		props = props or {}
		local variant = (VARIANTS[props.variant or "secondary"] or VARIANTS.secondary)()
		local height = math.max(theme.size[HEIGHTS[props.size or "md"]], responsive.minTarget())
		-- A button with neither a fixed width nor fill sizes to its label. That means
		-- the content row has to size to its own children too: AutomaticSize ignores
		-- a child whose width is a scale, so a (1, 0) row inside an auto-width button
		-- collapses the button to nothing.
		local autoWidth = not props.width and not props.fill

		local button = Instance.new("TextButton", parent)
		button.Text = ""
		button.AutoButtonColor = false
		button.Active = true
		button.Selectable = true
		base(button, {
			name = props.name or "Button",
			size = props.width and UDim2.new(0, props.width, 0, height)
				or (props.fill and UDim2.new(1, 0, 0, height) or UDim2.new(0, 0, 0, height)),
			auto = autoWidth and "X" or nil,
			position = props.position,
			anchor = props.anchor,
			layoutOrder = props.layoutOrder,
			-- `fillColor` is an explicit resting fill for a variant that normally has
			-- none -- a floating control (the transcript's jump-to-latest pill) has to
			-- read as a solid button over content rather than as transparent text laid
			-- on the reply beneath it. Recomputed in paint so setVariant still tracks
			-- the live variant for callers that do not pass one.
			bg = props.fillColor or variant.bg,
			radius = props.radius or theme.radius.md,
			zIndex = props.zIndex,
		})
		local outline = P.stroke(button, variant.stroke or theme.color.accent)
		outline.Transparency = variant.stroke and 0 or 1
		if not (props.fillColor or variant.bg) then button.BackgroundTransparency = 1 end

		local content, layout = P.row(button, {
			name = "Content",
			size = autoWidth and UDim2.new(0, 0, 1, 0) or UDim2.new(1, 0, 1, 0),
			auto = autoWidth and "X" or nil,
			gap = theme.space.xs,
			alignX = props.align or "Center",
			alignY = "Center",
			-- `padX` for the caller that has to line this button's label up with something
			-- outside it: a full-width ghost row under a block of code has to start where
			-- the code starts, and the default is the button's own inset, not that block's.
			padding = { x = props.padX or (props.tight and theme.space.xs or theme.space.md) },
		})
		layout.SortOrder = Enum.SortOrder.LayoutOrder

		local icons = env.require("ui/icons")
		local iconHolder
		local iconTint = props.iconColor
		if props.icon then
			iconHolder = P.frame(content, {
				name = "IconSlot",
				size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
				layoutOrder = 1,
			})
			icons.draw(props.icon, iconHolder, theme.size.icon, iconTint or variant.text, props.iconDirection)
		end

		local label
		if props.text and props.text ~= "" then
			-- Keep icon and text together at their natural width. Fill stretches the
			-- label alone, pinning the icon to the edge even in a centred button.
			-- Shrink still lets bounded buttons truncate when the pair cannot fit.
			label = P.text(content, {
				text = props.text, raw = props.raw,
				role = props.role or (props.size == "sm" and "small" or variant.font),
				color = variant.text,
				align = props.align or "Center",
				auto = autoWidth and "XY" or "X",
				size = not autoWidth and UDim2.new(0, 0, 1, 0) or nil,
				flex = not autoWidth and (props.trailing and "Fill" or "Shrink") or nil,
				truncate = not autoWidth,
				layoutOrder = 2,
			})
			if autoWidth then label.Size = UDim2.fromOffset(0, 0) end
		end

		-- A trailing glyph pinned to the button's right edge -- the chevron that marks a
		-- control as a dropdown. The label above takes Fill so this sits flush right.
		local trailingHolder
		if props.trailing then
			trailingHolder = P.frame(content, {
				name = "TrailingSlot",
				size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
				layoutOrder = 3,
			})
			icons.draw(props.trailing, trailingHolder, theme.size.icon, props.trailingColor or iconTint or variant.text, props.trailingDirection)
		end

		local handle = { instance = button, label = label, enabled = props.enabled ~= false, busy = false }
		local hovered, focused, pressed = false, false, false
		local iconParts = {}
		local function collectIconParts()
			iconParts = {}
			local holders = {}
			if iconHolder then holders[#holders + 1] = iconHolder end
			if trailingHolder then holders[#holders + 1] = trailingHolder end
			for _, holder in ipairs(holders) do
				for _, child in ipairs(holder:GetDescendants()) do
					if child:IsA("ImageLabel") then
						iconParts[#iconParts + 1] = { instance = child, property = "ImageColor3" }
					elseif child:IsA("UIStroke") then
						iconParts[#iconParts + 1] = { instance = child, property = "Color" }
					elseif child:IsA("Frame") and child.BackgroundTransparency < 1 then
						iconParts[#iconParts + 1] = { instance = child, property = "BackgroundColor3" }
					end
				end
			end
		end
		collectIconParts()

		local function paint()
			local restBg = props.fillColor or variant.bg
			local target = restBg
			local textColour = variant.text
			local active = handle.enabled and not handle.busy
			local motion = pressed and "press" or "hover"
			if not handle.enabled then
				target = restBg and theme.color.surfaceRaised or nil
				textColour = theme.color.textDisabled
			elseif active and pressed then
				target = variant.bgPress or variant.bgHover or restBg
				textColour = variant.textPress or variant.textHover or variant.text
			elseif active and (hovered or focused) then
				target = variant.bgHover or restBg
				textColour = variant.textHover or variant.text
			end
			P.animate(button, motion, {
				BackgroundColor3 = target or variant.bgHover or theme.color.surfaceHover,
				BackgroundTransparency = target and 0 or 1,
			})
			P.animate(outline, motion, {
				Color = focused and (variant.focus or theme.color.accent) or (variant.stroke or theme.color.border),
				Transparency = (focused or variant.stroke) and 0 or 1,
			})
			if label then P.animate(label, motion, { TextColor3 = textColour }) end
			for _, part in ipairs(iconParts) do
				P.animate(part.instance, motion, {
					[part.property] = handle.enabled and (iconTint or textColour) or theme.color.textDisabled,
				})
			end
		end

		button.MouseEnter:Connect(function() hovered = true; paint() end)
		button.MouseLeave:Connect(function() hovered = false; pressed = false; paint() end)
		button.MouseButton1Down:Connect(function() pressed = true; paint() end)
		button.MouseButton1Up:Connect(function() pressed = false; paint() end)
		button.SelectionGained:Connect(function() focused = true; paint() end)
		button.SelectionLost:Connect(function() focused = false; pressed = false; paint() end)

		button.Activated:Connect(function()
			if not handle.enabled or handle.busy then return end
			if props.onClick then
				local ok, err = pcall(props.onClick, handle)
				if not ok then
					env.require("runtime/log").warn("ui", "button handler failed", err)
				end
			end
		end)

		function handle.setEnabled(value)
			handle.enabled = value ~= false
			button.Active = handle.enabled and not handle.busy
			button.Selectable = handle.enabled and not handle.busy
			if not handle.enabled then focused = false; pressed = false end
			paint()
		end
		function handle.setBusy(value)
			handle.busy = value == true
			button.Active = handle.enabled and not handle.busy
			button.Selectable = handle.enabled and not handle.busy
			if handle.busy then focused, pressed = false, false end
			paint()
		end

		function handle.setText(text)
			if label then label.Text = props.raw and tostring(text) or language.text(tostring(text)) end
		end

		function handle.setIcon(name, colour)
			iconTint = colour
			if not iconHolder then
				iconHolder = P.frame(content, {
					name = "IconSlot",
					size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
					layoutOrder = 1,
				})
			end
			for _, child in ipairs(iconHolder:GetChildren()) do child:Destroy() end
			iconHolder.Visible = name ~= nil
			if name then icons.draw(name, iconHolder, theme.size.icon, iconTint or variant.text, props.iconDirection) end
			collectIconParts()
			paint()
		end

		function handle.setVariant(name)
			variant = (VARIANTS[name] or VARIANTS.secondary)()
			if label then applyFont(label, theme.textRole(props.role or (props.size == "sm" and "small" or variant.font)), {}) end
			paint()
		end

		handle.setEnabled(handle.enabled)
		return handle
	end

	function P.iconButton(parent, props)
		props = props or {}
		local size = math.max(props.diameter or theme.size.control, responsive.minTarget())
		-- Shallow, deliberately. `util.merge` deep-copies, and a deep copy of a UDim2 or
		-- a Vector2 is a plain table with the same fields and none of the type -- so an
		-- icon button given a position lost it, silently, on the way through.
		local merged = util.copy(props)
		merged.variant = props.variant or "ghost"
		merged.text = nil
		merged.width = size
		merged.tight = true
		merged.radius = props.radius or theme.radius.md
		local handle = P.button(parent, merged)
		handle.instance.Size = UDim2.fromOffset(size, size)
		handle.instance.AutomaticSize = Enum.AutomaticSize.None
		return handle
	end

	-- A whole row that is one hit target, with the row's own layout inside it.
	--
	-- The wrong way to make a row clickable -- and the way most of the rows in the
	-- sidebar, the composer and the settings dialog were built -- is to drop a
	-- transparent full-size TextButton into the row alongside its contents. A
	-- UIListLayout does not layer its children, it lays them out: the button takes a
	-- full-width slot of its own and pushes the icon and the label it was meant to
	-- cover out past the row's right edge, where they are still drawn because nothing
	-- clips them. What that renders as is an empty pill with its contents floating
	-- beside it, and the only part that answers a click is the empty part.
	--
	-- So the button *is* the row: the layout goes inside it. Which is what P.button
	-- has always done, and what the transcript's own rows already did correctly.
	function P.rowButton(parent, props)
		props = props or {}
		local height = math.max(props.height or theme.size.rowSmall, responsive.minTarget())
		-- The content row is as tall as the button actually is, not as tall as the
		-- floored minimum.
		--
		-- A caller that states its own `size` -- every chip in the composer, every pill on
		-- the home card, both segments of the sidebar's mode switch -- takes that size for
		-- the button while the row inside it kept the floored one. A 22px chip therefore
		-- held a 28px content row, 44 on a touch device, top-anchored: the icon and label
		-- centred three pixels below the chip's own centre line and drew through its
		-- bottom border. The hit-target floor still applies to any button that did not
		-- state a size, which is the case it exists for.
		local stated = props.size and props.size.Y.Scale == 0 and props.size.Y.Offset > 0
		local contentHeight = stated and props.size.Y.Offset or height
		local button = Instance.new("TextButton", parent)
		button.Text = ""
		button.AutoButtonColor = false
		button.Active = true
		button.Selectable = true
		base(button, {
			name = props.name or "Row",
			size = props.size or UDim2.new(1, 0, 0, height),
			auto = props.auto,
			position = props.position,
			anchor = props.anchor,
			layoutOrder = props.layoutOrder,
			zIndex = props.zIndex,
			bg = props.bg,
			radius = props.radius == nil and theme.radius.sm or props.radius,
			clip = props.clip,
			flex = props.flex,
		})
		local outline = P.stroke(button, props.strokeColor or theme.color.borderSubtle, props.strokeWidth)
		outline.Transparency = props.stroke and 0 or 1

		local inner = P.row
		if props.vertical then inner = P.column end
		local autoX = props.auto == "X" or props.auto == "XY"
		local autoY = props.auto == "Y" or props.auto == "XY"
		local row = inner(button, {
			name = "Content",
			size = UDim2.new(autoX and 0 or 1, 0, (autoX or autoY) and 0 or 1,
				(autoX and not autoY) and contentHeight or 0),
			auto = props.auto,
			gap = props.gap or theme.space.xs,
			padding = props.padding or { x = theme.space.xs },
			alignX = props.alignX,
			alignY = props.alignY or "Center",
		})

		local handle = { instance = button, row = row, selected = props.selected == true, enabled = props.enabled ~= false }
		local hovered, focused, pressed = false, false, false

		local function paint()
			local target = props.bg
			if handle.selected then target = props.bgSelected or theme.color.surfaceSelected end
			if handle.enabled and (hovered or focused) and not handle.selected then target = props.bgHover or theme.color.surfaceHover end
			if handle.enabled and pressed then target = props.bgPress or theme.color.surfaceActive end
			local motion = pressed and "press" or "hover"
			P.animate(button, motion, {
				BackgroundColor3 = target or props.bgHover or theme.color.surfaceHover,
				BackgroundTransparency = target and 0 or 1,
			})
			P.animate(outline, motion, {
				Color = focused and (props.strokeFocusColor or theme.color.accent) or (props.strokeColor or theme.color.borderSubtle),
				Transparency = (focused or props.stroke) and 0 or 1,
			})
		end

		button.MouseEnter:Connect(function() hovered = true; paint() end)
		button.MouseLeave:Connect(function() hovered = false; pressed = false; paint() end)
		button.MouseButton1Down:Connect(function() pressed = true; paint() end)
		button.MouseButton1Up:Connect(function() pressed = false; paint() end)
		button.SelectionGained:Connect(function() focused = true; paint() end)
		button.SelectionLost:Connect(function() focused = false; pressed = false; paint() end)

		button.Activated:Connect(function()
			if not handle.enabled then return end
			if props.onClick then
				local ok, err = pcall(props.onClick, handle)
				if not ok then env.require("runtime/log").warn("ui", "row handler failed", err) end
			end
		end)

		function handle.setSelected(value)
			handle.selected = value == true
			paint("rest")
		end
		function handle.setEnabled(value)
			handle.enabled = value ~= false
			button.Active, button.Selectable = handle.enabled, handle.enabled
			if not handle.enabled then hovered, focused, pressed = false, false, false end
			paint()
		end

		-- The two things every one of these rows puts in itself, so a caller does not
		-- have to remember that an auto-width label needs a height and that an icon
		-- needs a square to be drawn into.
		function handle.icon(name, order, colour, size)
			local diameter = size or theme.size.icon
			local slot = P.frame(row, {
				name = "IconSlot",
				size = UDim2.fromOffset(diameter, diameter),
				layoutOrder = order or 1,
			})
			local icons = env.require("ui/icons")
			icons.draw(name, slot, diameter, colour or theme.color.textSecondary)
			return slot
		end

		function handle.label(text, order, colour, role, raw)
			return P.text(row, {
				name = "Label",
				text = text, raw = raw,
				role = role or "caption",
				color = colour or theme.color.textSecondary,
				size = UDim2.new(0, 0, 0, theme.textRole(role or "caption").height),
				auto = autoX and "X" or nil,
				flex = not autoX and "Fill" or nil,
				truncate = not autoX,
				layoutOrder = order or 2,
			})
		end

		handle.setEnabled(handle.enabled)
		return handle
	end

	-- Input -----------------------------------------------------------------

	-- A text field with a real focus state. The reference client's prompt box gave
	-- no sign it had focus at all, which on a dark panel means typing into nothing;
	-- the border picking up the accent is the whole fix.
	--
	-- `bare` drops the field's own background, outline and corner so it can sit
	-- inside a container that owns them -- the composer puts the field and the send
	-- button in one bordered box, which is one control to look at rather than two.
	-- In that mode the caller paints focus itself, from onFocus and onBlur.
	--
	-- A multiline field has `newline()`, for when the Return key adds none. On a touch
	-- device it also carries a button for it, except where the caller draws its own.
	-- `onNewLine` gives a single line Shift+Enter; `onSend` a longer field Ctrl+Enter.
	function P.field(parent, props)
		props = props or {}
		local role = theme.textRole(props.role or "body")
		local multiline = props.multiline == true
		local bare = props.bare == true
		-- `height` is honoured on a single line too, not only when multiline.
		--
		-- It used to be ignored there, so a caller that wanted a composer rather than a
		-- search box got the 32px control token and had no way to say otherwise -- which
		-- is why the prompt field and the search field were the same height even though
		-- one of them is the primary surface of the app. The platform floor still
		-- applies: it is a minimum, not the value.
		local height = math.max(responsive.minTarget(), multiline
			and (props.height or theme.size.control * 2)
			or (props.height or theme.size.control))

		local shell = P.frame(parent, {
			name = props.name or "Field",
			size = props.size or UDim2.new(1, 0, 0, height),
			auto = props.auto,
			layoutOrder = props.layoutOrder,
			bg = (not bare) and (props.bg or theme.color.surfaceRaised) or nil,
			radius = (not bare) and (props.radius or theme.radius.md) or nil,
			clip = true,
			flex = props.flex,
		})
		local stroke = (not bare) and P.stroke(shell, theme.color.border) or nil

		local box = Instance.new("TextBox", shell)
		box.BackgroundTransparency = 1
		box.BorderSizePixel = 0
		box.Size = UDim2.new(1, 0, 1, 0)
		box.Text = tostring(props.text or "")
		box.PlaceholderText = language.text(tostring(props.placeholder or ""))
		box.PlaceholderColor3 = theme.color.textTertiary
		box.TextColor3 = theme.color.text
		box.Font = role.font
		if role.face then pcall(function() box.FontFace = role.face end) end
		box.TextSize = role.size
		box.LineHeight = role.line
		box.ClearTextOnFocus = false
		box.TextXAlignment = Enum.TextXAlignment[props.align or "Left"]
		box.TextYAlignment = multiline and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center
		box.MultiLine = multiline
		box.TextWrapped = multiline
		box.ClipsDescendants = true
		box.Selectable = true
		local padding = P.pad(box, {
			x = props.padX or (bare and theme.space.none or theme.space.md),
			y = multiline and (props.padY or theme.space.sm) or 0,
		})
		if multiline then
			-- Compact composers keep their native field when the keyboard opens.
			-- Let the inset yield before it clips the first line of the draft.
			local function fitPadding()
				local room = shell.AbsoluteSize.Y
				if room <= 0 then room = height end
				local inset = math.max(0, math.min(props.padY or theme.space.sm, math.floor((room - role.height) / 2)))
				padding.PaddingTop = UDim.new(0, inset)
				padding.PaddingBottom = UDim.new(0, inset)
			end
			shell:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitPadding)
			fitPadding()
		end

		local handle = { instance = box, shell = shell, stroke = stroke,
			enabled = props.enabled ~= false, readOnly = props.readOnly == true }
		local lineBreak = env.require("ui/line_break")

		local focused, hovered = false, false
		local function paintField()
			if not stroke then return end
			P.animate(stroke, "hover", {
				Color = focused and theme.color.accent or (hovered and theme.color.borderStrong or theme.color.border),
			})
			P.animate(shell, "hover", {
				BackgroundColor3 = focused and theme.color.surfaceOverlay or (props.bg or theme.color.surfaceRaised),
			})
		end
		shell.MouseEnter:Connect(function() hovered = true; paintField() end)
		shell.MouseLeave:Connect(function() hovered = false; paintField() end)
		box.Focused:Connect(function()
			focused = true
			paintField()
			if props.onFocus then pcall(props.onFocus, handle) end
		end)

		box.FocusLost:Connect(function(enterPressed)
			focused = false
			paintField()
			-- On a multiline box Enter inserts a newline, so submit is the caller's
			-- job there; on a single line it means "go".
			if enterPressed and not multiline then
				if props.onNewLine and lineBreak.shift() then pcall(props.onNewLine, handle)
				elseif props.onSubmit then pcall(props.onSubmit, box.Text, handle) end
			end
			if props.onBlur then pcall(props.onBlur, box.Text, handle) end
		end)

		if props.onChange then
			box:GetPropertyChangedSignal("Text"):Connect(function()
				pcall(props.onChange, box.Text, handle)
			end)
		end

		function handle.get() return box.Text end
		function handle.set(value) box.Text = tostring(value or "") end
		function handle.focus()
			if not handle.enabled then return false end
			return pcall(function() box:CaptureFocus() end)
		end
		function handle.clear() box.Text = "" end
		function handle.selectAll()
			if not handle.focus() then return false end
			box.CursorPosition, box.SelectionStart = #box.Text + 1, 1
			return true
		end
		function handle.setEnabled(value)
			handle.enabled = value ~= false
			box.TextEditable = handle.enabled and not handle.readOnly
			box.Active, box.Selectable = handle.enabled, handle.enabled
			box.TextColor3 = handle.enabled and theme.color.text or theme.color.textDisabled
			if handle.lineButton then handle.lineButton.instance.Visible = handle.enabled and not handle.readOnly end
			if not handle.enabled then pcall(function()
				if env.uis:GetFocusedTextBox() == box then box:ReleaseFocus() end
			end) end
		end
		function handle.setReadOnly(value)
			handle.readOnly = value == true
			handle.setEnabled(handle.enabled)
		end
		if multiline or props.onNewLine then
			-- After the handlers above, so a field that takes focus back settles last.
			local lines = lineBreak.attach(box, { indent = props.role == "mono", onSend = props.onSend,
				editable = function() return handle.enabled and not handle.readOnly and box.TextEditable end })
			handle.newline, handle.caret, handle.focusAt = lines.add, lines.caret, lines.focusAt
		end
		if multiline and not bare and not handle.readOnly and responsive.touch then
			local diameter = math.max(theme.size.controlSmall, responsive.minTarget())
			handle.lineButton = P.iconButton(shell, {
				name = "NewLine", icon = "newline", variant = "ghost", diameter = diameter, zIndex = box.ZIndex + 8,
				position = UDim2.new(1, -theme.space.hair, 1, -theme.space.hair), anchor = Vector2.new(1, 1),
				onClick = function() handle.newline() end,
			})
			padding.PaddingRight = UDim.new(0, diameter + theme.space.xxs)
		end
		handle.setEnabled(handle.enabled)
		if multiline and props.role == "mono" and props.syntax ~= false then
			box.TextWrapped = false
			handle.syntax = env.require("ui/code/syntax").attach(box, props.language or "luau")
		end

		return handle
	end

	-- Containers -------------------------------------------------------------

	-- A group of related controls. One step above the surface it sits on plus a
	-- hairline, and nothing else -- no shadow, no heavier fill. `stroke = false`
	-- drops the outline for a card that is only there to hold padding.
	function P.card(parent, props)
		props = props or {}
		local card, layout = P.column(parent, {
			name = props.name or "Card",
			size = props.size or UDim2.new(1, 0, 0, 0),
			auto = props.auto or "Y",
			layoutOrder = props.layoutOrder,
			bg = props.bg or theme.color.surfaceRaised,
			radius = props.radius or theme.radius.lg,
			gap = props.gap or theme.space.md,
			padding = props.padding or theme.space.lg,
			clip = props.clip,
		})
		if props.stroke ~= false then
			P.stroke(card, props.strokeColor or theme.color.borderSubtle)
		end
		return card, layout
	end

	-- A small label for a fact or a status. Neutral unless it is given a tone: most
	-- of these are a model id or an auth style, and colouring those blue because
	-- "info" was the default made a row of plain facts look like a row of warnings.
	function P.badge(parent, props)
		props = props or {}
		local tone = props.tone or "neutral"
		local holder = P.row(parent, {
			name = "Badge",
			size = UDim2.fromOffset(0, math.max(theme.size.controlSmall - theme.space.xs,
				theme.text.caption.height + theme.space.hair * 2)),
			auto = "XY",
			bg = props.bg or theme.toneSurface(tone),
			radius = theme.radius.xs + theme.space.hair,
			gap = theme.space.xxs,
			padding = { x = theme.space.xs, y = theme.space.hair },
			layoutOrder = props.layoutOrder,
		})
		if props.dot then
			local dot = P.frame(holder, {
				name = "Dot",
				size = UDim2.fromOffset(theme.space.xs, theme.space.xs),
				bg = props.dotColor or theme.toneColor(tone),
				radius = theme.radius.pill,
			})
			dot.LayoutOrder = 1
		end
		local label = P.text(holder, {
			text = tostring(props.text or ""),
			role = "caption",
			color = props.color or theme.toneColor(tone),
			auto = "XY",
			layoutOrder = 2,
		})
		label.Size = UDim2.fromOffset(0, 0)
		return holder, label
	end

	-- A scroll region with the two things Roblox does not give you: a canvas that
	-- sizes itself from its contents, and edge fades so a long list reads as
	-- continuing rather than as ending at a hard line.
	function P.scroll(parent, props)
		props = props or {}
		local scroll = Instance.new("ScrollingFrame", parent)
		base(scroll, {
			name = props.name or "Scroll",
			visible = props.visible,
			zIndex = props.zIndex,
			anchor = props.anchor,
			size = props.size or UDim2.new(1, 0, 1, 0),
			position = props.position,
			layoutOrder = props.layoutOrder,
			bg = props.bg,
			-- Forwarded like every other layout prop. It was not, so a scroll region asked
			-- to fill its line kept whatever size it was given -- which for the intended
			-- `UDim2.new(0, 0, 1, 0)` is no width at all. Three call sites had already
			-- worked around it by attaching a UIFlexItem by hand afterwards.
			flex = props.flex,
			clip = true,
		})
		scroll.ScrollBarThickness = props.bar or theme.size.scrollbar
		scroll.ScrollBarImageColor3 = theme.color.border
		scroll.ScrollBarImageTransparency = theme.opacity.scrollbar
		scroll.BorderSizePixel = 0
		scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
		scroll.AutomaticCanvasSize = props.horizontal and Enum.AutomaticSize.X or Enum.AutomaticSize.Y
		scroll.ScrollingDirection = props.horizontal and Enum.ScrollingDirection.X or Enum.ScrollingDirection.Y
		scroll.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
		scroll.Selectable = false
		scroll.Active = true
		if not props.horizontal then
			scroll.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
		end
		scroll.MouseEnter:Connect(function()
			P.animate(scroll, "hover", { ScrollBarImageTransparency = 0 })
		end)
		scroll.MouseLeave:Connect(function()
			P.animate(scroll, "hover", { ScrollBarImageTransparency = theme.opacity.scrollbar })
		end)

		local layout = Instance.new("UIListLayout", scroll)
		layout.FillDirection = props.horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, props.gap or theme.space.sm)
		if props.alignX then layout.HorizontalAlignment = Enum.HorizontalAlignment[props.alignX] end

		local padding = props.padding and P.pad(scroll, props.padding) or nil

		local handle = { instance = scroll, layout = layout }

		-- The room a fixed-height child can actually use. AbsoluteSize includes the
		-- scrollbar and padding, which makes a nested list overflow its outer canvas
		-- when callers use it as the child's height.
		function handle.viewportSize()
			local size = scroll.AbsoluteWindowSize
			if size.X <= 0 or size.Y <= 0 then size = scroll.AbsoluteSize end
			local width, height = size.X, size.Y
			if padding then
				width = width - (padding.PaddingLeft.Scale + padding.PaddingRight.Scale) * size.X
					- padding.PaddingLeft.Offset - padding.PaddingRight.Offset
				height = height - (padding.PaddingTop.Scale + padding.PaddingBottom.Scale) * size.Y
					- padding.PaddingTop.Offset - padding.PaddingBottom.Offset
			end
			return Vector2.new(math.max(0, width), math.max(0, height))
		end

		function handle.toBottom()
			if props.horizontal then
				scroll.CanvasPosition = Vector2.new(math.max(scroll.AbsoluteCanvasSize.X - scroll.AbsoluteWindowSize.X, 0), 0)
			else
				scroll.CanvasPosition = Vector2.new(0, math.max(scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteWindowSize.Y, 0))
			end
		end

		function handle.atBottom(slack)
			local axis = props.horizontal and "X" or "Y"
			local visible = scroll.AbsoluteWindowSize[axis]
			local total = scroll.AbsoluteCanvasSize[axis]
			if total <= visible then return true end
			return (total - visible - scroll.CanvasPosition[axis]) <= (slack or theme.space.huge)
		end

		function handle.clear()
			for _, child in ipairs(scroll:GetChildren()) do
				if not child:IsA("UIComponent") then child:Destroy() end
			end
		end

		if props.fade and not props.horizontal then
			local fades = {}
			for _, spec in ipairs({
				{ name = "FadeTop", anchor = Vector2.new(0, 0), position = UDim2.fromScale(0, 0), rotation = 90 },
				{ name = "FadeBottom", anchor = Vector2.new(0, 1), position = UDim2.fromScale(0, 1), rotation = -90 },
			}) do
				local fade = P.frame(parent, {
					name = spec.name,
					size = UDim2.new(1, 0, 0, theme.space.xl),
					anchor = spec.anchor,
					position = spec.position,
					bg = props.fadeColor or theme.color.surface,
					zIndex = (props.zIndex or 1) + 5,
				})
				fades[spec.name] = fade
				local gradient = Instance.new("UIGradient", fade)
				gradient.Rotation = spec.rotation
				gradient.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(1, 1),
				})
			end
			local function updateFades()
				fades.FadeTop.Visible = scroll.CanvasPosition.Y > theme.space.hair
				fades.FadeBottom.Visible = not handle.atBottom(theme.space.hair)
			end
			scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(updateFades)
			scroll:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(updateFades)
			scroll:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(updateFades)
			scroll.Destroying:Connect(function()
				for _, fade in pairs(fades) do fade:Destroy() end
			end)
			updateFades()
		end

		return handle
	end

	-- A small coloured dot used for provider health and busy state. Separate from
	-- badge because it is used inline in dense rows where a pill is too heavy.
	function P.statusDot(parent, props)
		props = props or {}
		return P.frame(parent, {
			name = "Status",
			size = UDim2.fromOffset(props.diameter or theme.size.dot, props.diameter or theme.size.dot),
			bg = props.color or theme.color.textTertiary,
			radius = theme.radius.pill,
			layoutOrder = props.layoutOrder,
			anchor = props.anchor,
			position = props.position,
		})
	end

	return P
end
