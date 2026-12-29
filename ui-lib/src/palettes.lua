-- Semantic palettes keep content scripts independent of concrete color values.
return function(env)
	local rgb = Color3.fromRGB
	local M = { Names = { "Neutral", "Graphite", "Ocean", "Forest", "Rose" } }
	-- The client's warm charcoal ramp and coral accent. Chrome and Sidebar match,
	-- so the title bar and rail read as one frame around the page.
	local modes = {
		Dark = {
			Canvas = rgb(33, 31, 30), Sidebar = rgb(26, 24, 23), Chrome = rgb(26, 24, 23),
			Surface = rgb(41, 38, 37), Raised = rgb(52, 48, 46), Input = rgb(45, 42, 40),
			Hover = rgb(62, 58, 55), Pressed = rgb(72, 67, 64), Track = rgb(78, 73, 70),
			Border = rgb(112, 105, 101), Subtle = rgb(48, 45, 43), Edge = rgb(58, 54, 51),
			Text = rgb(241, 238, 234), Secondary = rgb(203, 197, 191), Muted = rgb(167, 160, 154), Disabled = rgb(119, 112, 107),
			Accent = rgb(217, 119, 87), OnAccent = rgb(20, 20, 19), Primary = rgb(217, 119, 87), OnPrimary = rgb(20, 20, 19),
			Knob = rgb(252, 250, 247),
			Success = rgb(126, 201, 148), Warning = rgb(230, 180, 104), Danger = rgb(240, 136, 126), Scrim = rgb(10, 9, 9),
		},
		Light = {
			Canvas = rgb(252, 250, 247), Sidebar = rgb(244, 240, 235), Chrome = rgb(244, 240, 235),
			Surface = rgb(255, 254, 252), Raised = rgb(235, 229, 223), Input = rgb(242, 237, 232),
			Hover = rgb(226, 219, 212), Pressed = rgb(214, 206, 198), Track = rgb(204, 195, 187),
			Border = rgb(153, 145, 138), Subtle = rgb(232, 226, 220), Edge = rgb(217, 209, 202),
			Text = rgb(40, 37, 35), Secondary = rgb(74, 69, 66), Muted = rgb(101, 94, 89), Disabled = rgb(150, 142, 135),
			Accent = rgb(176, 78, 48), OnAccent = rgb(255, 255, 255), Primary = rgb(176, 78, 48), OnPrimary = rgb(255, 255, 255),
			Knob = rgb(255, 255, 255),
			Success = rgb(26, 112, 66), Warning = rgb(132, 84, 18), Danger = rgb(176, 46, 46), Scrim = rgb(10, 9, 9),
		},
	}
	local accents = {
		Graphite = { Dark = rgb(196, 199, 209), Light = rgb(75, 78, 92) },
		Ocean = { Dark = rgb(125, 184, 246), Light = rgb(30, 94, 169) },
		Forest = { Dark = rgb(136, 203, 158), Light = rgb(38, 111, 70) },
		Rose = { Dark = rgb(227, 153, 194), Light = rgb(155, 56, 111) },
	}
	-- Holiday palettes were removed after 1.6. Their names still load as Neutral,
	-- so scripts and saved profiles that chose one keep working.
	local retired = { Halloween = true, Christmas = true, NewYear = true, Valentine = true, EarthDay = true, Pride = true, Peace = true }
	function M.canonical(name) return retired[name] and "Neutral" or name end
	function M.valid(name)
		return name == "Neutral" or accents[name] ~= nil or retired[name] == true
	end
	function M.resolve(mode, name)
		if mode == nil then mode = "Dark" end
		if name == nil then name = "Neutral" end
		assert(modes[mode], "Theme must be Dark or Light")
		assert(M.valid(name), "Unknown palette: " .. tostring(name))
		local result = {}
		for key, value in pairs(modes[mode]) do result[key] = value end
		if accents[name] then
			result.Accent = accents[name][mode]
			-- Tint only neutral surfaces; text and status retain their semantics.
			for _, key in ipairs({ "Canvas", "Sidebar", "Chrome", "Raised", "Input" }) do
				result[key] = result[key]:Lerp(result.Accent, mode == "Dark" and 0.025 or 0.015)
			end
		end
		result.OnAccent = env.require("contrast").foreground(result.Accent)
		return result
	end
	return M
end
