-- A season's decoration. Outside a season every function here draws nothing.
--
-- Nothing here takes input or changes layout. The home scene and the weather behind
-- the conversation move; reduced motion, or turning seasonal effects off, stops both.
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

	-- x and y as a share of the area, size in pixels, rotation. The middle is left
	-- clear for the mark. Every third one is a small dot, for depth.
	local SCATTER = {
		{ 0.05, 0.30, 16, -14 }, { 0.12, 0.74, 12, 10 }, { 0.16, 0.16, 5, 0 }, { 0.22, 0.46, 18, 12 },
		{ 0.29, 0.82, 11, -8 }, { 0.31, 0.22, 4, 0 }, { 0.37, 0.60, 5, 0 }, { 0.63, 0.24, 5, 0 },
		{ 0.67, 0.76, 12, 14 }, { 0.73, 0.38, 18, -10 }, { 0.79, 0.84, 4, 0 }, { 0.84, 0.18, 12, 8 },
		{ 0.89, 0.62, 15, -12 }, { 0.95, 0.30, 5, 0 },
	}

	function M.motif(parent, props)
		if not theme.motif then return nil end
		props = props or {}
		local layer = P.frame(parent, { name = "SeasonMotif", size = props.size or UDim2.fromScale(1, 1),
			zIndex = props.zIndex or 1, clip = true })
		local still, tweens, signs = not moving(), {}, 0
		for index, entry in ipairs(SCATTER) do
			-- Farther ones sit closer to the page's own colour.
			local colour = theme.mix(theme.color.canvas, theme.ribbon[(index - 1) % #theme.ribbon + 1],
				entry[3] >= 15 and 0.85 or 0.55)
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
			if not still then
				-- Unequal periods, so the scene never moves as one block.
				local tween = env.tween:Create(fleck,
					TweenInfo.new(3.2 + index % 5 * 0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ Position = position + UDim2.fromOffset(index % 2 == 0 and 3 or -3, 7), Rotation = entry[4] + (index % 2 == 0 and 12 or -12) })
				tweens[#tweens + 1] = tween
				tween:Play()
			end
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
		snow = { dots = 26, signs = 7, icons = { "snowflake" }, size = { 2, 5 }, seconds = { 9, 18 }, sway = 0.05,
			colours = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(206, 232, 255) } },
		heart = { dots = 6, signs = 13, icons = { "heart" }, size = { 2, 4 }, seconds = { 10, 18 }, sway = 0.05, rises = true },
		leaf = { dots = 4, signs = 13, icons = { "leaf" }, size = { 2, 4 }, seconds = { 10, 17 }, sway = 0.12, turn = 220 },
		rainbow = { dots = 30, signs = 0, size = { 3, 6 }, seconds = { 7, 13 }, sway = 0.07, turn = 420, paper = true },
		feather = { dots = 4, signs = 8, icons = { "feather" }, size = { 2, 3 }, seconds = { 14, 24 }, sway = 0.14, turn = 60 },
		ghost = { dots = 20, signs = 6, icons = { "ghost" }, size = { 2, 4 }, seconds = { 8, 16 }, sway = 0.07, rises = true },
		burst = { fireworks = 3, sparks = 12 },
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
			local size = sign and math.floor(between(10, 17) * theme.metricScale + 0.5) or math.floor(between(kind.size[1], kind.size[2]) + 0.5)
			size = math.max(sign and 8 or 2, size)
			local colour = shade(index, sign and 0.34 or 0.42)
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
				play(node, node, math.max(0.5, between(kind.seconds[1], kind.seconds[2]) * (1 - done)), Enum.EasingStyle.Linear, {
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
		else
			for index = 1, math.floor(kind.dots * share + 0.5) do drifter(index, false) end
			for index = 1, math.floor(kind.signs * share + 0.5) do drifter(index, true) end
		end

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
