-- The sidebar: navigation, the mode switch, and the real conversation list.
--
-- Everything in here reads from `agent/session`. The list used to be three hardcoded
-- project names with eleven invented titles under them, copied from a screenshot --
-- which looked exactly right and told you nothing, and whose rows typed their own
-- label into the composer instead of opening anything. What is here now is the
-- threads the client actually has, grouped by their game or chosen folder, and
-- clicking one switches to it.
return function(env)
	local metadata = env.require("runtime/conversation_metadata")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local icons = env.require("ui/icons")
	local P = env.require("ui/primitives")
	local profileUI = env.require("ui/profile")
	local C = env.require("ui/controls")
	local sessions = env.require("agent/session")
	local subagent = env.require("agent/subagent")
	local providers = env.require("provider/registry")
	local place = env.require("runtime/place")

	local M = {}

	-- The panels the "More" row reveals. Chat is not in it: the mode switch above is
	-- what selects between the conversation and the shared session.
	local MORE_PANELS = {
		{ id = "agents", label = "Subagents", icon = "bot" },
		{ id = "mods", label = "UI mods", icon = "palette" },
		{ id = "providers", label = "Providers", icon = "plug" },
		{ id = "tools", label = "Tools", icon = "wrench" },
		{ id = "infinite", label = "Infinite Yield", icon = "infinity" },
		{ id = "logs", label = "Logs", icon = "document" },
	}

	function M.new(parent, host)
		local handle = {}

		-- One inset and one icon size for every row in here.
		--
		-- There were six of each. Row padding ran xxs, xs and md depending on which row
		-- it was, and the icon slot -- whose width is what decides where the label starts
		-- -- was written three different ways as `icon`, `icon - hair` and `icon - xxs`.
		-- The result was six different left text edges down one 240px column, two of them
		-- two pixels apart on adjacent rows. Both are also dimensionally wrong to
		-- subtract from each other: `space` scales by 0.78 under compact density and
		-- `size` by 0.86, so the gaps drifted rather than holding.
		local ROW_INSET = theme.space.sm
		local ROW_ICON = theme.size.icon
		local ROW_ROLE = theme.compactShell and "sidebar" or "caption"
		local STRONG_ROLE = theme.compactShell and "sidebarStrong" or "label"
		local GROUP_ROLE = theme.compactShell and "sidebarStrong" or "overline"

		local sidebar = P.column(parent, {
			name = "Sidebar",
			size = UDim2.fromScale(1, 1),
			-- One step of air between groups rather than the same six pixels used inside
			-- them: the nav strip, the mode switch, the new-conversation button, the action
			-- rows and the history are five separate things, and at a uniform xs they read
			-- as one undifferentiated stack.
			gap = theme.space.sm,
			-- The account card ends level with the main panel beside it.
			padding = { x = theme.space.sm, top = theme.space.md, bottom = theme.compactShell and theme.space.md or theme.space.sm },
		})

		-- Top row: the name on a desktop, with search and the app menu beside it. The two
		-- history arrows are in the window header there. A phone has no room for a name, so
		-- its row is the four controls.
		local topNav = P.row(sidebar, {
			name = "TopNav",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xxs,
			padding = not theme.compactShell and { left = theme.space.xs } or nil,
			layoutOrder = 1,
		})

		local function navButton(name, icon, order, onClick, enabled)
			local button = P.iconButton(topNav, {
				name = name,
				icon = icon,
				diameter = theme.size.controlSmall,
				layoutOrder = order,
				onClick = onClick,
			})
			button.instance.LayoutOrder = order
			if enabled == false then button.setEnabled(false) end
			return button
		end

		if theme.compactShell then
			navButton("Nav_menu", "bars", 1, function() host.showAppMenu(topNav) end)
			-- On a phone, search here means the conversations listed below.
			navButton("Nav_search", "search", 2, function() env.require("ui/conversations").browse(host) end)
			P.spacer(topNav, { grow = true, layoutOrder = 3 })
			handle.back = navButton("Nav_back", "arrowLeft", 4, function() host.back() end, host.canBack())
			handle.forward = navButton("Nav_forward", "arrowRight", 5, function() host.forward() end, host.canForward())
		else
			local mark = P.frame(topNav, { name = "SidebarBrand", layoutOrder = 1,
				size = UDim2.fromOffset(theme.size.iconLarge, theme.size.iconLarge) })
			if theme.motif then env.require("ui/season").sign(mark, theme.size.iconLarge) else icons.brand(mark, theme.size.iconLarge) end
			P.text(topNav, { name = "SidebarName", text = "Project UAI", role = "heading", truncate = true,
				size = UDim2.new(0, 0, 0, theme.text.heading.height), flex = "Fill", padding = { left = theme.space.xxs }, layoutOrder = 2 })
			navButton("Nav_search", "search", 3, function() host.showSearch() end)
			navButton("Nav_menu", "bars", 4, function() host.showAppMenu(topNav) end)
		end

		-- Shared conversation and Code workspace destinations.
		local modeRow = P.row(sidebar, {
			name = "ModeSwitcher",
			size = UDim2.new(1, 0, 0, math.max(theme.size.controlSmall, responsive.minTarget(),
				theme.text[ROW_ROLE].height) + theme.space.hair * 2),
			bg = theme.color.surface,
			radius = theme.radius.lg,
			padding = theme.space.hair,
			gap = theme.space.hair,
			layoutOrder = 2,
			stretch = true,
		})

		-- Recolours a drawn icon in place, so a row's glyph follows its label when the
		-- selection moves instead of keeping the colour it was first drawn with.
		local function tint(slot, colour)
			if not slot then return end
			for _, child in ipairs(slot:GetDescendants()) do
				if child:IsA("ImageLabel") then
					P.animate(child, "hover", { ImageColor3 = colour })
				elseif child:IsA("UIStroke") then
					P.animate(child, "hover", { Color = colour })
				elseif child:IsA("Frame") and child.BackgroundTransparency < 1 then
					P.animate(child, "hover", { BackgroundColor3 = colour })
				end
			end
		end

		local modes = {}
		local function modeButton(id, label, icon, order)
			local selected = host.panel == id
			local button = P.rowButton(modeRow, {
				name = "Segment_" .. id,
				size = UDim2.new(0, 0, 1, 0),
				flex = "Fill",
				height = theme.size.controlSmall,
				radius = theme.radius.md,
				bgSelected = theme.color.surfaceActive,
				selected = selected,
				alignX = "Center",
				gap = theme.space.xxs,
				padding = theme.space.none,
				layoutOrder = order,
				onClick = function()
					host.show(id)
				end,
			})
			-- Three words fit a phone's sidebar; three words and three icons do not.
			local slot = not theme.compactShell and button.icon(icon, 1, selected and theme.color.text or theme.color.textTertiary,
				theme.size.icon - theme.space.xxs) or nil
			local label2 = P.text(button.row, {
				text = label,
				role = ROW_ROLE,
				color = selected and theme.color.text or theme.color.textTertiary,
				size = UDim2.new(0, 0, 0, theme.text[ROW_ROLE].height),
				auto = "X",
				flex = "Shrink",
				truncate = true,
				layoutOrder = 2,
			})
			modes[id] = { button = button, label = label2, icon = slot, selected = selected }
			return button
		end
		modeButton("cowork", "Cowork", "monitor", 1)
		modeButton("chat", "Chat", "message", 2)
		modeButton("code", "Code", "code", 3)

		-- New conversation. A real thread rather than a wipe of the current one: the
		-- list below is what makes the difference visible, and clearing in place is what
		-- the composer's own clear control is for.
		local newButton = P.button(sidebar, {
			name = "NewChat",
			text = "New conversation",
			role = STRONG_ROLE,
			icon = "plus",
			variant = "primary",
			size = "md",
			fill = true,
			-- Its plus stands in the same column as every icon below it.
			align = "Left",
			padX = ROW_INSET,
			layoutOrder = 3,
			onClick = function()
				host.newConversation()
			end,
		})
		newButton.instance.LayoutOrder = 3

		local actions = P.column(sidebar, {
			name = "ActionRows",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.hair,
			layoutOrder = 4,
		})
		-- The four places to go are one strip of icons rather than a stack of rows, so the
		-- conversations are what the sidebar opens on. A phone has no width for the names
		-- under them; opening the last one lists the rest by name.
		local strip = P.row(actions, { name = "ToolStrip", gap = theme.space.xxs, stretch = true, layoutOrder = 1,
			size = UDim2.new(1, 0, 0, theme.compactShell and math.max(theme.size.controlSmall, responsive.minTarget())
				or theme.size.icon + theme.text.caption.height + theme.space.xxs + theme.space.sm * 2) })
		local function tool(name, icon, text, order, selected, onClick)
			local button = P.rowButton(strip, { name = name, vertical = true, size = UDim2.new(0, 0, 1, 0), flex = "Fill",
				padding = theme.space.none, gap = theme.space.xxs, alignX = "Center", radius = theme.radius.md,
				selected = selected, layoutOrder = order, onClick = onClick })
			local colour = selected and theme.color.text or theme.color.textSecondary
			local slot = button.icon(icon, 1, colour, ROW_ICON)
			local label = not theme.compactShell and P.text(button.row, { name = "Label", text = text, role = "caption", color = colour,
				align = "Center", truncate = true, size = UDim2.new(1, 0, 0, theme.text.caption.height), layoutOrder = 2 }) or nil
			return button, slot, label
		end
		local vaultButton, vaultIcon, vaultLabel = tool("MasterVault", "book", "Vault", 1, host.panel == "vault",
			function() host.show("vault") end)
		tool("MicroGoals", "target", "Goals", 2, false, function() host.showGoals() end)
		-- Settings is the modal, not the stacked panel: the panel is a page you have to
		-- navigate back from, and the same categories are already arranged for a dialog.
		tool("Settings", "gear", "Settings", 3, false, function() host.showSettingsDialog("general") end)

		local expanded = config.get("ui.sidebarExpanded", false) == true
		local moreIcon
		local _, chevronSlot = tool("More", "chevron", "More", 4, false, function()
			expanded = not expanded
			config.set("ui.sidebarExpanded", expanded, { quiet = true })
			-- The chevron points at what pressing it will do.
			P.animate(moreIcon, "slide", { Rotation = expanded and 180 or 0 })
			if expanded then
				handle.syncMore()
				P.fold(handle.moreList, true)
			else P.fold(handle.moreList, false, function() handle.syncMore() end) end
		end)
		moreIcon = chevronSlot
		moreIcon.Rotation = expanded and 180 or 0

		local moreList = P.column(actions, {
			name = "MorePanels",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.hair,
			layoutOrder = 2,
		})

		handle.moreList = moreList
		function handle.renderMore()
			P.setFolded(moreList, not expanded)
			for _, child in ipairs(moreList:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			if not expanded then return end
			for index, entry in ipairs(MORE_PANELS) do
				local selected = host.panel == entry.id
				local row = P.rowButton(moreList, {
					name = "NavRow_" .. entry.id,
					padding = { x = ROW_INSET },
					selected = selected,
					layoutOrder = index,
					onClick = function()
						host.show(entry.id)
					end,
				})
				row.icon(entry.icon, 1, selected and theme.color.text or theme.color.textSecondary, ROW_ICON)
				-- How many subagents are working, on the row that leads to them. A
				-- dispatch runs for minutes with nothing on screen once its card has
				-- scrolled away, so the count is the only standing sign of it.
				local label = entry.label
				if entry.id == "agents" then
					local running = #subagent.running()
					if running > 0 then label = label .. "  " .. tostring(running) end
				end
				row.label(label, 2, selected and theme.color.text or theme.color.textSecondary, ROW_ROLE)
			end
			if theme.compactShell then
				local folders = P.rowButton(moreList, { name = "ConversationFolders", padding = { x = ROW_INSET },
					layoutOrder = #MORE_PANELS + 1, onClick = function() host.manageFolders() end })
				folders.icon("folder", 1, theme.color.textSecondary, ROW_ICON)
				folders.label("Conversation folders", 2, theme.color.textSecondary, ROW_ROLE)
			end
		end

		-- Same guard as the history, for the same reason: this rebuilds five rows and it
		-- is called from refresh, which runs on every status event of every turn. The
		-- three things it can show are which panel is selected, whether it is open, and
		-- how many subagents are running.
		local function moreSignature()
			return string.format("%s|%s|%d", tostring(host.panel),
				expanded and "+" or "-", #subagent.running())
		end

		function handle.syncMore(force)
			local signature = moreSignature()
			if not force and signature == handle.moreSignature then return false end
			handle.moreSignature = signature
			handle.renderMore()
			return true
		end

		handle.renderMore()
		handle.moreSignature = moreSignature()

		-- The conversation list, which takes whatever height is left rather than a
		-- hand-summed remainder: the stack above it changes height with density, with
		-- the platform's hit-target floor and with whether More is open, and a fixed
		-- offset was wrong in all three directions at once.
		local historyHolder = P.frame(sidebar, {
			name = "HistoryHolder",
			size = UDim2.new(1, 0, 0, 0),
			layoutOrder = 5,
		})
		local historyFlex = Instance.new("UIFlexItem", historyHolder)
		historyFlex.FlexMode = Enum.UIFlexMode.Fill

		local history = P.scroll(historyHolder, {
			name = "HistoryScroll",
			size = UDim2.fromScale(1, 1),
			gap = theme.space.xs,
			padding = { top = theme.space.xs, bottom = theme.space.sm },
		})
		-- Expanded navigation can exceed a short window by itself. It shares the
		-- scroll viewport with history so the profile remains reachable below it.
		actions.Parent = history.instance
		actions.LayoutOrder = 1
		if not theme.compactShell then
			-- Searching and organising the list belong to its heading, not to rows of their own.
			local head = P.row(history.instance, { name = "HistoryHead", size = UDim2.new(1, 0, 0, theme.size.controlSmall),
				padding = { left = ROW_INSET }, gap = theme.space.hair, layoutOrder = 3 })
			P.text(head, { text = "Conversations", role = STRONG_ROLE, color = theme.color.textSecondary, truncate = true,
				size = UDim2.new(0, 0, 0, theme.text[STRONG_ROLE].height), flex = "Fill", layoutOrder = 1 })
			local function headButton(name, icon, order, onClick)
				local button = P.iconButton(head, { name = name, icon = icon, diameter = theme.size.controlSmall, onClick = onClick })
				button.instance.LayoutOrder = order
			end
			headButton("BrowseConversations", "list", 2, function() env.require("ui/conversations").browse(host) end)
			headButton("ConversationFolders", "folder", 3, function() host.manageFolders() end)
		end
		local historyList = P.column(history.instance, { name = "HistoryList",
			size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.xs, layoutOrder = 4 })

		-- Which place groups are folded, by placeId.
		--
		-- Stored rather than kept in a local: the list is rebuilt from scratch on every
		-- new thread, rename, delete, place change and busy transition, so a local would
		-- unfold everything several times a minute. Quiet writes, because this is a
		-- record of what the user folded and not a token anything derives from -- a noisy
		-- one would reach the theme's subscription and rebuild the whole interface.
		local function collapsedKey(group)
			return group.kind == "game" and ("ui.placeCollapsed." .. tostring(group.placeId))
				or ("ui.folderCollapsed." .. group.id)
		end

		local function isCollapsed(group)
			return config.get(collapsedKey(group), false) == true
		end

		local function setCollapsed(group, value)
			config.set(collapsedKey(group), value == true, { quiet = true })
		end

		local function sessionMenu(session, target)
			env.require("ui/conversations").menu(host, session, target)
		end

		function handle.renderHistory()
			for _, child in ipairs(historyList:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			local active = sessions.current()
			local groups = sessions.groups()
			local order = 0

			for _, group in ipairs(groups) do
				order = order + 1
				local column = P.column(historyList, {
					name = group.kind == "game" and ("Place_" .. tostring(group.placeId)) or ("Folder_" .. group.id),
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = theme.space.hair,
					layoutOrder = order,
				})

				-- The group header is the fold control, so the whole line answers a click
				-- rather than a chevron nobody can hit. The count rides on it because a
				-- folded group has to say how much it is hiding -- otherwise folding one
				-- loses the only sign those conversations exist.
				local collapsed = isCollapsed(group)
				local sessionRows
				local head = P.rowButton(column, {
					name = "PlaceHead",
					height = theme.size.rowTight,
					-- The same inset as the rows it heads. It was xxs against their xs, so
					-- a group's name sat two pixels left of every conversation under it.
					padding = { x = ROW_INSET },
					gap = theme.space.xs,
					layoutOrder = 1,
					onClick = function()
						local open = isCollapsed(group)
						setCollapsed(group, not open)
						-- Through the signature, so the fold state it just wrote becomes the
						-- baseline the next change is compared against. The list is drawn again
						-- either way: a group opens after that, and closes before it.
						if open then handle.unfold = collapsedKey(group); handle.syncHistory()
						else P.fold(sessionRows, false, function() handle.syncHistory() end) end
					end,
				})
				-- Points at what pressing it will do, like the More row above.
				local caret = P.frame(head.row, {
					name = "PlaceCaret",
					size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
					-- At the far end, so names and titles share the left edge.
					layoutOrder = 6,
				})
				icons.chevron(caret, theme.size.icon, theme.color.textTertiary,
					collapsed and "right" or "down")
				P.text(head.row, {
					name = "PlaceName",
					text = group.label,
					role = GROUP_ROLE,
					color = theme.color.textTertiary,
					size = UDim2.new(0, 0, 0, theme.text[GROUP_ROLE].height),
					flex = "Fill",
					truncate = true,
					layoutOrder = 2,
				})
				-- How many are in there, and how many of those are working. The second
				-- number is the reason a fold is safe to leave shut: a group with a turn
				-- running in it still says so from the header.
				local busyCount = 0
				for _, session in ipairs(group.sessions) do
					if session.busy then busyCount = busyCount + 1 end
				end
				if busyCount > 0 then
					local slot = P.frame(head.row, {
						name = "PlaceBusy",
						size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
						layoutOrder = 3,
					})
					C.spinner(slot, {
						diameter = theme.size.icon,
						anchor = Vector2.new(0.5, 0.5),
						position = UDim2.fromScale(0.5, 0.5),
					})
				end
				local countLabel = P.text(head.row, {
					name = "PlaceCount",
					text = tostring(#group.sessions),
					role = ROW_ROLE,
					color = theme.color.textTertiary,
					align = "Right",
					auto = "X",
					-- A phone gives the width to the name; the open list shows how many.
					visible = collapsed or not theme.compactShell,
					layoutOrder = 4,
				})
				countLabel.Size = UDim2.fromOffset(0, theme.text[ROW_ROLE].height)
				-- Custom folders and Universal are available in every game.
				if group.current or group.kind ~= "game" then
					local plus = P.iconButton(head.row, {
						name = group.kind == "game" and "NewInPlace" or "NewInFolder",
						icon = "plus",
						diameter = theme.size.rowTight,
						layoutOrder = 5,
						onClick = function()
							host.newConversation(group.id)
						end,
					})
					plus.instance.LayoutOrder = 5
				end

				-- The rows go in a holder of their own so folding hides one frame rather
				-- than each row: a hidden child still takes its slot in a list layout only
				-- if the layout can see it, and hiding thirty of them one at a time is
				-- thirty writes where one will do.
				local body = P.column(column, {
					name = "PlaceSessions",
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = theme.space.hair,
					layoutOrder = 2,
					visible = not collapsed,
				})
				sessionRows = body
				if handle.unfold == collapsedKey(group) then handle.unfold = nil; P.fold(body, true) end

				for index, session in ipairs(group.sessions) do
					local selected = session.id == active.id
					local held = false
					local row
					row = P.rowButton(body, {
						name = "SessionRow",
						height = theme.size.rowSmall,
						padding = { x = ROW_INSET },
						selected = selected,
						layoutOrder = index,
						onClick = function()
							if held then return end
							host.openSession(session.id)
						end,
					})
					-- Titles share the left edge of the folder name above them. A leading slot
					-- appears only for a conversation that is working -- leaving one does not
					-- stop it, and nothing else in the row says so -- or one that is pinned.
					local slot = (session.busy or session.metadata.pinned) and P.frame(row.row, {
						name = "IconSlot",
						size = UDim2.fromOffset(ROW_ICON, ROW_ICON),
						layoutOrder = 1,
					})
					if session.busy then
						C.spinner(slot, {
							diameter = ROW_ICON,
							anchor = Vector2.new(0.5, 0.5),
							position = UDim2.fromScale(0.5, 0.5),
						})
					end
					-- A pin takes the leading slot whenever no spinner needs it; what is
					-- waiting to be read stands at the far end, where a long title cannot
					-- push it out of sight.
					if session.metadata.pinned and slot and not session.busy then
						icons.draw("pin", slot, ROW_ICON, theme.color.textTertiary)
					end
					local titleText = session.title
					if session.ephemeral then titleText = titleText .. "  (not saved)" end
					row.label(titleText, 2,
						selected and theme.color.text or (session.metadata.failures > 0 and theme.color.warn or theme.color.textSecondary),
						selected and STRONG_ROLE or ROW_ROLE)
					local detail = metadata.waiting(session.metadata, theme.handheld)
					if detail ~= "" then
						local badge = P.text(row.row, { name = "SessionWaiting", text = detail, role = ROW_ROLE,
							color = session.metadata.failures > 0 and theme.color.warn or theme.color.accent,
							auto = "X", layoutOrder = 3 })
						badge.Size = UDim2.fromOffset(0, theme.text[ROW_ROLE].height)
					end
					-- On a phone the open conversation shows its menu and holding any other
					-- opens the same one, which leaves the row to the title.
					if theme.handheld then
						pcall(function()
							row.instance.TouchLongPress:Connect(function(_, state)
								if state == Enum.UserInputState.Begin then
									held = true
									sessionMenu(session, row.instance)
								elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
									-- Lifting the finger can still count as a tap on the row.
									clock.delay(0.15, function() held = false end)
								end
							end)
						end)
					end
					if selected or not theme.handheld then
						local menuButton = P.iconButton(row.row, {
							name = "SessionMenu",
							icon = "ellipsis",
							diameter = theme.size.rowTight,
							layoutOrder = 4,
							onClick = function(button)
								sessionMenu(session, button.instance)
							end,
						})
						menuButton.instance.LayoutOrder = 4
						-- With a pointer the menu comes to the row under it. A column of dots down
						-- the whole list only takes width from the titles.
						if not selected and responsive.pointer and not responsive.touch then
							menuButton.instance.Visible = false
							local function show(value) return function() menuButton.instance.Visible = value end end
							row.instance.MouseEnter:Connect(show(true))
							row.instance.MouseLeave:Connect(show(false))
						end
						row.instance.MouseButton2Click:Connect(function() sessionMenu(session, row.instance) end)
					end
				end
			end

			if order == 0 then
				local empty = P.text(historyList, {
					name = "NoHistory",
					text = "Your conversations will appear here, organized by folder.",
					role = ROW_ROLE,
					color = theme.color.textTertiary,
					wrap = true,
					auto = "Y",
					padding = { x = ROW_INSET },
					layoutOrder = 1,
				})
				empty.Size = UDim2.new(1, 0, 0, 0)
			end
		end

		handle.renderHistory()

		-- The account, on the same filled shape as the mode switch above. It needs no rule
		-- over it: the card is its own edge.
		local identity = profileUI.identity()
		local identityHeight = theme.text[STRONG_ROLE].height + theme.text[ROW_ROLE].height
		local profile, profileMenu, chevron
		-- Held sideways, a phone gives the second line of the profile to the conversations.
		local short = responsive.isShort()
		if short then identityHeight = theme.text[STRONG_ROLE].height end
		profile = P.rowButton(sidebar, {
			name = "ProfileBar",
			height = math.max(math.max(theme.size.control, responsive.minTarget()) + (short and theme.space.xs or theme.space.sm) * 2,
				identityHeight + theme.space.hair * 2),
			bg = theme.color.surface,
			radius = theme.radius.lg,
			gap = theme.space.sm,
			padding = { x = ROW_INSET },
			layoutOrder = 7,
			onClick = function()
				if profileMenu and not profileMenu.closed then profileMenu.close(); return end
				profileMenu = host.showProfileMenu(profile.instance, function()
					if not profile.instance.Parent then return end
					profile.setSelected(false)
					P.animate(chevron, "slide", { Rotation = 0 })
				end)
				if profileMenu and not profileMenu.closed then
					profile.setSelected(true)
					P.animate(chevron, "slide", { Rotation = 180 })
				end
			end,
		})
		local avatar = profileUI.avatar(profile.row, identity, theme.size.profileAvatar, 1)
		-- Whether a message can be sent, on the photo's corner. The ring is the card's own
		-- colour, so the dot reads as cut out of the photo.
		local status = P.frame(avatar, { name = "ProfileStatus", size = UDim2.fromOffset(theme.space.sm, theme.space.sm),
			position = UDim2.fromScale(1, 1), anchor = Vector2.new(1, 1), bg = theme.color.success,
			radius = theme.radius.pill, zIndex = 3 })
		P.stroke(status, theme.color.surface, theme.stroke.focus)
		local profileText = P.column(profile.row, {
			name = "ProfileIdentity",
			size = UDim2.new(0, 0, 0, identityHeight),
			flex = "Fill",
			gap = theme.space.none,
			alignY = "Center",
			layoutOrder = 2,
		})
		P.text(profileText, {
			name = "ProfileName",
			text = identity.name,
			role = STRONG_ROLE,
			size = UDim2.new(1, 0, 0, theme.text[STRONG_ROLE].height),
			alignY = "Bottom",
			color = theme.color.text,
			truncate = true,
			layoutOrder = 1,
		})
		local profileDetail = P.text(profileText, {
			name = "ProfileProvider",
			text = profileUI.providerLabel(),
			visible = not short,
			role = ROW_ROLE,
			size = UDim2.new(1, 0, 0, theme.text[ROW_ROLE].height),
			alignY = "Top",
			color = theme.color.textTertiary,
			truncate = true,
			layoutOrder = 2,
		})
		local function syncProfile()
			local ready = providers.admissionProblem() == nil
			profileDetail.Text = profileUI.providerLabel()
			profileDetail.TextColor3 = ready and theme.color.textTertiary or theme.color.warn
			status.BackgroundColor3 = ready and theme.color.success or theme.color.warn
		end
		syncProfile()
		chevron = P.frame(profile.row, {
			name = "ProfileChevron",
			size = UDim2.fromOffset(ROW_ICON, ROW_ICON),
			layoutOrder = 3,
		})
		icons.chevron(chevron, ROW_ICON, theme.color.textTertiary, "up")

		-- What the list currently shows, as a string.
		--
		-- The list is rebuilt from destroyed instances, and everything that can change it
		-- -- a new thread, a rename, a delete, a switch, a busy transition, a place
		-- resolving -- arrives as the same signal with no description of what moved. So
		-- the cheap thing is to ask whether the answer would differ before spending
		-- thirty instances per row finding out that it would not.
		--
		-- This is the stutter. `session.emit` fires listChanged on send, and app.syncNav
		-- runs on every status event -- of which a turn emits one per step plus one per
		-- request -- and each of those was tearing down and rebuilding every row in the
		-- sidebar. A twelve-conversation client spent about 1800 instance constructions
		-- per turn redrawing a list whose contents had not changed since the first one.
		local function listSignature()
			local parts = { tostring(sessions.activeId) }
			for _, group in ipairs(sessions.groups()) do
				-- `current` decides whether the header offers a new conversation here.
				parts[#parts + 1] = string.format("%s|%s|%s|%s",
					tostring(group.id), tostring(group.label),
					isCollapsed(group) and "-" or "+", group.current and "here" or "-")
				for _, session in ipairs(group.sessions) do
					parts[#parts + 1] = string.format("%s\1%s\1%s\1%s\1%s",
						tostring(session.id), tostring(session.title),
						session.busy and "b" or "-", session.ephemeral and "e" or "-", metadata.label(session.metadata))
				end
			end
			return table.concat(parts, "\2")
		end

		-- The list, only if it would look different. `force` is for the paths that know
		-- it changed for a reason the signature cannot see -- a fold, a theme rebuild.
		local function refreshHistory(force)
			if not sidebar.Parent then return false end
			local signature = listSignature()
			if not force and signature == handle.signature then return false end
			handle.signature = signature
			handle.renderHistory()
			return true
		end
		-- Host scripts can create many background conversations in one turn. Keep
		-- one pending layout instead of rebuilding the full list for each signal.
		local updateHistory, cancelHistory = clock.debounce(function() refreshHistory(false) end, 0)
		function handle.syncHistory(force)
			if force then cancelHistory(); return refreshHistory(true) end
			if not sidebar.Parent or listSignature() == handle.signature then return false end
			updateHistory(); return true
		end

		function handle.refresh()
			syncProfile()
			local left, entered
			for id, entry in pairs(modes) do
				local selected = host.panel == id
				-- refresh runs on every status event of a turn; only a change repaints.
				if selected ~= entry.selected then
					entry.selected = selected
					if selected then entered = entry.button.instance else left = entry.button.instance end
					local colour = selected and theme.color.text or theme.color.textTertiary
					entry.button.setSelected(selected)
					P.animate(entry.label, "hover", { TextColor3 = colour })
					tint(entry.icon, colour)
				end
			end
			if left and entered then P.carry(left, entered, theme.color.surfaceActive, theme.radius.md) end
			local onVault = host.panel == "vault"
			if vaultButton.selected ~= onVault then
				local colour = onVault and theme.color.text or theme.color.textSecondary
				vaultButton.setSelected(onVault)
				if vaultLabel then P.animate(vaultLabel, "hover", { TextColor3 = colour }) end
				tint(vaultIcon, colour)
			end
			if handle.back then
				handle.back.setEnabled(host.canBack())
				handle.forward.setEnabled(host.canForward())
			end
			handle.syncMore()
			handle.syncHistory()
		end

		handle.signature = listSignature()

		-- The list is the app's own state: a new thread, a rename, a delete or a switch
		-- all have to show up here without the panel knowing this exists.
		local unsubscribeSessions = sessions.listChanged:connect(function()
			if not sidebar.Parent then return end
			handle.syncHistory()
		end)
		local unsubscribeProviders = providers.changed:connect(function()
			if not sidebar.Parent then return end
			syncProfile()
		end)
		local unsubscribePlace = place.changed:connect(function()
			if not sidebar.Parent then return end
			-- The place decides a group's label, which the signature covers.
			handle.syncHistory()
		end)
		-- Only count changes affect navigation. Streaming text and tool progress must
		-- not schedule a new delayed task or postpone the count indefinitely.
		local agentCount = #subagent.running()
		local refreshAgents, cancelAgents = clock.debounce(function()
			if not sidebar.Parent then return end
			handle.syncMore()
		end, 0.3)
		local unsubscribeAgents = subagent.changed:connect(function()
			local count = #subagent.running()
			if count == agentCount then return end
			agentCount = count
			refreshAgents()
		end)

		sidebar.Destroying:Connect(function()
			pcall(unsubscribeSessions)
			pcall(unsubscribeProviders)
			pcall(unsubscribePlace)
			pcall(unsubscribeAgents)
			cancelAgents()
			cancelHistory()
		end)

		handle.instance = sidebar
		return handle
	end

	return M
end
