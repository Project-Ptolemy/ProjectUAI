-- The native Master Vault presents local notes and the bundled starter collection.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local dispose = env.require("runtime/dispose")
	local place = env.require("runtime/place")
	local vault = env.require("runtime/master_vault")
	local editor = env.require("ui/vault_editor")
	local reader = env.require("ui/vault_reader")
	local labels = env.require("ui/vault_labels")
	local C = env.require("ui/controls")
	local P = env.require("ui/primitives")
	local pages = env.require("ui/panels/page")
	local icons = env.require("ui/icons")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local M = {}
	local SEARCH_LIMIT = 256
	local retained = { query = "", scope = "relevant", project = "", kind = "", status = "", origin = "all", offset = 1, back = {} }
	local SCOPES = {
		{ value = "relevant", label = "This game and any game" }, { value = "all", label = "Everywhere" },
		{ value = "global", label = "Any game" }, { value = "game", label = "This game" },
		{ value = "project", label = "Project" },
	}
	-- The four things people come here for. Each is a scope and an origin; the filters
	-- below can still narrow further, and then none of the four is lit.
	local VIEWS = {
		{ value = "here", label = "For here", scope = "relevant", origin = "all" },
		{ value = "game", label = "This game", scope = "game", origin = "all" },
		{ value = "notes", label = "My notes", scope = "all", origin = "notes" },
		{ value = "starters", label = "Starters", scope = "all", origin = "starters" },
	}
	local KINDS = {
		{ value = "", label = "All types" }, { value = "recipe", label = "Recipes" },
		{ value = "bugfix", label = "Bug fixes" }, { value = "remote", label = "Remote contracts" },
		{ value = "instance", label = "Instance configurations" }, { value = "project", label = "Projects" },
		{ value = "reference", label = "References" },
	}
	local STATUSES = {
		{ value = "", label = "All statuses" }, { value = "draft", label = "Draft" },
		{ value = "verified", label = "Verified" }, { value = "outdated", label = "Outdated" },
	}
	local function labelOf(options, value)
		for _, option in ipairs(options) do if option.value == value then return option.label end end
		return tostring(value)
	end
	local function viewOf(state)
		for _, view in ipairs(VIEWS) do if view.scope == state.scope and view.origin == state.origin then return view.value end end
		return nil
	end
	function M.new(parent)
		local panel = {}
		local state = util.deepCopy(retained)
		local destroyed, visible, dirty, loading = false, true, true, false
		local generation, openGeneration = 0, 0
		local nextOffset, pending, resetPending
		local resultText = "Loading notes..."
		local load, queueLoad, previous, more, refresh, create, import, learn
		local info = vault.stats()
		local writable = info.writable == true
		local scroll = P.scroll(parent, { name = "MasterVaultPanel", size = UDim2.fromScale(1, 1),
			padding = pages.padding(), gap = theme.space.lg })
		pages.header(scroll.instance, { name = "VaultHeading", optional = true, caption = "What UAI should remember: working fixes, exact paths, remotes and recipes. It reads the notes that fit before it starts.", layoutOrder = 1 })
		local controls = P.column(scroll.instance, { name = "VaultBrowseControls", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.sm, layoutOrder = 3 })
		local pagination = P.row(scroll.instance, { name = "VaultPagination", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.xs, layoutOrder = 4 })
		local status = P.text(pagination, { name = "VaultBrowseStatus", text = resultText, role = "small",
			color = theme.color.textSecondary, auto = "Y", wrap = true, size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1 })
		local rows = P.column(scroll.instance, { name = "VaultNotes", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.none, layoutOrder = 5 })
		local views, project, scopeFilter
		views = C.segmented(controls, { name = "VaultViews", value = viewOf(state), options = VIEWS, layoutOrder = 1, onChange = function(value)
			for _, view in ipairs(VIEWS) do if view.value == value then state.scope, state.origin = view.scope, view.origin end end
			scopeFilter.setText(labelOf(SCOPES, state.scope)); project.shell.Visible = false
			load(true)
		end })
		P.field(controls, { name = "VaultSearch", placeholder = "Search titles, tags and note text", text = state.query, layoutOrder = 2,
			onChange = function(text, field)
				if #text > SEARCH_LIMIT or not util.validUtf8(text) or text:find("%z") then
					field.set(state.query); status.Text = "Search text must be valid UTF-8 within 256 bytes."; return
				end
				if text == state.query then return end
				state.query = text
				state.offset, state.back, nextOffset = 1, {}, nil
				if loading then pending, resetPending = true, true end
				if queueLoad then queueLoad(true) end
			end, onSubmit = function() if load then load(true) end end })
		-- On a phone held sideways the filters are one row that slides, not two that stack.
		local short = env.require("ui/responsive").isShort()
		local filters = short and P.scroll(controls, { name = "VaultBrowseFilters", horizontal = true, bar = 0,
			size = UDim2.new(1, 0, 0, math.max(theme.size.controlSmall, env.require("ui/responsive").minTarget())),
			gap = theme.space.xs, layoutOrder = 3 }).instance
			or P.row(controls, { name = "VaultBrowseFilters", auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0),
				gap = theme.space.xs, layoutOrder = 3 })
		project = P.field(controls, { name = "VaultProjectFilter", placeholder = "Exact project name", text = state.project, layoutOrder = 4,
			onChange = function(text, field)
				if #text > 160 or not util.validUtf8(text) or text:find("%z") then
					field.set(state.project); status.Text = "Project names must be valid UTF-8 within 160 bytes."; return
				end
				if text == state.project then return end
				state.project = text; state.offset, state.back, nextOffset = 1, {}, nil
				if loading then pending, resetPending = true, true end
				if queueLoad then queueLoad(true) end
			end,
			onSubmit = function() if load then load(true) end end })
		project.shell.Visible = state.scope == "project"
		local function filter(name, key, options, order)
			return P.button(filters, { name = name, text = labelOf(options, state[key]), variant = "secondary", size = "sm",
				trailing = "chevron", layoutOrder = order,
				onClick = function(button)
					local choices = {}
					for _, option in ipairs(options) do
						choices[#choices + 1] = { value = option.value, label = option.label, selected = option.value == state[key] }
					end
					overlay.menu({ target = button.instance, options = choices, onSelect = function(value)
						if destroyed then return end
						state[key] = value; button.setText(labelOf(options, value)); views.set(viewOf(state))
						project.shell.Visible = state.scope == "project"; load(true)
					end })
				end })
		end
		scopeFilter = filter("VaultScopeFilter", "scope", SCOPES, 1)
		filter("VaultKindFilter", "kind", KINDS, 2)
		filter("VaultStatusFilter", "status", STATUSES, 3)
		local function syncBusy()
			if previous then previous.setEnabled(not loading and #state.back > 0) end
			if more then more.setEnabled(not loading and nextOffset ~= nil) end
			-- One page needs no pager. Settled only between loads, so typing a search does
			-- not blink the buttons in and out.
			if previous and more and not loading then
				local paged = #state.back > 0 or nextOffset ~= nil
				previous.instance.Visible, more.instance.Visible = paged, paged
			end
			if refresh then refresh.setEnabled(not loading) end
			if create then create.setEnabled(writable) end
			if import then import.setEnabled(writable) end
		end
		local function open(id)
			if destroyed then return end
			openGeneration = openGeneration + 1; local mine = openGeneration
			status.Text = "Reading note..."
			clock.spawn(function()
				local document, why = vault.read(id)
				if destroyed or not visible or mine ~= openGeneration then return end
				if not document then status.Text = tostring(why); return end
				if not loading then status.Text = resultText end
				reader.open(document, function() if not destroyed then queueLoad(true) end end)
			end)
		end
		local function paint(page)
			for _, child in ipairs(rows:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			nextOffset = page.nextOffset
			resultText = util.pluralise(page.total, "matching note")
			if #page.items < page.total then
				resultText = resultText .. (" · %d–%d shown"):format(state.offset, state.offset + #page.items - 1)
			end
			if page.approximate then resultText = "No exact match. Closest: " .. resultText end
			if page.incomplete then resultText = resultText .. " · Some notes could not be searched." end
			if not info.filesystem then resultText = resultText .. " · Starter library only on this host."
			elseif not writable then resultText = resultText .. " · Read-only on this host." end
			status.Text = resultText
			if #page.items == 0 then
				local plain = state.query == "" and state.kind == "" and state.status == ""
				local own = plain and (state.origin == "notes" or state.scope == "game")
				pages.empty(rows, { name = "VaultEmpty", icon = own and "book" or nil,
					title = own and (state.scope == "game" and "Nothing saved about this game yet" or "No notes of your own yet") or nil,
					text = own and (writable and "Save what you find out, or let UAI write it down from this conversation." or "Notes are read-only on this host.")
						or "No matching notes. Try a broader scope or a different search.",
					action = own and writable and "Save what this chat found" or nil, actionName = "VaultLearn", onAction = function() learn() end })
				return
			end
			local list = pages.list(rows, { name = "VaultNoteList" })
			for index, document in ipairs(page.items) do
				local id = document.id
				local row = list.row(function(host, order)
					return P.rowButton(host, { name = "VaultNote_" .. tostring(index), vertical = true, auto = "Y",
						size = UDim2.new(1, 0, 0, 0), padding = theme.space.md, gap = theme.space.xxs,
						radius = theme.radius.md, layoutOrder = order, onClick = function() open(id) end })
				end)
				local kind, status = labels.kind(document.kind), labels.status(document.status)
				local line = P.row(row.row, { name = "VaultNoteLine", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.md, alignY = "Top", layoutOrder = 1 })
				local tile = P.frame(line, { name = "VaultNoteKind", size = UDim2.fromOffset(theme.size.controlSmall, theme.size.controlSmall),
					bg = theme.color.surfaceOverlay, radius = theme.radius.md, layoutOrder = 1 })
				local glyph = P.frame(tile, { size = UDim2.fromOffset(theme.size.icon, theme.size.icon), anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5) })
				icons.draw(kind.icon, glyph, theme.size.icon, document.readOnly and theme.color.textSecondary or theme.color.accent)
				local words = P.column(line, { name = "VaultNoteWords", auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", gap = theme.space.xxs, layoutOrder = 2 })
				P.text(words, { name = "VaultNoteTitle", text = document.title, role = "bodyStrong", auto = "Y", wrap = true,
					size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
				-- Where the search words stand says more than the note's own summary.
				local about = document.excerpt or document.description
				if about and about ~= "" then P.text(words, { name = document.excerpt and "VaultNoteExcerpt" or "VaultNoteAbout", text = about,
					role = "small", color = theme.color.textSecondary, auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 }) end
				local meta = P.row(words, { auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 3 })
				if document.status ~= "draft" then
					P.text(meta, { name = "VaultNoteStatus", text = status.label, role = "caption", auto = "X",
						color = theme.toneColor(status.tone), layoutOrder = 1 })
				end
				local facts = { kind.label, labels.scope(document) }
				facts[#facts + 1] = document.readOnly and "Starter" or labels.age(document.updatedAt)
				P.text(meta, { text = table.concat(facts, " · "), role = "caption", color = theme.color.textTertiary, auto = "X", layoutOrder = 2 })
				local chevron = P.frame(line, { size = UDim2.fromOffset(theme.size.icon, theme.size.icon), layoutOrder = 3 })
				icons.chevron(chevron, theme.size.icon, theme.color.textTertiary, "right")
			end
		end
		load = function(reset)
			if destroyed then return end
			if reset then state.offset, state.back = 1, {}; nextOffset = nil end
			dirty = true
			if not visible then return end
			if loading then pending, resetPending = true, resetPending or reset; return end
			if #state.query > SEARCH_LIMIT then status.Text = "Search text must fit within 256 bytes."; return end
			if #state.project > 160 then status.Text = "Project names must fit within 160 bytes."; return end
			if state.scope == "project" and util.trim(state.project) == "" then status.Text = "Enter a project name to search its notes."; return end
			if state.scope == "game" and (not place.id or place.id <= 0) then status.Text = "A current Place ID is unavailable on this host."; return end
			generation = generation + 1; local mine = generation
			local searchScope = state.scope == "relevant" and (not place.id or place.id <= 0) and "global" or state.scope
			local options = { query = state.query ~= "" and state.query or nil, scope = searchScope,
				placeId = place.id and place.id > 0 and place.id or nil,
				project = state.scope == "project" and state.project or nil, origin = state.origin, sort = state.query == "" and "recent" or "relevance",
				kind = state.kind ~= "" and state.kind or nil, status = state.status ~= "" and state.status or nil,
				offset = state.offset, limit = 12 }
			loading, dirty = true, false; syncBusy(); status.Text = "Searching notes..."
			clock.spawn(function()
				local page, why = vault.list(options)
				if destroyed or mine ~= generation then return end
				loading = false
				if pending then local resetNext = resetPending; pending, resetPending = nil, nil; load(resetNext); return end
				if not visible then dirty = true; syncBusy(); return end
				if not page and options.offset > 1 and why == "offset is past the end of this vault listing" then load(true); return end
				if page and page.total > 0 and state.offset > page.total then load(true); return end
				if page then paint(page) else status.Text = tostring(why) end
				syncBusy()
			end)
		end
		local stopQueue
		queueLoad, stopQueue = clock.debounce(load, 0.15)
		local actions = P.row(scroll.instance, { name = "VaultBrowseActions", auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.xs, layoutOrder = 2 })
		local function saved() if not destroyed then queueLoad(true) end end
		-- Asks the agent in the open conversation; it proposes notes the way it always does.
		learn = function()
			local sent, why = env.require("agent/session").current().send(labels.LEARN)
			if not sent then overlay.toast(tostring(why), "warn", 4); return end
			env.require("ui/app").show("chat")
		end
		create = P.button(actions, { name = "VaultNewNote", text = "New note", variant = "primary", size = "sm", trailing = "chevron", layoutOrder = 1, onClick = function(button)
			if not writable then return end
			local here = place.id and place.id > 0
			local options = { { label = "Blank note", value = "blank", icon = "plus" } }
			for _, template in ipairs(labels.TEMPLATES) do
				options[#options + 1] = { label = template.label, value = template.id, icon = labels.kind(template.kind).icon }
			end
			options[#options + 1] = { divider = true }
			options[#options + 1] = { label = "From this conversation", detail = "UAI writes down what it found", value = "learn", icon = "message" }
			overlay.menu({ target = button.instance, width = theme.size.menuWide, options = options, onSelect = function(value)
				if destroyed then return end
				if value == "learn" then learn(); return end
				for _, template in ipairs(labels.TEMPLATES) do
					if template.id == value then
						local scope = template.scope == "game" and here and "game" or "global"
						editor.openTemplate({ title = template.title, content = template.content, kind = template.kind, scope = scope,
							placeId = scope == "game" and place.id or nil, status = "draft" }, saved)
						return
					end
				end
				editor.open({ scope = state.scope == "game" and "game" or state.scope == "project" and "project" or "global",
					placeId = place.id, project = state.scope == "project" and state.project or nil }, saved)
			end })
		end })
		import = P.button(actions, { name = "VaultImport", text = short and "Import" or "Import Markdown", variant = "secondary", size = "sm", layoutOrder = 2, onClick = function()
			if writable then editor.import(function() if not destroyed then queueLoad(true) end end) end
		end })
		P.button(actions, { name = "VaultRecoverDrafts", text = "Recover drafts", variant = "ghost", size = "sm",
			layoutOrder = 3, onClick = function(button)
			local options = {}
			for _, draft in ipairs(editor.listDrafts()) do options[#options + 1] = { label = draft.title,
				value = draft.key, detail = draft.busy and "Operation in progress" or draft.blocked and "Review needed" or "Unsaved draft" } end
			if #options == 0 then overlay.toast("No unsaved vault drafts in this client run."); return end
			overlay.menu({ target = button.instance, options = options, onSelect = function(key)
				editor.reopen(key, function() if not destroyed then queueLoad(true) end end)
			end })
		end })
		refresh = P.button(actions, { name = "VaultRefresh", text = "Refresh", variant = "ghost", size = "sm", layoutOrder = 4,
			onClick = function() load(true) end })
		previous = P.button(pagination, { name = "VaultPrevious", text = "Previous", variant = "secondary", size = "sm",
			layoutOrder = 2, onClick = function()
			if not loading and #state.back > 0 then state.offset = table.remove(state.back); load(); scroll.instance.CanvasPosition = Vector2.new(0, 0) end
		end })
		more = P.button(pagination, { name = "VaultNext", text = "Next", variant = "secondary", size = "sm",
			layoutOrder = 3, onClick = function()
			if not loading and nextOffset then state.back[#state.back + 1] = state.offset; state.offset = nextOffset; load(); scroll.instance.CanvasPosition = Vector2.new(0, 0) end
		end })
		local unsubscribe = vault.changed:connect(function()
			dirty = true; state.offset, state.back, nextOffset = 1, {}, nil
			if loading then pending, resetPending = true, true end
			if visible then queueLoad(true) end
		end)
		local cleanup = dispose.add(function()
			if destroyed then return end
			destroyed = true; generation, openGeneration = generation + 1, openGeneration + 1
			retained = util.deepCopy(state); unsubscribe(); stopQueue()
		end, "master vault panel")
		parent.Destroying:Connect(cleanup)
		function panel.destroy() cleanup() end
		function panel.setVisible(value)
			visible = value == true
			if not visible then openGeneration = openGeneration + 1 end
			if visible and dirty and not destroyed then load() end
		end
		panel.scroll, panel.open = scroll, open
		function panel.refresh() load(true) end
		load(); syncBusy()
		return panel
	end
	return M
end
