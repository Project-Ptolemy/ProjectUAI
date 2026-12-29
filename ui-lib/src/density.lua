-- A density changes spacing together with targets. Touch retains its minimum
-- target even when the user prefers compact desktop spacing.
return function(env)
	local M = { Names = { "Comfortable", "Compact", "Spacious" } }
	local presets = {
		Comfortable = { Target = 30, Pad = 16, MobilePad = 16, RowX = 0, RowY = 5, Gap = 8, SectionGap = 22 },
		Compact = { Target = 26, Pad = 12, MobilePad = 12, RowX = 0, RowY = 2, Gap = 6, SectionGap = 14 },
		Spacious = { Target = 36, Pad = 22, MobilePad = 18, RowX = 0, RowY = 8, Gap = 12, SectionGap = 30 },
	}
	function M.valid(name) return presets[name] ~= nil end
	function M.resolve(name, touch, scale)
		local preset = presets[name or "Comfortable"]
		assert(preset, "Unknown density: " .. tostring(name))
		local result = {}
		for key, value in pairs(preset) do result[key] = value end
		result.Target = math.max(preset.Target, touch and 44 or 0, math.ceil((touch and 36 or 26) * (scale or 1)))
		return result
	end
	return M
end
