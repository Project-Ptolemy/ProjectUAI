-- Design tokens.
--
-- Every colour, size, radius, weight and duration in the interface comes from
-- here. No use site writes a literal, which is the only way a project this size
-- stays coherent -- and it is what lets density, accent and text scale change at
-- runtime without hunting through forty files.
--
-- The palette is a warm neutral, not a cool one, and not pure black. Warm because
-- the whole ramp is one hue family with the accent -- a coral -- so a page of prose
-- with two inline code spans in it reads as one material rather than as grey with
-- orange stuck on. Not pure black because on an OLED phone pure black next to a 1px
-- hairline reads as a seam, and a slight lift keeps the surface hierarchy legible at
-- low brightness.
--
-- The window is two layers. The deepest tone is the desk: the sidebar sits straight on
-- it. The page is a rounded card one clear step up, and everything after that -- cards,
-- controls, hover -- climbs in small, even steps.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local signal = env.require("runtime/signal")
	local seasonal = env.require("runtime/seasonal_theme")
	local clock = env.require("runtime/clock")
	local dispose = env.require("runtime/dispose")
	local mods = env.require("runtime/ui_mods")

	local M = { changed = signal.new("theme") }
	local modSignature = ""
	local function modAppearance()
		return not (env.context and env.context.safeMode) and mods.appearance() or {}
	end
	local function signature(value)
		local rows = {}
		for _, key in ipairs({ "theme", "accent", "density", "fontScale", "interfaceFont", "codeFont", "codeTheme", "transcriptWidth" }) do
			rows[#rows + 1] = key .. "=" .. tostring(value[key])
		end
		return table.concat(rows, "|")
	end

	local function rgb(r, g, b)
		return Color3.fromRGB(r, g, b)
	end

	-- Roblox has no alpha on Color3, so anything that would be a translucent
	-- overlay is pre-blended against the surface it sits on.
	function M.mix(from, to, alpha)
		return from:Lerp(to, util.clamp(alpha, 0, 1))
	end

	local NEUTRAL = {
		[0] = rgb(20, 20, 19),
		[1] = rgb(31, 31, 29),
		[2] = rgb(38, 38, 36),
		[3] = rgb(46, 46, 43),
		[4] = rgb(54, 54, 50),
		[5] = rgb(66, 65, 61),
		[6] = rgb(80, 79, 75),
		[7] = rgb(92, 91, 86),
		[8] = rgb(108, 107, 102),
		[9] = rgb(163, 161, 152),
		[10] = rgb(194, 191, 181),
		[11] = rgb(245, 244, 238),
	}

	-- Accents, all landing in the same lightness band so switching one does not
	-- change how loud the interface feels. The coral is the default and the one the
	-- rest of the palette is tuned around; the others are kept because someone who
	-- picked teal a version ago should not have it silently taken away.
	local ACCENTS = {
		claude = { base = rgb(217, 119, 87), hot = rgb(232, 146, 117), label = "Coral" },
		aurora = { base = rgb(58, 205, 186), hot = rgb(96, 226, 208), label = "Aurora" },
		indigo = { base = rgb(122, 136, 255), hot = rgb(153, 165, 255), label = "Indigo" },
		amber = { base = rgb(226, 160, 74), hot = rgb(243, 184, 108), label = "Amber" },
		rose = { base = rgb(240, 108, 138), hot = rgb(249, 142, 166), label = "Rose" },
	}

	M.ACCENTS = ACCENTS
	-- A mod may bring its own colour as "#rrggbb". It is used for text and thin lines on a
	-- dark page, so a colour too dark to read there is lightened first.
	local function customAccent(value)
		local r, g, b = tostring(value or ""):match("^#(%x%x)(%x%x)(%x%x)$")
		if not r then return nil end
		r, g, b = tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
		local light = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
		local lift = light < 0.42 and (0.42 - light) / (1 - light) or 0
		local function mix(part, amount) return math.floor(part + (255 - part) * amount + 0.5) end
		r, g, b = mix(r, lift), mix(g, lift), mix(b, lift)
		return { base = rgb(r, g, b), hot = rgb(mix(r, 0.25), mix(g, 0.25), mix(b, 0.25)) }
	end
	M.customAccent = customAccent
	-- Seasonal themes. Each one is the same interface in a different light:
	-- `hue` and `tint` colour the dark surfaces and leave the text almost white, the
	-- accent stays as strong as a standard one. `ui/season` draws the outline, signs,
	-- landscape and home scene for `motif`; `second` tints your own messages beside it.
	local SEASONAL = {
		newyear = { hue = 232, tint = 0.52, motif = "burst", greeting = "Happy New Year", icons = { "burst", "star", "bell" }, second = rgb(156, 180, 255),
			accent = { base = rgb(255, 210, 98), hot = rgb(255, 228, 154) },
			ribbon = { rgb(255, 196, 64), rgb(255, 244, 206), rgb(150, 176, 255), rgb(196, 156, 255), rgb(255, 196, 64) } },
		lunar = { hue = 4, tint = 0.46, motif = "lantern", greeting = "Happy Lunar New Year", icons = { "lantern", "blossom", "star" }, second = rgb(255, 194, 74),
			accent = { base = rgb(255, 106, 77), hot = rgb(255, 154, 128) },
			ribbon = { rgb(232, 50, 46), rgb(255, 194, 74), rgb(255, 122, 74), rgb(255, 224, 138), rgb(232, 50, 46) } },
		valentine = { hue = 338, tint = 0.44, motif = "heart", greeting = "Happy Valentine's Day", icons = { "heart", "blossom" }, second = rgb(255, 154, 122),
			accent = { base = rgb(255, 104, 142), hot = rgb(255, 156, 182) },
			ribbon = { rgb(255, 72, 118), rgb(255, 140, 190), rgb(255, 186, 140), rgb(255, 214, 226), rgb(255, 72, 118) } },
		patrick = { hue = 146, tint = 0.48, motif = "clover", greeting = "Happy St Patrick's Day", icons = { "clover", "rainbow", "star" }, second = rgb(255, 200, 90),
			accent = { base = rgb(79, 217, 138), hot = rgb(140, 235, 178) },
			ribbon = { rgb(47, 185, 108), rgb(166, 238, 140), rgb(255, 211, 106), rgb(70, 214, 154), rgb(47, 185, 108) } },
		easter = { hue = 256, tint = 0.34, motif = "egg", greeting = "Happy Easter", icons = { "egg", "blossom", "bell" }, second = rgb(255, 217, 138),
			accent = { base = rgb(200, 168, 255), hot = rgb(220, 200, 255) },
			ribbon = { rgb(255, 180, 204), rgb(255, 227, 154), rgb(168, 232, 180), rgb(156, 203, 255), rgb(205, 176, 255) } },
		earthday = { hue = 178, tint = 0.46, motif = "leaf", greeting = "Happy Earth Day", icons = { "leaf", "globe", "tree" }, second = rgb(72, 180, 230),
			accent = { base = rgb(126, 226, 112), hot = rgb(166, 240, 154) },
			ribbon = { rgb(64, 190, 108), rgb(170, 236, 104), rgb(72, 200, 220), rgb(64, 128, 240) } },
		spring = { hue = 318, tint = 0.36, motif = "blossom", greeting = "Spring is here", icons = { "blossom", "leaf", "heart" }, second = rgb(142, 224, 160),
			accent = { base = rgb(255, 159, 208), hot = rgb(255, 194, 226) },
			ribbon = { rgb(255, 143, 196), rgb(255, 208, 230), rgb(184, 240, 176), rgb(255, 230, 166), rgb(255, 143, 196) } },
		pride = { hue = 270, tint = 0.48, motif = "rainbow", greeting = "Happy Pride", icons = { "rainbow", "heart", "star" }, second = rgb(84, 156, 255),
			accent = { base = rgb(236, 134, 255), hot = rgb(244, 176, 255) },
			ribbon = { rgb(255, 84, 92), rgb(255, 160, 64), rgb(255, 226, 84), rgb(84, 214, 120), rgb(84, 156, 255), rgb(188, 108, 255) } },
		summer = { hue = 196, tint = 0.52, motif = "sun", greeting = "Hello, summer", icons = { "sun", "star", "leaf" }, second = rgb(47, 196, 216),
			accent = { base = rgb(255, 200, 69), hot = rgb(255, 220, 134) },
			ribbon = { rgb(255, 181, 46), rgb(255, 127, 92), rgb(255, 224, 138), rgb(53, 208, 216), rgb(47, 156, 240) } },
		peace = { hue = 212, tint = 0.54, motif = "feather", greeting = "Happy Peace Day", icons = { "feather", "leaf" }, second = rgb(150, 160, 255),
			accent = { base = rgb(122, 204, 255), hot = rgb(168, 224, 255) },
			ribbon = { rgb(84, 164, 255), rgb(168, 224, 255), rgb(250, 252, 255), rgb(168, 224, 255) } },
		autumn = { hue = 22, tint = 0.46, motif = "maple", greeting = "Autumn is here", icons = { "maple", "leaf", "tree" }, second = rgb(217, 72, 58),
			accent = { base = rgb(255, 138, 60), hot = rgb(255, 176, 122) },
			ribbon = { rgb(224, 82, 46), rgb(255, 154, 60), rgb(255, 201, 92), rgb(184, 84, 46), rgb(224, 82, 46) } },
		halloween = { hue = 280, tint = 0.48, motif = "ghost", greeting = "Happy Halloween", icons = { "ghost", "pumpkin", "bat" }, second = rgb(176, 88, 255),
			accent = { base = rgb(255, 146, 48), hot = rgb(255, 180, 104) },
			ribbon = { rgb(255, 128, 32), rgb(255, 186, 72), rgb(176, 88, 255), rgb(124, 224, 90), rgb(255, 128, 32) } },
		diwali = { hue = 300, tint = 0.46, motif = "lamp", greeting = "Happy Diwali", icons = { "lamp", "burst", "blossom" }, second = rgb(255, 92, 168),
			accent = { base = rgb(255, 176, 46), hot = rgb(255, 203, 116) },
			ribbon = { rgb(255, 164, 28), rgb(255, 92, 168), rgb(255, 224, 122), rgb(166, 108, 255), rgb(255, 164, 28) } },
		christmas = { hue = 156, tint = 0.46, motif = "snow", greeting = "Merry Christmas", icons = { "tree", "bell", "gift" }, second = rgb(64, 200, 116),
			accent = { base = rgb(255, 98, 98), hot = rgb(255, 146, 142) },
			ribbon = { rgb(240, 60, 72), rgb(255, 250, 244), rgb(48, 184, 104), rgb(255, 211, 106), rgb(240, 60, 72) } },
		winter = { hue = 220, tint = 0.50, motif = "frost", greeting = "Winter is here", icons = { "snowflake", "star", "tree" }, second = rgb(127, 180, 255),
			accent = { base = rgb(166, 227, 245), hot = rgb(200, 240, 250) },
			ribbon = { rgb(127, 196, 255), rgb(232, 248, 255), rgb(166, 227, 245), rgb(184, 180, 255), rgb(127, 196, 255) } },
	}

	-- The seasons in the order of the year.
	M.SEASONS = {}
	for _, name in ipairs(seasonal.names) do
		if SEASONAL[name] then M.SEASONS[#M.SEASONS + 1] = name end
	end

	-- Pitch: black ground, white type, grey in between. Unlike the seasons it has a ramp
	-- of its own, because the standard one is held off black on purpose. Red is the one
	-- colour left, so a failure or a Stop never has to be read to be noticed.
	local PITCH = {
		neutral = { [0] = rgb(0, 0, 0), rgb(0, 0, 0), rgb(12, 12, 12), rgb(19, 19, 19), rgb(29, 29, 29), rgb(44, 44, 44),
			rgb(60, 60, 60), rgb(84, 84, 84), rgb(112, 112, 112), rgb(158, 158, 158), rgb(196, 196, 196), rgb(255, 255, 255) },
		accent = { base = rgb(255, 255, 255), hot = rgb(255, 255, 255) },
		status = { success = rgb(236, 236, 236), warn = rgb(205, 205, 205), info = rgb(176, 176, 176),
			contextSystem = rgb(236, 236, 236), contextMessages = rgb(168, 168, 168), contextSummary = rgb(112, 112, 112) },
		code = { keyword = rgb(255, 255, 255), string = rgb(186, 186, 186), number = rgb(214, 214, 214), call = rgb(232, 232, 232),
			text = rgb(204, 204, 204), comment = rgb(130, 130, 130), addSurface = rgb(34, 34, 34), addText = rgb(255, 255, 255) },
	}	-- The accent and ground an appearance asks for, without applying it.
	function M.swatch(look)
		look = look or {}
		local season = SEASONAL[look.theme]
		local accent = season and season.accent or look.theme == "pitch" and PITCH.accent
			or ACCENTS[look.accent] or customAccent(look.accent) or ACCENTS.claude
		local ground = season and Color3.fromHSV(season.hue / 360, season.tint, 0.14) or look.theme == "pitch" and PITCH.neutral[1] or NEUTRAL[1]
		return accent.base, ground
	end

	local STATUS = { success = rgb(94, 200, 124), warn = rgb(226, 170, 78), danger = rgb(240, 132, 124), info = rgb(120, 162, 226),
		contextSystem = rgb(180, 157, 232), contextMessages = rgb(120, 162, 226), contextSummary = rgb(226, 170, 78) }

	local function hsv(hue, saturation, value)
		local sector = (hue % 360) / 60
		local index = math.floor(sector)
		local fraction = sector - index
		local low = value * (1 - saturation)
		local falling, rising = value * (1 - saturation * fraction), value * (1 - saturation * (1 - fraction))
		local channels = ({ [0] = { value, rising, low }, { falling, value, low }, { low, value, rising },
			{ low, falling, value }, { rising, low, value }, { value, low, falling } })[index]
		return Color3.new(channels[1], channels[2], channels[3])
	end

	local function brightness(colour)
		return 0.2126 * colour.R ^ 2.2 + 0.7152 * colour.G ^ 2.2 + 0.0722 * colour.B ^ 2.2
	end

	-- How much of the season's tint each step takes: all of it in the dark surfaces,
	-- a trace of it in the text.
	local TINT = { [0] = 1, 1, 0.98, 0.94, 0.90, 0.80, 0.70, 0.56, 0.46, 0.28, 0.16, 0.04 }
	for _, season in pairs(SEASONAL) do
		season.neutral = {}
		for index = 0, 11 do
			local step = NEUTRAL[index]
			-- Hold each step at the standard ramp's brightness, whatever the hue, so
			-- every contrast tuned for the default look carries over.
			local shade = hsv(season.hue, season.tint * TINT[index], 1)
			local value = (brightness(step) / brightness(shade)) ^ (1 / 2.2)
			season.neutral[index] = hsv(season.hue, season.tint * TINT[index], math.min(1, value))
		end
	end

	-- Type resolution, in two layers.
	--
	-- `Enum.Font` is the legacy pairing of a family with one baked-in weight --
	-- BuilderSansMedium is a member, and there is no way to ask that family for
	-- anything else. `FontFace` is the modern one: a family asset plus an independent
	-- weight axis, so a single family yields Regular, Medium and SemiBold rather than
	-- whichever pairs somebody happened to enumerate. Having the weight axis is most
	-- of the difference between type that reads as an application and type that reads
	-- as a 2016 forum: hierarchy comes from 400/500/600 at one or two sizes, not from
	-- jumping the size every level because only two weights exist.
	--
	-- The family string is never written here. It is read back off the engine with
	-- Font.fromEnum, so a family this client cannot load can never be named. A
	-- hardcoded rbxasset path has the opposite failure mode: it constructs fine and
	-- renders nothing, and there is no way to detect that from Lua.
	local function enumFont(name)
		local ok, item = pcall(function() return Enum.Font[name] end)
		if ok and item then return item end
		return nil
	end

	local function fontOr(name, fallback)
		return enumFont(name) or fallback
	end

	local function familyOf(name)
		local item = enumFont(name)
		if not item then return nil end
		local ok, face = pcall(function() return Font.fromEnum(item) end)
		if ok and face and type(face.Family) == "string" and face.Family ~= "" then
			return face.Family
		end
		return nil
	end

	-- Which point on the weight axis each role asks for. `strong` is SemiBold rather
	-- than Bold: at 15 and 16 pixels Bold on a dark ground blooms and reads as shouting,
	-- and 600 is what the interface this follows uses for a title.
	local WEIGHTS = { regular = "Regular", medium = "Medium", strong = "SemiBold" }

	local function faceFor(family, weight)
		if not family then return nil end
		local ok, face = pcall(function()
			return Font.new(family,
				Enum.FontWeight[WEIGHTS[weight] or "Regular"],
				Enum.FontStyle.Normal)
		end)
		if ok and face then return face end
		return nil
	end

	local SANS = fontOr("BuilderSans", Enum.Font.Gotham)
	local SANS_MEDIUM = fontOr("BuilderSansMedium", Enum.Font.GothamMedium)
	local SERIF = enumFont("Merriweather")

	-- The interface and code families a person can actually pick from.
	--
	-- A free-text font field is the one control in the reference client that cannot be
	-- honest here: Roblox renders from a fixed set of families and cannot load a name it
	-- was handed, so naming JetBrains Mono in a box would change nothing. What is
	-- offered instead is the set that exists *on this client*, discovered rather than
	-- declared -- every candidate below is probed against the engine and dropped if it
	-- does not resolve, so an older client shows a shorter list instead of a list with
	-- dead entries in it.
	--
	-- Every name here is a real member of Enum.Font. That is not a stylistic point: an
	-- invented one would be silently dropped by the probe on a real client and silently
	-- *accepted* by the test harness, whose Enum proxy resolves anything asked of it --
	-- so a typo would surface as a font option that exists only in the tests.
	local INTERFACE_CANDIDATES = {
		-- Montserrat leads: a contemporary geometric sans with a full weight axis,
		-- which reads as a modern interface face at the sizes this project uses.
		-- The order below is the fallback chain, so a client missing a family gets
		-- the next most contemporary one rather than the last.
		{ id = "montserrat", label = "Montserrat", regular = "Montserrat", medium = "MontserratMedium" },
		{ id = "builder", label = "Builder Sans", regular = "BuilderSans", medium = "BuilderSansMedium" },
		{ id = "arimo", label = "Arimo", regular = "Arimo", medium = "ArimoBold" },
		{ id = "roboto", label = "Roboto", regular = "Roboto", medium = "Roboto" },
		{ id = "nunito", label = "Nunito", regular = "Nunito", medium = "Nunito" },
		{ id = "titillium", label = "Titillium Web", regular = "TitilliumWeb", medium = "TitilliumWeb" },
		{ id = "ubuntu", label = "Ubuntu", regular = "Ubuntu", medium = "Ubuntu" },
		{ id = "source", label = "Source Sans", regular = "SourceSans", medium = "SourceSansSemibold" },
		{ id = "gotham", label = "Gotham", regular = "Gotham", medium = "GothamMedium" },
	}

	-- Two, because Enum.Font has two monospace families and no more. Anything else a
	-- code editor would reach for -- JetBrains Mono, Inconsolata, Fira -- is not in the
	-- engine, and offering it would be offering nothing.
	local CODE_CANDIDATES = {
		{ id = "code", label = "Source Code Pro", regular = "Code" },
		{ id = "roboto", label = "Roboto Mono", regular = "RobotoMono" },
	}

	-- Resolution happens once, at load. Probing is a dozen pcalls; doing it per rebuild
	-- would repeat them on every accent change.
	local function resolveFamilies(candidates, fallbackEnum)
		local byId, order = {}, {}
		for _, entry in ipairs(candidates) do
			local regular = enumFont(entry.regular)
			local family = familyOf(entry.regular)
			-- Kept when either layer works: the family gives the weight axis, the enum
			-- alone still renders. Dropped only when the client has neither.
			if regular or family then
				byId[entry.id] = {
					id = entry.id,
					label = entry.label,
					family = family,
					enumName = entry.regular,
					regular = regular or fallbackEnum,
					medium = fontOr(entry.medium or entry.regular, regular or fallbackEnum),
					faces = {
						regular = faceFor(family, "regular"),
						medium = faceFor(family, "medium"),
						strong = faceFor(family, "strong"),
					},
				}
				order[#order + 1] = entry.id
			end
		end
		return byId, order
	end

	local INTERFACE_FONTS, INTERFACE_ORDER = resolveFamilies(INTERFACE_CANDIDATES, SANS)
	local CODE_FONTS, CODE_ORDER = resolveFamilies(CODE_CANDIDATES, Enum.Font.Code)

	M.INTERFACE_FONTS = INTERFACE_FONTS
	M.INTERFACE_ORDER = INTERFACE_ORDER
	M.CODE_FONTS = CODE_FONTS
	M.CODE_ORDER = CODE_ORDER

	-- The first candidate that resolved, which is the most contemporary family this
	-- client has. Named rather than assumed: on a client old enough to be missing
	-- Builder Sans the default has to move, and a stored setting naming a family that
	-- is not here has to fall back to something rather than to nil.
	M.defaultInterfaceFont = INTERFACE_ORDER[1] or "gotham"
	M.defaultCodeFont = CODE_ORDER[1] or "code"

	-- The two code palettes the appearance pane previews and the transcript uses.
	--
	-- Light is a real option rather than a swatch: a code block on a light card in a
	-- dark interface is what the reference client does, and the setting has to change
	-- what a fenced block in the transcript looks like or it is decoration.
	local CODE_THEMES = {
		dark = {
			label = "Claude Dark",
			surface = NEUTRAL[0],
			border = NEUTRAL[4],
			bar = NEUTRAL[2],
			text = NEUTRAL[11],
			-- Line numbers and the language label. It has to clear 3:1 on the bar it
			-- sits on: a gutter nobody can read is a column of noise down the left.
			gutter = NEUTRAL[9],
			addSurface = rgb(24, 54, 34),
			addText = rgb(126, 217, 148),
			removeSurface = rgb(64, 28, 32),
			removeText = rgb(240, 138, 132),
			keyword = rgb(201, 171, 235),
			string = rgb(165, 201, 148),
			number = rgb(227, 184, 134),
			comment = NEUTRAL[9],
			call = rgb(149, 193, 225),
		},
		light = {
			label = "Claude Light",
			surface = rgb(250, 249, 245),
			border = rgb(214, 211, 202),
			bar = rgb(237, 235, 228),
			text = rgb(38, 38, 36),
			gutter = rgb(104, 102, 95),
			addSurface = rgb(219, 245, 226),
			addText = rgb(21, 105, 55),
			removeSurface = rgb(252, 226, 226),
			removeText = rgb(163, 32, 32),
			keyword = rgb(116, 63, 156),
			string = rgb(53, 106, 43),
			number = rgb(144, 81, 23),
			comment = rgb(103, 104, 94),
			call = rgb(31, 96, 147),
		},
	}
	local CODE_THEME_ORDER = { "dark", "light" }

	M.CODE_THEMES = CODE_THEMES
	M.CODE_THEME_ORDER = CODE_THEME_ORDER

	-- Line heights, named. Four of them were loose numbers inside the type table and
	-- three more were repeated at use sites that needed a label to sit on a control's
	-- centre line -- a title at the reading measure of 1.6 is 40px of box around 16px
	-- of glyph, which is why the window header's two lines had one pixel of air above
	-- and below them.
	-- `code` is the loosest of them on purpose. A block of output is read one line at
	-- a time, looking for the one that matters, and at the 1.5 the rest of the mono
	-- text uses, eleven lines of `key: value` arrive as a solid slab -- the gaps
	-- between the lines are what the eye scans down.
	M.line = { tight = 1.2, snug = 1.35, normal = 1.5, reading = 1.6, code = 1.65 }

	-- Body text is the one thing in here a person actually reads, so it gets the
	-- room: 15 on a 1.6 line, which is a reading measure rather than a UI measure.
	-- Everything that is not prose is quieter and tighter than it used to be --
	-- headings a step down, labels one weight rather than bold-and-uppercase --
	-- because the interface this follows gets its hierarchy from spacing and colour,
	-- not from size. A 22px bold display over 13px body is a dashboard; this is a
	-- document with controls at the edges.
	--
	-- `weight` names a point on the family's weight axis rather than a font, because
	-- the family is a setting: the interface font and the code font are both pickable,
	-- and a resolved Enum.Font baked in here could not follow them.
	local BASE_TEXT = {
		-- The greeting is the one line set in a serif: it is a voice, not a label.
		display = { size = 32, mobileSize = 17, weight = "display", line = M.line.tight },
		title = { size = 20, mobileSize = 12, weight = "strong", line = M.line.tight },
		heading = { size = 17, mobileSize = 11, weight = "strong", line = M.line.snug },
		body = { size = 15, mobileSize = 11, weight = "regular", line = M.line.reading },
		bodyStrong = { size = 15, mobileSize = 11, weight = "medium", line = M.line.reading },
		small = { size = 13, mobileSize = 10, weight = "regular", line = M.line.normal },
		label = { size = 12, mobileSize = 10, weight = "medium", line = M.line.tight },
		caption = { size = 12, mobileSize = 9, weight = "regular", line = M.line.snug },
		-- Navigation has less room than conversation text on the handheld sidebar.
		sidebar = { size = 12, mobileSize = 9, weight = "regular", line = M.line.snug },
		sidebarStrong = { size = 12, mobileSize = 9, weight = "medium", line = M.line.tight },
		overline = { size = 11, mobileSize = 9, weight = "medium", line = M.line.tight },
		mono = { size = 13, mobileSize = 10, weight = "mono", line = M.line.normal },
		monoSmall = { size = 12, mobileSize = 9, weight = "mono", line = M.line.normal },
	}

	local BASE_SPACE = {
		none = 0, hair = 2, xxs = 4, xs = 6, sm = 8, md = 12, lg = 16, xl = 20, xxl = 28, huge = 40,
	}

	local BASE_SIZE = {
		codeToolbar = 38,
		codeStatus = 22,
		codeWide = 800,
		codeOutput = 170,
		codeGutter = 44,
		codeOverscan = 8,
		control = 34,      -- default button / field height
		controlSmall = 28,
		controlLarge = 42,
		icon = 16,
		iconLarge = 20,
		row = 36,
		-- Tall enough for two lines of chrome plus air. At 42 the window header's title
		-- and subtitle -- 40px of type between them at the reading measure -- had a
		-- single pixel above and below, so the title touched the window's top edge.
		header = 56,
		rail = 52,
		tab = 30,
		launcher = 44,
		scrollbar = 4,
		avatar = 26,
		profileAvatar = 32,
		profileAvatarLarge = 48,
		-- The switch. `switchWide` is the width, kept as a token because it was a
		-- hardcoded 38 that four panels each reserved a hand-summed 46 for -- every one
		-- of which would have gone wrong the moment either number moved. Those rows now
		-- fill instead of reserving, but the size still belongs here.
		switch = 20,
		switchWide = 34,
		-- Slider and progress geometry.
		track = 3,
		knob = 12,
		-- The label column in a key/value list, wide enough for the longest key any
		-- panel in here uses.
		keyColumn = 104,
		-- Status dots, and the right-hand column a transcript row puts a duration or a
		-- progress count in. Both were literals repeated at five and three sites
		-- respectively, with two of the dot sizes disagreeing by a pixel.
		dot = 6,
		dotSmall = 4,
		metaColumn = 52,
		metaColumnWide = 88,
		-- Overlay widths. Twelve independent literals between 160 and 420 used to
		-- decide how wide a menu, a dropdown or a dialog was, which is why no two
		-- dialogs in here were the same width.
		menu = 200,
		menuMin = 160,
		menuWide = 320,
		menuMax = 440,
		modal = 380,
		modalWide = 480,
		modalMin = 260,
		modalTall = 620,
		-- The provider gallery is the first screen of the add flow: a wide card list
		-- needs room for a name, a sentence and an access line without wrapping every
		-- card onto three lines.
		providerPicker = 640,
		providerPickerTall = 640,
		modalHistory = 580,
		modalCode = 420,
		formTextarea = 108,
		promptTextarea = 120,
		-- The reading column. Past roughly this width a line of prose becomes a single
		-- sentence a foot long, which is unreadable however correct the layout is.
		-- Overridden by the transcript-width setting, which is why the three widths it
		-- offers are tokens too rather than numbers in a panel.
		codeViewport = 380,
		reading = 1000,
		readingNarrow = 660,
		readingMedium = 800,
		panel = 1000,
		sidebar = 248,
		-- Dense list furniture: a session row in the sidebar, a group header above it,
		-- the pinned profile bar at the bottom, a chip in the composer.
		rowSmall = 30,
		rowTight = 22,
		bar = 36,
		chip = 26,
		-- Chat-only geometry: a full-width prompt above an independent toolbar.
		composerPrompt = 44,
		composerExpanded = 144,
		-- The most a message box grows to as lines are added.
		composerTall = 320,
		composerModel = 200,
		composerModelMin = 110,
		composerFieldMin = 240,
		promptCard = 88,
		-- A chat this tall greets with the message box in the middle of the page, and one
		-- this tall gives the box its own row of controls.
		homeDock = 430,
		composerRoomy = 440,
		promptColumns = 380,
		modelPicker = 540,
		modelPickerHeight = 560,
		tableColumnMin = 104,
		tableColumnMax = 320,
		tableViewport = 380,
		-- The home card: its column, one metric tile, and one cell of the activity
		-- grid. All three were literals in the surface that drew them.
		statCard = 560,
		statTile = 56,
		cell = 11,
		-- The settings dialog, which is a window of its own rather than a modal card.
		dialog = 820,
		dialogTall = 600,
		dialogNav = 190,
	}

	-- Soft but not round: controls at 10, cards at 14, the window at 20. Each step is
	-- roughly its parent's radius less the inset, so nested corners run parallel.
	local BASE_RADIUS = { none = 0, xs = 3, sm = 8, md = 10, lg = 14, xl = 20, pill = 999 }
	M.radius = {}
	M.stroke = { hair = 1, focus = 2 }

	-- The visual constants that are neither a colour nor a size. They were literals
	-- at half a dozen use sites, which is how the modal scrim ended up at 0.45 and the
	-- quick-chat scrim -- the same effect, one layer up -- at 0.5.
	M.opacity = { scrollbar = 0.4, scrim = 0.5, dim = 0.6 }

	-- How far a surface is scaled down as it enters. Small on purpose: a panel that
	-- springs in from 0.9 is a phone app, and three surfaces here were each doing it
	-- by a slightly different amount.
	M.scale = { enter = 0.98 }

	M.motion = {
		-- Durations, in seconds, for a caller that needs a number rather than a tween.
		fast = 0.12,
		base = 0.18,
		slow = 0.3,
		-- Tweens. `instant` is a real TweenInfo rather than a zero, because the thing
		-- callers actually want from it is "apply this now" through the same
		-- TweenService path as every other paint -- a bare 0 is not a TweenInfo and
		-- cannot be passed to Create at all.
		instant = TweenInfo.new(0.01, Enum.EasingStyle.Linear),
		enter = TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		exit = TweenInfo.new(0.2, Enum.EasingStyle.Cubic, Enum.EasingDirection.InOut),
		-- The window crosses most of the screen, so it needs longer to be followed.
		windowEnter = TweenInfo.new(0.5, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		windowExit = TweenInfo.new(0.26, Enum.EasingStyle.Cubic, Enum.EasingDirection.In),
		-- Bounded overlays fade as a unit at their final geometry. A short,
		-- non-overshooting curve keeps repeated prompts calm and responsive.
		modalEnter = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		modalExit = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		hover = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		press = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		slide = TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		-- The repeating pair. These are the only tweens here with a negative repeat
		-- count, and they deliberately do not go through M.tween: collapsing the
		-- duration to 0.01s for reduced motion would spin them at a hundred hertz
		-- rather than stop them. Callers check responsive.reduceMotion themselves and
		-- skip the tween entirely.
		spin = TweenInfo.new(0.9, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
		pulse = TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, -1, true),
	}

	-- A dropdown is always opened from something, so it has to sit above whatever
	-- opened it -- including a modal. It used to rank below one, which is why the
	-- preset menu in the Add provider dialog opened behind the dialog.
	M.z = { base = 1, raised = 10, header = 20, overlay = 100, modal = 160, dropdown = 200, quick = 210, toast = 240 }

	-- Recomputed whenever density, accent or text scale changes.
	function M.rebuild()
		-- Everything drawn after this is drawn in the chosen language.
		env.require("ui/language").refresh()
		local overrides = modAppearance()
		modSignature = signature(overrides)
		local function preference(key, fallback)
			local value = overrides[key]
			if value ~= nil then return value end
			return config.get("ui." .. key, fallback)
		end
		local accentName = preference("accent", "claude")
		local accent = ACCENTS[accentName] or customAccent(accentName) or ACCENTS.claude
		M.themeName = seasonal.resolve(preference("theme", "default"), config.get("ui.seasonalThemes", true))
		local holiday = SEASONAL[M.themeName]
		local pitch = M.themeName == "pitch" and PITCH or nil
		local palette = holiday or pitch
		local neutral = palette and palette.neutral or NEUTRAL
		-- A theme brings its own accent, unless the running mod names one and no theme.
		if palette and not (overrides.accent and not overrides.theme) then accent = palette.accent end
		local status = pitch and setmetatable(pitch.status, { __index = STATUS }) or STATUS
		-- The mark is drawn in the brand's coral everywhere but on a black and white page.
		local brand = env.require("ui/brand")
		brand.color = pitch and neutral[11] or brand.coral
		local density = preference("density", "comfortable")
		local compact = density == "compact"
		local textScale = util.clamp(tonumber(preference("fontScale", 1)) or 1, 0.85, 1.4)
		local spaceScale = compact and 0.78 or 1
		local sizeScale = compact and 0.86 or 1
		-- One interface, rendered with smaller native metrics on handheld devices.
		-- Keep this independent of orientation and keyboard height: rotating must
		-- relayout the existing fields, not rebuild them or resample their text.
		M.handheld = env.require("ui/responsive").isMobile()
		-- Sideways phones and tablets use the desktop arrangement at handheld metrics;
		-- only a narrow or tiny screen folds labels, brand and history buttons away.
		M.compactShell = M.handheld and not env.require("ui/responsive").isRoomy()
		M.metricScale = M.handheld and 0.62 or 1
		spaceScale = spaceScale * M.metricScale
		sizeScale = sizeScale * M.metricScale
		for name, value in pairs(BASE_RADIUS) do
			M.radius[name] = name == "pill" and value or math.floor(value * M.metricScale + 0.5)
		end

		M.accentName = accentName
		M.greeting = holiday and holiday.greeting or nil
		M.motif, M.ribbon = holiday and holiday.motif or nil, holiday and holiday.ribbon or nil
		M.seasonIcons, M.seasonSecond = holiday and holiday.icons or nil, holiday and holiday.second or nil
		M.density = density

		-- Families. Both layers resolve here: `enum` is what gets assigned to Font and
		-- always works, `face` is the FontFace that carries the weight axis and is
		-- applied over the top when the client has one. A stored id naming a family this
		-- client does not have falls back to the first that resolved rather than to nil.
		local family = INTERFACE_FONTS[preference("interfaceFont", M.defaultInterfaceFont)]
			or INTERFACE_FONTS[M.defaultInterfaceFont]
			or INTERFACE_FONTS[INTERFACE_ORDER[1]]
		local monoFamily = CODE_FONTS[preference("codeFont", M.defaultCodeFont)]
			or CODE_FONTS[M.defaultCodeFont]
			or CODE_FONTS[CODE_ORDER[1]]

		local enums = {
			regular = (family and family.regular) or SANS,
			medium = (family and family.medium) or SANS_MEDIUM,
			-- No legacy member is a semibold of anything except Source Sans, so `strong`
			-- degrades to medium rather than to bold: one step too heavy is louder than
			-- one step too light, and this is the fallback path.
			strong = (family and family.medium) or SANS_MEDIUM,
			mono = (monoFamily and monoFamily.regular) or Enum.Font.Code,
			display = SERIF or (family and family.medium) or SANS_MEDIUM,
		}
		local faces = {
			regular = family and family.faces.regular or nil,
			medium = family and family.faces.medium or nil,
			strong = family and family.faces.strong or nil,
			mono = monoFamily and monoFamily.faces.regular or nil,
		}
		if SERIF then faces.display = faceFor(familyOf("Merriweather"), "regular") else faces.display = faces.strong end

		M.interfaceFontName = (family and family.label) or "Gotham"
		M.codeFontName = (monoFamily and monoFamily.label) or "Source Code Pro"
		-- The legacy enum name, for RichText's `face` attribute -- which takes an
		-- Enum.Font name string and knows nothing about FontFace. Inline code in a reply
		-- goes through it, so it has to follow the code-font setting rather than saying
		-- "Code" forever.
		M.codeFontEnumName = (monoFamily and monoFamily.enumName) or "Code"
		-- Whether the weight axis is live, so the appearance pane can say so instead of
		-- claiming a weight the client is not rendering.
		M.hasFontFace = faces.regular ~= nil

		local codeThemeName = preference("codeTheme", "dark")
		local code = CODE_THEMES[codeThemeName] or CODE_THEMES.dark
		M.codeThemeName = CODE_THEMES[codeThemeName] and codeThemeName or "dark"
		if palette and M.codeThemeName == "dark" then
			local copy = {}
			for key, value in pairs(code) do copy[key] = value end
			copy.surface, copy.border, copy.bar = neutral[0], neutral[4], neutral[2]
			copy.text, copy.gutter, copy.comment = neutral[11], neutral[9], neutral[9]
			for key, value in pairs(pitch and pitch.code or {}) do copy[key] = value end
			code = copy
		end
		M.code = code

		M.color = {
			-- Surfaces, darkest to lightest. The canvas sits one step above the
			-- deepest tone rather than on it, so a code block can go *below* the page
			-- it is on -- which is how the interface this follows separates verbatim
			-- text from prose, and it needs a step in hand to do it.
			canvas = neutral[1],
			sidebar = neutral[0],
			sidebarActive = neutral[2],
			surface = neutral[2],
			surfaceRaised = neutral[3],
			surfaceOverlay = neutral[4],
			surfaceHover = neutral[4],
			surfaceActive = neutral[5],
			-- Selected list rows. A few percent toward the accent rather than a plain
			-- grey step, so a selection reads as chosen rather than merely hovered -- the
			-- one place a list earns a touch of colour.
			surfaceSelected = holiday and M.mix(neutral[4], holiday.second, 0.14) or neutral[4],
			scrim = neutral[0],

			-- The activity grid climbs from a trace of the accent to all of it.
			activityBlue = M.mix(neutral[2], accent.base, 0.72),
			activityBlueLight = M.mix(neutral[2], accent.base, 0.46),
			activityBlueDark = accent.base,
			activityCell = neutral[2],

			-- Lines.
			-- Outlines sit three to five steps above the surface they are drawn on.
			-- borderSubtle used to be neutral[3], one step above surfaceRaised, which
			-- is a contrast ratio of about 1.05 to 1 -- every card edge, every
			-- segmented outline and the header rule were all invisible, and the
			-- interface read as untitled blocks of near-black rather than as panels.
			borderSubtle = neutral[5],
			border = neutral[6],
			borderStrong = neutral[7],

			-- Type. Secondary and tertiary each moved a step brighter: on a warm dark
			-- ramp the old pair sat at 3.1 and 2.4 to 1 against the canvas, and a
			-- caption nobody can read is a caption that may as well not be there.
			text = neutral[11],
			textSecondary = neutral[10],
			textTertiary = neutral[9],
			textDisabled = neutral[8],
			textOnAccent = neutral[0],

			-- The brightest fill there is, for the small moving part of a control: a slider's
			-- knob, a focused switch. Buttons use the accent.
			solid = neutral[11],
			onSolid = neutral[0],

			-- Accent and its quiet variants.
			accent = accent.base,
			accentHot = accent.hot,
			-- Code inside a sentence. Warm enough to pick out, near enough to the text
			-- that a paragraph full of names still reads as one paragraph.
			codeInline = M.mix(neutral[11], accent.hot, 0.28),
			accentMuted = M.mix(neutral[2], accent.base, 0.26),
			accentSurface = M.mix(neutral[2], accent.base, 0.13),
			accentBorder = M.mix(neutral[5], accent.base, 0.5),

			-- Status. Saturated enough to read at caption size against a warm dark
			-- ramp, and pulled away from the coral in hue so a danger row and an
			-- accented row are not the same colour with a different label on it.
			success = status.success,
			successSurface = M.mix(neutral[3], status.success, 0.13),
			warn = status.warn,
			warnSurface = M.mix(neutral[3], status.warn, 0.13),
			danger = status.danger,
			dangerSurface = M.mix(neutral[3], status.danger, 0.13),
			dangerBorder = M.mix(neutral[5], status.danger, 0.45),
			info = status.info,
			infoSurface = M.mix(neutral[3], status.info, 0.13),

			-- Context categories keep their colors independently of pressure/status.
			contextSystem = status.contextSystem,
			contextMessages = status.contextMessages,
			contextSummary = status.contextSummary,
			contextUnused = neutral[6],

			-- The one message surface. The agent's turn is the canvas itself -- a reply
			-- is the page, not an object on it -- and tool rows, subagent cards and
			-- reasoning are all flat now too, so the only fill left in a transcript is
			-- the user's own turn.
			--
			-- A bubble that fits its text and sits at the right edge, so it cannot be
			-- mistaken for the composer. A trace of accent keeps it off the plain ramp;
			-- more than a trace turned the whole transcript brown.
			bubbleUser = holiday and M.mix(neutral[2], holiday.second, 0.10) or M.mix(neutral[4], accent.base, 0.03),
			bubbleUserBorder = M.mix(neutral[5], accent.base, 0.18),
			-- The code palette, which is a setting: a fenced block in the transcript,
			-- the diff preview in the appearance pane and the identity readout all draw
			-- from these, so switching the code theme changes what code looks like
			-- rather than only what the preview looks like.
			codeSurface = code.surface,
			codeBorder = code.border,
			codeBar = code.bar,
			codeText = code.text,
			-- Keeps every syntax foreground above 4.5:1 in both code palettes.
			codeSelection = M.mix(code.surface, accent.base, 0.16),
			codeGutter = code.gutter,
			codeAddSurface = code.addSurface,
			codeAddText = code.addText,
			codeRemoveSurface = code.removeSurface,
			codeRemoveText = code.removeText,
		}

		M.text = {}
		for role, spec in pairs(BASE_TEXT) do
			-- Six-to-eight-pixel glyphs lose their strokes at the handheld scale.
			-- Keep the compact layout, but give text its own readable sizes before
			-- applying the user's text setting so that setting remains effective.
			local baseSize = spec.size * M.metricScale
			if M.handheld then baseSize = spec.mobileSize or math.max(10, baseSize) end
			local size = math.max(math.floor(baseSize * textScale + 0.5), M.handheld and 9 or 8)
			M.text[role] = {
				size = size,
				font = enums[spec.weight] or enums.regular,
				-- May be nil, and a nil FontFace is never assigned -- P.text applies the
				-- enum first and only layers the face over it when there is one.
				face = faces[spec.weight],
				weight = spec.weight,
				line = spec.line,
				-- One rendered line, rounded up. A fixed-height label sized from `size`
				-- alone clips its descenders the moment the line height goes past 1.3,
				-- so the height a caller needs is published rather than recomputed.
				height = math.ceil(size * spec.line),
			}
		end

		M.space = {}
		for name, value in pairs(BASE_SPACE) do
			M.space[name] = (value == 0) and 0 or math.max(math.floor(value * spaceScale + 0.5), 1)
		end
		-- The one side margin of the conversation: messages, plan, composer. A phone
		-- keeps the narrower step, because there the words need the width more.
		M.space.page = M.handheld and M.space.lg or math.floor(24 * spaceScale + 0.5)

		M.size = {}
		for name, value in pairs(BASE_SIZE) do
			-- Floored at one, not at eight. The old floor predated the small tokens and
			-- silently clamped every one of them: a 3px slider track, a 4px scrollbar and
			-- a 6px status dot all came out as 8, which is why the scrollbar had never
			-- been the width it said it was.
			M.size[name] = math.max(math.floor(value * sizeScale + 0.5), 1)
		end
		-- Density shrinks chrome independently of type. Reserve the actual line
		-- box before callers budget their toolbars, fields and navigation rows;
		-- enlarging only the label lets it spill out of an otherwise compact control.
		M.size.controlSmall = math.max(M.size.controlSmall, M.text.small.height + M.space.hair * 2)
		M.size.control = math.max(M.size.control, M.text.body.height + M.space.hair * 2)
		M.size.controlLarge = math.max(M.size.controlLarge, M.size.control)
		M.size.rowSmall = math.max(M.size.rowSmall, M.size.controlSmall)
		M.size.row = math.max(M.size.row, M.size.control)
		M.size.chip = math.max(M.size.chip, M.text.caption.height + M.space.hair * 2)
		M.size.tab = math.max(M.size.tab, M.size.controlSmall)
		M.size.codeStatus = math.max(M.size.codeStatus, M.text.caption.height + M.space.hair * 2)
		if M.handheld then
			-- The existing icon artwork has a one-pixel stroke at twelve pixels.
			M.size.icon = math.max(12, M.size.icon)
			M.size.iconLarge = math.max(14, M.size.iconLarge)
			-- Navigation yields first on a small screen; the conversation needs the room.
			M.size.sidebar = math.floor(M.size.sidebar * (M.compactShell and 0.78 or 1.06))
		end

		-- The transcript column is the one size a setting names directly. Resolved after
		-- the ramp so the chosen width is the chosen width rather than the chosen width
		-- times the density scale.
		local widths = {
			narrow = M.size.readingNarrow,
			medium = M.size.readingMedium,
			wide = M.size.reading,
		}
		M.readingName = preference("transcriptWidth", "medium")
		if not widths[M.readingName] then M.readingName = "medium" end
		M.size.reading = widths[M.readingName]

		M.changed:fire(M)
		return M
	end

	-- Convenience accessors so a use site reads as prose.
	function M.textRole(role)
		return M.text[role] or M.text.body
	end

	function M.riskColor(risk)
		if risk == "read" then return M.color.textSecondary end
		if risk == "danger" then return M.color.danger end
		return M.color.warn
	end

	function M.toneColor(tone)
		if tone == "good" then return M.color.success end
		if tone == "warn" then return M.color.warn end
		if tone == "bad" or tone == "danger" then return M.color.danger end
		if tone == "accent" then return M.color.accent end
		-- "neutral" is a fact rather than a status -- a model id, an auth style -- and
		-- it is the default, because most chips in here are labels that happened to be
		-- given a colour by a tone system that had no way to say "no tone".
		if tone == "neutral" then return M.color.textSecondary end
		return M.color.info
	end

	function M.toneSurface(tone)
		if tone == "good" then return M.color.successSurface end
		if tone == "warn" then return M.color.warnSurface end
		if tone == "bad" or tone == "danger" then return M.color.dangerSurface end
		if tone == "accent" then return M.color.accentSurface end
		if tone == "neutral" then return M.color.surfaceOverlay end
		return M.color.infoSurface
	end

	-- Motion respects the platform preference: GuiService.ReducedMotionEnabled is
	-- a real accessibility setting, and an interface that ignores it is the sort of
	-- thing that makes people close it.
	function M.tween(name)
		local responsive = env.require("ui/responsive")
		if responsive.reduceMotion then
			return M.motion.instant
		end
		local info = M.motion[name]
		-- Only a TweenInfo may come back. The table also holds plain durations, and
		-- returning 0.18 to a caller about to pass it to TweenService is a crash a
		-- typo away.
		if typeof(info) == "TweenInfo" then return info end
		return M.motion.hover
	end

	function M.duration(name)
		local responsive = env.require("ui/responsive")
		if responsive.reduceMotion then return 0.01 end
		local value = M.motion[name]
		if type(value) == "number" then return value end
		return M.motion.base
	end

	M.rebuild()

	-- Density, accent and scale live in config, so the theme rebuilds itself when any
	-- of them is written rather than every panel having to remember to.
	--
	-- Only the keys that decide a token, though. A rebuild fires theme.changed, which
	-- the app answers by destroying and reconstructing every panel, the window and the
	-- launcher -- so accepting the whole `ui.` namespace meant that maximising the
	-- window, moving the launcher, switching panel or pinning the layout each tore the
	-- interface down and built it again. Anything not in this table cannot change a
	-- token, and so has no business rebuilding anything.
	local TOKEN_KEYS = {
		["ui.accent"] = true,
		["ui.theme"] = true,
		["ui.seasonalThemes"] = true,
		["ui.seasonalEffects"] = true,
		["ui.density"] = true,
		["ui.fontScale"] = true,
		["ui.language"] = true,
		["ui.interfaceFont"] = true,
		["ui.codeFont"] = true,
		["ui.codeTheme"] = true,
		["ui.transcriptWidth"] = true,
	}

	dispose.add(config.changed:connect(function(path)
		-- nil is a whole-file load; "ui" is a namespace reset, which startsWith("ui.")
		-- does not match and which used to leave the interface on the old tokens.
		if path == nil or path == "ui" or TOKEN_KEYS[tostring(path)] then
			M.rebuild()
		end
	end), "theme.configChanged")
	dispose.add(mods.changed:connect(function()
		if signature(modAppearance()) ~= modSignature then M.rebuild() end
	end), "theme.modChanged")

	-- Mounted applications own this watcher. A calendar check only rebuilds when
	-- the effective palette changes, leaving ordinary minutes and manual themes idle.
	function M.watchSeasonal(screen)
		local stop = clock.interval(60, function()
			local overrides = modAppearance()
			local name = seasonal.resolve(overrides.theme or config.get("ui.theme", "default"), config.get("ui.seasonalThemes", true))
			if name ~= M.themeName then M.rebuild() end
		end)
		screen.Destroying:Connect(stop)
		return stop
	end

	return M
end
