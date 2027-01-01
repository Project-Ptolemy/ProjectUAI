-- Saved profiles as two rows a script can place in any section: the picker, and
-- Load, Save as and Delete. Nothing is written without one of those presses.
return function(env)
	local C = env.require("core")
	local M, Manager = {}, {}
	Manager.__index = Manager
	function M.ProfileManager(section, options)
		options = options or {}
		assert(type(options) == "table", "ProfileManager expects a table")
		assert(options.OnLoad == nil or type(options.OnLoad) == "function", "ProfileManager OnLoad must be a function")
		local window, id = section._window, options.Id or "profiles"
		assert(type(id) == "string" and #id > 0, "ProfileManager Id must be a nonempty string")
		local self = setmetatable({ _window = window }, Manager)
		local function tell(title, content, kind) window:Notify({ Title = title, Content = content, Kind = kind }) end
		local picker, actions
		local function enable()
			if not (actions and actions.Alive) then return end
			local chosen = picker:Get() ~= nil
			actions:SetActionEnabled("load", chosen):SetActionEnabled("delete", chosen)
		end
		local function save(name)
			local ok, why = window:SaveConfig(name)
			if not window.Alive then return end
			if not ok then tell("Could not save " .. name, tostring(why), "Warning"); return end
			self:Refresh(name)
			tell("Saved " .. name, "", "Success")
		end
		picker = section:Dropdown({ Id = id .. "-selected", Text = tostring(options.Text or "Saved profile"), Description = options.Description,
			Options = {}, Placeholder = "Nothing saved yet", Persist = false, DependsOn = options.DependsOn, DependsMode = options.DependsMode,
			Callback = enable })
		local ok, result = pcall(section.ActionGroup, section, { Id = id .. "-actions", Text = "", DependsOn = options.DependsOn, DependsMode = options.DependsMode, Actions = {
			{ Id = "load", Text = "Load", Disabled = true, Callback = function()
				local name = picker:Get()
				if name == nil then return end
				local loaded, count, skipped = window:LoadConfig(name, { SkipInvalid = true, Silent = options.Silent })
				if not window.Alive then return end
				if not loaded then tell("Could not load " .. name, tostring(count), "Warning"); return end
				local left = 0
				for _ in pairs(skipped or {}) do left = left + 1 end
				tell("Loaded " .. name, left > 0 and left .. (left == 1 and " setting no longer applies and was" or " settings no longer apply and were") .. " left as it is." or "", left > 0 and "Info" or "Success")
				C.call(window, options.OnLoad, name)
			end },
			{ Id = "save", Text = "Save as", Callback = function()
				window:Prompt({ Title = "Save profile", Placeholder = "Profile name", ConfirmText = "Save", Default = picker:Get() or "",
					Required = true, RequiredMessage = "Enter a name.", MaxLength = 48, Pattern = "^[%w_-]+$", ValidationMessage = "Use letters, digits, hyphens and underscores.",
					Callback = function(name)
						local listed, names = window:ListConfigs()
						local exists = false
						if listed then for _, item in ipairs(names) do if item == name then exists = true end end end
						if exists and not window:Ask({ Title = "Replace " .. name .. "?", Content = "Its saved settings become the current ones.", ConfirmText = "Replace" }) then return end
						if window.Alive then save(name) end
					end })
			end },
			{ Id = "delete", Text = "Delete", Style = "Danger", Disabled = true, Callback = function()
				local name = picker:Get()
				if name == nil or not window:Ask({ Title = "Delete " .. name .. "?", Content = "Your current settings stay as they are.", ConfirmText = "Delete", Danger = true }) then return end
				local done, why = window:DeleteConfig(name)
				if not window.Alive then return end
				if not done then tell("Could not delete " .. name, tostring(why), "Warning"); return end
				self:Refresh()
				tell("Deleted " .. name, "", "Success")
			end },
		} })
		if not ok then picker:Destroy(); error(result, 2) end
		actions = result
		self.Picker, self.Actions = picker, actions
		C.elevate(self)
		self:Refresh()
		return self
	end
	-- Lists the saved files again and, with a name, selects it.
	function Manager:Refresh(name)
		if not self.Picker.Alive then return false end
		local ok, names = self._window:ListConfigs()
		names = ok and names or {}
		-- The profile AutoSave keeps is the live settings, not one to choose.
		local automatic, shown = self._window._autosave and self._window._autosave.name, {}
		for _, item in ipairs(names) do if item ~= automatic then shown[#shown + 1] = item end end
		self.Picker:SetOptions(shown, true)
		if name ~= nil then for _, item in ipairs(shown) do if item == name then self.Picker:Set(name, true) end end end
		if self.Actions.Alive then
			local chosen = self.Picker:Get() ~= nil
			self.Actions:SetActionEnabled("load", chosen):SetActionEnabled("delete", chosen)
		end
		return ok
	end
	function Manager:Destroy() self.Picker:Destroy(); self.Actions:Destroy() end
	C.elevate(Manager)
	return M
end
