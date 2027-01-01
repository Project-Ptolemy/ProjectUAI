-- Range slider, table, chart and log.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h, UI, window, section, check, done = require("ui_library_support").new("data")
local E, V = h.sandbox.Enum, h.dt.Vector3
local uis = h.services.UserInputService
local function refused(fn) return not pcall(fn) end

-- RangeSlider ----------------------------------------------------------------
local changed, commits = {}, 0
local range = section:RangeSlider({ Id = "range", Text = "Range", Min = 0, Max = 100, Step = 5, Default = { 20, 60 }, MinGap = 10, Suffix = " m",
	Callback = function(low, high) changed = { low, high } end, OnCommit = function() commits = commits + 1 end })
local hit, track = h.byName("RangeSlider", range.Frame), h.byName("Track", range.Frame)
local function at(share, kind) return { UserInputType = kind or E.UserInputType.MouseButton1, UserInputState = E.UserInputState.Begin,
	Position = V.new(track.AbsolutePosition.X + track.AbsoluteSize.X * share, track.AbsolutePosition.Y, 0) } end
local function drag(from, to)
	local input = at(from); hit.InputBegan:Fire(input)
	uis.InputChanged:Fire(at(to, E.UserInputType.MouseMovement)); uis.InputEnded:Fire(input)
end
local function is(low, high) local a, b = range:Get(); return a == low and b == high end
check("both bounds are returned and shown", is(20, 60) and h.byName("Readout", range.Frame).Text == "20 – 60 m")
drag(0.25, 0.1)
check("the nearer thumb moves and commits once", is(10, 60) and changed[1] == 10 and changed[2] == 60 and commits == 1)
drag(0.9, 0)
check("thumbs never cross or break the gap", is(10, 20))
hit.InputBegan:Fire({ KeyCode = E.KeyCode.Right, UserInputType = E.UserInputType.Keyboard })
hit.InputBegan:Fire({ KeyCode = E.KeyCode.Return, UserInputType = E.UserInputType.Keyboard })
hit.InputBegan:Fire({ KeyCode = E.KeyCode.Home, UserInputType = E.UserInputType.Keyboard })
check("keys move one thumb and switch between them", is(0, 25))
check("invalid ranges are refused", refused(function() range:SetRange(60, 20) end) and refused(function() range:SetRange(20, 25) end) and refused(function() range:Set(5) end) and is(0, 25))
range:SetRange(33, 71)
check("bounds follow the step", is(35, 70))
local saved = window:ExportConfig()
range:Reset()
check("reset and profiles keep both bounds", is(20, 60) and window:ImportConfig(saved) == true and is(35, 70) and window:GetValues().range.High == 70)

-- Table ----------------------------------------------------------------------
local rows = {}
for index = 1, 23 do rows[index] = { Id = "r" .. index, name = "Item " .. index, size = index % 7, ready = index % 2 == 0 } end
rows[5].size = nil
local picked
local grid = section:Table({ Id = "grid", Text = "Grid", Searchable = true, PageSize = 5, Rows = rows, Callback = function(id) picked = id end, Columns = {
	{ Id = "name", Text = "Name", Width = 2 }, { Id = "size", Text = "Size", Format = function(value) return value .. " kg" end }, { Id = "ready", Text = "Ready", Optional = true } } })
local function cell(row, column) return h.byName("Cell_" .. column, h.byName("Row_" .. row, grid.Frame)) end
check("rows show in order with formatted cells", cell(1, "name").Text == "Item 1" and cell(1, "size").Text == "1 kg" and cell(5, "size").Text == "")
check("number columns align right", cell(1, "size").TextXAlignment == E.TextXAlignment.Right and cell(1, "name").TextXAlignment == E.TextXAlignment.Left)
local head = h.byName("Column_size", grid.Frame)
head.Activated:Fire()
check("a heading sorts by value, ties in order", cell(1, "name").Text == "Item 7" and cell(2, "name").Text == "Item 14")
head.Activated:Fire()
check("pressing it again reverses", cell(1, "name").Text == "Item 6" and select(2, grid:GetSort()) == true)
grid:SetPage(5)
check("rows without a value stay last", cell(3, "name").Text == "Item 5" and not h.byName("Row_4", grid.Frame).Visible)
grid:SetSort(nil):SetQuery("item 2")
check("search filters and returns to the first page", select(3, grid:GetPage()) == 5 and cell(2, "name").Text == "Item 20")
h.byName("Row_2", grid.Frame).Activated:Fire()
check("pressing a row selects it", picked == "r20" and grid:Get() == "r20")
grid:SetQuery("")
local node = h.byName("Row_1", grid.Frame)
grid:SetCell("r1", "name", "Renamed")
check("one cell updates in place", cell(1, "name").Text == "Renamed" and h.byName("Row_1", grid.Frame) == node and grid:GetRows()[1].name == "Renamed")
check("bad rows leave the table as it was", refused(function() grid:SetRows({ { Id = "a", nope = 1 } }) end) and refused(function() grid:SetRows({ { Id = "a" }, { Id = "a" } }) end)
	and refused(function() grid:SetCell("r1", "name", {}) end) and #grid:GetRows() == 23)
grid:SetRows({ { Id = "z", name = "Only" } })
check("replacing rows drops a missing selection quietly", grid:Get() == "" and picked == "r20" and cell(1, "name").Text == "Only" and not h.byName("ListPages", grid.Frame).Visible)
grid:SetRows({})
check("an empty table says so", h.byName("PageStatus", grid.Frame).Text == "No rows" and not h.byName("Next", grid.Frame).Visible)
local searchBox = h.byName("TableSearch", grid.Frame)
check("a wide table searches beside its title", searchBox.Position.Y.Offset < 0 and searchBox.Position.X.Offset > 0 and h.byName("TableHead", grid.Frame).Position.Y.Offset == 0)
window:SetSize(300, 400)
check("a narrow one gives search its own line", searchBox.Position.Y.Offset == 0 and h.byName("TableHead", grid.Frame).Position.Y.Offset > 0)
check("optional columns step aside when space is short", not h.byName("Column_ready", grid.Frame).Visible and h.byName("Column_name", grid.Frame).Visible)
window:ResetSize()
check("transient tables stay out of profiles", not window:ExportConfig():find('"grid"', 1, true))

-- Chart ----------------------------------------------------------------------
local chart = section:Chart({ Id = "chart", Text = "Rate", Capacity = 5, Suffix = " fps" })
local reading = h.byName("Readout", chart.Frame)
check("an empty chart says so", reading.Text == "No data yet" and not h.byName("Point", chart.Frame).Visible)
for index = 1, 8 do chart:Push(index * 10) end
h.settle(0.1)
check("a chart keeps its newest samples", #chart:Get() == 5 and chart:Get()[1] == 40 and reading.Text == "80 fps" and h.byName("High", chart.Frame).Text == "High 80 fps")
local plot = h.byName("Plot", chart.Frame)
plot.InputChanged:Fire({ UserInputType = E.UserInputType.MouseMovement, Position = V.new(plot.AbsolutePosition.X + 1, plot.AbsolutePosition.Y, 0) })
check("pointing reads a sample", reading.Text == "40 fps" and h.byName("Cursor", chart.Frame).Visible)
plot.MouseLeave:Fire()
check("leaving returns to the newest", reading.Text == "80 fps" and not h.byName("Cursor", chart.Frame).Visible)
chart:Set({ 5, 5, 5 }); h.settle(0.1)
check("flat data still draws", h.byName("Mark_2", chart.Frame).Visible and not h.byName("Mark_3", chart.Frame).Visible)
check("bad samples are refused", refused(function() chart:Push(0 / 0) end) and refused(function() chart:Set({ 1, "x" }) end) and #chart:Get() == 3)
local bars = section:Chart({ Text = "Bars", Style = "Bars", Values = { 2, -2, 4 } })
local up, down = h.byName("Mark_1", bars.Frame), h.byName("Mark_2", bars.Frame)
check("bars measure from zero", math.abs(up.Size.Y.Offset - down.Size.Y.Offset) < 1e-6 and math.abs(up.Position.Y.Offset + up.Size.Y.Offset - down.Position.Y.Offset) < 1e-6)

-- Rotated frames are not clipped by Roblox -------------------------------------
check("sloping lines draw on a surface that clips", h.byName("Mark_1", chart.Frame).Parent.ClassName == "CanvasGroup")
local choice = section:Dropdown({ Text = "Choice", Options = { "a" } })
local arrow = h.byName("chevron", choice.Frame)
local page = window:GetActiveTab().Frame
local function moveTo(y) arrow.__props.AbsolutePosition = h.dt.Vector2.new(0, page.AbsolutePosition.Y + y); arrow:GetPropertyChangedSignal("AbsolutePosition"):Fire() end
moveTo(-6)
check("an icon crossing the page edge hides its strokes", not arrow:GetChildren()[1].Visible)
moveTo(20)
check("and shows them again inside", arrow:GetChildren()[1].Visible)
arrow.__props.AbsolutePosition = nil

-- Log ------------------------------------------------------------------------
local log = section:Log({ Id = "log", Text = "Log", MaxLines = 4, Lines = 2 })
log:Write("start"); log:Write("same"); log:Write("same"); log:Write("bad", "Danger")
h.settle(0.1)
check("repeats join into a count", #log:Get() == 3 and log:Get()[2].Count == 2 and log:GetText():find("same  ×2", 1, true) ~= nil)
for index = 1, 6 do log:Write("line " .. index) end
h.settle(0.1)
local view = h.byName("LogViewport", log.Frame)
check("the oldest lines leave first", #log:Get() == 4 and log:Get()[1].Text == "line 3")
local bottom = view.CanvasSize.Y.Offset - view.Size.Y.Offset
check("it follows the newest line", bottom > 0 and view.CanvasPosition.Y == bottom)
view.CanvasPosition = h.dt.Vector2.new(0, 0); log:Write("later"); h.settle(0.1)
check("scrolling up stops following", view.CanvasPosition.Y == 0)
log:ScrollToEnd()
check("it can follow again", view.CanvasPosition.Y > 0)
log:Write("careful", "Warning"); log:SetFilter("Warning"); h.settle(0.1)
local shown = 0
for _, child in ipairs(view:GetChildren()) do if child.Name == "Line" and child.Visible then shown = shown + 1 end end
check("a filter hides without removing", shown == 1 and #log:Get() == 4)
log:Clear(); h.settle(0.1)
check("a cleared log says so", #log:Get() == 0 and h.byName("EmptyLog", log.Frame).Visible)
local heavy = section:Log({ Text = "Heavy", MaxLines = 20 })
for index = 1, 500 do heavy:Write("burst " .. index) end
h.settle(0.1)
local labels = 0
for _, child in ipairs(h.byName("LogViewport", heavy.Frame):GetChildren()) do if child.Name == "Line" then labels = labels + 1 end end
check("a burst only builds the rows it shows", labels == 20)
for _, control in ipairs({ range, grid, chart, log }) do control:SetDisabled(true); control:SetDisabled(false); control:Destroy() end
window:SetTheme("Light"); window:SetTextScale(1.4)
done()
