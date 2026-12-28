-- Which build to run, asked before anything else loads.
--
-- The published loader carries the released client. The beta branch carries the one
-- being tested. This card offers both, remembers the last answer, and starts it by
-- itself so a loader in an autoexec folder never waits for someone. Like ui/boot it
-- uses no theme, config or controls: none of them may load for a build not chosen.
return function(env)
	local M = {
		BETA_URL = "https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/beta/dist/uai.lua",
		SECONDS = 10,
	}
	local FILE = "UAI/channel.txt"
	local COLOR = {
		surface = Color3.fromRGB(35, 35, 33), raised = Color3.fromRGB(45, 45, 42),
		border = Color3.fromRGB(75, 74, 69), text = Color3.fromRGB(245, 244, 238),
		dim = Color3.fromRGB(179, 177, 167), accent = Color3.fromRGB(220, 126, 91),
	}
	local CHOICES = {
		{ id = "stable", name = "Main", detail = "The released version" },
		{ id = "beta", name = "Beta", detail = "The next version, for testing" },
	}

	function M.valid(value)
		value = type(value) == "string" and value:lower():match("^%s*(%a+)%s*$") or nil
		if value == "main" then value = "stable" end
		return (value == "stable" or value == "beta") and value or nil
	end
	function M.remembered()
		if type(isfile) ~= "function" or type(readfile) ~= "function" then return nil end
		local ok, value = pcall(function() return isfile(FILE) and readfile(FILE) or nil end)
		return ok and M.valid(value) or nil
	end
	function M.remember(choice)
		if type(writefile) ~= "function" then return end
		pcall(function()
			if type(isfolder) == "function" and type(makefolder) == "function" and not isfolder("UAI") then makefolder("UAI") end
			writefile(FILE, choice)
		end)
	end

	local function corner(instance, radius)
		Instance.new("UICorner", instance).CornerRadius = UDim.new(0, radius)
	end
	local function outline(instance, color)
		local stroke = Instance.new("UIStroke", instance)
		stroke.Color, stroke.Thickness = color, 1
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	end
	local function label(parent, name, value, size, color, font)
		local item = Instance.new("TextLabel", parent)
		item.Name, item.Text = name, value
		item.BackgroundTransparency, item.BorderSizePixel = 1, 0
		item.TextColor3, item.TextSize, item.Font = color, size, font
		item.TextXAlignment, item.TextYAlignment = Enum.TextXAlignment.Left, Enum.TextYAlignment.Center
		item.TextWrapped = true
		return item
	end

	-- Shows the card and yields until there is an answer. Closing the card from
	-- outside counts as the remembered answer, so the caller always gets one.
	function M.ask()
		local preferred = M.remembered() or "stable"
		local container = env.require("ui/boot").container()
		if not container then return preferred end
		-- Running the loader twice must not start two clients.
		if container:FindFirstChild("UAI_Channel") then return nil end
		local screen = Instance.new("ScreenGui")
		screen.Name, screen.ResetOnSpawn = "UAI_Channel", false
		screen.DisplayOrder = 2147481000
		screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		pcall(function() screen.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
		screen.Parent = container

		local card = Instance.new("Frame", screen)
		card.Name, card.BorderSizePixel = "ChannelCard", 0
		card.BackgroundColor3, card.Active = COLOR.surface, true
		card.AnchorPoint, card.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		card.Size = UDim2.new(1, -24, 0, 194)
		Instance.new("UISizeConstraint", card).MaxSize = Vector2.new(384, 194)
		corner(card, 16); outline(card, COLOR.border)
		local mark = Instance.new("Frame", card)
		mark.Name, mark.BackgroundTransparency = "ChannelBrand", 1
		mark.Size, mark.Position = UDim2.fromOffset(26, 26), UDim2.fromOffset(18, 17)
		pcall(function() env.require("ui/brand").draw(mark, 26) end)
		local title = label(card, "ChannelTitle", "Which version do you want?", 16, COLOR.text, Enum.Font.GothamBold)
		title.Position, title.Size = UDim2.fromOffset(54, 16), UDim2.new(1, -72, 0, 28)
		local note = label(card, "ChannelNote", "", 12, COLOR.dim, Enum.Font.Gotham)
		note.Position, note.Size = UDim2.fromOffset(18, 152), UDim2.new(1, -36, 0, 28)

		local answer
		local connections = {}
		for index, choice in ipairs(CHOICES) do
			local button = Instance.new("TextButton", card)
			button.Name, button.Text = "Channel_" .. choice.id, ""
			button.AutoButtonColor, button.Selectable, button.BorderSizePixel = true, true, 0
			button.BackgroundColor3 = COLOR.raised
			button.Position = index == 1 and UDim2.fromOffset(18, 58) or UDim2.new(0.5, 5, 0, 58)
			button.Size = UDim2.new(0.5, -23, 0, 84)
			corner(button, 12)
			outline(button, choice.id == preferred and COLOR.accent or COLOR.border)
			local name = label(button, "Name", choice.name, 15, COLOR.text, Enum.Font.GothamBold)
			name.Position, name.Size = UDim2.fromOffset(14, 12), UDim2.new(1, -28, 0, 20)
			local detail = label(button, "Detail", choice.detail, 12, COLOR.dim, Enum.Font.Gotham)
			detail.Position, detail.Size = UDim2.fromOffset(14, 34), UDim2.new(1, -28, 0, 36)
			detail.TextYAlignment = Enum.TextYAlignment.Top
			connections[#connections + 1] = button.Activated:Connect(function() answer = answer or choice.id end)
		end

		local names = { stable = "Main", beta = "Beta" }
		local elapsed = 0
		while not answer and screen.Parent do
			local left = math.ceil(M.SECONDS - elapsed)
			if left <= 0 then break end
			note.Text = string.format("%s starts in %d second%s.", names[preferred], left, left == 1 and "" or "s")
			elapsed = elapsed + (tonumber(task.wait(0.1)) or 0.1)
		end
		for _, connection in ipairs(connections) do connection:Disconnect() end
		-- Only a real choice is worth remembering; running out of time is not one.
		if answer then M.remember(answer) end
		answer = answer or preferred
		if answer == "beta" and screen.Parent then
			note.Text = "Downloading Beta…"
			task.wait()
		end
		return answer, function() pcall(function() screen:Destroy() end) end
	end

	-- The beta build as a function, or nil and why it cannot be run.
	function M.fetch()
		local ok, source = pcall(function() return game:HttpGet(M.BETA_URL) end)
		if not ok or type(source) ~= "string" then return nil, "could not be downloaded" end
		-- An error page or a cut-off download must not reach loadstring.
		if source:sub(1, 15) ~= "-- Project UAI " or not source:find("__UAI_BUILD", 1, true) then
			return nil, "did not download completely"
		end
		local run, problem = loadstring(source, "=UAI beta")
		if type(run) ~= "function" then return nil, "could not be read: " .. tostring(problem) end
		return run
	end

	return M
end
