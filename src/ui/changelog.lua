-- The What's New modal: release notes as one continuous document.
--
-- Reads runtime/changelog, one entry per version, newest first. Entries mount in
-- small batches as the reader scrolls through the modal body. Each one is a title,
-- a line saying which version it is and when it shipped, and its changes; a
-- hairline separates it from the release above.
return function(env)
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local overlay = env.require("ui/overlay")
	local changelog = env.require("runtime/changelog")
	local clipboard = env.require("runtime/clipboard")
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")

	local M = {}
	local cancelAutomatic
	local OPEN_DELAY = 1.2
	local RELEASE_BATCH = 2

	function M.show(options)
		local current = options and options.automatic and changelog.current() or nil
		if options and options.automatic and not current then return nil end
		local modal = overlay.modal({
			title = "What's new",
			width = theme.size.modalWide,
			height = theme.size.modalHistory,
			scroll = true,
		})
		if not modal then return nil end

		local releases = changelog.all(current and current.version)
		local latestVersion = releases[1] and releases[1].version
		local indexText = {}
		for index, release in ipairs(releases) do
			local terms = { release.version, release.title or "", release.date or "", release.highlights or "" }
			for _, section in ipairs(release.sections or {}) do
				terms[#terms + 1] = section.label or section.category
				for _, item in ipairs(section.items or {}) do terms[#terms + 1] = item end
			end
			indexText[index] = table.concat(terms, " "):lower()
		end
		local count = P.text(modal.content, { name = "ReleaseSearchCount", text = "", role = "caption",
			auto = "Y", wrap = true, color = theme.color.textSecondary, layoutOrder = -1 })

		local function drawRelease(release, index)
			local card = P.column(modal.content, {
				name = "Release_" .. release.version,
				size = UDim2.new(1, 0, 0, 0),
				auto = "Y",
				padding = { top = index > 1 and theme.space.md or 0, bottom = theme.space.sm },
				gap = theme.space.md,
				layoutOrder = index,
			})
			if index > 1 then P.divider(card, { layoutOrder = 0 }) end

			local head = P.column(card, { name = "Head", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				gap = theme.space.hair, layoutOrder = 1 })
			P.text(head, {
				name = "Title",
				text = release.title,
				role = "heading",
				color = theme.color.text,
				wrap = true,
				auto = "Y",
				size = UDim2.new(1, 0, 0, 0),
				layoutOrder = 1,
			})
			local meta = { "v" .. release.version, release.date }
			if release.version == latestVersion then table.insert(meta, 2, "latest") end
			P.text(head, {
				name = "Version",
				text = table.concat(meta, " \194\183 "),
				role = "caption",
				color = theme.color.textTertiary,
				wrap = true,
				auto = "Y",
				size = UDim2.new(1, 0, 0, 0),
				layoutOrder = 2,
			})

			if release.highlights and release.highlights ~= "" then
				P.text(card, {
					name = "Highlights",
					text = release.highlights,
					role = "small",
					line = theme.line.reading,
					color = theme.color.text,
					wrap = true,
					auto = "Y",
					size = UDim2.new(1, 0, 0, 0),
					layoutOrder = 3,
				})
			end

			for sectionIndex, section in ipairs(release.sections or {}) do
				local group = P.column(card, {
					name = "Category_" .. section.category,
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = theme.space.xs,
					layoutOrder = 10 + sectionIndex,
				})

				P.text(group, {
					name = "Section_" .. section.category,
					text = section.label or section.category,
					role = "label",
					wrap = true,
					color = theme.color.text,
					auto = "Y",
					size = UDim2.new(1, 0, 0, 0),
					layoutOrder = 1,
				})

				local list = P.column(group, {
					name = "Items_" .. section.category,
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = theme.space.xs,
					layoutOrder = 2,
				})

				local smallRole = theme.textRole("small")
				local markerWidth = theme.space.sm
				-- A wrapped line ends at the font's height, so each item reserves the rest.
				local lineGap = math.max(0, smallRole.height - math.ceil(smallRole.size * 1.1))
				for _, item in ipairs(section.items or {}) do
					local itemRow = P.row(list, {
						size = UDim2.new(1, 0, 0, 0),
						auto = "Y",
						gap = theme.space.xs,
						alignY = "Top",
					})
					P.text(itemRow, {
						name = "Marker",
						text = "\194\183",
						role = "small",
						line = smallRole.line,
						color = theme.color.textTertiary,
						align = "Right",
						alignY = "Top",
						size = UDim2.new(0, markerWidth, 0, smallRole.height),
						layoutOrder = 1,
					})
					P.text(itemRow, {
						padding = { bottom = lineGap },
						text = item,
						role = "small",
						line = smallRole.line,
						color = theme.color.textSecondary,
						wrap = true,
						auto = "Y",
						alignY = "Top",
						size = UDim2.new(1, -(markerWidth + theme.space.xs), 0, 0),
						layoutOrder = 2,
					})
				end
			end
			return card
		end

		local cards, matches = {}, {}
		local more
		local scroll = modal.scroll.instance
		local rendering = false
		local function showMore()
			if modal.closed or rendering then return end
			rendering = true
			for index = #cards + 1, math.min(#cards + RELEASE_BATCH, #matches) do
				cards[index] = drawRelease(matches[index], index)
			end
			more.instance.Visible = #cards < #matches
			rendering = false
		end
		more = P.button(modal.content, { name = "ShowMoreReleases", text = "Show more releases", variant = "ghost", size = "sm",
			layoutOrder = #releases + 1, onClick = showMore })
		scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			if #cards < #matches and scroll.CanvasPosition.Y > 0 and modal.scroll.atBottom(theme.size.control) then showMore() end
		end)

		local function filter(query)
			if modal.closed then return end
			local terms = {}
			for term in query:sub(1, 160):lower():gmatch("%S+") do terms[#terms + 1] = term end
			local filtered, unchanged = {}, true
			for index, release in ipairs(releases) do
				local visible = true
				for _, term in ipairs(terms) do
					if not indexText[index]:find(term, 1, true) then visible = false; break end
				end
				if visible then
					filtered[#filtered + 1] = release
					if matches[#filtered] ~= release then unchanged = false end
				end
			end
			local total = #filtered
			count.Text = total == 0 and "No matching releases." or string.format("%d release%s", total, total == 1 and "" or "s")
			if unchanged and #matches == total then return end
			rendering = true
			matches = filtered
			for _, card in ipairs(cards) do card:Destroy() end
			cards = {}
			scroll.CanvasPosition = Vector2.new(0, 0)
			rendering = false
			showMore()
		end
		more.instance.Visible = false
		local updateSearch, cancelSearch = clock.debounce(filter, 0.12)
		modal.card.Destroying:Connect(cancelSearch)
		local search = P.field(modal.content, { name = "ReleaseSearch", placeholder = "Find a release or change", layoutOrder = -2,
			onChange = updateSearch })
		filter("")

		P.button(modal.footer, { name = "ClearReleaseSearch", text = "Clear search", variant = "ghost", size = "sm", layoutOrder = 2,
			onClick = function() search.clear(); search.focus() end })
		P.button(modal.footer, { name = "CopyLatestRelease", text = "Copy latest", variant = "secondary", size = "sm", layoutOrder = 3,
			enabled = releases[1] ~= nil, onClick = function()
				local release = releases[1]
				if not release then return end
				local lines = { "Project UAI " .. release.version .. " - " .. release.title, release.date, release.highlights or "" }
				for _, section in ipairs(release.sections or {}) do
					lines[#lines + 1] = "\n" .. (section.label or section.category)
					for _, item in ipairs(section.items or {}) do lines[#lines + 1] = "- " .. item end
				end
				local ok, why = clipboard.write(table.concat(lines, "\n"))
				overlay.toast(ok and "Release notes copied." or why, ok and "good" or "warn")
			end })
		P.button(modal.footer, {
			text = "Close",
			layoutOrder = 1,
			variant = "ghost",
			size = "sm",
			onClick = function() modal.close() end,
		})
		-- Consume the pending release prompt after its contents are built.
		-- Manual access also avoids a redundant automatic open afterward.
		changelog.markRead(current and current.version)
		changelog.markShown()
		return modal
	end

	-- App startup starts this owned watch after all bootstrap work has finished.
	-- Hidden embeddings retain the notice until their normal window is shown.
	function M.oncePerRelease(app)
		if cancelAutomatic then cancelAutomatic() end
		if not changelog.shouldShowAutomatically() or not app or not app.screen then return function() end end
		local alive, pending, destroyed = true, nil, nil
		local function cancel()
			alive = false
			if pending then pcall(task.cancel, pending); pending = nil end
			if destroyed then destroyed:Disconnect(); destroyed = nil end
			if cancelAutomatic == cancel then cancelAutomatic = nil end
		end
		local attempt
		attempt = function()
			pending = nil
			if not alive then return end
			if not changelog.shouldShowAutomatically() or app.disposed or not app.screen.Parent then cancel(); return end
			local ok, focused = pcall(function() return env.uis:GetFocusedTextBox() end)
			if app.startupReady ~= true or app.screen.Enabled == false or not app.window or not app.window.visible
				or config.accessProblem() or config.vaultStatus().busy or #overlay.open > 0
				or not ok or focused or env.require("agent/session").busyCount() > 0 then
				pending = clock.delay(OPEN_DELAY, attempt)
				return
			end
			local modal = M.show({ automatic = true })
			if modal then cancel()
			else pending = clock.delay(OPEN_DELAY, attempt) end
		end
		cancelAutomatic = cancel
		destroyed = app.screen.Destroying:Connect(cancel)
		pending = clock.delay(OPEN_DELAY, attempt)
		return cancel
	end

	-- The menu row's label, with the unread marker when the running version
	-- has notes the user has not opened. Kept here so the menu and the modal
	-- cannot drift apart on what "new" means.
	function M.menuLabel()
		if changelog.isUnread() then
			return "What's new \226\128\162"
		end
		return "What's new"
	end

	return M
end
