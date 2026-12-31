-- Connection settings for files owned by the local bridge computer.
return function(env)
	local clock = env.require("runtime/clock")
	local clipboard = env.require("runtime/clipboard")
	local bridge = env.require("net/bridge")
	local transport = env.require("net/obsidian")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local R = env.require("ui/settingsrows")
	local util = env.require("runtime/util")
	local M = {}
	function M.build(container)
		local alive, loading, epoch = true, false, 0
		container.Destroying:Connect(function() alive, epoch = false, epoch + 1 end)
		local vaults = P.column(container, { name = "ObsidianVaults", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.sm, layoutOrder = 1 })
		local head = P.row(vaults, { name = "ObsidianStatusRow", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.sm, layoutOrder = 1 })
		local status = P.text(head, { name = "ObsidianStatus", text = "Checking vault connections…", role = "small",
			color = theme.color.textSecondary, size = UDim2.new(0, 0, 0, 0), flex = "Fill", wrap = true, auto = "Y", layoutOrder = 1 })
		local connections = R.section(vaults, { name = "ObsidianConnections", flat = true, layoutOrder = 2 })
		connections.Parent.Visible = false
		local add = R.section(container, { title = "Connect a vault", flat = true, description = "Use the full folder path on the computer running the bridge.", layoutOrder = 2 })
		local name = R.field(add, { name = "ObsidianVaultName", label = "Vault name", value = "", placeholder = "Personal notes" })
		local root = R.field(add, { name = "ObsidianVaultRoot", label = "Folder on bridge computer", value = "", placeholder = "C:/Users/you/Documents/Notes" })
		local readOnly = true
		R.toggle(add, { label = "Read-only", hint = "Turn this off only when you want the agent to create or edit notes.", value = true, onChange = function(value) readOnly = value end })
		local connectButton, refreshButton
		local function busy(value)
			loading = value
			if connectButton then connectButton.setEnabled(not value) end
			if refreshButton then refreshButton.setEnabled(not value) end
		end
		local function paint(value)
			for _, child in ipairs(connections:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			connections.Parent.Visible = #value.vaults > 0
			status.Text = #value.vaults == 0 and "No vaults connected. Add one below."
				or util.pluralise(#value.vaults, "vault") .. " connected."
			for index, entry in ipairs(value.vaults) do
				local row = P.column(connections, { name = "ObsidianVault_" .. entry.id, size = UDim2.new(1, 0, 0, 0),
					auto = "Y", gap = theme.space.hair, layoutOrder = index })
				P.text(row, { text = entry.name, raw = true, role = "small", size = UDim2.new(1, 0, 0, 0), wrap = true, auto = "Y", layoutOrder = 1 })
				R.paragraph(row, entry.available and ((entry.obsidian and "Obsidian vault" or "Markdown folder")
					.. " · " .. (entry.readOnly and "Read-only" or "Editing enabled")) or "Folder unavailable. Reconnect or remove it.",
					{ color = entry.available and theme.color.textTertiary or theme.color.warn, layoutOrder = 2 })
				local actions = P.row(row, { name = "ObsidianActions_" .. entry.id, size = UDim2.new(1, 0, 0, 0), auto = "Y",
					wrap = true, gap = theme.space.xs, padding = { top = theme.space.xs }, layoutOrder = 3 })
				P.button(actions, { name = "ObsidianBrowse_" .. entry.id, text = "Browse notes", variant = "secondary", size = "sm", layoutOrder = 1,
					enabled = entry.available == true, onClick = function()
					if loading or not entry.available then return end
					env.require("ui/obsidian_browser").open(entry)
				end })
				P.button(actions, { name = "ObsidianCopy_" .. entry.id, text = "Copy vault ID", variant = "ghost", size = "sm", layoutOrder = 3, onClick = function()
					local ok, why = clipboard.write(entry.id)
					status.Text = ok and "Vault ID copied." or tostring(why)
				end })
				P.button(actions, { name = "ObsidianPolicy_" .. entry.id, text = entry.readOnly and "Enable editing" or "Make read-only", variant = "ghost", size = "sm", layoutOrder = 2, onClick = function()
					if loading then return end
					busy(true); status.Text = "Saving vault permissions…"
					clock.spawn(function()
						local result, why = transport.configure({ action = "policy", id = entry.id, readOnly = not entry.readOnly }, { aborted = function() return not alive end })
						if not alive then return end; busy(false)
						if result then paint(result) else status.Text = tostring(why) end
					end)
				end })
				P.button(actions, { name = "ObsidianDisconnect_" .. entry.id, text = "Disconnect", variant = "ghost", size = "sm", layoutOrder = 4, onClick = function()
					if loading then return end
					busy(true); status.Text = "Disconnecting vault…"
					clock.spawn(function()
						local result, why = transport.configure({ action = "remove", id = entry.id }, { aborted = function() return not alive end })
						if not alive then return end; busy(false)
						if result then paint(result) else status.Text = tostring(why) end
					end)
				end })
			end
		end
		local function refresh()
			if loading then return end
			busy(true); status.Text = "Checking vault connections…"; epoch = epoch + 1
			local mine = epoch
			clock.spawn(function()
				local result, why = transport.list({ aborted = function() return not alive or mine ~= epoch end })
				if not alive or mine ~= epoch then return end; busy(false)
				if result then paint(result) else status.Text = tostring(why) end
			end)
		end
		connectButton = P.button(add, { name = "ObsidianConnect", text = "Connect vault", variant = "primary", size = "sm", onClick = function()
			if loading then return end
			local input = { action = "connect", name = name.get(), root = root.get(), readOnly = readOnly }
			busy(true); status.Text = "Connecting vault…"
			clock.spawn(function()
				local result, why = transport.configure(input, { aborted = function() return not alive end })
				if not alive then return end; busy(false)
				if result then paint(result); name.set(""); root.set("") else status.Text = tostring(why) end
			end)
		end })
		refreshButton = P.button(head, { name = "ObsidianRefresh", text = "Refresh", variant = "ghost", size = "sm", layoutOrder = 2, onClick = refresh })
		R.paragraph(container, "Unsaved note drafts stay in memory until you save or discard them, so copy them before unloading. Disconnecting a vault keeps its files. Agent edits follow the Obsidian tool group's permissions.", { layoutOrder = 3 })
		if bridge.status().online then refresh() else status.Text = "Connect UAI Bridge in Cowork, then refresh vaults." end
	end
	return M
end
