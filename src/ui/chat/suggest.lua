-- Suggestions above the message field: `/` runs a command, `@` names something.
--
-- A mention becomes a path the model can use, or an attachment for a file or note.
-- The field stays the owner of the text; this list only proposes a replacement.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local fsx = env.require("runtime/fsx")
	local responsive = env.require("ui/responsive")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local sessions = env.require("agent/session")
	local M = {}
	local LIMIT, SCAN = 7, 2000

	local function app() return env.require("ui/app") end
	local function plain(name) return name:match("^[%a_][%w_]*$") ~= nil end
	local function join(parent, name)
		return plain(name) and parent .. "." .. name or string.format("%s[%q]", parent, name)
	end

	-- props: shell, inset, composer, actions
	function M.new(props)
		local composer, actions = props.composer, props.actions
		local S = {}
		local card, rows, entries, selected, token = nil, {}, {}, 1, nil
		local previous, generation, scroll, scrolledAt = "", 0, nil, 0

		local commands = {
			{ id = "new", detail = "Start another conversation", icon = "plus", run = function() app().newConversation() end },
			{ id = "retry", detail = "Answer your last message again", icon = "refresh", run = function() actions.retryLast() end },
			{ id = "edit", detail = "Change your last message", icon = "pencil", run = function() actions.editLast() end },
			{ id = "branch", detail = "Continue in a copy of this conversation", icon = "branch", run = function() actions.branch(nil) end },
			{ id = "model", detail = "Change model or effort", icon = "bot", run = function() composer.chooseModel() end },
			{ id = "find", detail = "Search this conversation", icon = "search", run = function() env.require("ui/chat/search").open(sessions.current()) end },
			{ id = "outline", detail = "Jump to any message you sent", icon = "list", run = function() app().showOutline() end },
			{ id = "compact", detail = "Summarise older messages to free context", icon = "sliders", run = function() composer.compact() end },
			{ id = "goals", detail = "Open micro-goals", icon = "target", run = function() app().showGoals() end },
			{ id = "vault", detail = "Open your saved notes", icon = "book", run = function() app().show("vault") end },
			{ id = "learn", detail = "Save what this conversation found to the vault", icon = "book", run = function() actions.send(env.require("ui/vault_labels").LEARN) end },
			{ id = "mods", detail = "Change how UAI looks and what it shows", icon = "palette", run = function() app().showUiMods() end },
			{ id = "export", detail = "Copy or save as Markdown", icon = "download", run = function() app().exportConversation() end },
			{ id = "report", detail = "Report a problem with full diagnostics", icon = "shield", run = function() env.require("ui/report").open() end },
			{ id = "rename", detail = "Give this conversation a title", icon = "pencil", run = function() env.require("ui/conversations").rename(sessions.current()) end },
			{ id = "clear", detail = "Discard this conversation's messages", icon = "trash", run = function() composer.clearConversation() end },
		}
		for _, item in ipairs(env.require("ui/chat/prompts").items) do
			commands[#commands + 1] = { id = item.id, detail = item.label .. ". Fills in a prompt", icon = item.icon,
				run = function() composer.insert(item.text) end }
		end

		local function findCommands(query)
			local out, later = {}, {}
			for _, command in ipairs(commands) do
				local at = command.id:find(query, 1, true)
				local entry = { label = "/" .. command.id, detail = command.detail, icon = command.icon, run = command.run }
				if at == 1 then out[#out + 1] = entry
				elseif at or (#query > 1 and command.detail:lower():find(query, 1, true)) then later[#later + 1] = entry end
			end
			for _, entry in ipairs(later) do out[#out + 1] = entry end
			return out
		end

		local function findMentions(query)
			local out, wanted = {}, util.lower(query)
			local function full() return #out >= LIMIT end
			local function children(parent, path, part)
				-- Objects that share a name also share the path, so one row covers them.
				local seen = {}
				for index, child in ipairs(parent:GetChildren()) do
					if full() or index > SCAN then return end
					if child.Name ~= "" and not seen[child.Name] and util.lower(child.Name):sub(1, #part) == part then
						seen[child.Name] = true
						out[#out + 1] = { label = child.Name, detail = child.ClassName .. " in " .. path, icon = "code", text = join(path, child.Name) }
					end
				end
			end
			-- `@workspace.Map.Ho` looks inside what has been named so far.
			local base, part = query:match("^(.*)%.([^%.]*)$")
			if base then
				local node, path = nil, nil
				for name in base:gmatch("[^%.]+") do
					if not node then
						local lower = name:lower()
						if lower == "workspace" then node, path = workspace, "workspace"
						elseif lower == "game" then node, path = game, "game"
						else node, path = workspace:FindFirstChild(name), join("workspace", name) end
					else node, path = node:FindFirstChild(name), join(path, name) end
					if not node then return out end
				end
				if node then children(node, path, util.lower(part)) end
				return out
			end
			for _, player in ipairs(env.players:GetPlayers()) do
				if full() then break end
				if util.lower(player.Name):sub(1, #wanted) == wanted or util.lower(tostring(player.DisplayName)):sub(1, #wanted) == wanted then
					out[#out + 1] = { label = player.Name, detail = player == env.plr and "You" or "Player", icon = "eye", text = join("game.Players", player.Name) }
				end
			end
			if fsx.enabled then
				local count = 0
				for _, file in ipairs(fsx.list("", { scope = "files" }) or {}) do
					if full() or count >= 3 then break end
					if not file.isDir and util.lower(file.name):find(wanted, 1, true) then
						count = count + 1
						out[#out + 1] = { label = file.name, detail = "Attach this file", icon = "document", attach = function() composer.attachFile(file.path) end }
					end
				end
			end
			-- Titles the last look at the vault saw; a fresh look follows in the background.
			local vault, offered = env.require("runtime/master_vault"), 0
			clock.spawn(function() pcall(vault.refreshKnown, 60000) end)
			for _, note in ipairs(vault.known()) do
				if full() or offered >= 3 then break end
				if util.lower(note.title):find(wanted, 1, true) then
					offered = offered + 1
					out[#out + 1] = { label = note.title, detail = "Attach this vault note", icon = "book", attach = function() composer.attachVault(note.id) end }
				end
			end
			local notes = 0
			for _, note in ipairs(env.require("agent/state").memoryList()) do
				if full() or notes >= 2 then break end
				if util.lower(note.key):find(wanted, 1, true) then
					notes = notes + 1
					out[#out + 1] = { label = note.key, detail = "Attach this saved note", icon = "book", attach = function() composer.attachMemory(note.key) end }
				end
			end
			children(workspace, "workspace", wanted)
			return out
		end

		local function paint()
			for index, row in ipairs(rows) do row.setSelected(index == selected) end
			-- Keep the chosen row in view.
			local list, row = scroll and scroll.instance, rows[selected]
			if not list or not row then return end
			local height = row.instance.Size.Y.Offset
			local top, at = (selected - 1) * (height + theme.space.hair), list.CanvasPosition.Y
			local wanted = math.min(math.max(at, top + height - list.AbsoluteSize.Y), top)
			if wanted ~= at then list.CanvasPosition = Vector2.new(0, wanted) end
		end

		function S.isOpen() return card ~= nil end
		function S.hide()
			generation = generation + 1
			if card then card:Destroy() end
			card, scroll, rows, entries, token = nil, nil, {}, {}, nil
		end

		local function accept(index)
			local entry, at = entries[index], token
			if not entry or not at then return false end
			S.hide()
			if entry.run then
				previous = ""
				composer.field.set("")
				entry.run()
				return true
			end
			local text = at.before .. (entry.text and entry.text .. " " or "") .. at.after
			previous = text
			composer.field.set(text)
			if entry.attach then entry.attach() end
			-- Enter has just released the field; take it back once that has settled.
			task.defer(function()
				if not composer.isAlive() then return end
				composer.focus()
				pcall(function() composer.field.instance.CursorPosition = #at.before + #(entry.text or "") + (entry.text and 2 or 1) end)
			end)
			return true
		end
		function S.accept() return card ~= nil and accept(selected) end

		local function show(found)
			local fresh = card == nil
			if card then card:Destroy() end
			entries, rows, selected = found, {}, 1
			local rowHeight = math.max(theme.size.row, responsive.minTarget())
			-- Never past the page. On the home page the field sits in the middle, so the
			-- list opens on whichever side has more room.
			local page, shell = props.shell.Parent, props.shell
			local above = shell.AbsolutePosition.Y - page.AbsolutePosition.Y
			local below = page.AbsoluteSize.Y - above - shell.AbsoluteSize.Y
			local down = below > above
			local room = math.max(above, below) - theme.space.sm * 3
			local fits = room > 0 and math.floor(room / (rowHeight + theme.space.hair)) or LIMIT
			local shown = math.min(#entries, math.max(1, math.min(LIMIT, fits)))
			local listHeight = shown * (rowHeight + theme.space.hair) - theme.space.hair
			-- Half a row at the bottom edge says that the list goes on.
			if shown < #entries and shown > 1 then listHeight = listHeight - math.floor(rowHeight / 2) end
			card = P.column(props.shell, { name = "ComposerSuggestions", bg = theme.color.surfaceOverlay, radius = theme.radius.lg,
				size = UDim2.new(1, -props.inset * 2, 0, listHeight + theme.space.xs * 2),
				anchor = Vector2.new(0, down and 0 or 1),
				position = down and UDim2.new(0, props.inset, 1, theme.space.xs) or UDim2.fromOffset(props.inset, -theme.space.xs),
				padding = theme.space.xs, zIndex = theme.z.raised + 1 })
			card.Active = true
			scroll = P.scroll(card, { name = "SuggestionList", gap = theme.space.hair })
			local list = scroll.instance
			list:GetPropertyChangedSignal("CanvasPosition"):Connect(function() scrolledAt = clock.ms() end)
			-- One column of names, so every description starts at the same place.
			local nameWidth = 0
			for _, entry in ipairs(entries) do
				nameWidth = math.max(nameWidth, P.measureText(util.ellipsis(entry.label, 32), { role = "small" }).X)
			end
			nameWidth = math.min(math.ceil(nameWidth) + theme.space.sm, math.floor(math.max(props.shell.AbsoluteSize.X, 1) * 0.5))
			P.stroke(card, theme.color.border)
			for index, entry in ipairs(entries) do
				local row = P.rowButton(list, { name = "Suggestion", height = rowHeight, padding = { x = theme.space.sm }, gap = theme.space.sm,
					-- The usual selected colour is this card's own background.
					bgSelected = theme.color.surfaceActive, selected = index == 1, layoutOrder = index, onClick = function() accept(index) end })
				row.icon(entry.icon, 1, theme.color.textSecondary)
				P.text(row.row, { name = "SuggestionLabel", text = util.ellipsis(entry.label, 32), role = "small", truncate = true,
					size = UDim2.new(0, nameWidth, 1, 0), layoutOrder = 2 })
				P.text(row.row, { name = "SuggestionDetail", text = entry.detail, role = "caption", color = theme.color.textTertiary, truncate = true,
					size = UDim2.new(0, 0, 1, 0), flex = "Fill", layoutOrder = 3 })
				rows[index] = row
			end
			if fresh then P.pop(card) end
		end

		-- The `@word` that ends at the caret, or at the end of the text.
		local function mention(text)
			local caret = composer.field.instance.CursorPosition
			for _, last in ipairs({ type(caret) == "number" and caret > 0 and caret - 1 or #text, #text }) do
				local before, word = text:sub(1, last):match("^(.*)@([%w_%.%-\128-\255]*)$")
				if before and (before == "" or before:match("%s$")) then
					return { before = before, after = text:sub(last + 1) }, word
				end
			end
			return nil
		end

		function S.update(text)
			-- A field with several lines turns Enter into a new line. Read it as a choice.
			if card and text == previous .. "\n" then accept(selected); return end
			previous = text
			generation = generation + 1
			local found
			local command = text:match("^/(%w*)$")
			local place, word = nil, nil
			if command then
				found, place = findCommands(command:lower()), { before = "", after = "" }
			else
				place, word = mention(text)
				if place then
					local ok, result = pcall(findMentions, word)
					found = ok and result or {}
				end
			end
			if not found or #found == 0 then S.hide(); return end
			show(found)
			token = place
		end

		-- A click on a row takes focus from the field before it lands.
		function S.blur()
			local mine = generation
			local function settle()
				if not card or mine ~= generation then return end
				-- A drag on the list also takes the focus; leave the list open for it.
				if clock.ms() - scrolledAt < 3000 then clock.delay(1, settle) else S.hide() end
			end
			clock.delay(0.4, settle)
		end

		local input = env.uis.InputBegan:Connect(function(event)
			if not composer.isAlive() or env.uis:GetFocusedTextBox() ~= composer.field.instance then return end
			local key = event.KeyCode
			if not card then
				if key == Enum.KeyCode.Up and composer.field.get() == "" and not composer.busy and #sessions.current().log > 0 then actions.editLast() end
				return
			end
			if key == Enum.KeyCode.Down then selected = selected % #entries + 1; paint()
			elseif key == Enum.KeyCode.Up then selected = (selected - 2) % #entries + 1; paint()
			elseif key == Enum.KeyCode.Tab then accept(selected) end
		end)
		props.shell.Destroying:Connect(function() input:Disconnect(); generation = generation + 1; card = nil end)
		return S
	end
	return M
end
