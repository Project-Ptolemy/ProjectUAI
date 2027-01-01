-- Execute consumer examples against the generated library, with local downloads.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local function read(path)
	local file = assert(io.open(path, "rb")); local value = file:read("*a"); file:close(); return value
end
for _, name in ipairs({ "starter", "showcase", "forms", "profiles", "debounce", "activity", "workspace", "dashboard", "editor", "explorer" }) do
	local h = envMock.new()
	h.sandbox.game.HttpGet = function(_, url)
		assert(url == "https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua", "unexpected example download")
		return read("dist/uai-ui.lua")
	end
	if name == "explorer" then
		-- The mock's services are plain records, so a real tree of instances stands in.
		local getService = h.sandbox.game.GetService
		h.sandbox.game.GetService = function(self, service)
			if debug.getinfo(2, "S").source:find("explorer", 1, true) then
				local folder = h.sandbox.Instance.new("Folder"); folder.Name = service
				local child = h.sandbox.Instance.new("Part"); child.Name = service .. "Child"; child.Parent = folder
				return folder
			end
			return getService(self, service)
		end
	end
	local source = read("ui-lib/examples/" .. name .. ".lua")
	local window = assert(h.sandbox.loadstring(source, "@example-" .. name))()
	assert(window.Alive and h.byName("Attribution", window.ScreenGui) == nil)
	if name == "forms" then
		window:Get("batch-name"):Set("Reviewed batch", true)
		window:Get("batch-apply"):Press(); h.settle(0.1)
		assert(window:Get("batch-status"):Get() == "Applied")
	elseif name == "profiles" then
		window:Get("profile-save"):Press(); h.settle(0.1)
		assert(window:Get("profile-selected"):Get() == "default")
		window:Get("enabled"):Set(false)
		window:Get("profile-load"):Press(); h.settle(0.1)
		assert(window:Get("enabled"):Get())
	elseif name == "debounce" then
		window:Get("query"):Set("does-not-exist")
		h.settle(0.3)
		assert(#window:Get("player"):GetOptions() == 0)
	elseif name == "activity" then
		h.services.RunService.Heartbeat:Fire(2); h.settle(0.3)
		assert(tonumber(window:Get("elapsed"):Get()) >= 2)
	elseif name == "workspace" then
		window:Get("tasks"):Set("lighting")
		window:Get("actions"):Press("complete"); h.settle(0.1)
		assert(window:Get("details"):Get()[2].Value == "1")
		assert(window:Get("preview"):Get():find("interior", 1, true))
	elseif name == "explorer" then
		local tree = window:Get("tree")
		tree:Set("2"):Expand("2"); h.settle(0.1)
		assert(tree:GetItem("5").Text == "PlayersChild" and tree:GetItem("5").Parent == "2")
		assert(window:Get("details"):Get()[1].Value == "Players")
	elseif name == "editor" then
		local code, output = window:Get("code"), window:Get("output")
		window:Get("actions"):Press("run"); h.settle(0.1)
		assert(output:GetText():find("Together: 0", 1, true), output:GetText())
		code:Set("local x\nprint(x.y)")
		window:Get("actions"):Press("run"); h.settle(0.1)
		assert(code:GetMarkedLine() == 2)
	elseif name == "dashboard" then
		h.services.RunService.Heartbeat:Fire(2); h.settle(0.3)
		assert(#window:Get("rate"):Get() == 1 and window:Get("log"):GetText():find("Frame rate is", 1, true))
		window:Get("warn"):Set(false)
		assert(not window:Get("range").Visible and not window:Get("channel").Visible)
		h.settle(2)
		assert(#select(2, window:ListConfigs()) == 1)
	end
	local replacement = assert(h.sandbox.loadstring(source, "@example-rerun-" .. name))()
	assert(not window.Alive and replacement.Alive, "example rerun must replace its own window")
	replacement:Destroy(); h.settle(0.5)
	assert(#h.errors() == 0 and #h.instanceState.typeErrors == 0, "example leaked errors: " .. name)
	print("ok example " .. name .. " loads, runs, replaces and cleans up")
end
-- The guide's advanced snippets have to run as they are printed.
local h = envMock.new()
local UI = assert(h.boot("dist/uai-ui.lua"))
local guide = read("docs/UI_LIBRARY.md"):gsub("\r\n", "\n")
for index, marker in ipairs({ "section:Table({", 'Column = "Left"', 'window:AutoSave("default")', 'Id = "alerts"', "window:Ask({", "window:Prompt({", "PlayerDropdown({ Id", "ProfileManager({", "Progress = 0 })", "window:OnVisibilityChanged(function(visible)\n" }) do
	local found
	for block in guide:gmatch("```lua\n(.-)```") do if block:find(marker, 1, true) then found = block; break end end
	assert(found, "the guide no longer shows " .. marker)
	local window = UI:CreateWindow({ Id = "guide-" .. index })
	local tab = window:Tab("Guide")
	local run = assert(h.sandbox.loadstring("local window, tab, section, refresh, removeList, selected = ...\nlocal actions, items, collect, applySettings = section, { 1, 2 }, function() end, refresh\n" .. found, "@guide-" .. index))
	h.sandbox.task.spawn(run, window, tab, tab:Section("Guide"), function() end, function() end)
	h.settle(0.2); window:Destroy(); h.settle(0.2)
	assert(#h.errors() == 0 and #h.instanceState.typeErrors == 0, "guide snippet failed: " .. marker)
end
print("ok advanced guide snippets run as printed")
