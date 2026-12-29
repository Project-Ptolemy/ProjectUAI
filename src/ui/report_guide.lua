-- The "Found a bug?" picture on the report window, and the short video behind it.
--
-- The picture is embedded like the icons. The video is downloaded once, when somebody
-- asks for it, and both reach Roblox through getcustomasset. A host without that, or
-- one that cannot play the file, loses nothing: the steps are written out below.
return function(env)
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local fsx = env.require("runtime/fsx")
	local log = env.require("runtime/log")
	local theme = env.require("ui/theme")
	local icons = env.require("ui/icons")
	local P = env.require("ui/primitives")
	local M = {}
	M.URL = "https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/assets/report-guide.webm"
	-- The exact size catches a cut-off download, and a transport that mangled the bytes.
	-- A new cut of the video needs a new size and a new local name.
	M.SIZE = 1375161
	local PATH, LOAD_MS = "media/report-guide-1.webm", 10000

	local function whole(bytes) return type(bytes) == "string" and #bytes == M.SIZE and bytes:sub(1, 4) == "\26\69\223\163" end

	-- Returns the content id, or nil and a reason a person can read.
	local function video()
		if not whole(fsx.read(PATH)) then
			local res, err = env.require("net/http").send({ url = M.URL, method = "GET", identity = "browser", tag = "report-guide", timeout = 60000, attempts = 2 })
			if not res or res.status ~= 200 or not whole(res.body) then
				log.warn("report", "could not download the guide video", err or res and "HTTP " .. tostring(res.status) .. ", " .. #tostring(res.body or "") .. " bytes")
				return nil, "Could not download the video. The steps are written below."
			end
			if not fsx.write(PATH, res.body) then return nil, "Could not save the video. The steps are written below." end
		end
		local ok, asset = pcall(caps.fn.customasset, (fsx.resolve(PATH)))
		if not ok or type(asset) ~= "string" or asset == "" then return nil, "This executor cannot open the video. The steps are written below." end
		return asset
	end

	-- props.say shows a sentence in the window. Returns nil when pictures are unavailable.
	function M.add(parent, props)
		local image = icons.image("reportGuide")
		if not image then return nil end
		local alive, player, busy = true, nil, false
		local holder = P.column(parent, { name = "ReportGuide", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm, layoutOrder = props.layoutOrder })
		local screen = P.frame(holder, { name = "ReportGuideScreen", size = UDim2.new(1, 0, 0, 0), bg = theme.color.surfaceRaised, layoutOrder = 1 })
		screen.ClipsDescendants = true
		-- Height follows the width the window gives it.
		local function fit()
			local height = math.floor(screen.AbsoluteSize.X * 9 / 16 + 0.5)
			if screen.Size.Y.Offset ~= height then screen.Size = UDim2.new(1, 0, 0, height) end
		end
		screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
		Instance.new("UICorner", screen).CornerRadius = UDim.new(0, theme.radius.lg)
		local picture = Instance.new("ImageLabel", screen)
		picture.Name, picture.Image, picture.BackgroundTransparency, picture.Size = "ReportGuidePicture", image, 1, UDim2.fromScale(1, 1)
		Instance.new("UICorner", picture).CornerRadius = UDim.new(0, theme.radius.lg)

		local button
		local function stop()
			if player then player:Destroy(); player = nil end
			if alive then picture.Visible = true; button.setText("Watch the video") end
		end
		local function play()
			local asset, why = video()
			if not alive then return end
			if not asset then return why end
			local made, err = pcall(function()
				player = Instance.new("VideoFrame", screen)
				player.Name, player.BackgroundTransparency, player.Size = "ReportGuideVideo", 1, UDim2.fromScale(1, 1)
				Instance.new("UICorner", player).CornerRadius = UDim.new(0, theme.radius.lg)
				player.Looped, player.Volume, player.Video = false, 0.5, asset
				player.Ended:Connect(stop)
			end)
			local started = clock.ms()
			while made and alive and player and not player.IsLoaded and clock.since(started) < LOAD_MS do clock.wait(0.1) end
			if not alive then return end
			if not made or not player.IsLoaded then
				log.warn("report", "the guide video did not load", err)
				return "This executor cannot play the video. The steps are written below."
			end
			picture.Visible = false
			player:Play()
			button.setText("Stop video")
		end
		button = P.button(holder, { name = "ReportGuidePlay", text = "Watch the video", variant = "secondary", size = "sm", layoutOrder = 2,
			onClick = function()
				if busy then return end
				if player then stop(); return end
				busy = true; button.setText("Loading video"); button.setEnabled(false)
				local called, problem = pcall(play)
				busy = false
				if not alive then return end
				button.setEnabled(true)
				if not called then log.warn("report", "the guide video failed", problem); problem = "The video could not be played. The steps are written below." end
				if problem then stop(); props.say(problem) end
			end })
		holder.Destroying:Connect(function() alive, player = false, nil end)
		return holder
	end

	return M
end
