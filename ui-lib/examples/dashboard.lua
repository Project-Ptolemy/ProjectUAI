-- A monitoring workspace: two-column pages, grouped tabs, a live chart, a sortable
-- table, a log, dependent settings, a finder and a profile that saves itself.
local UI = loadstring(game:HttpGet("https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"))()
local Players, RunService = game:GetService("Players"), game:GetService("RunService")
local window = UI:CreateWindow({ Id = "uai-library-dashboard", Title = "Session monitor", Finder = true })

local live = window:Tab({ Id = "live", Title = "Live", Group = "Monitor" })
local people = window:Tab({ Id = "people", Title = "Players", Group = "Monitor" })
local alerts = window:Tab({ Id = "alerts", Title = "Alerts", Group = "Setup" })

local summary = live:Section({ Title = "Now" })
local stats = summary:Stats({ Id = "stats", Items = {
	{ Id = "fps", Text = "Frame rate" },
	{ Id = "players", Text = "Players" },
	{ Id = "uptime", Text = "Watching for", Value = "0 min" },
	{ Id = "warnings", Text = "Warnings", Value = 0 },
} })
local performance = live:Section({ Title = "Performance", Column = "Left" })
local rate = performance:Chart({ Id = "rate", Text = "Frame rate", Min = 0, Suffix = " fps", Capacity = 40 })
local online = performance:Chart({ Id = "online", Text = "Players online", Style = "Bars", Capacity = 20 })
local log
local activity = live:Section({ Title = "Activity", Column = "Right", Action = { Text = "Copy log", Callback = function()
	local ok, why = log:Copy()
	window:Notify({ Title = ok and "Log copied" or "Could not copy", Content = why or "", Kind = ok and "Success" or "Warning" })
end } })
log = activity:Log({ Id = "log", Text = "Events", Lines = 6, MaxLines = 100 })
activity:Button({ Id = "clear", Text = "Clear the log", ActionText = "Clear", Style = "Danger",
	Confirm = { Content = "Its lines cannot be brought back.", ConfirmText = "Clear" }, Callback = function() log:Clear() end })

local roster = people:Section({ Title = "In this server" })
local list = roster:Table({
	Id = "roster", Text = "Players", Searchable = true, PageSize = 6, EmptyText = "No players match",
	Columns = {
		{ Id = "name", Text = "Name", Width = 2 },
		{ Id = "team", Text = "Team", Width = 1.4, Optional = true },
		{ Id = "age", Text = "Account age", Width = 1.3, Format = function(days) return days .. " days" end },
	},
	Sort = { Column = "name" },
	Actions = {
		{ Text = "Note in the log", Callback = function(_, row) log:Write(row.name .. " was noted") end },
		{ Text = "Copy user Id", Callback = function(id)
			if setclipboard then setclipboard(id) else window:Notify({ Title = "User Id", Content = id, Duration = 0 }) end
		end },
	},
})

local rules = alerts:Section({ Title = "Frame rate" })
rules:Toggle({ Id = "warn", Text = "Warn when it leaves the range", Default = true })
rules:RangeSlider({ Id = "range", Text = "Expected range", Min = 0, Max = 240, Step = 5, Default = { 45, 240 }, MinGap = 10, Suffix = " fps", DependsOn = "warn" })
rules:Segmented({ Id = "channel", Text = "Tell me with", Options = { "Log", "Notification" }, Default = "Log", DependsOn = "warn" })
rules:Slider({ Id = "duration", Text = "Keep it visible", Min = 2, Max = 20, Default = 5, Suffix = " s",
	DependsOn = { Id = "channel", Value = "Notification" } })
rules:Keybind({ Id = "warn-key", Text = "Warnings on or off", Default = Enum.KeyCode.J, Toggles = "warn" })

local function refresh()
	local rows = {}
	for index, player in ipairs(Players:GetPlayers()) do
		rows[index] = { Id = tostring(player.UserId), name = player.DisplayName, team = player.Team and player.Team.Name or "None", age = player.AccountAge or 0 }
	end
	list:SetRows(rows)
	people:SetBadge(#rows)
	stats:SetStat("players", #rows)
	online:Push(#rows)
end
local refreshSoon = window:Debounce(0.1, refresh)
window:Give(Players.PlayerAdded:Connect(function(player) log:Write(player.DisplayName .. " joined", "Success"); refreshSoon() end))
window:Give(Players.PlayerRemoving:Connect(function(player) log:Write(player.DisplayName .. " left", "Info"); refreshSoon() end))

local started, frames, elapsed, outside, warnings = os.clock(), 0, 0, false, 0
window:Give(RunService.Heartbeat:Connect(function(seconds)
	frames, elapsed = frames + 1, elapsed + seconds
	if elapsed < 1 then return end
	local fps = math.floor(frames / elapsed + 0.5)
	frames, elapsed = 0, 0
	rate:Push(fps)
	stats:SetStat("fps", fps)
	stats:SetStat("uptime", math.floor((os.clock() - started) / 60) .. " min")
	local low, high = window:Get("range"):Get()
	local now = window:Get("warn"):Get() and (fps < low or fps > high)
	if now and not outside then
		warnings = warnings + 1
		stats:SetStat("warnings", warnings, "Last at " .. fps .. " fps", "Warning")
		local text = "Frame rate is " .. fps .. " fps"
		if window:Get("channel"):Get() == "Log" then log:Write(text, "Warning")
		else window:Notify({ Title = text, Kind = "Warning", Duration = window:Get("duration"):Get() }) end
	end
	outside = now
end))

window:KeybindList()
log:Write("Monitoring started")
refresh()
-- Restores the last settings, then keeps them saved. Hosts without files still run.
window:AutoSave("default")
return window
