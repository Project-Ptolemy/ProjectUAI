-- A season's decoration. Outside a season every function here draws nothing.
--
-- Nothing here takes input or changes layout. The landscape behind a page stands still.
-- The home scene and the weather in front of that landscape move; reduced motion, or
-- turning seasonal effects off, stops both.
return function(env)
	local theme = env.require("ui/theme")
	local config = env.require("runtime/config")
	local icons = env.require("ui/icons")
	local responsive = env.require("ui/responsive")
	local P = env.require("ui/primitives")
	local M = {}

	local WHITE = Color3.new(1, 1, 1)

	local function moving()
		return theme.motif ~= nil and not responsive.reduceMotion and config.get("ui.seasonalEffects", true) == true
	end

	-- The season's colours spread over `from`..`to`, then `rest` for what is left.
	local function sequence(rest, to)
		local points, count = {}, #theme.ribbon
		to = to or 1
		for index, colour in ipairs(theme.ribbon) do
			points[index] = ColorSequenceKeypoint.new((index - 1) / (count - 1) * to, colour)
		end
		if to < 1 then points[count + 1] = ColorSequenceKeypoint.new(1, rest) end
		return ColorSequence.new(points)
	end
	-- A gradient multiplies the colour underneath it, so its host turns white.
	local function gradient(host, colours, rotation)
		local shade = Instance.new("UIGradient", host)
		shade.Color, shade.Rotation = colours, rotation or 0
		return shade
	end

	-- The window's own outline carries the season. A stroke follows the rounded
	-- corners, which a bar laid along the top edge cannot.
	function M.outline(stroke, rest)
		if not theme.motif then return nil end
		stroke.Color = WHITE
		return gradient(stroke, sequence(rest, 0.62), 35)
	end

	-- A hairline that is already part of the layout, in the season's colours.
	function M.rule(line, rest)
		if not theme.motif then return nil end
		line.BackgroundColor3 = WHITE
		return gradient(line, sequence(rest, 0.7))
	end

	-- A trace of the season's second colour at the top of a surface, gone by the middle.
	function M.wash(surface, base)
		if not theme.motif then return nil end
		surface.BackgroundColor3 = WHITE
		return gradient(surface, ColorSequence.new({
			ColorSequenceKeypoint.new(0, theme.mix(base, theme.seasonSecond, 0.09)),
			ColorSequenceKeypoint.new(0.5, base), ColorSequenceKeypoint.new(1, base) }), 90)
	end

	-- The season's own sign, such as a snowflake or a heart.
	function M.sign(parent, size, colour, index)
		if not theme.motif then return nil end
		local names = theme.seasonIcons
		return icons.draw(names[((index or 1) - 1) % #names + 1], parent, size, colour or theme.color.accent)
	end

	-- Words in the season's colours, held close to the ordinary text colour.
	function M.shine(label)
		if not theme.motif then return nil end
		local points, count = {}, #theme.ribbon
		for index, colour in ipairs(theme.ribbon) do
			points[index] = ColorSequenceKeypoint.new((index - 1) / (count - 1), theme.mix(theme.color.text, colour, 0.42))
		end
		label.TextColor3 = WHITE
		return gradient(label, ColorSequence.new(points))
	end

	-- What stands behind each season. `land` is the ground, `light` hangs in the sky,
	-- `plants` stand on the ground, and `string` is what hangs across the home page.
	local SCENES = {
		burst = { land = "city", stars = true, string = "bulbs" },
		lantern = { land = "hills", light = "moon", plants = { "tree", "blossom" }, string = "lantern" },
		heart = { land = "hills", light = "sun", plants = { "heart" }, string = "heart" },
		clover = { land = "hills", light = "sun", plants = { "clover" }, string = "clover" },
		egg = { land = "hills", light = "sun", plants = { "egg", "blossom" }, string = "egg" },
		leaf = { land = "hills", light = "sun", plants = { "tree" }, string = "leaf" },
		blossom = { land = "hills", light = "sun", plants = { "blossom", "tree" }, string = "blossom" },
		rainbow = { land = "rainbow", string = "flags" },
		sun = { land = "waves", light = "sun", string = "flags" },
		feather = { land = "waves", light = "moon", string = "flags" },
		maple = { land = "hills", light = "sun", plants = { "tree", "maple" }, string = "maple" },
		ghost = { land = "hills", light = "moon", stars = true, plants = { "pumpkin", "tree" }, string = "bat" },
		lamp = { land = "city", stars = true, string = "lamp" },
		snow = { land = "hills", stars = true, plants = { "tree" }, string = "bulbs" },
		frost = { land = "peaks", light = "moon", stars = true, plants = { "tree" }, string = "bulbs" },
	}
	-- How strongly the landscape may show. Text lies straight on it, so the nearest
	-- ground is the brightest thing here, and small text still has to read over it.
	M.GROUND = { 0.05, 0.08, 0.11 }

	local STARS = { { 0.06, 0.12 }, { 0.13, 0.30 }, { 0.19, 0.07 }, { 0.27, 0.22 }, { 0.34, 0.10 }, { 0.41, 0.33 }, { 0.48, 0.06 },
		{ 0.55, 0.20 }, { 0.61, 0.36 }, { 0.67, 0.09 }, { 0.72, 0.27 }, { 0.80, 0.42 }, { 0.93, 0.08 }, { 0.96, 0.33 } }
	-- Tops across the page, in pixels above its bottom edge: far, middle, near.
	local HILLS = { { 150, { 0.10, 0.62 } }, { 104, { 0.34, 0.96 } }, { 62, { 0.02, 0.50, 0.80 } } }
	local PEAKS = { { 210, { 0.16, 0.66 } }, { 150, { 0.40, 0.92 } }, { 84, { 0.04, 0.56, 0.78 } } }
	local TOWERS = { { 0.02, 96 }, { 0.09, 148 }, { 0.15, 70 }, { 0.22, 118 }, { 0.30, 176 }, { 0.37, 88 }, { 0.44, 132 }, { 0.52, 64 },
		{ 0.58, 156 }, { 0.65, 100 }, { 0.72, 190 }, { 0.80, 78 }, { 0.87, 140 }, { 0.93, 108 }, { 0.99, 164 } }

	-- The place a page looks out on. It belongs behind everything else in `parent`.
	function M.backdrop(parent, background)
		local scene = theme.motif and SCENES[theme.motif]
		if not scene then return nil end
		-- Clipping is square, so the layer stops just short of the card's round corners.
		local inset = math.ceil(theme.radius.lg * 0.3)
		local layer = P.frame(parent, { name = "SeasonScene", position = UDim2.fromOffset(inset, 0),
			size = UDim2.new(1, -inset * 2, 1, -inset), clip = true, zIndex = 0 })
		local scale, ribbon = theme.metricScale, theme.ribbon
		local function shade(index, strength) return theme.mix(background, ribbon[(index - 1) % #ribbon + 1], strength) end
		local function px(value) return math.floor(value * scale + 0.5) end
		local function disc(name, position, size, colour, anchor)
			return P.frame(layer, { name = name, anchor = anchor or Vector2.new(0.5, 0.5), position = position,
				size = UDim2.fromOffset(size, size), bg = colour, radius = theme.radius.pill })
		end

		local sky = P.frame(layer, { name = "Sky", size = UDim2.fromScale(1, 0.7), bg = WHITE })
		-- It begins at the page's own colour, so there is no edge under the header.
		gradient(sky, ColorSequence.new({ ColorSequenceKeypoint.new(0, background),
			ColorSequenceKeypoint.new(0.35, theme.mix(background, theme.seasonSecond, 0.09)), ColorSequenceKeypoint.new(1, background) }), 90)
		if scene.stars then
			for index, star in ipairs(STARS) do
				disc("Star", UDim2.fromScale(star[1], star[2]), index % 3 == 0 and 3 or 2, theme.mix(background, WHITE, index % 2 == 0 and 0.5 or 0.3))
			end
		end
		if scene.light then
			-- Rings that brighten toward the middle stand in for a glow.
			local colour = scene.light == "moon" and theme.mix(WHITE, theme.seasonSecond, 0.25) or theme.color.accent
			for ring, size in ipairs({ 250, 178, 116 }) do
				disc("Light", UDim2.fromScale(0.84, 0.2), px(size), theme.mix(background, colour, ({ 0.035, 0.065, 0.115 })[ring]))
			end
			if scene.light == "moon" then
				for _, crater in ipairs({ { -20, -12, 22 }, { 16, 14, 30 }, { 12, -28, 13 } }) do
					disc("Crater", UDim2.new(0.84, px(crater[1]), 0.2, px(crater[2])), px(crater[3]), theme.mix(background, colour, 0.08))
				end
			end
		end

		local function plant(count, x, bottom, size, strength)
			local names = scene.plants
			if not names then return end
			local holder = P.frame(layer, { name = "Plant", anchor = Vector2.new(0.5, 1), position = UDim2.new(x, 0, 1, -bottom),
				size = UDim2.fromOffset(size, size) })
			icons.draw(names[(count - 1) % #names + 1], holder, size, theme.mix(background, ribbon[(count - 1) % #ribbon + 1], strength))
		end
		local count = 0
		if scene.land == "hills" or scene.land == "peaks" then
			local peaks = scene.land == "peaks"
			for depth, row in ipairs(peaks and PEAKS or HILLS) do
				local top = px(row[1])
				for index, x in ipairs(row[2]) do
					local colour = shade(depth, M.GROUND[depth])
					if peaks then
						local side = px(420)
						P.frame(layer, { name = "Peak", anchor = Vector2.new(0.5, 0.5), rotation = 45, size = UDim2.fromOffset(side, side),
							position = UDim2.new(x, 0, 1, math.floor(side * 0.7071) - top), bg = colour, radius = theme.radius.sm })
					else
						disc("Hill", UDim2.new(x, 0, 1, -top), px(980), colour, Vector2.new(0.5, 0))
					end
					if depth > 1 or not peaks then
						-- Beside the top, where the ground has fallen by only a pixel or two.
						for side = -1, 1, 2 do
							count = count + 1
							if (count + index) % 3 ~= 0 and not peaks then
								plant(count, x + side * 0.03, top - px(6), px(14 + depth * 7), 0.13 + depth * 0.045)
							end
						end
					end
				end
			end
		elseif scene.land == "waves" then
			for depth, top in ipairs({ 120, 78, 38 }) do
				for step = 0, 8 do
					disc("Wave", UDim2.new((step + (depth % 2) * 0.5) / 8, 0, 1, -px(top)), px(300), shade(depth + 2, M.GROUND[depth]), Vector2.new(0.5, 0))
				end
			end
		elseif scene.land == "rainbow" then
			for band, colour in ipairs(ribbon) do
				disc("Arc", UDim2.new(0.5, 0, 1, px(140)), px(1040 - band * 58), theme.mix(background, colour, 0.10))
			end
			disc("Arc", UDim2.new(0.5, 0, 1, px(140)), px(1040 - (#ribbon + 1) * 58), background)
		elseif scene.land == "city" then
			for index, tower in ipairs(TOWERS) do
				local near, height = index % 2 == 0, px(tower[2])
				local block = P.frame(layer, { name = "Tower", anchor = Vector2.new(0.5, 1), position = UDim2.fromScale(tower[1], 1),
					size = UDim2.new(0.075, 0, 0, height), bg = shade(near and 3 or 1, near and M.GROUND[3] or M.GROUND[2]), zIndex = near and 2 or 1 })
				for floor = 1, math.floor(height / px(24)) do
					local lit = (floor * 7 + index * 5) % 6
					if lit < 3 then
						P.frame(block, { name = "Window", position = UDim2.new(0.2 + lit * 0.25, 0, 0, floor * px(22) - px(10)),
							size = UDim2.fromOffset(px(5), px(7)), bg = theme.mix(background, theme.color.accent, 0.38) })
					end
				end
			end
		end
		return layer
	end

	-- x and y as a share of the area, size in pixels, rotation. The middle is left
	-- clear for the mark and the top for the string. Every third one is a small dot.
	local SCATTER = {
		{ 0.05, 0.62, 18, -14 }, { 0.13, 0.86, 12, 10 }, { 0.16, 0.50, 4, 0 }, { 0.23, 0.68, 22, 12 },
		{ 0.31, 0.90, 11, -8 }, { 0.34, 0.56, 5, 0 }, { 0.66, 0.58, 4, 0 },
		{ 0.69, 0.88, 12, 14 }, { 0.77, 0.68, 22, -10 }, { 0.83, 0.52, 5, 0 }, { 0.87, 0.86, 12, 8 },
		{ 0.95, 0.62, 18, -12 },
	}

	function M.motif(parent, props)
		if not theme.motif then return nil end
		props = props or {}
		local layer = P.frame(parent, { name = "SeasonMotif", size = props.size or UDim2.fromScale(1, 1),
			zIndex = props.zIndex or 1, clip = true })
		local still, tweens, signs = not moving(), {}, 0
		local function move(node, seconds, goal)
			if still then return end
			local tween = env.tween:Create(node, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), goal)
			tweens[#tweens + 1] = tween
			tween:Play()
		end
		local function colourAt(index, strength)
			return theme.mix(theme.color.canvas, theme.ribbon[(index - 1) % #theme.ribbon + 1], strength)
		end

		-- A soft light behind the mark.
		for ring, size in ipairs({ 2.5, 1.9, 1.4 }) do
			local across = math.floor(theme.size.controlLarge * size + 0.5)
			P.frame(layer, { name = "Glow", anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5), radius = theme.radius.pill,
				size = UDim2.fromOffset(across, across), bg = theme.mix(theme.color.canvas, theme.color.accent, ({ 0.04, 0.08, 0.13 })[ring]) })
		end

		-- The string hangs in two loops, one on each side of the mark. It is dots rather
		-- than lines, so it keeps its curve at any width.
		local function hang(x) local t = (x * 2) % 1; return 0.05 + 0.26 * 4 * t * (1 - t) end
		for step = 0, 56 do
			local x = step / 56
			P.frame(layer, { name = "String", anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(x, hang(x)),
				size = UDim2.fromOffset(2, 2), bg = theme.mix(theme.color.canvas, theme.color.text, 0.28), radius = theme.radius.pill })
		end
		local kind = (SCENES[theme.motif] or {}).string or "bulbs"
		for index = 1, 12 do
			local x = (index - 0.5) / 12
			local size = math.max(8, math.floor((kind == "bulbs" and 9 or kind == "flags" and 11 or 16) * theme.metricScale + 0.5))
			local colour, dim = colourAt(index, 0.95), colourAt(index, 0.6)
			local piece = P.frame(layer, { name = "Hanging", anchor = Vector2.new(0.5, 0), position = UDim2.new(x, 0, hang(x), 1),
				size = UDim2.fromOffset(size, kind == "bulbs" and math.floor(size * 1.35) or kind == "flags" and math.floor(size * 1.2) or size) })
			if kind == "bulbs" or kind == "flags" then
				piece.BackgroundTransparency, piece.BackgroundColor3 = 0, colour
				P.corner(piece, kind == "bulbs" and theme.radius.pill or 2)
				if kind == "bulbs" then move(piece, 0.9 + index % 4 * 0.35, { BackgroundColor3 = dim })
				else piece.Rotation = -7; move(piece, 1.6 + index % 3 * 0.4, { Rotation = 7 }) end
			else
				icons.draw(kind, piece, size, colour)
				piece.Rotation = -9; move(piece, 1.7 + index % 3 * 0.4, { Rotation = 9 })
			end
		end

		for index, entry in ipairs(SCATTER) do
			-- Farther ones sit closer to the page's own colour.
			local colour = colourAt(index, entry[3] >= 15 and 0.8 or 0.5)
			local small = entry[3] <= 5
			local size = small and entry[3] or math.max(8, math.floor(entry[3] * theme.metricScale + 0.5))
			local position = UDim2.fromScale(entry[1], entry[2])
			local fleck = P.frame(layer, { name = "Fleck", anchor = Vector2.new(0.5, 0.5), position = position,
				size = UDim2.fromOffset(size, size), rotation = entry[4],
				bg = small and colour or nil, radius = small and theme.radius.pill or nil })
			if not small then
				signs = signs + 1
				M.sign(fleck, size, colour, signs)
			end
			-- Unequal periods, so the scene never moves as one block.
			move(fleck, 3.2 + index % 5 * 0.7, { Position = position + UDim2.fromOffset(index % 2 == 0 and 3 or -3, 7),
				Rotation = entry[4] + (index % 2 == 0 and 12 or -12) })
		end
		layer.Destroying:Connect(function()
			for _, tween in ipairs(tweens) do tween:Cancel() end
		end)
		return layer
	end

	-- What each season sends across the window. `dots` and `signs` are how many of each
	-- are in the air on a desktop; `from` and `to` are heights as a share of the area,
	-- so a rising season simply has them the other way up. Every piece is one frame on
	-- one engine tween: nothing here runs per frame, and the count never grows.
	local WEATHER = {
		snow = { dots = 28, signs = 8, icons = { "snowflake" }, size = { 2, 5 }, seconds = { 9, 18 }, sway = 0.05,
			colours = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(206, 232, 255) } },
		frost = { dots = 30, signs = 8, icons = { "snowflake", "star" }, size = { 2, 4 }, seconds = { 6, 13 }, sway = 0.16, turn = 180 },
		heart = { dots = 8, signs = 14, icons = { "heart" }, size = { 2, 4 }, seconds = { 10, 18 }, sway = 0.05, rises = true },
		leaf = { dots = 6, signs = 14, icons = { "leaf" }, size = { 2, 4 }, seconds = { 10, 17 }, sway = 0.12, turn = 220 },
		maple = { dots = 6, signs = 16, icons = { "maple", "leaf" }, size = { 2, 4 }, seconds = { 8, 15 }, sway = 0.16, turn = 300 },
		blossom = { dots = 22, signs = 9, icons = { "blossom" }, size = { 4, 7 }, seconds = { 10, 18 }, sway = 0.14, turn = 260, paper = true },
		clover = { dots = 10, signs = 13, icons = { "clover" }, size = { 2, 4 }, seconds = { 10, 18 }, sway = 0.08, turn = 200 },
		egg = { dots = 22, signs = 8, icons = { "blossom", "egg" }, size = { 3, 6 }, seconds = { 10, 18 }, sway = 0.08, turn = 120, paper = true },
		sun = { dots = 24, signs = 4, icons = { "sun" }, size = { 2, 5 }, seconds = { 11, 20 }, sway = 0.08, turn = 90, rises = true },
		lantern = { dots = 14, signs = 11, icons = { "lantern" }, size = { 2, 4 }, seconds = { 14, 24 }, sway = 0.05, rises = true },
		rainbow = { dots = 32, signs = 4, icons = { "heart", "star" }, size = { 3, 6 }, seconds = { 7, 13 }, sway = 0.07, turn = 420, paper = true },
		feather = { dots = 6, signs = 10, icons = { "feather" }, size = { 2, 3 }, seconds = { 14, 24 }, sway = 0.14, turn = 60 },
		ghost = { dots = 20, signs = 10, icons = { "ghost", "bat" }, size = { 2, 4 }, seconds = { 8, 16 }, sway = 0.10, rises = true },
		burst = { fireworks = 3, sparks = 10, dots = 8, signs = 0, size = { 2, 5 }, seconds = { 8, 14 }, sway = 0.05, turn = 300, paper = true },
		lamp = { fireworks = 2, sparks = 10, dots = 12, signs = 5, icons = { "lamp" }, size = { 2, 4 }, seconds = { 11, 19 }, sway = 0.05, rises = true },
	}

	local function between(low, high) return low + (high - low) * math.random() end

	-- A quiet layer that belongs behind `parent`'s other children. Returns a handle with
	-- setRunning(value), or nil when the season, the setting or reduced motion says no.
	function M.weather(parent, background, share)
		local kind = moving() and WEATHER[theme.motif]
		if not kind then return nil end
		local layer = P.frame(parent, { name = "SeasonWeather", size = UDim2.fromScale(1, 1), clip = true, zIndex = 0 })
		local running, tweens, generation = false, {}, 0
		local handle = { root = layer }
		share = (share or 1) * (theme.handheld and 0.5 or 1)
		local colours = kind.colours or theme.ribbon
		-- Mixed toward the page rather than made transparent, so text over it stays clear.
		local function shade(index, strength)
			return theme.mix(background, colours[(index - 1) % #colours + 1], strength)
		end
		local function play(key, node, seconds, style, goal, after)
			local mine = generation
			local tween = env.tween:Create(node, TweenInfo.new(seconds, style, Enum.EasingDirection.Out), goal)
			tweens[key] = tween
			tween.Completed:Connect(function(state)
				if running and mine == generation and state == Enum.PlaybackState.Completed then after() end
			end)
			tween:Play()
		end

		local starts = {}
		local function drifter(index, sign)
			-- Every third sign is near: larger, clearer and quicker than the rest.
			local near = sign and index % 3 == 0
			local size = near and between(20, 27) or sign and between(10, 15) or between(kind.size[1], kind.size[2])
			size = math.max(sign and 8 or 2, math.floor(size * (sign and theme.metricScale or 1) + 0.5))
			local colour = shade(index, near and 0.38 or sign and 0.26 or 0.42)
			local pace = near and 0.7 or 1
			local node = P.frame(layer, { name = sign and "Sign" or "Dot", anchor = Vector2.new(0.5, 0.5),
				size = UDim2.fromOffset(size, kind.paper and math.max(2, math.floor(size / 2)) or size),
				bg = not sign and colour or nil, radius = not sign and (kind.paper and 1 or theme.radius.pill) or nil })
			if sign then icons.draw(kind.icons[(index - 1) % #kind.icons + 1], node, size, colour) end
			local from, to = -0.06, 1.06
			if kind.rises then from, to = to, from end
			local function cross(first)
				-- The first crossing starts part way, so the air is never empty at once.
				local done = first and math.random() or 0
				local x = math.random()
				node.Position = UDim2.fromScale(x, from + (to - from) * done)
				node.Rotation = kind.turn and math.random(0, 360) or sign and math.random(-20, 20) or 0
				play(node, node, math.max(0.5, between(kind.seconds[1], kind.seconds[2]) * pace * (1 - done)), Enum.EasingStyle.Linear, {
					Position = UDim2.fromScale(x + between(-kind.sway, kind.sway), to),
					Rotation = node.Rotation + (kind.turn and between(-kind.turn, kind.turn) or 0),
				}, function() cross(false) end)
			end
			starts[#starts + 1] = function() cross(true) end
		end

		-- One firework: its sparks leave a point together, slow down and go out.
		local function firework(index)
			local sparks = {}
			for spark = 1, kind.sparks do
				sparks[spark] = P.frame(layer, { name = "Spark", anchor = Vector2.new(0.5, 0.5), radius = theme.radius.pill,
					size = UDim2.fromOffset(spark % 2 == 0 and 3 or 2, spark % 2 == 0 and 3 or 2), bg = background, bgTransparency = 1 })
			end
			local function launch(first)
				local x, y, reach = between(0.08, 0.92), between(0.1, 0.65), between(34, 74) * theme.metricScale
				local colour = shade(math.random(1, #colours), 0.75)
				-- An invisible first beat keeps the three from going off together.
				play(sparks[1], sparks[1], first and index * 0.9 or between(0.6, 2.6), Enum.EasingStyle.Linear, { BackgroundTransparency = 1 }, function()
					for spark, node in ipairs(sparks) do
						local angle = spark / #sparks * math.pi * 2
						local far = reach * (spark % 2 == 0 and 1 or 0.62)
						node.Position, node.BackgroundColor3, node.BackgroundTransparency = UDim2.fromScale(x, y), colour, 0
						play(node, node, 1.7, Enum.EasingStyle.Quart, {
							Position = UDim2.new(x, math.cos(angle) * far, y, math.sin(angle) * far + 10),
							BackgroundTransparency = 1,
						}, function() if spark == 1 then launch(false) end end)
					end
				end)
			end
			starts[#starts + 1] = function()
				for _, node in ipairs(sparks) do node.BackgroundTransparency = 1 end
				launch(true)
			end
		end

		if kind.fireworks then
			for index = 1, math.max(1, math.floor(kind.fireworks * share + 0.5)) do firework(index) end
		end
		for index = 1, math.floor(kind.dots * share + 0.5) do drifter(index, false) end
		for index = 1, math.floor(kind.signs * share + 0.5) do drifter(index, true) end

		-- Stopped completely while the window is hidden.
		function handle.setRunning(value)
			value = value == true and layer.Parent ~= nil
			if value == running then return end
			running, generation = value, generation + 1
			layer.Visible = value
			for _, tween in pairs(tweens) do tween:Cancel() end
			tweens = {}
			if value then for _, start in ipairs(starts) do start() end end
		end
		layer.Visible = false
		layer.Destroying:Connect(function()
			running, generation = false, generation + 1
			for _, tween in pairs(tweens) do tween:Cancel() end
			tweens = {}
		end)
		return handle
	end
	return M
end
