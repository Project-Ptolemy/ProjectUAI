-- Holiday palettes and the calendar switch were removed after v1.6. Scripts and
-- profiles that used them must still load, and no date may change a window.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local passed = 0
local function check(label, value) assert(value, label); passed = passed + 1; print("ok " .. label) end
local h = require("env").new()
local reads = 0
local date = { Year = 2026, Month = 12, Day = 31, Hour = 23, Minute = 59, Second = 0 }
h.sandbox.DateTime.now = function() return { UnixTimestamp = 1767225600, ToLocalTime = function() reads = reads + 1; return date end } end
local UI = assert(h.boot("dist/uai-ui.lua"))
local names = { "Halloween", "Christmas", "NewYear", "Valentine", "EarthDay", "Pride", "Peace" }

local window = UI:CreateWindow({ Id = "retired", Palette = "Ocean", SeasonalTheme = true, ReducedMotion = true })
window:Tab("Main"):Section("Main"):Toggle({ Id = "enabled" })
local canvas = window.Theme.Canvas
for _, day in ipairs({ { 1, 1 }, { 2, 14 }, { 4, 22 }, { 6, 15 }, { 9, 21 }, { 10, 31 }, { 12, 25 } }) do
	date = { Year = 2027, Month = day[1], Day = day[2], Hour = 12, Minute = 0, Second = 0 }
	h.settle(61)
end
check("a window keeps its palette on every holiday and never reads the calendar", window.Theme.Canvas == canvas
	and window:GetActivePalette() == "Ocean" and reads == 0)
local offered = table.concat(UI:GetAppearanceOptions().Palette, ",")
check("holiday palettes are no longer offered", offered == "Neutral,Graphite,Ocean,Forest,Rose")

local neutral = UI:GetPalette("Neutral", "Dark")
for _, name in ipairs(names) do
	window:SetAppearance({ Palette = name, SeasonalTheme = false })
	check(name .. " still loads, as Neutral", window:GetAppearance().Palette == "Neutral" and window.Theme.Canvas == neutral.Canvas
		and UI:GetPalette(name, "Dark").Accent == neutral.Accent)
end
check("the old switch is not reported back", window:GetAppearance().SeasonalTheme == nil)
check("invalid values are still rejected", not pcall(window.SetAppearance, window, { SeasonalTheme = "yes" })
	and not pcall(window.SetAppearance, window, { Palette = "Easter" }))

window:SetAppearance({ Palette = "Rose" })
local profile = h.json.decode(window:ExportConfig())
check("new profiles leave the switch out", profile.appearance.seasonalTheme == nil and profile.appearance.palette == "Rose")
profile.appearance.palette, profile.appearance.seasonalTheme, profile.values.enabled.value = "Christmas", true, true
check("a profile saved with a holiday palette imports", window:ImportConfig(h.json.encode(profile)) == true
	and window:Get("enabled"):Get() == true and window:GetAppearance().Palette == "Neutral")
UI:DestroyAll(); h.settle(0.3)
check("nothing failed", #h.errors() == 0 and #h.instanceState.typeErrors == 0)
print("UI library retired seasons: " .. passed .. " checks passed")
