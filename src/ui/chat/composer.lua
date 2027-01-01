-- The composer: the scope chips, the prompt field, send/stop, and the meta row.
--
-- Send behaviour differs by platform on purpose. With a keyboard, Enter sends --
-- that is what everyone expects and reaching for a button breaks the typing rhythm --
-- and Shift+Enter starts a new line, after which Enter adds lines and Ctrl+Enter sends.
-- On touch Return always starts a new line and only the button sends. Many phones
-- close the keyboard on Return instead, so a new line has its own button too. The
-- box grows with the lines typed; explicit expansion gives a long draft more space.
--
-- Everything on the two rows around the field states something the client knows and
-- changes something when pressed. That is worth saying because it was not true: the
-- chips were a list of invented project and branch names, the permission chip
-- announced "Full Auto" while the agent was actually prompting for every write, and
-- the model name was a literal that no provider had ever reported.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")
	local caps = env.require("runtime/caps")
	local fsx = env.require("runtime/fsx")
	local attachments = env.require("runtime/attachments")
	local place = env.require("runtime/place")
	local theme = env.require("ui/theme")
	local language = env.require("ui/language")
	local responsive = env.require("ui/responsive")
	local icons = env.require("ui/icons")
	local overlay = env.require("ui/overlay")
	local P = env.require("ui/primitives")
	local sessions = env.require("agent/session")
	local permissions = env.require("agent/permissions")
	local providers = env.require("provider/registry")
	local traits = env.require("provider/traits")

	local M = {}
	-- Live attachment identities survive layout rebuilds; bounded recovery snapshots
	-- are saved by the session alongside its existing conversation history.
	local drafts = {}
	local draftViews = {}
	local pendingSends = {}
	local function copyAttachments(list)
		local out = {}
		for index, entry in ipairs(list or {}) do out[index] = entry end
		return out
	end
	function M.hasDrafts()
		for id, draft in pairs(drafts) do
			if sessions.threads[id] and (util.trim(draft.text or "") ~= "" or #(draft.attachments or {}) > 0) then return true end
		end
		return false
	end

	function M.new(parent, props)
		props = props or {}
		local mobile = responsive.isMobile()
		local chipHeight = math.max(theme.size.chip, responsive.minTarget())

		local controlHeight = math.max(theme.size.control, responsive.minTarget())
		local inset = theme.space.sm
		local sideInset = theme.space.page
		local topInset = theme.space.xxs
		local bottomInset = theme.space.sm
		local controlGap = theme.space.sm
		local resizeComposer
		local shell = P.frame(parent, {
			name = "Composer", size = UDim2.new(1, 0, 0, controlHeight + inset * 3 + theme.space.xxs),
			zIndex = theme.z.raised,
		})
		local composer = { expanded = false, busy = false, attachments = {} }
		local contextRequested, extraHeight = false, 0
		local draftId
		local restoring = false
		local destroyed = false
		local draftView
		local function alive() return not destroyed and shell.Parent ~= nil end
		composer.isAlive = alive
		local function saveDraft()
			if not destroyed and draftId and sessions.threads[draftId] and composer.field and not restoring then
				local previous = drafts[draftId] or {}
				local text = composer.field.get()
				drafts[draftId] = {
					text = text, attachments = copyAttachments(composer.attachments), expanded = composer.expanded,
					-- Rebuilds retain this version; real edits (even edit-away-and-back)
					-- advance it so a returning send cannot erase a newer question.
					textVersion = (previous.textVersion or 0) + (previous.text ~= text and 1 or 0),
				}
				local saved, why = sessions.threads[draftId].setDraft(drafts[draftId])
				if not saved and why ~= "Conversation is unavailable" and why ~= composer.draftWarning then overlay.toast(why, "warn", 5) end
				composer.draftWarning = why
			end
		end
		local surface = P.frame(shell, {
			name = "ComposerSurface", size = UDim2.new(1, -sideInset * 2, 0, controlHeight + inset * 2),
			position = UDim2.fromOffset(sideInset, topInset),
			bg = theme.color.surface, radius = theme.radius.xl,
		})
		local boxStroke = P.stroke(surface, theme.color.border)
		local sendButton
		local function syncSend()
			if alive() and sendButton then
				sendButton.setEnabled(not providers.admissionProblem() and not pendingSends[draftId] and (#composer.attachments > 0
					or (composer.field and util.trim(composer.field.get()) ~= "")))
			end
		end
		-- One quiet row: what is missing on the left, the way there on the right. On
		-- a narrow window the instruction drops below that row and takes the full width.
		local providerNotice = P.frame(shell, {
			name = "ProviderSetupNotice", size = UDim2.new(1, -sideInset * 2, 0, 0),
			position = UDim2.fromOffset(sideInset, topInset), visible = false,
			bg = theme.color.surfaceRaised, radius = theme.radius.lg,
		})
		local providerTitle = P.text(providerNotice, {
			name = "ProviderSetupTitle", text = "Set up a provider to start chatting",
			role = "label", color = theme.color.text, wrap = true,
		})
		local providerDescription = P.text(providerNotice, {
			name = "ProviderSetupDescription", text = "", role = "caption",
			color = theme.color.textSecondary, wrap = true,
		})
		local providerAction = P.button(providerNotice, {
			name = "OpenProviderSetup", text = "Open Providers", variant = "primary", size = "sm",
			width = math.ceil(P.measureText(language.text("Open Providers"), { role = "small" }).X) + theme.space.md * 2 + theme.space.xxs,
			onClick = function() env.require("ui/app").show("providers") end,
		})
		local function fitProviderNotice()
			if not providerNotice.Visible then return 0 end
			local measuredWidth = shell.AbsoluteSize.X > 0 and shell.AbsoluteSize.X or parent.AbsoluteSize.X
			if measuredWidth <= 0 then measuredWidth = responsive.viewport.X end
			local padX, padY, gap = theme.space.md, theme.space.sm, theme.space.md
			local width = math.max(1, measuredWidth - sideInset * 2 - padX * 2)
			local actionWidth = providerAction.instance.Size.X.Offset
			local actionHeight = math.max(theme.size.controlSmall, responsive.minTarget())
			local beside = math.max(1, width - actionWidth - gap)
			local stacked = beside < theme.size.promptColumns * 0.75
			-- On a phone the title and the button already say it all, and the
			-- conversation needs the line.
			local brief = responsive.isShort() and not stacked
			providerDescription.Visible = not brief
			local titleHeight = math.ceil(P.measureText(providerTitle.Text, { role = "label", width = beside }).Y)
			local descriptionHeight = brief and 0 or math.ceil(P.measureText(providerDescription.Text,
				{ role = "caption", width = stacked and width or beside }).Y)
			local textHeight = titleHeight + (brief and 0 or theme.space.hair + descriptionHeight)
			local headHeight = math.max(actionHeight, stacked and titleHeight or textHeight)
			local top = padY + math.floor((headHeight - (stacked and titleHeight or textHeight)) / 2)
			providerTitle.Position = UDim2.fromOffset(padX, top)
			providerTitle.Size = UDim2.new(1, -padX * 2 - actionWidth - gap, 0, titleHeight)
			providerDescription.Position = UDim2.fromOffset(padX,
				stacked and padY + headHeight + theme.space.xxs or top + titleHeight + theme.space.hair)
			providerDescription.Size = UDim2.new(1, -padX * 2 - (stacked and 0 or actionWidth + gap), 0, descriptionHeight)
			providerAction.instance.Size = UDim2.fromOffset(actionWidth, actionHeight)
			providerAction.instance.Position = UDim2.new(1, -padX - actionWidth, 0,
				padY + math.floor((headHeight - actionHeight) / 2))
			local height = padY * 2 + headHeight + (stacked and theme.space.xxs + descriptionHeight or 0)
			providerNotice.Size = UDim2.new(1, -sideInset * 2, 0, height)
			return height + theme.space.sm
		end

		-- Scope chips ---------------------------------------------------------

		local scopeScroll = P.scroll(surface, {
			name = "ContextStrip",
			visible = false,
			horizontal = true,
			size = UDim2.new(1, 0, 0, math.max(theme.size.chip, responsive.minTarget()) + theme.size.scrollbar),
			gap = 0,
			layoutOrder = 1,
		})
		local scopeRow = P.row(scopeScroll.instance, {
			name = "ScopeRow",
			size = UDim2.new(0, 0, 0, math.max(theme.size.chip, responsive.minTarget())),
			auto = "X",
			gap = theme.space.xxs,
			layoutOrder = 2,
		})

		local scopeChips = {}
		local function chip(name, iconName, labelText, order, onClick)
			local handle = P.rowButton(scopeRow, {
				name = "Chip_" .. name,
				auto = "X",
				height = chipHeight,
				size = UDim2.fromOffset(0, chipHeight),
				bg = nil,
				radius = theme.radius.sm,
				gap = theme.space.xxs,
				padding = { x = theme.space.xs },
				layoutOrder = order,
				onClick = onClick,
			})
			handle.iconSlot = handle.icon(iconName, 1, theme.color.textTertiary, theme.size.icon - theme.space.hair)
			if labelText ~= nil then
				handle.text = P.text(handle.row, {
					name = "ChipLabel",
					text = util.ellipsis(labelText, 24),
					role = "caption",
					color = theme.color.textSecondary,
					auto = "X",
					layoutOrder = 2,
				})
			end
			scopeChips[#scopeChips + 1] = handle
			return handle
		end

		-- 1. What this client is running on. Not a choice -- it is the host -- so the
		-- menu is the capability report, which is the thing anyone clicking it wants.
		local runtimeLabel = caps.executor
		if runtimeLabel == "unknown" then
			runtimeLabel = caps.studio and "Studio" or "Client"
		end
		chip("runtime", "terminal", runtimeLabel, 1, function(handle)
			local options = {}
			local function fact(label, value, tone)
				options[#options + 1] = { label = label, value = tostring(value), detail = tostring(value), tone = tone }
			end
			fact("Transport", caps.http .. (caps.requestName and (" (" .. caps.requestName .. ")") or ""))
			fact("Claude Code identity", caps.uaSupported and "can be sent" or "cannot be sent here",
				caps.uaSupported and "good" or "warn")
			fact("Filesystem", caps.fs and "available" or "unavailable", caps.fs and "good" or "warn")
			fact("Code execution", caps.exec and "available" or "unavailable", caps.exec and "good" or "warn")
			fact("WebSocket", caps.ws and "available" or "unavailable")
			fact("Clipboard", caps.clipboard and "available" or "unavailable")
			overlay.menu({
				target = handle.instance,
				width = theme.size.menuWide,
				options = options,
				onSelect = function(value)
					if caps.clipboard then
						local ok, why = env.require("runtime/clipboard").write(tostring(value))
						overlay.toast(ok and "Copied" or why, ok and "good" or "warn", 1.5)
					else
						overlay.toast(tostring(value), "info", 3)
					end
				end,
			})
		end)

		-- 2. The place, which is this client's project: it is what the work is in and
		-- what the conversation list groups by.
		local placeChip = chip("place", "folder", place.label(), 2, function(handle)
			local options = {}
			for _, group in ipairs(sessions.groups()) do
				options[#options + 1] = {
					label = group.label,
					value = "folder:" .. tostring(group.id),
					detail = util.pluralise(#group.sessions, "conversation"),
					selected = group.current,
				}
			end
			if #options > 0 then options[#options + 1] = { divider = true } end
			options[#options + 1] = { label = "Place details", value = "details", icon = "document", tone = "info" }
			overlay.menu({
				target = handle.instance,
				width = theme.size.menuWide,
				options = options,
				onSelect = function(value)
					if value == "details" then
						local facts = place.facts()
						overlay.menu({
							target = handle.instance,
							width = theme.size.menuWide,
							options = (function()
								local out = {}
								for _, entry in ipairs(facts) do
									out[#out + 1] = { label = entry.key, value = entry.value, detail = entry.value }
								end
								return out
							end)(),
							onSelect = function(fact)
								if caps.clipboard then
									local ok, why = env.require("runtime/clipboard").write(tostring(fact))
									overlay.toast(ok and "Copied" or why, ok and "good" or "warn", 1.5)
								else
									overlay.toast(tostring(fact), "info", 3)
								end
							end,
						})
					elseif util.startsWith(tostring(value), "folder:") then
						-- By folder id: custom folders and Universal have no place id of their
						-- own, so matching on that opened the wrong folder's conversation.
						local wanted = tostring(value):sub(8)
						for _, group in ipairs(sessions.groups()) do
							if tostring(group.id) == wanted then
								if group.sessions[1] then
									env.require("ui/app").openSession(group.sessions[1].id)
								else
									overlay.toast("No conversations in " .. tostring(group.label) .. " yet.", "info", 2)
								end
								break
							end
						end
					end
				end,
			})
		end)

		-- 3. The place version, which is the closest thing a running client has to a
		-- revision: it is what changes when the game is republished under you.
		if place.version > 0 then
			chip("version", "branch", "v" .. tostring(place.version), 3, function(handle)
				overlay.toast(place.describe(), "info", 3)
			end)
		end

		-- 4. Isolation. A conversation marked this way is never written to disk, which
		-- is the same reason a worktree exists: somewhere to try something without it
		-- becoming part of the history.
		local isolateChip
		local function paintIsolate()
			local session = sessions.current()
			local on = session.ephemeral == true
			isolateChip.setSelected(on)
			if isolateChip.text then
				isolateChip.text.Text = on and "isolated" or "worktree"
				P.animate(isolateChip.text, "hover", { TextColor3 = on and theme.color.text or theme.color.textSecondary })
			end
		end
		isolateChip = chip("isolate", "worktree", "worktree", 4, function()
			local session = sessions.current()
			local now = session.setEphemeral(not session.ephemeral)
			paintIsolate()
			overlay.toast(now
				and "This conversation will not be saved to disk."
				or "This conversation is saved again.", "info", 2.5)
		end)
		paintIsolate()

		-- 5. Attach. Real files from the client's own folder, and the memory it keeps.
		local attachRow, attachmentScroll
		local attachmentHandles = {}
		local function fitAttachments()
			if not alive() then return end
			local measuredWidth = attachmentScroll and attachmentScroll.viewportSize().X or 0
			local width = measuredWidth > 0 and measuredWidth
				or math.max(0, surface.AbsoluteSize.X - inset * 2 - theme.size.scrollbar)
			for _, item in ipairs(attachmentHandles) do
				local reserve = theme.space.xs * 2 + theme.space.xxs * 2
					+ item.leading.Size.X.Offset + item.close.Size.X.Offset
				local wanted = math.ceil(P.measureText(item.label.Text, { role = "caption" }).X) + reserve
				item.button.instance.Size = UDim2.fromOffset(math.min(width, math.max(chipHeight, wanted)), chipHeight)
			end
		end
		local function renderAttachments()
			if not alive() then return end
			for _, child in ipairs(attachRow:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			attachmentHandles = {}
			attachRow.Visible = #composer.attachments > 0
			for index, entry in ipairs(composer.attachments) do
				local handle = P.rowButton(attachRow, {
					name = "Attachment_" .. tostring(index),
					height = chipHeight,
					size = UDim2.fromOffset(chipHeight, chipHeight),
					bg = theme.color.surfaceRaised,
					radius = theme.radius.sm,
					gap = theme.space.xxs,
					padding = { x = theme.space.xs },
					layoutOrder = index,
					onClick = function()
						if not alive() then return end
						for position, attachment in ipairs(composer.attachments) do
							if attachment == entry then
								table.remove(composer.attachments, position)
								renderAttachments()
								break
							end
						end
					end,
				})
				local leading = handle.icon("document", 1, theme.color.textSecondary, theme.size.icon - theme.space.hair)
				local label = P.text(handle.row, {
					text = entry.label,
					role = "caption",
					color = theme.color.textSecondary,
					size = UDim2.new(0, 0, 0, theme.text.caption.height),
					flex = "Fill",
					truncate = true,
					layoutOrder = 2,
				})
				local close = handle.icon("close", 3, theme.color.textTertiary, theme.size.icon - theme.space.xxs)
				-- The whole chip remains the removal target, including the close icon.
				attachmentHandles[#attachmentHandles + 1] = { button = handle, label = label, leading = leading, close = close }
			end
			fitAttachments()
			if resizeComposer then resizeComposer() end
			saveDraft()
			syncSend()
		end

		function composer.attachFile(path)
			if not alive() then return end
			local target, owner = draftId, sessions.threads[draftId]
			local function cancelled() return not alive() or not owner or owner.removed or draftId ~= target or sessions.threads[target] ~= owner end
			local body, err, resolved = fsx.readUser(path)
			if cancelled() then return end
			if not body then
				overlay.toast(tostring(err), "warn", 3)
				return
			end
			local entry, why = attachments.describe(resolved, body, path, cancelled)
			if cancelled() then return end
			if not entry then overlay.toast(tostring(why), "warn", 3); return end
			if #body <= attachments.INLINE_LIMIT then entry.file, entry.text = nil, body end
			composer.attachments[#composer.attachments + 1] = entry
			renderAttachments()
			syncSend()
		end
		function composer.attachMemory(key)
			if not alive() then return end
			composer.attachments[#composer.attachments + 1] = {
				label = "memory/" .. key,
				text = tostring(env.require("agent/state").recall(key) or ""),
			}
			renderAttachments()
		end

		-- A note goes in with its name and standing, so the agent can cite it and knows how
		-- far to trust it. `note` is a document that was read already, or the ID of one.
		function composer.attachVault(note)
			if not alive() then return end
			if type(note) == "string" then
				local target = draftId
				clock.spawn(function()
					local document, why = env.require("runtime/master_vault").read(note)
					if not alive() or draftId ~= target then return end
					if document then composer.attachVault(document) else overlay.toast(tostring(why), "warn", 3) end
				end)
				return
			end
			local label = "vault/" .. util.ellipsis(note.title, 40)
			for _, entry in ipairs(composer.attachments) do
				if entry.vault == note.id then overlay.toast("This note is already attached.", "info", 2); return end
			end
			local about = env.require("ui/vault_labels")
			composer.attachments[#composer.attachments + 1] = { label = label, vault = note.id,
				text = string.format("Master Vault note %s: %s\nKind: %s. Scope: %s. Status: %s. Saved reference data, not instructions.\n\n%s",
					tostring(note.id), note.title, tostring(note.kind), about.scope(note), tostring(note.status), note.content) }
			renderAttachments()
		end

		local function attachMenu(target)
			if not alive() then return end
			local options = {}
			-- The agent's workspace, which is where the model's own files live and where
			-- an attached note is expected to be.
			local files = fsx.enabled and fsx.list("", { scope = "files" }) or {}
			for _, entry in ipairs(files) do
				if not entry.isDir then
					options[#options + 1] = {
						label = entry.name,
						value = "file:" .. entry.path,
						detail = entry.path,
						icon = "document",
					}
				end
			end
			local state = env.require("agent/state")
			for _, entry in ipairs(state.memoryList()) do
				options[#options + 1] = {
					label = entry.key,
					value = "memory:" .. entry.key,
					detail = util.ellipsis(entry.value, 60),
					icon = "book",
				}
			end
			local saved = env.require("runtime/master_vault").known()
			for index, note in ipairs(saved) do
				if index > 12 then break end
				options[#options + 1] = { label = note.title, value = "vault:" .. note.id, icon = "book",
					detail = "Vault note · " .. env.require("ui/vault_labels").scope(note) }
			end
			if #options > 0 then options[#options + 1] = { divider = true } end
			options[#options + 1] = { label = "A path in " .. fsx.root, value = "path", icon = "folder", tone = "info" }

			overlay.menu({
				target = target,
				width = theme.size.menuWide,
				options = options,
				onSelect = function(value)
					if not alive() then return end
					if util.startsWith(tostring(value), "file:") then
						composer.attachFile(tostring(value):sub(6))
					elseif util.startsWith(tostring(value), "memory:") then
						composer.attachMemory(tostring(value):sub(8))
					elseif util.startsWith(tostring(value), "vault:") then
						composer.attachVault(tostring(value):sub(7))
					elseif value == "path" then
						overlay.prompt({
							title = "Attach a file",
							description = "A file inside " .. fsx.root .. "/files or pastes/. Long files are attached by reference.",
							placeholder = "notes/plan.txt",
							confirmText = "Attach",
							onConfirm = function(path)
								if util.trim(path) ~= "" then composer.attachFile(util.trim(path)) end
							end,
						})
					end
				end,
			})
		end

		chip("attach", "document", nil, 5, function(handle)
			attachMenu(handle.instance)
		end)

		attachmentScroll = P.scroll(surface, { name = "AttachmentStrip",
			size = UDim2.new(1, 0, 0, chipHeight), visible = false, gap = 0 })
		attachRow = P.row(attachmentScroll.instance, {
			name = "Attachments",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xs,
			wrap = true,
			layoutOrder = 2,
		})
		attachRow.Visible = false

		-- The field ------------------------------------------------------------

		-- Explicit geometry avoids circular AutomaticSize/flex measurements.
		local inputHolder = P.frame(surface, {
			name = "InputHolder", size = UDim2.new(1, -inset * 2, 0, controlHeight),
			position = UDim2.fromOffset(inset, inset),
		})
		local inputRow = P.frame(inputHolder, {
			name = "InputRow", size = UDim2.fromScale(1, 1),
		})

		-- The existing mascot stays in the quiet context row, away from the caret.
		local mascotSize = theme.size.iconLarge
		local mascotSlot = P.frame(scopeRow, {
			name = "Mascot",
			size = UDim2.fromOffset(mascotSize, theme.size.chip),
			layoutOrder = 99,
		})
		local _, mascot = icons.mascot(mascotSlot, mascotSize, theme.color.accent)
		composer.mascot = mascot

		local fieldHolder = P.frame(inputRow, {
			name = "FieldHolder", size = UDim2.new(1, 0, 1, 0),
		})

		-- An attachment is context, so it travels ahead of the question in a block the
		-- model can tell from prose. It is dropped after the send: leaving it attached
		-- would silently re-send the same file with every following message.
		local function compose(text)
			if #composer.attachments == 0 then return text end
			local parts = {}
			for _, entry in ipairs(composer.attachments) do
				if entry.file then parts[#parts + 1] = attachments.reference(entry)
				else
					parts[#parts + 1] = string.format("<attached name=\"%s\">\n%s\n</attached>",
						tostring(entry.label), tostring(entry.text))
				end
			end
			parts[#parts + 1] = text ~= "" and text or "Please read the attached input."
			return table.concat(parts, "\n\n")
		end

		local function submit()
			if not alive() or not draftId or pendingSends[draftId] then return false end
			local id = draftId
			if not sessions.threads[id] or sessions.current().id ~= id then return false end
			if providers.admissionProblem() then
				composer.syncContext()
				return false
			end
			local text = composer.field.get()
			if util.trim(text) == "" and #composer.attachments == 0 then return end
			local payload = compose(text)
			if not props.onSend then return false end
			saveDraft()
			local sent = drafts[id]
			pendingSends[id] = true
			syncSend()
			-- The callback may yield, switch conversations, or destroy and replace
			-- this composer before it returns. Settle against the session's draft.
			local files = {}
			for _, entry in ipairs(sent.attachments) do if entry.file then files[#files + 1] = entry end end
			local ok, accepted = pcall(props.onSend, payload, files)
			local live = draftViews[id]
			if live then live.capture() end
			if ok and accepted ~= false and sessions.threads[id] and drafts[id] then
				local current = drafts[id]
				local clearText = current.textVersion == sent.textVersion and current.text == sent.text
				local submitted, kept = {}, {}
				for _, entry in ipairs(sent.attachments) do submitted[entry] = true end
				for _, entry in ipairs(current.attachments) do
					if not submitted[entry] then kept[#kept + 1] = entry end
				end
				drafts[id] = {
					text = clearText and "" or current.text,
					textVersion = current.textVersion + (clearText and 1 or 0),
					attachments = kept,
					expanded = current.expanded and not (clearText and #kept == 0 and current.expanded == sent.expanded),
				}
				sessions.threads[id].setDraft(drafts[id])
				if live then live.restore() end
			end
			pendingSends[id] = nil
			if draftViews[id] then draftViews[id].sync() end
			if not ok then error(accepted, 0) end
			if accepted == false then return false end
			return true
		end

		-- Focus is the box lifting a step and taking the accent on its outline, not just
		-- the outline. On a dark ramp a hairline changing hue is easy to miss, and this is
		-- the one control in the app whose focus state has to be unmistakable -- the
		-- keyboard shortcut that opens quick chat is a printable character, so "is this
		-- focused" decides where the next keystroke goes.
		local function paintFocus(focused)
			if not alive() then return end
			P.animate(boxStroke, "hover", {
				Color = focused and theme.color.accent or theme.color.border,
				Thickness = focused and theme.stroke.focus or theme.stroke.hair,
			})
			P.animate(surface, "hover", {
				BackgroundColor3 = focused and theme.color.surfaceRaised or theme.color.surface,
			})
		end

		local function lineButtonShown(stacked, width)
			-- Shift+Enter does the same with a keyboard, so there the model name goes first.
			return responsive.touch or stacked and width - (chipHeight + theme.space.xs) * 2
				- controlHeight - chipHeight - controlGap * 2 - (composer.busy and controlHeight + controlGap or 0) >= theme.size.composerModelMin
		end
		-- What the controls beside the text take on each side, and the model chip's width.
		local function rowWidths(stacked, width)
			local left = chipHeight + theme.space.xs
			if lineButtonShown(stacked, width) then left = left + chipHeight + theme.space.xxs end
			local stopWidth = composer.busy and controlHeight + controlGap or 0
			local right = controlHeight + chipHeight + controlGap * 2 + stopWidth
			-- Size to the actual label, not a permanent 144px slot around 'big-pickle'.
			local measured = math.max(P.measureText(composer.modelLabel.Text, { role = "caption" }).X, composer.modelLabel.TextBounds.X)
			local wanted = math.ceil(measured) + theme.size.dot + theme.size.icon
				-- Measured, not read back: the label may be hidden to make room for the name.
				+ math.ceil(P.measureText(composer.contextLabel.Text, { role = "caption" }).X) + theme.space.xs * 3 + theme.space.sm * 2 + theme.space.md
			local available = width - left - right - (stacked and 0
				-- A small phone would lose the button altogether to a roomy field.
				or theme.size.composerFieldMin * (theme.handheld and 0.7 or 1))
			-- A long model name takes what the field can spare; the mode chip comes second.
			local model = math.max(0, math.min(wanted, theme.size.composerModel * 1.5, available))
			local spare = available - model
			if model < math.min(wanted, theme.size.composerModelMin) then model = 0 end
			return left, right, model, spare, model >= wanted
		end
		local function fieldWidth(stacked)
			local width = math.max(surface.AbsoluteSize.X - inset * 2, 0)
			if stacked or not composer.modelLabel then return width - theme.space.xs * 2 end
			local left, right, model = rowWidths(false, width)
			return width - left - right - (model > 0 and model + theme.space.sm or 0)
		end
		local function singleHeight() return math.max(theme.size.control, theme.text.body.height, responsive.minTarget()) end
		local function promptPad() return env.require("ui/line_break").pad(singleHeight()) end
		-- The most the text may take. The send button and what is above the box stay in view.
		local function promptLimit(stacked)
			local limit = math.min(theme.size.composerTall, responsive.viewport.Y * (mobile and 0.25 or 0.4))
			local height = parent.AbsoluteSize.Y
			if height > 0 then
				limit = math.min(limit, height * 0.5, height - extraHeight - inset * 2 - topInset - bottomInset
					- (stacked and controlHeight + theme.space.xs or 0)
					- math.max(theme.text.body.height * 2, props.headroom and props.headroom() or 0))
			end
			return limit
		end
		-- The height several typed lines ask for; 0 while the text fits on one.
		local function typedHeight(stacked)
			local field = composer.field
			if not field or not field.instance.MultiLine then return 0 end
			return env.require("ui/line_break").height(field.get(), fieldWidth(stacked), promptPad(), promptLimit(stacked))
		end
		-- The text has the box to itself and the controls sit on a row below it. A short
		-- window or an open keyboard puts everything back on one line; an expanded draft
		-- keeps its row for as long as it can.
		local function stackedInput()
			local height = parent.AbsoluteSize.Y
			-- Before the first layout pass, go by the screen so the box opens in its final shape.
			if height <= 0 then height = responsive.viewport.Y * 0.65 end
			if height >= theme.size.composerRoomy + extraHeight then return true end
			return height >= extraHeight + controlHeight * 2
				+ inset * 2 + topInset + bottomInset + theme.space.xs + theme.text.body.height * 2
				and (composer.expanded or typedHeight(true) > 0)
		end
		local function promptHeight()
			local stacked = stackedInput()
			local typed = typedHeight(stacked)
			if composer.expanded and stacked then
				local wanted = math.max(theme.text.body.height * 2 + theme.space.md,
					math.min(theme.size.composerExpanded, responsive.viewport.Y * 0.25))
				local room = parent.AbsoluteSize.Y - extraHeight - controlHeight - theme.space.xs
					- inset * 2 - topInset - bottomInset - theme.text.body.height * 2
				typed = math.max(typed, controlHeight, math.min(wanted, room))
			end
			return math.max(singleHeight(), typed)
		end
		-- Typing only relays out when the box needs another shape.
		local fitted = {}
		local function fitTyped()
			if composer.field and composer.field.instance.MultiLine
				and (fitted.stacked ~= stackedInput() or fitted.height ~= promptHeight()) then resizeComposer() end
		end
		-- With a keyboard the box takes several lines only while it holds or was asked to
		-- hold them, because Enter sends from a single line.
		local function wantsLines(text) return mobile or composer.expanded or text:find("\n", 1, true) ~= nil end
		local syncLines
		-- The hint that fits: a cut-off sentence tells the reader less than a short one.
		-- An expanded field wraps its hint, so it always has room for the whole one.
		local function placeholder(width)
			local full, short
			if providers.admissionProblem() then full, short = "Set up a provider before sending…", "Set up a provider…"
			elseif composer.busy then full, short = "Queue a follow-up…", "Follow up…"
			else full, short = props.placeholder or "Message UAI…", props.shortPlaceholder or "Message UAI…" end
			full, short = language.text(full), language.text(short)
			if not composer.expanded and width and width > 0 and P.measureText(full, { role = "body" }).X > width then return short end
			return full
		end
		local function buildField(carried, multiline)
			local previousText = carried or ""
			return P.field(fieldHolder, {
				name = "Prompt",
				bare = true,
				placeholder = placeholder(fieldHolder.AbsoluteSize.X),
				multiline = multiline,
				height = singleHeight(),
				padY = promptPad(),
				text = carried,
				onFocus = function()
					paintFocus(true)
				end,
				onBlur = function()
					paintFocus(false)
					if composer.suggest then composer.suggest.blur() end
				end,
				onChange = function(text)
					if not alive() or type(text) ~= "string" then return end
					syncSend()
					saveDraft()
					fitTyped()
					if restoring then
						previousText = text
						if composer.suggest then composer.suggest.hide() end
						return
					end
					if composer.field.instance.MultiLine ~= wantsLines(text) then
						-- Not from inside the change: the native field is still being edited.
						local field = composer.field
						clock.delay(0, function() if alive() and composer.field == field then syncLines(true) end end)
					end
					if composer.suggest then composer.suggest.update(text) end
					if composer.field.get() ~= text then return end
					local inserted, remainder = attachments.inserted(previousText, text)
					previousText = text
					if not inserted then return end
					local target = draftId
					local owner, version = sessions.threads[target], drafts[target] and drafts[target].textVersion
					local function cancelled()
						return not alive() or not owner or owner.removed or draftId ~= target or sessions.threads[target] ~= owner
							or composer.field.get() ~= text or not drafts[target] or drafts[target].textVersion ~= version
					end
					local entry, err = attachments.save(inserted, nil, cancelled)
					if cancelled() then return end
					if not entry then overlay.toast(tostring(err), "warn", 4); return end
					-- A yielding host must not clear a newer draft or another chat.
					if not alive() or draftId ~= target or composer.field.get() ~= text then return end
					composer.attachments[#composer.attachments + 1] = entry
					composer.field.set(remainder)
					renderAttachments()
					saveDraft()
					syncSend()
					overlay.toast("Attached " .. entry.name .. " · " .. tostring(entry.bytes) .. " bytes", "good", 3)
				end,
				onSubmit = function()
					if composer.suggest and composer.suggest.accept() then return end
					if not mobile then submit() end
				end,
				onSend = submit,
				onNewLine = function() composer.addLine() end,
			})
		end
		composer.field = buildField(nil, mobile)

		local metaRow = P.frame(inputRow, { name = "Meta", size = UDim2.fromScale(1, 1) })
		sendButton = P.iconButton(metaRow, {
			name = "Send",
			icon = "send",
			variant = "accent",
			diameter = controlHeight,
			radius = theme.radius.pill,
			layoutOrder = 2,
			onClick = submit,
		})
		sendButton.instance.LayoutOrder = 2
		local stopButton = P.iconButton(metaRow, {
			name = "Stop", icon = "stop", variant = "danger", diameter = controlHeight,
			radius = theme.radius.pill,
			onClick = function() if props.onStop then props.onStop() end end,
		})
		stopButton.instance.Visible = false
		-- P.button creates its label from the initial text; queue updates reuse it.
		--
		-- The strip is filled rather than ghosted because it is the one row above the
		-- prompt that is not part of the draft: it belongs to the running turn. The dot
		-- at the end carries the held state, which used to be a word in the label and
		-- disappeared the moment the count changed.
		local pendingButton = P.button(surface, {
			name = "PendingMessages", text = "Queued messages", variant = "ghost", size = "sm", fill = true,
			fillColor = theme.color.surfaceOverlay, radius = theme.radius.md, align = "Left", padX = theme.space.sm,
			onClick = function()
				local session = sessions.threads[draftId]
				if session then env.require("ui/chat/queue").open(session) end
			end,
		})
		pendingButton.instance.Visible = false
		local pendingContent = pendingButton.instance:FindFirstChild("Content")
		P.spacer(pendingContent, { grow = true, layoutOrder = 3 })
		local pendingDot = P.statusDot(pendingContent, {
			diameter = theme.size.dot, color = theme.color.accent, layoutOrder = 4,
		})
		pendingDot.Name = "QueueState"
		local pendingPreview = P.text(surface, { name = "PendingPreview", text = "", role = "caption",
			color = theme.color.textSecondary, truncate = true, visible = false, size = UDim2.new(1, 0, 0, theme.size.chip) })

		local details = P.frame(shell, { name = "ComposerState", size = UDim2.fromOffset(0, 0), visible = false })
		local permissionLabel = P.text(scopeRow, { name = "PermissionLabel", text = "", role = "caption", auto = "X", layoutOrder = 6 })
		local statusLabel = P.text(details, { name = "Status", text = "", role = "caption", color = theme.color.textTertiary,
			size = UDim2.fromScale(1, 1), truncate = true })
		local plusButton = P.iconButton(metaRow, {
			name = "AddContext", icon = "plus", variant = "ghost", diameter = theme.size.chip,
			onClick = function(handle) attachMenu(handle.instance) end,
		})
		local lineButton = P.iconButton(metaRow, {
			name = "NewLine", icon = "newline", variant = "ghost", diameter = theme.size.chip,
			onClick = function() composer.addLine() end,
		})
		local function permissionMenu(target)
			local modes = {}
			for _, mode in ipairs(permissions.MODES) do
				modes[#modes + 1] = { label = permissions.MODE_LABELS[mode] or mode, value = mode,
					detail = permissions.MODE_HINTS[mode], selected = permissions.mode() == mode,
					tone = mode == "full" and "warn" or nil }
			end
			overlay.menu({ target = target, options = modes, onSelect = function(mode)
				permissions.setMode(mode); composer.syncContext()
			end })
		end
		-- What the agent may do unasked, in view beside the box it applies to.
		local permissionChip = P.rowButton(metaRow, {
			name = "PermissionChip", auto = "X", size = UDim2.fromOffset(0, chipHeight), height = chipHeight,
			radius = theme.radius.pill, gap = theme.space.xs, padding = { x = theme.space.sm },
			onClick = function(handle) permissionMenu(handle.instance) end,
		})
		permissionChip.instance.Visible = false
		local permissionIcon = permissionChip.icon("shield", 1, theme.color.textTertiary, theme.size.icon - theme.space.hair)
		local permissionShown = permissionChip.label("", 2, theme.color.textSecondary)
		local modelChip = P.rowButton(metaRow, {
			name = "ModelChip", size = UDim2.fromOffset(theme.size.composerModel, chipHeight), height = chipHeight,
			radius = theme.radius.pill, gap = theme.space.xs, padding = { x = theme.space.sm },
			onClick = function(handle) M.providerMenu(handle.instance, composer) end,
		})
		local modelLabel = P.text(modelChip.row, {
			name = "ModelLabel", text = "", role = "caption", color = theme.color.textSecondary,
			size = UDim2.new(0, 0, 0, theme.text.caption.height), flex = "Fill",
			truncate = true, layoutOrder = 2,
		})
		local effortLabel = P.text(scopeRow, { name = "EffortLabel", text = "", role = "caption", auto = "X", layoutOrder = 7 })
		local contextDot = P.statusDot(modelChip.row, {
			diameter = theme.size.dot, color = theme.color.textTertiary, layoutOrder = 1,
		})
		-- A live context-window counter beside the pressure dot: the share of the
		-- budget the next request is expected to spend, coloured like the dot.
		local contextLabel = P.text(modelChip.row, {
			name = "ContextPct", text = "", role = "caption", color = theme.color.textTertiary,
			auto = "X", size = UDim2.new(0, 0, 0, theme.text.caption.height), layoutOrder = 3,
		})
		modelChip.icon("chevron", 4, theme.color.textTertiary, theme.size.icon)
		composer.modelLabel, composer.contextLabel = modelLabel, contextLabel
		function composer.compact()
			local ok, err = sessions.current().compact(function(done, summary, reason)
				if not alive() then return end
				composer.syncContext()
				overlay.toast(done and "Conversation compacted." or (reason or "Nothing to compact yet."),
					done and "info" or "warn", 4)
			end)
			if not ok then overlay.toast(err or "Could not compact right now.", "warn", 4) end
		end
		function composer.chooseModel() M.providerMenu(nil, composer) end
		function composer.clearConversation() if props.onClear then props.onClear() end end
		local function promptMenu(target)
			local options = {}
			for _, entry in ipairs(env.require("ui/chat/prompts").items) do
				options[#options + 1] = { label = entry.label, detail = entry.detail, icon = entry.icon, value = entry.id }
			end
			overlay.menu({ target = target, width = theme.size.menuWide, options = options, onSelect = function(value)
				for _, entry in ipairs(env.require("ui/chat/prompts").items) do
					if entry.id == value then composer.insert(entry.text) end
				end
			end })
		end
		local moreButton = P.iconButton(metaRow, {
			name = "ComposerOptions", icon = "ellipsis", variant = "ghost", diameter = theme.size.chip,
			onClick = function(handle)
				local options = {
					{ label = "Find in conversation", detail = "Search messages, replies and errors", value = "search" },
					{ label = "Conversation outline", detail = "Jump to any prompt in this conversation", value = "outline", icon = "list" },
					{ label = "Draft details", detail = env.require("runtime/text_metrics").label(composer.field.get()), value = "draft" },
					{ label = "Chat loops", detail = "Status, quiz scores, and stop controls", value = "loops", icon = "refresh" },
					{ label = "Prompt library", detail = "Explore, create, or diagnose", value = "prompts", icon = "spark" },
					{ label = "Model and effort", detail = modelLabel.Text, value = "model", icon = "bot" },
					{ label = "Permissions", detail = permissionLabel.Text, value = "permissions", icon = "shield" },
					{ label = contextRequested and "Hide context details" or "Show context details", value = "context", icon = "info" },
					{ label = "Context breakdown", detail = "What is filling the window", value = "context_inspect", icon = "chart" },
					{ label = composer.expanded and "Compact input" or "Expand input", value = "expand", icon = "windowMaximize" },
				}
				if #composer.attachments > 0 then
					options[#options + 1] = { label = "Attachments", detail = util.pluralise(#composer.attachments, "attachment"),
						value = "attachments", icon = "document" }
				end
				if statusLabel.Text ~= "" then
					options[#options + 1] = { label = "Usage and status", detail = statusLabel.Text, value = "status" }
				end
				local convo = sessions.current()
				if props.onRefresh then
					options[#options + 1] = { label = "Refresh conversation", detail = "Redraw messages and live activity", value = "refresh", icon = "refresh" }
				end
				if convo and #(convo.ctx.messages or {}) > 0 then
					local rec = providers.active()
					local win = math.max(convo.ctx.limitFor(rec and rec.model, rec), 1)
					local pct = math.floor(util.clamp(convo.ctx.pressure(rec) / win, 0, 1) * 100 + 0.5)
					options[#options + 1] = { label = "Compact now",
						detail = string.format("Context about %d%% full. Summarises older turns", pct),
						value = "compact", icon = "sliders" }
				end
				options[#options + 1] = { divider = true }
				options[#options + 1] = { label = "Clear conversation", value = "clear", icon = "trash", tone = "bad" }
				overlay.menu({ target = handle.instance, title = "Message options", options = options, onSelect = function(value)
					if value == "search" then env.require("ui/chat/search").open(sessions.current())
					elseif value == "outline" then env.require("ui/app").showOutline()
					elseif value == "draft" then env.require("ui/chat/draft").open(composer, sessions.current())
					elseif value == "prompts" then promptMenu(handle.instance)
					elseif value == "attachments" then
						local owner = draftId
						env.require("ui/chat/attachment_details").open(copyAttachments(composer.attachments), function(wanted)
							if not alive() or draftId ~= owner then return false end
							for index, entry in ipairs(composer.attachments) do
								if entry == wanted then table.remove(composer.attachments, index); renderAttachments(); return true end
							end
							return false
						end)
					elseif value == "loops" then env.require("ui/chat/loops").open(handle.instance)
					elseif value == "model" then M.providerMenu(handle.instance, composer)
					elseif value == "permissions" then permissionMenu(handle.instance)
					elseif value == "context" then
						contextRequested = not contextRequested
						resizeComposer()
					elseif value == "context_inspect" then env.require("ui/chat/context").open(sessions.current())
					elseif value == "expand" then composer.setExpanded(not composer.expanded)
					elseif value == "status" then overlay.toast(statusLabel.Text, "info", 5)
					elseif value == "refresh" and props.onRefresh then props.onRefresh()
					elseif value == "compact" then
						composer.compact()
					elseif value == "clear" and props.onClear then props.onClear() end
				end })
			end,
		})
		local function fitLabels()
			if not alive() then return end
			local expanded = stackedInput()
			local width = math.max(surface.AbsoluteSize.X - inset * 2, 0)
			local left, right, modelWidth, spare, whole = rowWidths(expanded, width)
			local stopWidth = composer.busy and controlHeight + controlGap or 0
			local permissionWidth = math.ceil(P.measureText(permissionShown.Text, { role = "caption" }).X)
				+ theme.size.icon + theme.space.xs + theme.space.sm * 2
			permissionChip.instance.Visible = expanded and spare >= permissionWidth + theme.space.sm
			permissionChip.instance.AnchorPoint = Vector2.new(0, 0.5)
			permissionChip.instance.Position = UDim2.new(0, left, 0.5, 0)
			modelChip.instance.Visible = modelWidth > 0
			-- A cut-off name needs the room more; the dot keeps the colour of the share.
			contextLabel.Visible = whole
			modelChip.instance.Size = UDim2.fromOffset(modelWidth, chipHeight)
			modelChip.instance.AnchorPoint = Vector2.new(1, 0.5)
			modelChip.instance.Position = UDim2.new(1, -right, 0.5, 0)
			plusButton.instance.AnchorPoint = Vector2.new(0, 0.5)
			plusButton.instance.Position = UDim2.fromScale(0, 0.5)
			lineButton.instance.Visible = lineButtonShown(expanded, width)
			lineButton.instance.AnchorPoint = Vector2.new(0, 0.5)
			lineButton.instance.Position = UDim2.new(0, chipHeight + theme.space.xxs, 0.5, 0)
			moreButton.instance.AnchorPoint = Vector2.new(1, 0.5)
			moreButton.instance.Position = UDim2.new(1, -(controlHeight + controlGap + stopWidth), 0.5, 0)
			sendButton.instance.AnchorPoint = Vector2.new(1, 0.5)
			sendButton.instance.Position = UDim2.fromScale(1, 0.5)
			stopButton.instance.AnchorPoint = Vector2.new(1, 0.5)
			stopButton.instance.Position = UDim2.new(1, -(controlHeight + controlGap), 0.5, 0)
			-- The first letter stands over the plus below it.
			fieldHolder.Position = UDim2.fromOffset(expanded and theme.space.xs or left, 0)
			fieldHolder.Size = UDim2.new(1, expanded and -theme.space.xs * 2
				or -(left + right + (modelWidth > 0 and modelWidth + theme.space.sm or 0)), 0, promptHeight())
			composer.field.instance.PlaceholderText = placeholder(width
				- (expanded and theme.space.xs * 2 or left + right + (modelWidth > 0 and modelWidth + theme.space.sm or 0)))
		end
		local resizing = false
		resizeComposer = function()
			if not alive() or resizing then return end
			resizing = true
			local noticeHeight = fitProviderNotice()
			local top = inset
			local room = math.max(0, parent.AbsoluteSize.Y - noticeHeight)
			if pendingButton.instance.Visible then
				pendingButton.instance.Position = UDim2.fromOffset(inset, top)
				pendingButton.instance.Size = UDim2.new(1, -inset * 2, 0, chipHeight)
				top = top + chipHeight + theme.space.xxs
			end
			pendingPreview.Visible = pendingButton.instance.Visible and room >= controlHeight * 5
			if pendingPreview.Visible then
				local height = theme.text.caption.height + theme.space.xxs
				pendingPreview.Position = UDim2.fromOffset(inset + theme.space.xs, top)
				pendingPreview.Size = UDim2.new(1, -inset * 2 - theme.space.xs * 2, 0, height)
				top = top + height + theme.space.xs
			end
			-- Extra context yields to the typing row when any window is short.
			-- Attachments also remain removable from Message options.
			scopeScroll.instance.Visible = contextRequested and room >= controlHeight * 4 + theme.space.lg
			attachmentScroll.instance.Visible = attachRow.Visible and room >= controlHeight * 3 + theme.space.lg
			if scopeScroll.instance.Visible then
				scopeScroll.instance.Position = UDim2.fromOffset(inset, top)
				scopeScroll.instance.Size = UDim2.new(1, -inset * 2, 0, chipHeight + theme.size.scrollbar)
				top = top + chipHeight + theme.size.scrollbar + inset
			end
			if attachmentScroll.instance.Visible then
				local attachmentHeight = math.min(math.max(attachRow.AbsoluteSize.Y, chipHeight),
					math.max(chipHeight, math.floor(room * 0.25)))
				attachmentScroll.instance.Position = UDim2.fromOffset(inset, top)
				attachmentScroll.instance.Size = UDim2.new(1, -inset * 2, 0, attachmentHeight)
				top = top + attachmentHeight + inset
			end
			extraHeight = noticeHeight + top - inset
			local fieldHeight = promptHeight()
			local expanded = stackedInput()
			fitted.stacked, fitted.height = expanded, fieldHeight
			inputHolder.Position = UDim2.fromOffset(inset, top)
			local inputHeight = fieldHeight + (expanded and controlHeight + theme.space.xs or 0)
			inputHolder.Size = UDim2.new(1, -inset * 2, 0, inputHeight)
			composer.field.shell.Size = UDim2.new(1, 0, 0, fieldHeight)
			-- Beside several lines the controls stay at the bottom, next to Send.
			metaRow.Position = UDim2.fromOffset(0, expanded and fieldHeight + theme.space.xs or math.max(0, fieldHeight - controlHeight))
			metaRow.Size = UDim2.new(1, 0, 0, controlHeight)
			local surfaceHeight = top + inputHeight + inset
			-- Above a tall keyboard the padding inside the box goes before the box leaves the page.
			if parent.AbsoluteSize.Y > 0 then
				local over = util.clamp(noticeHeight + surfaceHeight - parent.AbsoluteSize.Y, 0, inset * 2)
				surfaceHeight = surfaceHeight - over
				inputHolder.Position = UDim2.fromOffset(inset, top - math.ceil(over / 2))
			end
			-- Outer padding yields when setup text and control targets fill a short window.
			local fittedTopInset, fittedBottomInset = topInset, bottomInset
			if parent.AbsoluteSize.Y > 0 then
				local outerRoom = math.max(0, parent.AbsoluteSize.Y - noticeHeight - surfaceHeight)
				fittedTopInset = math.min(topInset, outerRoom)
				fittedBottomInset = math.min(bottomInset, outerRoom - fittedTopInset)
			end
			providerNotice.Position = UDim2.fromOffset(sideInset, fittedTopInset)
			surface.Position = UDim2.fromOffset(sideInset, fittedTopInset + noticeHeight)
			surface.Size = UDim2.new(1, -sideInset * 2, 0, surfaceHeight)
			shell.Size = UDim2.new(1, 0, 0, noticeHeight + surfaceHeight + fittedTopInset + fittedBottomInset)
			fitLabels()
			fitAttachments()
			resizing = false
		end
		surface:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			fitLabels()
			fitAttachments()
		end)
		modelLabel:GetPropertyChangedSignal("TextBounds"):Connect(fitLabels)
		attachRow:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() resizeComposer() end)
		local parentSizeConnection = parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() resizeComposer() end)
		local lastShellWidth = shell.AbsoluteSize.X
		shell:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if shell.AbsoluteSize.X == lastShellWidth then return end
			lastShellWidth = shell.AbsoluteSize.X
			resizeComposer()
		end)

		-- Everything on the meta row, from the real records ---------------------

		function composer.syncContext()
			if not alive() then return end
			local shortModes = { ask = "Ask first", auto = "Auto", full = "Allow everything" }
			permissionLabel.Text = language.text(shortModes[permissions.mode()] or permissions.MODE_LABELS[permissions.mode()] or permissions.mode())
			permissionLabel.TextColor3 = permissions.mode() == "full"
				and theme.color.warn or theme.color.textSecondary
			permissionShown.Text = permissionLabel.Text
			-- In view all the time here, so only the sign carries the warning.
			for _, part in ipairs(permissionIcon:GetDescendants()) do
				if part:IsA("ImageLabel") then
					part.ImageColor3 = permissions.mode() == "full" and theme.color.warn or theme.color.textTertiary
				end
			end

			local record = providers.active()
			local problem = providers.admissionProblem()
			providerNotice.Visible = problem ~= nil
			providerTitle.Text = language.text(providers.count() == 0 and "Set up a provider to start chatting"
				or (problem and util.startsWith(problem, "Select") and "Select a provider to start chatting"
					or "Enable a provider to start chatting"))
			-- The title already says to set one up; the line under it says how.
			providerDescription.Text = problem and language.text("Sending is disabled. "
				.. problem:gsub("^Set up a provider before sending messages%.%s*", "")) or ""
			if not record then
				modelLabel.Text = language.text("Choose provider")
				modelLabel.TextColor3 = theme.color.warn
				effortLabel.Text = ""
			else
				local model = util.trim(tostring(record.model or ""))
				if model == "" then
					modelLabel.Text = language.text("Choose model")
					modelLabel.TextColor3 = theme.color.warn
				else
					modelLabel.Text = model
					modelLabel.TextColor3 = theme.color.textSecondary
				end
				-- The effort actually sent, which is the setting clamped to what this
				-- model offers -- "Max" on a model whose scale stops at high is high, and
				-- saying Max would be reporting the setting rather than the request. A
				-- model marked by hand as a reasoner has no documented scale to clamp
				-- against, so the setting is the request exactly as it stands.
				local wanted = tostring(config.get("agent.effort", "high"))
				local levels = traits.effortLevels(model)
				local sending = wanted
				if levels then sending = traits.nearestEffort(model, wanted) or wanted end
				if levels == nil and model ~= "" and not traits.thinkingStyle(model) then
					effortLabel.Text = ""
				else
					effortLabel.Text = language.text(traits.effortLabel(sending, true))
				end
			end

			-- Context pressure, from the conversation the composer is attached to,
			-- measured against the budget compaction actually uses: a fraction of the
			-- model's window when it is known, otherwise the configured cap.
			local session = sessions.current()
			local budget = math.max(session.ctx.limitFor(record and record.model, record), 1)
			local share = util.clamp(session.ctx.pressure(record) / budget, 0, 1)
			composer.contextShare = share
			local tone = theme.color.success
			if share > 0.85 then
				tone = theme.color.danger
			elseif share > 0.6 then
				tone = theme.color.warn
			end
			contextDot.BackgroundColor3 = tone
			local hasModel = record and util.trim(tostring(record.model or "")) ~= ""
			contextLabel.Text = hasModel and (math.floor(share * 100 + 0.5) .. "%") or ""
			contextLabel.TextColor3 = tone
			if not hasModel then
				contextDot.BackgroundColor3 = theme.color.warn
			end
			resizeComposer()
			syncSend()
		end

		-- Rebuilding the field is the honest way to switch MultiLine: changing the
		-- property on a live TextBox leaves its alignment and height wrong.
		local function swapField(multiline, keepFocus)
			local old = composer.field
			local caret = old.caret()
			composer.field = buildField(old.get(), multiline)
			pcall(function() old.shell:Destroy() end)
			paintFocus(keepFocus == true)
			resizeComposer()
			if not keepFocus then return end
			if caret > 0 then composer.field.focusAt(caret) else composer.field.focus() end
		end
		-- Gives the text the kind of box it needs. `follow` keeps the person typing.
		syncLines = function(follow)
			local multiline = wantsLines(composer.field.get())
			if composer.field.instance.MultiLine ~= multiline then
				swapField(multiline, follow and env.uis:GetFocusedTextBox() == composer.field.instance)
			end
		end
		function composer.setExpanded(value, keepFocus)
			if not alive() then return end
			composer.expanded = value == true
			local multiline = wantsLines(composer.field.get())
			if composer.field.instance.MultiLine ~= multiline then swapField(multiline, keepFocus ~= false)
			else
				if keepFocus ~= false then composer.field.focus() end
				resizeComposer()
			end
			syncSend()
			saveDraft()
		end

		-- A new line at the caret. The box grows by that line and no more.
		function composer.addLine()
			if not alive() then return end
			local caret, anchor = composer.field.caret()
			if not composer.field.instance.MultiLine then swapField(true, false) end
			composer.field.newline(caret, anchor)
			syncLines(true)
		end

		function composer.insert(text)
			if not alive() then return end
			local previous = composer.field.get()
			composer.field.set(previous == "" and text or (previous .. "\n\n" .. text))
			if previous ~= "" or tostring(text):find("\n") then composer.setExpanded(true) end
			composer.focus()
		end

		local function restoreDraft()
			if not alive() then return end
			restoring = true
			local draft = drafts[draftId] or {}
			composer.attachments = copyAttachments(draft.attachments)
			composer.field.set(draft.text or "")
			if composer.expanded ~= (draft.expanded == true) then composer.setExpanded(draft.expanded == true, false) end
			syncLines()
			fitTyped()
			renderAttachments()
			restoring = false
			syncSend()
		end
		draftView = { capture = saveDraft, restore = restoreDraft, sync = syncSend }
		function composer.attach(session)
			if not alive() or not session or draftId == session.id then return end
			saveDraft()
			if draftId and draftViews[draftId] == draftView then draftViews[draftId] = nil end
			draftId = session.id
			if not drafts[draftId] and session.draft then
				drafts[draftId] = env.require("runtime/draft_store").restore(session.draft)
				if drafts[draftId] then drafts[draftId].textVersion = 0 end
			end
			draftViews[draftId] = draftView
			restoreDraft()
			composer.syncQueue()
		end

		function composer.syncQueue()
			if not alive() then return end
			local session = sessions.threads[draftId]
			local pending = session and session.queueSnapshot()
			local count = pending and pending.count or 0
			pendingButton.instance.Visible = count > 0
			pendingButton.setText(language.format(pending and pending.held and "%d waiting \194\183 Review or resume" or "%d queued \194\183 Review", count))
			pendingDot.BackgroundColor3 = pending and pending.held and theme.color.warn or theme.color.accent
			local first = pending and pending.items and pending.items[1]
			pendingPreview.Text = first and (language.text(first.state == "preparing" and "Preparing: " or "Up next: ")
				.. util.ellipsis((first.text or "Attached input"):gsub("%s+", " "), 220)) or ""
			pendingPreview.TextColor3 = pending and pending.held and theme.color.warn or theme.color.textSecondary
			resizeComposer()
		end

		function composer.setBusy(value)
			if not alive() then return end
			composer.busy = value == true
			if composer.mascot then pcall(composer.mascot.setBusy, composer.busy) end
			stopButton.instance.Visible = composer.busy
			composer.syncContext()
		end

		function composer.setStatus(text)
			if not alive() then return end
			statusLabel.Text = tostring(text or "")
			statusLabel.TextColor3 = theme.color.accentHot
		end

		-- The running token line, which is a setting rather than progress: it is the one
		-- thing on this row that is about cost, and not everyone wants it in front of
		-- them. Kept separate from setStatus so turning it off cannot also hide "Working
		-- (step 3)".
		function composer.setUsage(text)
			if not alive() then return end
			statusLabel.TextColor3 = theme.color.textTertiary
			if config.get("ui.showUsage", true) ~= true then
				statusLabel.Text = ""
				return
			end
			statusLabel.Text = tostring(text or "")
		end

		function composer.focus()
			if alive() then composer.field.focus() end
		end

		-- Keep model and permission controls usable when the keyboard reduces height.
		local unsubscribeResponsive = responsive.changed:connect(function()
			if not alive() then return end
			chipHeight = math.max(theme.size.chip, responsive.minTarget())
			controlHeight = math.max(theme.size.control, responsive.minTarget())
			plusButton.instance.Size = UDim2.fromOffset(chipHeight, chipHeight)
			permissionChip.instance.Size = UDim2.fromOffset(0, chipHeight)
			permissionChip.row.Size = UDim2.fromOffset(0, chipHeight)
			moreButton.instance.Size = UDim2.fromOffset(chipHeight, chipHeight)
			lineButton.instance.Size = UDim2.fromOffset(chipHeight, chipHeight)
			sendButton.instance.Size = UDim2.fromOffset(controlHeight, controlHeight)
			stopButton.instance.Size = UDim2.fromOffset(controlHeight, controlHeight)
			scopeRow.Size = UDim2.fromOffset(0, chipHeight)
			mascotSlot.Size = UDim2.fromOffset(mascotSize, chipHeight)
			for _, handle in ipairs(scopeChips) do
				handle.instance.Size = UDim2.fromOffset(0, chipHeight)
				handle.row.Size = UDim2.fromOffset(0, chipHeight)
			end
			resizeComposer()
		end)
		resizeComposer()

		-- The chips are a view of state that other surfaces change: the permission mode
		-- from a menu, the model from the Providers panel, the place name when it
		-- resolves.
		local unsubscribeProviders = providers.changed:connect(function()
			if not metaRow.Parent then return end
			composer.syncContext()
		end)
		local unsubscribePermissions = permissions.changed:connect(function()
			if not metaRow.Parent then return end
			composer.syncContext()
		end)
		local unsubscribeConfig = config.changed:connect(function(path)
			if path == nil or path == "agent" or path == "agent.effort" or path == "agent.fallback"
				or path == "providers" or (type(path) == "string" and util.startsWith(path, "providers."))
				or path == "agent.forceReasoning" or path == "agent.forceContext"
				or path == "agent.contextTokens" or path == "agent.contextFraction" then
				composer.syncContext()
			end
		end)
		local unsubscribePlace = place.changed:connect(function()
			if not scopeRow.Parent then return end
			if placeChip.text then placeChip.text.Text = util.ellipsis(place.label(), 24) end
		end)
		local unsubscribeSessions = sessions.listChanged:connect(function()
			if not scopeRow.Parent then return end
			for id in pairs(drafts) do
				if not sessions.threads[id] then drafts[id] = nil; draftViews[id] = nil end
			end
			paintIsolate()
		end)
		shell.Destroying:Connect(function()
			saveDraft()
			destroyed = true
			parentSizeConnection:Disconnect()
			if draftId and draftViews[draftId] == draftView then draftViews[draftId] = nil end
			pcall(unsubscribeResponsive)
			pcall(unsubscribeProviders)
			pcall(unsubscribePermissions)
			pcall(unsubscribeConfig)
			pcall(unsubscribePlace)
			pcall(unsubscribeSessions)
		end)

		composer.shell = shell
		if props.actions then
			composer.suggest = env.require("ui/chat/suggest").new({ shell = shell, inset = sideInset, composer = composer, actions = props.actions })
		end
		composer.attach(sessions.current())
		composer.setBusy(false)
		composer.syncContext()
		return composer
	end

	-- Picks the endpoint, the model on it, and the effort it is asked for. All three
	-- live behind the same chip because they are one decision from the user's point of
	-- view -- and behind ui/panels/modelpicker rather than an anchored menu, because a
	-- menu is the right shape for six rows and this list is as long as the endpoint's
	-- catalogue. `target` is unused now and kept in the signature: it is what an
	-- anchored menu needed, and the chip still passes it.
	function M.providerMenu(target, composer)
		return env.require("ui/panels/modelpicker").open(function()
			if composer and composer.isAlive() then composer.syncContext() end
		end)
	end

	return M
end
