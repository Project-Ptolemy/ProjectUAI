-- Cowork uses the automatically discovered desktop app. Mobile provider traffic
-- keeps the companion relay's independent pairing, status and controls.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local caps = env.require("runtime/caps")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local page = env.require("ui/panels/page")
	local overlay = env.require("ui/overlay")
	local bridge = env.require("net/bridge")
	local sessions = env.require("agent/session")
	local relayLink = env.require("net/relay_link")

	local M = {}

	function M.new(parent)
		local panel = {}
		local mobile = relayLink.mobile()
		local scroll = P.scroll(parent, {
			name = "Cowork",
			size = UDim2.new(1, 0, 1, 0),
			gap = theme.space.lg,
			padding = page.padding(),
		})

		page.header(scroll.instance, {
			title = "Cowork",
			caption = mobile
				and "Pair with UAI Relay on this phone. Messages, tools and permissions stay in this Roblox session."
				or "Work from the UAI Bridge desktop app. Messages, tools and permissions stay in this Roblox session.",
			layoutOrder = 1,
		})

		M.rows(scroll.instance, { layoutOrder = 2 })

		panel.scroll = scroll
		return panel
	end

	-- Share live status and discovery controls between Cowork and Settings.
	function M.rows(container, props)
		props = props or {}
		local order = (props.layoutOrder or 1) - 1
		local function nextOrder()
			order = order + 1
			return order
		end
		local mobile = relayLink.mobile()

		-- The companion relay is the mobile answer to the executor's request limit. It
		-- is independent of the Cowork link, so it gets its own card, its own mode and
		-- its own actions rather than sharing the desktop connection's controls.
		--
		-- On a computer it comes last: the desktop app is what that page is about.
		local relayCard = P.card(container, { name = "RelayCompanion", gap = theme.space.md,
			layoutOrder = mobile and nextOrder() or order + 3 })
		local relayIntro = P.column(relayCard, { size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xxs, layoutOrder = 1 })
		P.text(relayIntro, { text = "Mobile relay (companion app)", role = "label", wrap = true, auto = "Y", layoutOrder = 1 })
		P.text(relayIntro, {
			text = "Start UAI Relay on the phone that runs this script. Long provider requests go through it, so the executor's "
				.. "request limit cannot cut them off. Pairing is automatic; no token copying.",
			role = "caption", color = theme.color.textSecondary, wrap = true, auto = "Y", layoutOrder = 2 })
		local relayRow = P.row(relayCard, { size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm, layoutOrder = 3 })
		local relayDot = P.statusDot(relayRow, { diameter = theme.size.dot, color = theme.color.textTertiary, layoutOrder = 1 })
		local relayText = P.text(relayRow, {
			name = "RelayStatusText", text = "", role = "small", color = theme.color.text, wrap = true,
			auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 2 })
		local relayDetail = P.text(relayCard, {
			name = "RelayStatusDetail", text = "", role = "caption", color = theme.color.textTertiary,
			padding = { left = theme.size.dot + theme.space.sm }, wrap = true, auto = "Y", layoutOrder = 4 })
		relayDetail.Size = UDim2.new(1, 0, 0, 0)
		local function describeRelay()
			local status = relayLink.status()
			local token = tostring(config.get("relay.token", ""))
			if status.state == "ready" then
				relayDot.BackgroundColor3 = theme.color.success
				relayText.Text = "Companion connected. Long replies are relayed through this phone."
			elseif status.mode == "off" then
				relayDot.BackgroundColor3 = theme.color.textTertiary
				relayText.Text = "Relay mode is off, so the script calls providers directly."
			elseif not caps.has("http") then
				relayDot.BackgroundColor3 = theme.color.warn
				relayText.Text = "This host has no HTTP transport, so the companion cannot be reached."
			else
				relayDot.BackgroundColor3 = theme.color.warn
				relayText.Text = status.state == "searching" and "Looking for the companion app…"
					or "Companion connection failed. Check the details below, then press Scan now."
			end
			local parts = { "Port " .. tostring(status.port) }
			if status.server and status.server ~= "" then parts[#parts + 1] = "Server " .. tostring(status.server) end
			if #token > 10 then parts[#parts + 1] = "Paired ···" .. token:sub(-4) end
			if (status.placeId or 0) > 0 then parts[#parts + 1] = "Place " .. tostring(status.placeId) end
			if status.error then parts[#parts + 1] = tostring(status.error) end
			if status.kilo then parts[#parts + 1] = "Kilo: " .. status.kilo.state .. " - " .. status.kilo.message end
			relayDetail.Text = table.concat(parts, "  ·  ")
		end
		local relayMode = C.segmented(relayCard, {
			options = { { label = "Auto", value = "auto" }, { label = "Always", value = "always" }, { label = "Off", value = "off" } },
			value = config.get("relay.mode", "auto"), layoutOrder = 5,
			onChange = function(value) config.set("relay.mode", value) end })
		local relayButtons = P.row(relayCard, { size = UDim2.new(1, 0, 0, 0), auto = "Y", wrap = true, gap = theme.space.sm, layoutOrder = 6 })
		P.button(relayButtons, {
			name = "RelayScan", text = "Scan now", variant = "secondary", size = "sm", layoutOrder = 1,
			onClick = function(button)
				button.setEnabled(false)
				button.setText("Scanning…")
				local ok, err = relayLink.scan()
				if not relayCard.Parent then return end
				button.setEnabled(true)
				button.setText("Scan now")
				describeRelay()
				if not ok then overlay.toast(tostring(err or "No companion answered on that port"), "warn", 3) end
			end })
		P.button(relayButtons, {
			name = "RelayUnpair", text = "Reset pairing", variant = "ghost", size = "sm", layoutOrder = 2,
			onClick = function()
				relayLink.forget()
				describeRelay()
				overlay.toast("Pairing reset", "good", 2)
			end })

		if mobile then
			describeRelay()
			local unsubscribeConfig = config.changed:connect(function(path)
				if path == nil or path == "relay" or util.startsWith(tostring(path), "relay.") then
					relayMode.set(config.get("relay.mode", "auto")); describeRelay()
				end
			end)
			local unsubscribeRelay = relayLink.changed:connect(function()
				if relayCard.Parent then describeRelay() end
			end)
			relayCard.Destroying:Connect(function() unsubscribeConfig(); unsubscribeRelay() end)
			return relayCard
		end
		-- One card for the one connection: what it is, how it stands, what to do about
		-- it, and whether to look for it.
		local desktopCard = P.card(container, { name = "DesktopBridge", layoutOrder = nextOrder(), gap = theme.space.md })
		local desktopIntro = P.column(desktopCard, { size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xxs, layoutOrder = 1 })
		P.text(desktopIntro, { text = "UAI Bridge desktop app", role = "label", wrap = true, auto = "Y", layoutOrder = 1 })
		P.text(desktopIntro, { text = "Click Start Cowork in UAI Bridge.exe. This script connects automatically and reconnects when the app restarts.",
			role = "caption", color = theme.color.textSecondary, wrap = true, auto = "Y", layoutOrder = 2 })
		P.divider(desktopCard, { layoutOrder = 5 })
		local autoRow = P.row(desktopCard, { size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm, layoutOrder = 6 })
		P.text(autoRow, { text = "Find desktop app automatically", role = "small", size = UDim2.new(0, 0, 0, 0), auto = "Y",
			wrap = true, flex = "Fill", layoutOrder = 1 })
		local autoToggle = C.switch(autoRow, { value = config.get("bridge.autoDiscover", true) == true,
			onChange = function(value) config.set("bridge.autoDiscover", value) end })
		autoToggle.instance.Name = "AutoDiscoverDesktop"
		autoToggle.instance.LayoutOrder = 2

		local statusCard = desktopCard
		local statusBlock = P.column(statusCard, { name = "StatusBlock", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.xxs, layoutOrder = 3 })
		local statusRow = P.row(statusBlock, {
			name = "Status",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.sm,
			layoutOrder = 1,
		})
		local dot = P.statusDot(statusRow, {
			diameter = theme.size.dot,
			color = theme.color.textTertiary,
			layoutOrder = 1,
		})
		local statusText = P.text(statusRow, {
			name = "StatusText",
			text = "",
			role = "small",
			color = theme.color.text,
			wrap = true,
			auto = "Y",
			size = UDim2.new(0, 0, 0, 0),
			flex = "Fill",
			layoutOrder = 2,
		})

		-- Under the status text rather than under its dot.
		local detail = P.text(statusBlock, {
			name = "StatusDetail",
			text = "",
			role = "caption",
			color = theme.color.textTertiary,
			padding = { left = theme.size.dot + theme.space.sm },
			wrap = true,
			auto = "Y",
			layoutOrder = 2,
		})
		detail.Size = UDim2.new(1, 0, 0, 0)

		-- Everything on this row is a fact about the running bridge rather than a
		-- control, which is why it is text and not a badge: three of the four values are
		-- only interesting when something is wrong.
		local runtimeText, reconnect, disconnect
		local function describe()
			local status = bridge.status()
			local shared = sessions.current()
			if reconnect then reconnect.setEnabled(caps.has("http") and config.get("bridge.autoDiscover", true) == true) end
			if disconnect then disconnect.setEnabled(status.running or status.searching) end
			if runtimeText then runtimeText.Text = status.online and "Web runtime · Connected" or "Game runtime · No bridge connection" end
			if not status.running then
				dot.BackgroundColor3 = theme.color.textTertiary
				statusText.Text = status.searching and "Looking for UAI Bridge. Click Start Cowork in the desktop app."
					or not caps.has("http") and "This host cannot connect to the desktop app because HTTP is unavailable."
					or config.get("bridge.autoDiscover", true) ~= true and "Automatic desktop connection is off. Enable Find desktop app automatically to connect."
					or "Cowork is disconnected. Choose Reconnect to look for the desktop app."
				detail.Text = string.format("Address: %s\nWill share: %s", status.url, shared.title)
				return
			end
			if status.online then
				dot.BackgroundColor3 = theme.color.success
				statusText.Text = "Desktop app connected automatically. Cowork is ready."
				detail.Text = string.format("Address: %s\nSharing: %s", status.url, shared.title)
				if (status.queued or 0) > 0 then detail.Text = detail.Text .. "\nQueued: " .. tostring(status.queued) end
				if status.kilo then detail.Text = detail.Text .. "\nKilo: " .. status.kilo.state .. " - " .. status.kilo.message end
				if status.cline then detail.Text = detail.Text .. "\nCline: " .. status.cline.state .. " - " .. status.cline.message end
				return
			end
			dot.BackgroundColor3 = theme.color.warn
			statusText.Text = "Desktop app found. Connecting to Cowork..."
			detail.Text = string.format("Address: %s\n%s", status.url, tostring(status.error or "No answer yet"))
		end

		local runtimeCard = P.card(container, { layoutOrder = nextOrder(), gap = theme.space.xxs })
		P.text(runtimeCard, { text = "Automatic runtime", role = "label", wrap = true, auto = "Y", layoutOrder = 1 })
		runtimeText = P.text(runtimeCard, { name = "BridgeRuntimeStatus", text = "", role = "small", wrap = true, auto = "Y", layoutOrder = 2 })
		P.text(runtimeCard, { text = "Connecting to Cowork selects Web for live replies. Disconnecting returns new requests to Game. Tools and permissions stay in Roblox. "
			.. "Bridge replies have no time limit. Use Stop to cancel a reply.",
			role = "caption", color = theme.color.textSecondary, wrap = true, auto = "Y", layoutOrder = 3 })
		local buttons = P.row(statusCard, {
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			wrap = true,
			gap = theme.space.sm,
			layoutOrder = 4,
		})
		reconnect = P.button(buttons, {
			name = "Reconnect",
			text = "Reconnect",
			variant = "secondary",
			size = "sm",
			layoutOrder = 1,
			onClick = function()
				-- Stop then sync: the poller backs off up to ten seconds between
				-- attempts, and after starting the server on the other side nobody wants
				-- to wait out the backoff.
				bridge.stop()
				local ok, why = bridge.sync()
				if not ok and why then overlay.toast(tostring(why), "warn", 3) end
				describe()
			end,
		})
		disconnect = P.button(buttons, { name = "DisconnectCowork", text = "Disconnect", variant = "ghost", size = "sm", layoutOrder = 2,
			onClick = function() bridge.stop(); describe() end })

		describe()
		describeRelay()
		local unsubscribeConfig = config.changed:connect(function(path)
			if autoToggle and (path == nil or path == "bridge" or path == "bridge.autoDiscover") then
				autoToggle.set(config.get("bridge.autoDiscover", true) == true, true)
			end
			if path == nil or path == "relay" or util.startsWith(tostring(path), "relay.") then
				relayMode.set(config.get("relay.mode", "auto"))
				describeRelay()
			end
		end)
		local unsubscribeBridge = bridge.changed:connect(function()
			if not statusCard.Parent then return end
			describe()
		end)
		local unsubscribeRelay = relayLink.changed:connect(function()
			if not relayCard.Parent then return end
			describeRelay()
		end)
		local unsubscribeSessions = sessions.listChanged:connect(function()
			if not statusCard.Parent then return end
			describe()
		end)
		statusCard.Destroying:Connect(function()
			pcall(unsubscribeBridge)
			pcall(unsubscribeSessions)
			pcall(unsubscribeConfig)
			pcall(unsubscribeRelay)
		end)

		return statusCard
	end

	return M
end
