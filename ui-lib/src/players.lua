-- A dropdown of the players in this server that keeps itself current. Its value
-- is a UserId, which stays the same when a player changes their display name.
return function(env)
	local C = env.require("core")
	local M = {}
	function M.PlayerDropdown(section, options)
		options = C.copy(options)
		local filter = options.Filter
		assert(filter == nil or type(filter) == "function", "PlayerDropdown Filter must be a function")
		assert(options.IncludeSelf == nil or type(options.IncludeSelf) == "boolean", "PlayerDropdown IncludeSelf must be a boolean")
		local players = env.services.Players
		local function listed()
			local result = {}
			for _, player in ipairs(players:GetPlayers()) do
				local keep = options.IncludeSelf == true or player ~= players.LocalPlayer
				if keep and filter then
					local ok, wanted = pcall(filter, player)
					if not ok then warn("UI LIB PlayerDropdown: " .. tostring(wanted)) end
					keep = ok and wanted == true
				end
				if keep then result[#result + 1] = player end
			end
			table.sort(result, function(a, b)
				local x, y = C.lower(a.DisplayName), C.lower(b.DisplayName)
				if x == y then return a.UserId < b.UserId end
				return x < y
			end)
			return result
		end
		local function choices()
			local result, signature = {}, {}
			for index, player in ipairs(listed()) do
				-- Display names repeat, so a different account name is shown with it.
				local label = player.DisplayName == player.Name and player.Name or player.DisplayName .. " (@" .. player.Name .. ")"
				result[index] = { Label = label, Value = player.UserId,
					Image = string.format("rbxthumb://type=AvatarHeadShot&id=%.0f&w=150&h=150", player.UserId) }
				signature[index] = string.format("%.0f:", player.UserId) .. label
			end
			return result, table.concat(signature, "\n")
		end
		local current
		options.Options, current = choices()
		options.Placeholder = options.Placeholder or "Choose a player"
		options.Persist = options.Persist == true
		local self = env.require("choice").Dropdown(section, options)
		self.Kind = "PlayerDropdown"
		local window, replace, open = self._window, self.SetOptions, self.Open
		local cancel, waiting
		local function update()
			cancel = nil
			-- New rows would close the menu under the pointer, so an open one finishes first.
			if window._overlay and window._overlay.Control == self then waiting = true; return end
			waiting = false
			local values, signature = choices()
			if signature == current then return end
			current = signature
			replace(self, values)
		end
		local function soon(seconds)
			if cancel then cancel() end
			cancel = self._scope:Delay(seconds, update)
		end
		function self:SetOptions() error("PlayerDropdown lists the players itself; use Filter to choose which", 2) end
		function self:Open()
			local panel = open(self)
			if panel then panel._scope:Add(function() if waiting and self.Alive then soon(0) end end) end
			return panel
		end
		-- For a Filter whose answer changed, such as one that compares teams.
		function self:Refresh()
			assert(self.Alive, "Control is destroyed")
			if cancel then cancel() end
			update()
			return self
		end
		function self:GetPlayers()
			local result = {}
			local chosen = self:Get()
			if not self.Multi then chosen = { chosen } end
			for _, id in ipairs(chosen) do
				for _, player in ipairs(players:GetPlayers()) do if player.UserId == id then result[#result + 1] = player; break end end
			end
			return result
		end
		function self:GetPlayer() return self:GetPlayers()[1] end
		-- A leaving player can still be listed while the event runs.
		self._scope:Connect(players.PlayerAdded, function() soon(0.1) end)
		self._scope:Connect(players.PlayerRemoving, function() soon(0.1) end)
		return self
	end
	return M
end
