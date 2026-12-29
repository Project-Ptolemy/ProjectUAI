-- Scripts written for v1.6 load the same URL, so the current bundle must accept
-- them unchanged: their calls, their saved profiles, and their open windows.
-- The fixtures are frozen output of the v1.6.0 bundle. Never regenerate them
-- from a newer one.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local passed = 0
local function check(label, value) assert(value, label); passed = passed + 1; print("ok " .. label) end
local function read(path) local file = assert(io.open(path, "rb")); local text = file:read("*a"); file:close(); return text end
local h = require("env").new()
local library = read("dist/uai-ui.lua")
h.game.HttpGet = function() return library end
local function load(source, name) return assert(h.sandbox.loadstring(source, name)) end

-- A window an older copy left on screen is replaced through its own cleanup.
local UI = load(library, "library")()
local older = { destroyed = 0 }
function older:Destroy() self.destroyed = self.destroyed + 1 end
h.sandbox._G.__PROJECT_UAI_UI_LIB_V1.Windows["uai-library-showcase"] = older

local window = load(read("test/fixtures/ui_library_v1_6_showcase.lua"), "v1.6 showcase")()
h.settle(0.3)
check("a v1.6 script runs unchanged and replaces its older window once", window.Alive and older.destroyed == 1 and UI:GetWindow("uai-library-showcase") == window)
check("its chosen palette and headings are kept", window:GetAppearance().Palette == "Graphite" and window:GetAppearance().TabHeader == "Detailed")

local section = window:Tab("Surface"):Section("Surface")
local samples = {
	Label = "Text", Button = { Text = "Text" }, Toggle = { Text = "Text" }, Checkbox = { Text = "Text" }, Slider = { Text = "Text" },
	Input = { Text = "Text" }, NumberInput = { Text = "Text" }, Dropdown = { Text = "Text", Options = { "a" }, Multi = true },
	Segmented = { Text = "Text", Options = { "a" } }, Keybind = { Text = "Text" }, ColorPicker = { Text = "Text", Alpha = 1 },
	Badge = { Text = "Text", Default = "x" }, Progress = { Text = "Text" }, Callout = { Text = "Text", Content = "x" },
	TextView = { Text = "Text" }, KeyValue = { Text = "Text", Items = {} }, ItemList = { Text = "Text", Items = {} },
	ActionGroup = { Text = "Text", Actions = { { Id = "a", Text = "A", Callback = function() end } } }, Divider = {},
}
local targets = { UI = UI, Window = window, Tab = window.Tabs[1], Section = section, Token = window.Theme }
for name, options in pairs(samples) do targets[name] = section[name](section, options) end
local missing, entries, offered = {}, 0, UI:GetAppearanceOptions()
for line in read("test/fixtures/ui_library_v1_6_api.txt"):gmatch("[^\r\n]+") do
	entries = entries + 1
	local list, choice = line:match("^Option%.([^=]+)=(.+)$")
	local found = false
	if list then
		for _, value in ipairs(offered[list] or {}) do found = found or tostring(value) == choice end
		-- Holiday palettes are gone, but a script that names one must still run.
		if not found and list == "Palette" then found = UI:GetPalette(choice, "Dark") ~= nil end
	else
		local kind, name = line:match("^(%w+)%.(%w+)$")
		found = kind ~= nil and targets[kind] ~= nil and targets[kind][name] ~= nil
	end
	if not found then missing[#missing + 1] = line end
end
check("every v1.6 method, color token and appearance choice remains: " .. table.concat(missing, ", "), entries > 350 and #missing == 0)

local callbacks = 0
window:Get("radius"):OnChanged(function() callbacks = callbacks + 1 end)
check("a profile saved by v1.6 imports", window:ImportConfig(read("test/fixtures/ui_library_v1_6_profile.json")) == true)
local appearance = window:GetAppearance()
check("its control values are restored", window:Get("radius"):Get() == 75 and window:Get("automatic"):Get() == false and window:Get("mode"):Get() == "all"
	and window:Get("filters"):Get()[1] == "Markers" and window:Get("name"):Get() == "Old name" and window:Get("limit"):Get() == 42
	and window:Get("shortcut"):Get() == h.sandbox.Enum.KeyCode.J)
check("its appearance is restored", appearance.Palette == "Forest" and appearance.Theme == "Light" and appearance.CornerRadius == 6
	and appearance.Density == "Compact" and math.abs(appearance.TextScale - 1.1) < 1e-9)
local exported = window:ExportConfig()
check("profiles keep the version 1 format, so older copies can read them", type(exported) == "string" and h.json.decode(exported).version == 1
	and h.json.decode(exported).format == "project-uai-ui")

local sized = UI:CreateWindow({ Id = "sized", Title = "Sized", Width = 780, Height = 580 })
local width, height = sized:GetSize()
check("an explicit window size is still honored", width == 780 and height == 580)
sized:Minimize(); sized:Show(); h.settle(0.3)
check("minimize and restore return to the same place and size", sized.Visible and select(1, sized:GetSize()) == 780
	and sized.Frame.Size.X.Offset == 780 and sized.Frame.Size.Y.Offset == 580 and not sized._launcher.Visible)
local cleaned = 0
window:Give(function() cleaned = cleaned + 1 end)
UI:DestroyAll(); h.settle(0.3)
check("owned resources are released once and nothing failed", cleaned == 1 and #h.errors() == 0 and #h.instanceState.typeErrors == 0)
print("UI library v1.6 compatibility: " .. passed .. " checks passed")
