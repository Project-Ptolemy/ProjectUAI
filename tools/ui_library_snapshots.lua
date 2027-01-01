-- Export the public showcase for offline visual inspection after manual review.
-- luajit tools/ui_library_snapshots.lua [output directory]
-- node test/render_mobile.js <output directory>
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local directory = arg[1] or "refer/ui-library-review"
local function read(path)
	local file = assert(io.open(path, "rb"))
	local source = file:read("*a"); file:close(); return source
end
local library, example = read("dist/uai-ui.lua"), read("ui-lib/examples/showcase.lua")
-- Advance widths of ASCII 32-126 in Inter, per thousand units, so the preview
-- measures labels in the face it draws. The mock's own estimate is monospace.
local advances = {}
for name, source in pairs({
	regular = "281 288 466 633 642 982 644 300 365 365 501 662 288 460 288 360 631 407 610 618 646 608 620 566 619 620 288 302 662 662 662 511 966 690 654 730 722 601 590 746 743 269 571 672 565 903 753 765 639 765 644 642 646 744 690 985 682 679 629 365 360 365 471 456 323 562 612 571 612 583 370 613 591 242 242 549 242 876 591 600 612 612 376 528 327 591 562 818 546 562 552 426 333 426 662",
	bold = "252 321 523 644 650 1004 663 326 373 373 540 673 319 465 319 379 660 423 623 636 666 629 640 576 640 640 319 329 673 673 673 543 999 728 659 737 722 605 588 749 746 277 580 703 565 922 759 769 645 773 652 650 660 736 728 1020 720 713 652 373 379 373 481 469 351 574 624 583 624 591 389 625 612 262 262 569 262 900 612 609 624 624 397 549 353 612 587 839 569 588 566 455 359 455 673",
}) do
	advances[name] = {}
	for value in source:gmatch("%d+") do advances[name][#advances[name] + 1] = tonumber(value) / 1000 end
end
local function measureText(_, text, size, font, frame)
	local face = tostring(font)
	local widths = (face:find("Bold") or face:find("Medium")) and advances.bold or advances.regular
	local mono = face:find("Code") or face:find("Mono")
	local cap, longest, lines = frame and frame.X or math.huge, 0, 0
	for line in (tostring(text) .. "\n"):gmatch("(.-)\n") do
		local current = 0
		lines = lines + 1
		for word in line:gmatch("%s*[^%s]+") do
			local width = 0
			for index = 1, #word do width = width + (mono and 0.6 or widths[word:byte(index) - 31] or 0.6) * size end
			if current > 0 and current + width > cap then lines, current = lines + 1, 0 end
			current = current + width
			while current > cap do lines, current, longest = lines + 1, current - cap, cap end
			longest = math.max(longest, current)
		end
	end
	return { X = longest, Y = lines * size * 1.2 }
end
local properties = {
	"Size", "Position", "AnchorPoint", "Visible", "AutomaticSize", "BackgroundColor3", "BackgroundTransparency",
	"ClipsDescendants", "ZIndex", "LayoutOrder", "Rotation", "Text", "TextSize", "TextColor3", "TextTransparency",
	"TextXAlignment", "TextYAlignment", "TextWrapped", "TextTruncate", "RichText", "Font", "LineHeight",
	"PlaceholderText", "PlaceholderColor3", "FillDirection", "SortOrder", "Padding", "HorizontalAlignment", "VerticalAlignment",
	"PaddingLeft", "PaddingRight", "PaddingTop", "PaddingBottom", "CornerRadius", "Color", "Thickness", "Transparency",
	"CanvasPosition", "ScrollingDirection", "ScrollBarThickness", "ScrollingEnabled",
}
local function serialize(value)
	if type(value) ~= "table" then return value end
	if value.EnumType then return value.Name end
	if value.Keypoints then
		local points = {}
		for _, point in ipairs(value.Keypoints) do points[#points + 1] = { time = point.Time, value = serialize(point.Value) } end
		return { keypoints = points }
	end
	if value.R then return { value.R, value.G, value.B } end
	if value.X and type(value.X) == "table" then return { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset } end
	if value.X then return { value.X, value.Y } end
	if value.Scale then return { value.Scale, value.Offset } end
	return tostring(value)
end
local function tree(node)
	local result = { class = node.ClassName, name = node.Name, props = {}, children = {} }
	for _, key in ipairs(properties) do
		if node.__props[key] ~= nil or node.__defaults[key] ~= nil then result.props[key] = serialize(node[key]) end
	end
	for _, child in ipairs(node:GetChildren()) do
		if child:IsA("GuiObject") or child:IsA("UIComponent") then result.children[#result.children + 1] = tree(child) end
	end
	return result
end
-- The mock leaves lists, padding and automatic heights unresolved, so a menu
-- would open beside the wrong row. Work out where its field really sits.
local function spacing(node)
	local pad, list = node:FindFirstChildOfClass("UIPadding"), node:FindFirstChildOfClass("UIListLayout")
	return pad and pad.PaddingLeft.Offset or 0, pad and pad.PaddingTop.Offset or 0, pad and pad.PaddingBottom.Offset or 0, list
end
local function rowsOf(node)
	local rows = {}
	for index, child in ipairs(node:GetChildren()) do
		if child:IsA("GuiObject") and child.Visible then rows[#rows + 1] = { node = child, order = child.LayoutOrder, index = index } end
	end
	table.sort(rows, function(a, b) if a.order == b.order then return a.index < b.index end; return a.order < b.order end)
	return rows
end
local function heightOf(node)
	if not tostring(node.AutomaticSize):find("Y") then return node.AbsoluteSize.Y end
	local _, top, bottom, list = spacing(node)
	local total, rows = 0, rowsOf(node)
	for _, row in ipairs(rows) do total = total + heightOf(row.node) end
	return top + bottom + total + (list and list.Padding.Offset * math.max(0, #rows - 1) or 0)
end
local function widthOf(node)
	if node.ClassName == "ScreenGui" then return node.AbsoluteSize.X end
	local pad = node.Parent:FindFirstChildOfClass("UIPadding")
	local inner = widthOf(node.Parent) - (pad and pad.PaddingLeft.Offset + pad.PaddingRight.Offset or 0)
	return node.Size.X.Scale * inner + node.Size.X.Offset, inner
end
local function originOf(node, V)
	if node.ClassName == "ScreenGui" then return V.new(0, 0) end
	local parent = node.Parent
	local origin = originOf(parent, V)
	local left, top, _, list = spacing(parent)
	if list and list.FillDirection.Name ~= "Horizontal" then
		local y = top
		for _, row in ipairs(rowsOf(parent)) do
			if row.node == node then break end
			y = y + heightOf(row.node) + list.Padding.Offset
		end
		return V.new(origin.X + left, origin.Y + y)
	end
	local width, inner = widthOf(node)
	return V.new(origin.X + left + node.Position.X.Scale * inner + node.Position.X.Offset - node.AnchorPoint.X * width,
		origin.Y + top + node.AbsolutePosition.Y - parent.AbsolutePosition.Y)
end
for _, viewport in ipairs({ { 1280, 800, false }, { 390, 844, true }, { 844, 390, true }, { 320, 568, true }, { 667, 375, true }, { 820, 1180, true } }) do
	local h = envMock.new()
	h.services.TextService.GetTextSize = measureText
	h.services.UserInputService.TouchEnabled = viewport[3]
	h.setViewport(viewport[1], viewport[2])
	h.game.HttpGet = function() return library end
	local window = assert(h.sandbox.loadstring(example, "showcase"))()
	local prefix = (viewport[3] and "mobile-" or "desktop-") .. viewport[1] .. "x" .. viewport[2]
	local function snapshot(name, keyboard, revealName)
		h.settle(0.3)
		local file = assert(io.open(directory .. "/" .. prefix .. "-" .. name .. ".json", "wb"))
		file:write(h.json.encode({ name = name, engine = "LuaJIT", width = viewport[1], height = viewport[2],
			keyboard = keyboard or 0, revealName = revealName, root = tree(window.ScreenGui) }))
		file:close()
		print("snapshot " .. prefix .. "-" .. name)
	end
	snapshot("overview")
	for _, palette in ipairs({ "Neutral", "Ocean", "Forest", "Rose" }) do
		window:SetAppearance({ Palette = palette, Accent = false, Colors = {}, TabHeader = "Simple" })
		snapshot("palette-" .. palette:lower())
	end
	window:SetAppearance({ Palette = "Neutral", Contrast = "High", Density = "Compact", Shape = "Square", Typography = "System" })
	snapshot("high-contrast-compact")
	window:SetAppearance({ Contrast = "Standard", Density = "Spacious", Shape = "Soft", Typography = "Mono" })
	snapshot("spacious-mono")
	window:ResetAppearance()
	window:SelectTab("controls"); snapshot("controls")
	local field = window:Get("mode")._inputs[1]
	field.AbsolutePosition = originOf(field, h.dt.Vector2)
	window:Get("mode"):Open(); snapshot("dropdown"); window:_CloseOverlay()
	field.__props.AbsolutePosition = nil
	window:Get("highlight"):Open(); snapshot("color"); window:_CloseOverlay()
	window:SelectTab("preferences"); snapshot("preferences")
	window:SetAppearance({ Colors = { Canvas = h.dt.Color3.fromRGB(19, 28, 34), Surface = h.dt.Color3.fromRGB(26, 38, 46) }, Accent = h.dt.Color3.fromRGB(122, 205, 191), CornerRadius = 4 })
	snapshot("custom-appearance"); window:ResetAppearance()
	window:SelectTab("overview"); window:SetTheme("Light"); snapshot("light"); window:SetTheme("Dark")
	window:Dialog({ Title = "Reset session?", Content = "Your selection and progress will return to their defaults.", Buttons = {
		{ Text = "Cancel" }, { Text = "Reset", Style = "Danger" },
	} }); snapshot("dialog"); window:_CloseOverlay()
	for index = 1, 3 do window:Notify({ Title = "Workspace updated", Content = "Your selection is ready. Changes are available for this session.", Kind = "Success", Duration = 0 }) end
	snapshot("notifications")
	while #window._toasts > 0 do window._toasts[1]:Close() end
	window:Minimize(); snapshot("minimized"); window:Show()
	window:SetTheme("Light"); window:Minimize(); snapshot("minimized-light"); window:Show(); window:SetTheme("Dark")
	window:SetTextScale(1.5); window:Minimize(); snapshot("minimized-large-text"); window:Show(); window:SetTextScale(1)
	window:SelectTab("overview"); window:SetTextScale(1.5); snapshot("large-text"); window:SetTextScale(1)
	if not viewport[3] then
		for _, size in ipairs({ { 300, 260 }, { 420, 420 }, { 560, 360 }, { 1000, 640 } }) do
			window:SetSize(size[1], size[2]); snapshot("sized-" .. size[1] .. "x" .. size[2])
		end
		window:ResetSize()
	end
	if viewport[3] then
		local keyboard = math.floor(viewport[2] * 0.42)
		h.services.UserInputService.OnScreenKeyboardVisible = true
		h.services.UserInputService.OnScreenKeyboardSize = h.dt.Vector2.new(viewport[1], keyboard)
		h.services.UserInputService.OnScreenKeyboardPosition = h.dt.Vector2.new(0, viewport[2] - keyboard)
		window:_Layout(); snapshot("keyboard", keyboard)
	end
	window:Destroy()
	h.services.UserInputService.OnScreenKeyboardVisible = false
	window = assert(h.sandbox.loadstring(read("ui-lib/examples/starter.lua"), "starter"))(); snapshot("starter"); window:Destroy()
	window = assert(h.sandbox.loadstring(read("ui-lib/examples/forms.lua"), "forms"))(); snapshot("forms"); window:Destroy()
	window = assert(h.sandbox.loadstring(read("ui-lib/examples/workspace.lua"), "workspace"))()
	snapshot("workspace-list")
	window:Get("tasks"):Set("lighting")
	-- The mock does not resolve list positions/AutomaticSize. Let Chromium reveal
	-- the same target after its approximate layout, without claiming native input QA.
	window:Reveal("preview"); snapshot("workspace-readout", nil, "Control_preview")
	window:Reveal("actions"); snapshot("workspace-actions", nil, "Control_actions")
	window:SetAppearance({ Density = "Compact", Typography = "Mono", TextScale = 1.5 })
	window:Reveal("actions"); snapshot("workspace-large-text", nil, "Control_actions")
	window:Destroy()
	window = assert(h.sandbox.loadstring(read("ui-lib/examples/editor.lua"), "editor"))()
	local code, output = window:Get("code"), window:Get("output")
	snapshot("editor-write")
	output:Write("Mara carries 4"); output:Write("Theo carries 2"); output:Write("Together: 6"); output:Write("Finished", "Success")
	code:MarkLine(6, "attempt to index nil with 'FindFirstChild'"); snapshot("editor-marked")
	window:SetTheme("Light"); snapshot("editor-write-light"); window:SetTheme("Dark")
	window:SelectTab("aim"); snapshot("editor-aim")
	window:SetTextScale(1.5); snapshot("editor-aim-large-text"); window:SelectTab("write"); snapshot("editor-large-text"); window:SetTextScale(1)
	window:Destroy()
	-- Mock services are plain records without children, so the example gets folders.
	local getService = h.sandbox.game.GetService
	h.sandbox.game.GetService = function(self, service)
		if not debug.getinfo(2, "S").source:find("explorer") then return getService(self, service) end
		local folder = h.sandbox.Instance.new("Folder"); folder.Name = service
		return folder
	end
	window = assert(h.sandbox.loadstring(read("ui-lib/examples/explorer.lua"), "explorer"))()
	h.sandbox.game.GetService = getService
	local tree = window:Get("tree")
	tree:SetItems({
		{ Id = "w", Text = "Workspace", Detail = "Workspace", Children = {
			{ Id = "b", Text = "Baseplate", Detail = "Part" },
			{ Id = "m", Text = "Market", Detail = "Model", Children = { { Id = "s", Text = "Stall", Detail = "Model", Children = { { Id = "r", Text = "Roof", Detail = "MeshPart" }, { Id = "c", Text = "Counter with a long descriptive name", Detail = "UnionOperation" } } }, { Id = "l", Text = "Lamp", Detail = "Model", Children = true } } },
			{ Id = "t", Text = "Terrain", Detail = "Terrain" } } },
		{ Id = "p", Text = "Players", Detail = "Players", Children = true }, { Id = "g", Text = "Lighting", Detail = "Lighting", Children = true },
	}):Expand("w"):Expand("m"):Expand("s"):Set("r", true)
	snapshot("explorer"); window:SetTheme("Light"); snapshot("explorer-light"); window:SetTheme("Dark")
	tree:SetQuery("roof"); snapshot("explorer-search"); tree:SetQuery("")
	window:OpenFinder(); snapshot("explorer-finder"); window:_CloseOverlay()
	window:Destroy()
	window = assert(h.sandbox.loadstring(read("ui-lib/examples/dashboard.lua"), "dashboard"))()
	local rate, log, roster, rows = window:Get("rate"), window:Get("log"), window:Get("roster"), {}
	for index = 1, 40 do rate:Push(math.floor(58 + 9 * math.sin(index / 3) - (index == 29 and 31 or 0))) end
	for index, count in ipairs({ 8, 9, 9, 11, 12, 12, 10, 9, 13, 14, 14, 15, 13, 12 }) do window:Get("online"):Push(count) end
	log:Write("Mara joined", "Success"); log:Write("Frame rate is 27 fps", "Warning"); log:Write("Frame rate is 27 fps", "Warning")
	log:Write("Theo left", "Info"); log:Write("The teleport service did not answer, so this request will be tried again in a moment", "Danger")
	for index, name in ipairs({ "Mara", "Theo", "Ines", "Kofi", "Lena", "Oskar", "Priya", "Sam with a very long display name", "Yuki" }) do
		rows[index] = { Id = "p" .. index, name = name, team = index % 2 == 0 and "Red" or "Blue", age = index * 137 }
	end
	window:Get("stats"):SetStat("fps", 64, "Steady", "Success"):SetStat("players", 9, "2 joined"):SetStat("uptime", "18 min"):SetStat("warnings", 2, "Last at 27 fps", "Warning")
	roster:SetRows(rows):Set("p3"); window:SelectTab("people"); window:GetActiveTab():SetBadge(9)
	window:SelectTab("live"); snapshot("dashboard-live")
	window:SetTheme("Light"); snapshot("dashboard-live-light"); window:SetTheme("Dark")
	window:Reveal("log"); snapshot("dashboard-log", nil, "Control_log")
	window:SelectTab("people"); snapshot("dashboard-table")
	window:Get("channel"):Set("Notification"); window:SelectTab("alerts"); snapshot("dashboard-alerts")
	window:SetTheme("Light"); snapshot("dashboard-alerts-light"); window:SetTheme("Dark")
	window:OpenFinder(); h.byName("FinderInput", window._overlay.Root).Text = "a"; snapshot("dashboard-finder"); window:_CloseOverlay()
	window:Prompt({ Title = "Name this view", Content = "It is saved with your settings.", Placeholder = "Morning check", ConfirmText = "Save" })
	snapshot("dashboard-prompt"); window:_CloseOverlay()
	window:SetTextScale(1.5); window:SelectTab("people"); snapshot("dashboard-large-text"); window:SetTextScale(1)
	local more = h.byName("RowActions", h.byName("Row_2", roster.Frame))
	more.AbsolutePosition = originOf(more, h.dt.Vector2)
	more.Activated:Fire(); snapshot("dashboard-row-menu"); window:_CloseOverlay(); more.__props.AbsolutePosition = nil
	local saved = window:Tab({ Id = "saved", Title = "Saved", Group = "Setup" })
	saved:Section({ Title = "Target" }):PlayerDropdown({ Id = "target", Text = "Player", IncludeSelf = true })
	saved:Section({ Title = "Profiles" }):ProfileManager()
	window:SelectTab("saved")
	window:Notify({ Title = "Collecting", Content = "12 of 30", Progress = 0.4 })
	snapshot("dashboard-profiles")
	window:Destroy(); h.settle(0.3)
	assert(#h.errors() == 0 and #h.instanceState.typeErrors == 0, "Preview scenario reported a runtime/property error")
end
