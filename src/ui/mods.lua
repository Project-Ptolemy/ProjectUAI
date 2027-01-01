-- UI mods: the saved ones, the ready-made ones, and the editor. One unfinished draft
-- survives panel refreshes, whether it was changed through the form or as JSON.
-- Applying and disabling use the session controller; this module never runs source.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local dispose = env.require("runtime/dispose")
	local mods = env.require("runtime/ui_mods")
	local document = env.require("runtime/ui_mod_document")
	local preview = env.require("ui/mod_preview")
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local C = env.require("ui/controls")
	local gallery = env.require("runtime/ui_mod_gallery")
	local autostart = env.require("runtime/ui_mod_autostart")
	local forms = env.require("ui/mod_form")
	local M = {}
	-- IDs seen in listings, so a new mod does not take the name of a saved one.
	local seen, applySaved = {}, nil
	local alive, opened, draft, controllerBusy = true, nil, nil, false
	local refreshOpen, refreshDraft, openEditor
	local function label(parent, name, text, order, role)
		return P.text(parent, { name = name, text = text or "", role = role or "small", wrap = true,
			auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
	end
	local function message(value)
		return util.ellipsis(util.sanitise(tostring(value or "The operation could not finish.")), 1600)
	end
	local function changed()
		if refreshDraft then refreshDraft() end
		if refreshOpen then refreshOpen() end
	end
	local function unfinished(entry) return entry and (entry.dirty or entry.blocked or entry.busy) end
	function M.hasDrafts() return alive and unfinished(draft) == true end
	local function release(entry)
		if draft == entry and not entry.owner and not unfinished(entry) then draft = nil end
	end
	local function copySpec(spec, report)
		local json, why = document.format(spec)
		if not json then report(message(why)); return end
		local ok, reason = env.require("runtime/clipboard").write(json)
		if ok then report("Portable JSON copied, including source and attribution."); return end
		report(message(reason))
		local modal = overlay.modal({ title = "Export UI mod", description = "Select and copy the complete portable definition.",
			width = theme.size.modalWide, scroll = true, fitContent = true })
		if not modal then return end
		modal.card.Name = "UiModExport"
		local field = P.field(modal.content, { name = "UiModExportJson", text = json, multiline = true,
			height = theme.size.controlLarge * 7, role = "mono", syntax = false, readOnly = true })
		P.button(modal.footer, { name = "UiModExportClose", text = "Close", variant = "ghost", size = "sm", onClick = modal.close })
		P.button(modal.footer, { name = "UiModExportSelect", text = "Select all", variant = "secondary", size = "sm", layoutOrder = 2, onClick = field.selectAll })
		return modal
	end
	local function begin(mode, record, spec, report)
		if not alive then return nil end
		if draft and unfinished(draft) then
			if record and draft.id == record.id and draft.owner and not draft.owner.closed then return draft.owner end
			report("Resume or discard the unfinished JSON form before opening another one."); return nil
		end
		if draft and draft.owner and not draft.owner.closed then draft.owner.close() end
		local json, why
		if spec then json, why = document.format(spec) else json = "" end
		if not json then report(message(why)); return nil end
		draft = { mode = mode, id = record and record.id, revision = record and record.revision,
			json = json, baseline = json, dirty = mode == "edit" and record and spec ~= record.spec or false,
			blocked = false, busy = false }
		return openEditor(draft, report)
	end
	local function freeId(stem)
		local id, index = stem, 2
		while seen[id] do id = stem .. "-" .. index; index = index + 1 end
		return id
	end
	local function template(kind)
		local spec = { version = 1, kind = kind, id = freeId("my-ui-mod"), name = "My UI mod", description = "", sources = {} }
		if kind == "script" then
			spec.source = "-- Return a startup factory; UAI calls it when this mod is applied.\nreturn function(context)\n"
				.. "\tlocal panel = assert(context:CreatePanel({ id = \"workspace\", title = \"My workspace\" }))\n"
				.. "\tlocal section = assert(panel:Section({ id = \"actions\", title = \"Actions\" }))\n"
				.. "\tsection:Text({ id = \"welcome\", text = \"Your native Project UAI panel.\" })\n"
				.. "\tsection:Button({ id = \"chat\", text = \"Open Chat\", callback = function() context.app.show(\"chat\") end })\n"
				.. "\tpanel:Show()\nend"
		else
			spec.appearance = { accent = "indigo" }
			spec.panels = { { id = "overview", title = "My page", description = "", widgets = {
				{ id = "game", type = "metric", label = "Current game", selector = "game" },
				{ id = "players", type = "metric", label = "Players here", selector = "players" },
				{ id = "look-around", type = "prompt", label = "Look around", body = "Describe this game in a few short points." },
				{ id = "open-vault", type = "action", label = "Open Vault", action = "vault" },
			} } }
		end
		return spec
	end
	openEditor = function(entry, parentReport)
		if not alive or draft ~= entry then return nil end
		if entry.owner and not entry.owner.closed then return entry.owner end
		if entry.busy then parentReport("This form has an operation in progress. Resume it after completion."); return nil end
		local modal, feedback, field, bytes, save, saveApply, readCurrent, previewButton, discard, copy, form, paintForm
		local painting = false
		local function report(text)
			if modal and not modal.closed and feedback then feedback.Text = message(text); feedback.Visible = feedback.Text ~= "" end
		end
		local function cleanup()
			entry.owner = nil
			refreshDraft, form = nil, nil
			if entry.review and not entry.review.closed then entry.review.close() end
			if entry.export and not entry.export.closed then entry.export.close() end
			release(entry); changed()
		end
		modal = overlay.modal({ title = entry.mode == "edit" and "Edit UI mod" or entry.mode == "import" and "Import UI mod" or "New UI mod",
			width = theme.size.providerPicker, scroll = true, fitContent = true, onClose = cleanup })
		if not modal then release(entry); return nil end
		entry.owner = modal; modal.card.Name = "UiModEditor"
		-- A visual mod opens as choices; its JSON stays one button away. A script or an
		-- import has nothing to choose from, so there the text is the editor.
		local formHost = P.column(modal.content, { name = "UiModFormHost", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.lg, layoutOrder = 1 })
		local jsonHost = P.column(modal.content, { name = "UiModJsonHost", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 3 })
		label(jsonHost, "UiModJsonLabel", "Definition as JSON", 1, "label")
		local function sync()
			if modal.closed then return end
			local state = mods.state()
			bytes.Text = tostring(#entry.json) .. " / " .. tostring(document.limits.json) .. " bytes"
				.. (entry.blocked and " / current storage must be reviewed" or entry.dirty and " / unsaved" or "")
			field.setEnabled(not entry.busy)
			if form then form.setEnabled(not entry.busy) end
			local ready = not entry.busy and not controllerBusy and not entry.blocked and state.writable == true and util.trim(entry.json) ~= ""
			save.setEnabled(ready); saveApply.setEnabled(ready and applySaved ~= nil)
			readCurrent.setEnabled(not entry.busy)
			previewButton.setEnabled(not entry.busy and util.trim(entry.json) ~= "")
			discard.setEnabled(not entry.busy)
			copy.setEnabled(not entry.busy and util.trim(entry.json) ~= "")
		end
		field = P.field(jsonHost, { name = "UiModJson", text = entry.json, multiline = true,
			height = theme.size.controlLarge * 7, role = "mono", syntax = false, layoutOrder = 2,
			onChange = function(value, control)
				if painting then return end
				if entry.busy or #value > document.limits.json or not util.validUtf8(value) or value:find("[%z\1-\8\11\12\14-\31\127]") then
					painting = true; control.set(entry.json); painting = false
					report(entry.busy and "Wait for the current operation to finish." or "The previous text was kept. JSON must be valid UTF-8 within its byte limit."); return
				end
				if value ~= entry.json then entry.json, entry.dirty = value, true; sync(); changed() end
			end })
		bytes = label(jsonHost, "UiModJsonBytes", "", 3, "caption")
		feedback = label(modal.content, "UiModEditorNotice", "", 4, "caption")
		feedback.Visible = false
		local shown, stopSample, showSample
		do
			local opening = entry.mode ~= "import" and document.parse(entry.json) or nil
			local visual = opening ~= nil and opening.kind == "visual"
			formHost.Visible, jsonHost.Visible = visual, not visual
			if visual then
				local sample = P.column(formHost, { name = "UiModFormSample", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 2 })
				local function paintSample()
					if modal.closed then return end
					local spec = document.parse(entry.json)
					if shown then shown.destroy(); shown = nil end
					sample.Visible = spec ~= nil and spec.kind == "visual" and #spec.panels > 0
					if sample.Visible then shown = preview.renderVisual(sample, spec, { preview = true, layoutOrder = 2 }) end
				end
				P.text(sample, { text = "Preview of your pages", role = "bodyStrong", auto = "Y", layoutOrder = 1 })
				showSample, stopSample = clock.debounce(paintSample, 0.25)
				form = forms.new(formHost, { spec = opening, layoutOrder = 1,
					-- A mod saved once keeps its ID; until then it is filed under its name.
					rename = function(id)
						local spec = not entry.id and entry.mode == "new" and freeId(id)
						return spec or entry.id or id
					end,
					onChange = function(spec)
						if entry.busy or modal.closed then return end
						-- A blank label is someone still typing: keep it as written and say so on Save.
						local json = document.format(spec) or util.encode(spec)
						if json == entry.json or #json > document.limits.json then return end
						local first = not entry.dirty
						entry.json, entry.dirty = json, true
						painting = true; field.set(json); painting = false
						sync(); if first then changed() end
						showSample()
					end })
				paintForm = function()
					local spec = document.parse(entry.json)
					if not form or modal.closed then return end
					if spec and spec.kind == "visual" then form.set(spec); showSample() end
				end
				paintSample()
			end
			modal.scrim.Destroying:Connect(function() if stopSample then stopSample() end end)
		end
		local actions = P.row(modal.content, { name = "UiModEditorActions", wrap = true, auto = "Y",
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 5 })
		local function parse()
			local spec, why = document.parse(entry.json)
				if not spec then report(why) end
			return spec
		end
		local function reviewSpec(record, description)
			if entry.review and not entry.review.closed then entry.review.close() end
			local reviewing = overlay.modal({ title = "Mod preview", description = description,
				width = theme.size.modalWide, scroll = true, fitContent = true })
			if not reviewing then return end
			entry.review = reviewing; reviewing.card.Name = "UiModDraftPreview"
			preview.render(reviewing.content, record, { sourceLabel = "Unsaved JSON form" })
			P.button(reviewing.footer, { name = "UiModPreviewClose", text = "Close", variant = "ghost", size = "sm", onClick = reviewing.close })
			return reviewing
		end
		previewButton = P.button(actions, { name = "UiModPreviewDraft", text = "Preview", variant = "secondary", size = "sm",
			onClick = function() if entry.busy or modal.closed then return end; local spec = parse(); if spec then reviewSpec({ spec = spec }, "This preview does not activate the mod or run its source.") end end })
		copy = P.button(actions, { name = "UiModCopyDraft", text = "Export JSON", variant = "ghost", size = "sm", layoutOrder = 2,
			onClick = function()
				if entry.busy or modal.closed then return end
				local spec = parse()
				if spec then
					if entry.export and not entry.export.closed then entry.export.close() end
					entry.export = copySpec(spec, report)
				end
			end })
		readCurrent = P.button(actions, { name = "UiModReadCurrent", text = "Read current", variant = "ghost", size = "sm", layoutOrder = 3,
			onClick = function()
				if entry.busy or modal.closed then return end
				local spec = document.parse(entry.json)
				local id = entry.id or spec and spec.id
				if not id then report("Provide a valid portable ID before reading current storage."); return end
				entry.busy = true; sync(); changed()
				clock.spawn(function()
					local ok, latest, why, detail = pcall(mods.read, id, { refresh = true, aborted = function() return not alive or modal.closed end })
					entry.busy = false
					if not alive then return end
					if modal.closed then release(entry); changed(); return end
					sync()
					local missing = ok and latest == nil and detail and detail.missing == true
					if not ok or not latest and not missing then report(ok and why or "Current storage could not be read. The draft is kept."); return end
					if entry.review and not entry.review.closed then entry.review.close() end
					local reviewing = overlay.modal({ title = "Review current UI mod", description = missing
						and "This ID is confirmed absent. The draft is kept until your next explicit Save."
						or "Review this saved definition before adopting its revision or replacing your form.",
						width = theme.size.modalWide, scroll = true, fitContent = true })
					if not reviewing then return end
					entry.review = reviewing; reviewing.card.Name = "UiModCurrentReview"
					if latest then
						preview.render(reviewing.content, latest, { sourceLabel = "Current executor storage" })
						local json = assert(document.format(latest.spec))
						P.field(reviewing.content, { name = "UiModCurrentJson", text = json, multiline = true,
							height = theme.size.controlLarge * 4, role = "mono", syntax = false, readOnly = true, layoutOrder = 2 })
					end
					label(reviewing.content, "UiModReviewEffect", missing
						and "Save as new prepares a create against this confirmed absence. It does not write storage."
						or "Keep draft adopts this exact revision for the next Save. Use file replaces the unsaved form with the definition shown.", 3, "caption")
					P.button(reviewing.footer, { text = "Cancel", variant = "ghost", size = "sm", onClick = reviewing.close })
					P.button(reviewing.footer, { name = "UiModKeepDraft", text = missing and "Save as new" or "Keep draft",
						variant = "secondary", size = "sm", layoutOrder = 2, onClick = function()
							if modal.closed or reviewing.closed or entry.busy then return end
							entry.id, entry.revision = latest and latest.id or nil, latest and latest.revision or nil
							entry.mode, entry.blocked, entry.dirty = latest and "edit" or "new", false, true
							reviewing.close(); report("Draft kept. Save will use the reviewed storage state."); sync(); changed()
						end })
					if latest then P.button(reviewing.footer, { name = "UiModUseFile", text = "Use file", variant = "primary", size = "sm", layoutOrder = 3,
						onClick = function()
							if modal.closed or reviewing.closed or entry.busy then return end
							entry.id, entry.revision, entry.mode = latest.id, latest.revision, "edit"
							entry.json, entry.baseline = assert(document.format(latest.spec)), assert(document.format(latest.spec))
							entry.dirty, entry.blocked = false, false
							painting = true; field.set(entry.json); painting = false
							if form then paintForm() end
							reviewing.close(); report("The reviewed file is in the form."); sync(); changed()
						end }) end
				end)
			end })
		if form then
			P.button(actions, { name = "UiModToggleJson", text = "Edit as JSON", variant = "ghost", size = "sm", layoutOrder = 4, onClick = function(button)
				local json = not jsonHost.Visible
				jsonHost.Visible, formHost.Visible = json, not json
				button.setText(json and "Edit with the form" or "Edit as JSON")
				if not json then
					local spec, why = document.parse(entry.json)
					if spec and spec.kind == "visual" then paintForm()
					else
						jsonHost.Visible, formHost.Visible = true, false
						button.setText("Edit with the form"); report(why or "The form edits visual mods only.")
					end
				end
			end })
		end
		P.button(modal.footer, { name = "UiModEditorClose", text = "Close", variant = "ghost", size = "sm", onClick = modal.close })
		discard = P.button(modal.footer, { name = "UiModDiscardDraft", text = "Discard draft", variant = "ghost", size = "sm", layoutOrder = 2,
			onClick = function()
				if entry.busy or modal.closed then return end
				if entry.review and not entry.review.closed then entry.review.close() end
				entry.review = overlay.confirm({ title = "Discard the unfinished form?", description = "This removes the JSON draft kept in memory. Saved definitions remain available.",
					confirmText = "Discard draft", danger = true, onConfirm = function()
						if not alive or entry.busy or modal.closed then return end
						if draft == entry then draft = nil end
						entry.dirty, entry.blocked = false, false; modal.close(); changed()
					end })
			end })
		local function store(thenApply)
				if entry.busy or controllerBusy or entry.blocked or modal.closed or not mods.state().writable then return end
				local spec = parse(); if not spec then return end
				if entry.mode == "edit" and spec.id ~= entry.id then report("Keep this mod's ID while editing. Use a new form to save another identity."); return end
				entry.busy = true; sync(); changed()
				local json, revision, mode = entry.json, entry.revision, entry.mode
				clock.spawn(function()
					local options = { aborted = function() return not alive or dispose.draining end }
					local ok, saved, why, detail
					if mode == "import" then ok, saved, why, detail = pcall(mods.import, json, options)
					else ok, saved, why, detail = pcall(mods.save, spec, revision, options) end
					entry.busy = false
					if not alive then return end
					if ok and saved then
						entry.id, entry.revision, entry.mode = saved.id, saved.revision, "edit"
						entry.json = assert(document.format(saved.spec)); entry.baseline = entry.json
						entry.dirty, entry.blocked = false, false
						if not modal.closed then
							painting = true; field.set(entry.json); painting = false
							if thenApply and applySaved then modal.close(); release(entry); changed(); applySaved(saved); return end
							report("Saved version " .. tostring(saved.version) .. ". It is switched off until you apply it.")
						end
					else
						entry.blocked, entry.dirty = true, true
						report((ok and message(why) or "The save stopped unexpectedly.") .. " Draft kept. Read current before retrying.")
					end
					if not modal.closed then sync() end
					release(entry); changed()
				end)
		end
		save = P.button(modal.footer, { name = "UiModSaveDraft", text = "Save", variant = "secondary", size = "sm", layoutOrder = 3, onClick = function() store(false) end })
		saveApply = P.button(modal.footer, { name = "UiModSaveApply", text = "Save and apply", variant = "primary", size = "sm", layoutOrder = 4, onClick = function() store(true) end })
		refreshDraft = sync
		sync()
		return modal
	end
	function M.open(props)
		props = props or {}
		if not alive or dispose.draining then return nil end
		if opened and not opened.closed then return opened end
		local modal, notice, summary, storage, rows, queryField, details, exported, disableButton, syncDetails
		local pending, queued, needRefresh, query = false, false, false, ""
		local readyRows, states = nil, {}
		local buttons, rowButtons, cached = {}, {}, { writable = false }
		local refresh, schedule
		local function report(text)
			if modal and not modal.closed and notice then
				notice.Text = message(text)
				notice.Visible = notice.Text ~= ""
			end
		end
		local function currentSession()
			if type(props.getSession) == "function" then return props.getSession() end
			return props.session or env.require("agent/session").current()
		end
		local function cleanup()
			if opened == modal then opened, refreshOpen, applySaved = nil, nil, nil end
			if details and not details.closed then details.close() end
			if exported and not exported.closed then exported.close() end
			if draft and draft.owner and not draft.owner.closed then draft.owner.close() end
		end
		modal = overlay.modal({ title = "UI mods", description = "Change how UAI looks, or give it pages and tools of its own.",
			width = theme.size.providerPicker, scroll = true, fitContent = true, onClose = cleanup })
		if not modal then return nil end
		opened = modal; modal.card.Name = "UiModsManager"
		local creation = P.column(modal.content, { name = "UiModsCreation", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.sm, padding = { bottom = theme.space.sm }, layoutOrder = 1 })
		local actions = P.row(creation, { name = "UiModsActions", wrap = true, auto = "Y",
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 2 })
		local saved = P.column(modal.content, { name = "UiModsCatalog", auto = "Y",
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 2 })
		label(saved, "UiModsSavedTitle", "Saved mods", 1, "bodyStrong")
		queryField = P.field(saved, { name = "UiModsSearch", placeholder = "Search names, IDs or descriptions",
			bg = theme.color.surface, layoutOrder = 2,
			onChange = function(value, control)
				if #value > 160 or not util.validUtf8(value) or value:find("[%z\1-\31\127]") then control.set(query); report("Search accepts one line within 160 UTF-8 bytes."); return end
				if query ~= value then query = value; if schedule then schedule() end end
			end })
		local toolbar = P.row(saved, { name = "UiModsCatalogToolbar", wrap = true, auto = "Y",
			size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 3 })
		summary = P.text(toolbar, { name = "UiModsSummary", text = "Loading…", role = "caption",
			color = theme.color.textSecondary, auto = "XY", size = UDim2.fromOffset(0, 0), layoutOrder = 1 })
		storage = label(saved, "UiModsStorage", "", 4, "caption")
		storage.TextColor3, storage.Visible = theme.toneColor("warn"), false
		notice = label(modal.content, "UiModsNotice", "", 3, "small")
		notice.Visible = false
		rows = P.column(modal.content, { name = "UiModRecords", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.sm, layoutOrder = 4 })
		local ready = P.column(modal.content, { name = "UiModsGallery", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.sm, padding = { top = theme.space.md }, layoutOrder = 5 })
		label(ready, "UiModsGalleryTitle", "Ready-made", 1, "bodyStrong")
		label(ready, "UiModsGalleryText", "Adding one saves your own copy, which you can edit.", 2, "caption").TextColor3 = theme.color.textSecondary
		readyRows = P.row(ready, { name = "UiModsGalleryItems", auto = "Y", wrap = true, alignY = "Top", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 3 })
		local function sync()
			if modal.closed then return end
			for _, button in ipairs(buttons) do button.setEnabled(not pending) end
			for _, item in ipairs(rowButtons) do item.button.setEnabled(not pending and (not item.write or not controllerBusy and cached.writable == true)) end
			buttons.resume.instance.Visible = unfinished(draft) == true
			buttons.resume.setEnabled(not pending and buttons.resume.instance.Visible and not draft.busy)
			if disableButton then disableButton.setEnabled(not pending and not controllerBusy) end
			storage.Text = cached.error or "Storage is read-only."
			storage.Visible = cached.loaded == true and cached.writable ~= true
			if syncDetails then syncDetails() end
		end
		local function run(operation, finish, controlsClient)
			if modal.closed or pending or not alive or controlsClient and controllerBusy then return false end
			if controlsClient then controllerBusy = true; changed() end
			pending = true; sync()
			clock.spawn(function()
				local ok, value, why, detail = pcall(operation)
				pending = false
				if controlsClient then controllerBusy = false; changed() end
				if modal.closed or not alive then return end
				if not ok then report("The operation stopped unexpectedly."); sync()
				else if finish then finish(value, why, detail) end; sync() end
				if needRefresh then needRefresh = false; schedule() end
			end)
			return true
		end
		local function apply(record)
			if pending or controllerBusy or modal.closed then return end
			local session = currentSession()
			if not session or type(session.applyUiMod) ~= "function" then report("The current session cannot apply UI mods."); return end
			report("Applying the exact saved version...")
			run(function() return session.applyUiMod(record.id, record.revision) end, function(value, why)
				local failed = value == nil or value == false or type(value) == "table" and
					(value.ok == false or type(value.data) == "table" and value.data.applied == false)
				local text = type(value) == "table" and value.text or why or (failed and "The UI mod was not applied." or "UI mod applied.")
				report(text)
				-- The notice can be a page away from the button that was pressed.
				overlay.toast(util.ellipsis(message(text), 240), failed and "warn" or "good", 4)
				schedule()
			end, true)
		end
		applySaved = apply
		local function disable()
			if pending or controllerBusy or modal.closed then return end
			local session = currentSession()
			local stop = type(props.disable) == "function" and props.disable or session and session.disableUiMods
			if type(stop) ~= "function" then report("The current session cannot disable UI mods."); return end
			report("Disabling mods…")
			run(function() return stop() end, function(value, why)
				report(type(value) == "table" and value.text or why or (value and "UI mods disabled." or "UI mods could not be disabled.")); schedule()
			end, true)
		end
		local function showDetails(record)
			if details and not details.closed then details.close() end
			local viewing, selected, rendered, jsonField, applyButton, detailExport, update = nil, record, nil, nil, nil, nil, nil
			viewing = overlay.modal({ title = record.name, description = "Read the complete definition and its retained versions. Export preserves source and attribution.",
				width = theme.size.modalWide, scroll = true, fitContent = true, onClose = function()
					if syncDetails == update then syncDetails = nil end
					if rendered then rendered.destroy() end
					if detailExport and not detailExport.closed then detailExport.close() end
				end })
			if not viewing then return end
			details = viewing; viewing.card.Name = "UiModDetails"
			local versions = P.row(viewing.content, { name = "UiModVersions", wrap = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 1 })
			local body = P.column(viewing.content, { name = "UiModVersionBody", auto = "Y", size = UDim2.new(1, 0, 0, 0),
				gap = theme.space.sm, layoutOrder = 2 })
			local detailNotice = label(viewing.content, "UiModDetailsNotice", "", 3, "caption")
			local function paint(value)
				if viewing.closed then return end
				selected = value
				if rendered then rendered.destroy() end
				if jsonField then jsonField.shell:Destroy() end
				rendered = preview.render(body, selected, { sourceLabel = selected == record and "Current saved definition" or "Retained saved version", layoutOrder = 1 })
				jsonField = P.field(body, { name = "UiModDetailsJson", text = assert(document.format(selected.spec)), multiline = true,
					height = theme.size.controlLarge * 4, role = "mono", syntax = false, readOnly = true, layoutOrder = 2 })
				if update then update() end
				detailNotice.Text = selected == record and "Apply starts this exact saved revision."
					or "Restore this version as a draft, then Save and Apply."
			end
			P.button(versions, { name = "UiModVersionCurrent", text = "Current version", variant = "secondary", size = "sm", onClick = function() paint(record) end })
			for index, previous in ipairs(record.history or {}) do
				local version = { spec = previous.spec, version = previous.version }
				P.button(versions, { name = "UiModVersion_" .. tostring(previous.version), text = "Version " .. tostring(previous.version),
					variant = "ghost", size = "sm", layoutOrder = index + 1, onClick = function() paint(version) end })
			end
			P.button(viewing.footer, { name = "UiModDetailsClose", text = "Close", variant = "ghost", size = "sm", onClick = viewing.close })
			P.button(viewing.footer, { name = "UiModExportVersion", text = "Export JSON", variant = "ghost", size = "sm", layoutOrder = 2,
				onClick = function()
					if viewing.closed then return end
					if detailExport and not detailExport.closed then detailExport.close() end
					detailExport = copySpec(selected.spec, function(text) if not viewing.closed then detailNotice.Text = message(text) end end)
				end })
			P.button(viewing.footer, { name = "UiModRestoreVersion", text = "Restore as draft", variant = "secondary", size = "sm", layoutOrder = 3,
				onClick = function() if viewing.closed then return end; local editor = begin("edit", record, selected.spec, report); if editor then viewing.close() end end })
			applyButton = P.button(viewing.footer, { name = "UiModApplyVersion", text = "Apply", variant = "primary", size = "sm", layoutOrder = 4,
				onClick = function()
					if not viewing.closed and not pending and not controllerBusy and selected == record then viewing.close(); apply(record) end
				end })
			update = function() if not viewing.closed then applyButton.setEnabled(selected == record and cached.writable == true and not pending and not controllerBusy) end end
			syncDetails = update
			paint(record)
		end
		-- Ready-made mods under the saved ones. Adding never replaces a mod already saved.
		local function paintGallery()
			for _, child in ipairs(readyRows:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			local offered = {}
			-- One that is saved already stands in the list above.
			for _, spec in ipairs(gallery.list()) do if not states[spec.id] then offered[#offered + 1] = spec end end
			ready.Visible = #offered > 0
			for index, spec in ipairs(offered) do
				local entry = spec
				local card = P.card(readyRows, { name = "UiModReady_" .. entry.id, size = UDim2.new(0.5, -math.ceil(theme.space.sm / 2), 0, 0),
					gap = theme.space.sm, padding = theme.space.md, layoutOrder = index })
				local head = P.row(card, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, alignY = "Top", layoutOrder = 1 })
				preview.swatch(head, entry, { layoutOrder = 1 })
				local words = P.column(head, { auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", gap = theme.space.hair, layoutOrder = 2 })
				label(words, "UiModReadyName_" .. entry.id, entry.name, 1, "bodyStrong")
				label(words, "UiModReadyText_" .. entry.id, entry.description, 2, "small").TextColor3 = theme.color.textSecondary
				local row = P.row(card, { auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 2 })
				local use = P.button(row, { name = "UiModUse_" .. entry.id, text = "Add and apply",
					variant = "secondary", size = "sm", layoutOrder = 1, onClick = function()
						if pending or controllerBusy or modal.closed then return end
						report("")
						run(function() return gallery.add(entry.id, { aborted = function() return not alive or dispose.draining end }) end, function(saved, why)
							if not saved then report(why); schedule(); return end
							seen[saved.id] = true
							-- `run` clears its own busy mark before this, so the next step may start.
							apply(saved)
						end)
					end })
				rowButtons[#rowButtons + 1] = { button = use, write = true }
				local look = P.button(row, { name = "UiModLook_" .. entry.id, text = "Look inside", variant = "ghost", size = "sm", layoutOrder = 2, onClick = function()
					if modal.closed then return end
					if details and not details.closed then details.close() end
					local viewing = overlay.modal({ title = entry.name, width = theme.size.providerPicker, scroll = true, fitContent = true })
					if not viewing then return end
					details = viewing; viewing.card.Name = "UiModReadyDetails"
					preview.render(viewing.content, entry, { sourceLabel = "Comes with Project UAI" })
					P.button(viewing.footer, { text = "Close", variant = "ghost", size = "sm", onClick = viewing.close })
				end })
				rowButtons[#rowButtons + 1] = { button = look, write = false }
			end
		end
		local function rowAction(parent, name, text, variant, write, callback)
			local button = P.button(parent, { name = name, text = text, variant = variant, size = "sm",
				layoutOrder = #rowButtons + 1, onClick = callback })
			rowButtons[#rowButtons + 1] = { button = button, write = write }
		end
		local function paint(page)
			cached = page.state or mods.state()
			for _, child in ipairs(rows:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			rowButtons = {}
			local searching = util.trim(query) ~= ""
			summary.Text = util.pluralise(page.total, searching and "result" or "saved mod")
			if not searching then states = {} end
			for _, record in ipairs(page.items) do states[record.id], seen[record.id] = true, true end
			-- Nothing saved yet means nothing to search, so the ready-made ones come first.
			saved.Visible = searching or page.total > 0 or cached.loaded ~= true or cached.writable ~= true
			if #page.items == 0 then
				local empty = P.column(rows, { name = "UiModsEmptyState", size = UDim2.new(1, 0, 0, 0), auto = "Y",
					gap = theme.space.sm, padding = { y = theme.space.xs }, layoutOrder = 1 })
				label(empty, "UiModsEmpty", searching and "No matching mods." or "No mods of your own yet. Add a ready-made one below, or make a new one.",
					1, "small").TextColor3 = theme.color.textSecondary
				if searching then
					P.button(empty, { text = "Clear search", variant = "secondary", size = "sm", layoutOrder = 2, onClick = queryField.clear })
				end
			end
			for index, item in ipairs(page.items) do
				local record = item
				local card = P.card(rows, { name = "UiModRecord_" .. record.id, layoutOrder = index,
					padding = theme.space.md, gap = theme.space.xs })
				local head = P.row(card, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.md, alignY = "Top", layoutOrder = 1 })
				preview.swatch(head, record, { layoutOrder = 1 })
				local words = P.column(head, { auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", gap = theme.space.hair, layoutOrder = 2 })
				label(words, "UiModName_" .. record.id, record.name, 1, "bodyStrong")
				if record.description and record.description ~= "" then
					label(words, "UiModDescription_" .. record.id, record.description, 2).TextColor3 = theme.color.textSecondary
				end
				local meta = P.row(words, { name = "UiModMetadata_" .. record.id, auto = "Y", wrap = true,
					size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 3 })
				P.text(meta, { name = "UiModState_" .. record.id, text = record.active and "On" or "Off",
					role = "caption", color = record.active and theme.toneColor("good") or theme.color.textTertiary,
					auto = "XY", size = UDim2.fromOffset(0, 0), layoutOrder = 1 })
				P.text(meta, { text = (record.kind == "script" and "Script mod" or "Visual mod") .. " · version " .. tostring(record.version) .. " · " .. record.id,
					role = "caption", color = theme.color.textTertiary, auto = "XY", size = UDim2.fromOffset(0, 0), layoutOrder = 2 })
				if record.active then
					for _, child in ipairs(card:GetChildren()) do if child:IsA("UIStroke") then child.Color = theme.color.accent end end
				end
				-- A visual mod comes back by itself. A script runs code, so that is its own choice.
				if record.kind == "script" and record.selected then
					local start = P.row(card, { name = "UiModStart_" .. record.id, auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 2 })
					P.text(start, { text = "Start this script when UAI opens", role = "small", wrap = true, auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1 })
					local toggle
					toggle = C.switch(start, { name = "UiModAutostart_" .. record.id, value = autostart.enabled(record), layoutOrder = 2, onChange = function(on)
						local started = run(function() return autostart.set(record.id, on) end, function(done, why)
							if not done then report(why); schedule(); return end
							report(on and "This exact version starts with UAI. Editing it turns this off." or "It stays off until you apply it.")
						end)
						if not started then toggle.set(not on, true) end
					end })
				end
				local row = P.row(card, { name = "UiModActions_" .. record.id, wrap = true, auto = "Y",
					size = UDim2.new(1, 0, 0, 0), gap = theme.space.xxs, layoutOrder = 5 })
				local function read(finish)
					run(function() return mods.read(record.id, { refresh = true, aborted = function() return not alive or modal.closed end }) end,
						function(value, why) if value then finish(value) else report(why); schedule() end end)
				end
				rowAction(row, "UiModApply_" .. record.id, record.active and "Apply again" or "Apply", record.active and "ghost" or "secondary", true, function() apply(record) end)
				if record.active then rowAction(row, "UiModOff_" .. record.id, "Turn off", "secondary", false, disable) end
				rowAction(row, "UiModRead_" .. record.id, "Details", "ghost", false, function() read(showDetails) end)
				rowAction(row, "UiModEdit_" .. record.id, "Edit", "ghost", false, function() read(function(value) begin("edit", value, value.spec, report) end) end)
				rowAction(row, "UiModDuplicate_" .. record.id, "Duplicate", "ghost", false, function()
					read(function(value)
						local copy = util.deepCopy(value.spec)
						copy.id, copy.name = freeId(util.ellipsis(copy.id, 40):gsub("[^a-z0-9_-]", "") .. "-copy"), util.ellipsis(copy.name, 90) .. " copy"
						begin("new", nil, copy, report)
					end)
				end)
				rowAction(row, "UiModExport_" .. record.id, "Export", "ghost", false, function()
					read(function(value) if exported and not exported.closed then exported.close() end; exported = copySpec(value.spec, report) end)
				end)
				rowAction(row, "UiModDelete_" .. record.id, "Delete", "ghost", true, function()
					if pending or controllerBusy or modal.closed then return end
					if unfinished(draft) and draft.id == record.id then report("Save or discard this mod's unfinished form before deleting it."); return end
					details = overlay.confirm({ title = "Delete this UI mod?", description = record.name .. " / " .. record.id .. ". Its saved definition and retained versions will be removed.",
						confirmText = "Delete", danger = true, onConfirm = function()
							seen[record.id] = nil
							run(function() return mods.delete(record.id, record.revision, { aborted = function() return not alive or dispose.draining end }) end,
								function(value, why) report(value and "UI mod deleted." or why); schedule() end)
						end })
				end)
			end
			paintGallery()
		end
		refresh = function(force)
			if pending then needRefresh = true; return end
			local searched = query
			run(function() return mods.list({ query = searched, limit = 16, refresh = force == true,
				aborted = function() return not alive or modal.closed end }) end,
				function(value, why)
					if searched ~= query then needRefresh = true; return end
					if value then paint(value)
					else
						cached = mods.state(); summary.Text = "Refresh failed"
						if why ~= cached.error then report(why) end
					end
				end)
		end
		schedule = function()
			if modal.closed or queued then return end
			queued = true
			clock.delay(0.05, function() queued = false; if not modal.closed then refresh(false) end end)
		end
		local function action(name, text, variant, callback)
			local button = P.button(actions, { name = name, text = text, variant = variant, size = "sm",
				layoutOrder = #buttons + 1, onClick = callback })
			buttons[#buttons + 1] = button; return button
		end
		action("UiModsAsk", "Ask UAI to make one", "primary", function()
			if pending then return end
			local app = env.require("ui/app")
			modal.close(); app.show("chat")
			if app.chatPanel and app.chatPanel.composer then app.chatPanel.composer.insert("Make a UI mod for UAI that ") end
		end)
		action("UiModsNewVisual", "New look or page", "secondary", function() if not pending then begin("new", nil, template("visual"), report) end end)
		action("UiModsNewScript", "New script", "secondary", function() if not pending then begin("new", nil, template("script"), report) end end)
		action("UiModsImport", "Import", "secondary", function() if not pending then begin("import", nil, nil, report) end end)
		buttons.resume = action("UiModsResume", "Resume draft", "secondary", function() if draft then openEditor(draft, report) end end)
		buttons[#buttons + 1] = P.button(toolbar, { name = "UiModsRefresh", text = "Refresh", variant = "ghost", size = "sm",
			layoutOrder = 2, onClick = function() refresh(true) end })
		disableButton = P.button(modal.footer, { name = "UiModsDisable", text = "Disable mods", variant = "secondary", size = "sm", layoutOrder = 2,
			onClick = function()
				disable()
			end })
		buttons[#buttons + 1] = disableButton
		P.button(modal.footer, { name = "UiModsClose", text = "Close", variant = "ghost", size = "sm", layoutOrder = 1, onClick = modal.close })
		refreshOpen = schedule
		local unsubscribe = dispose.add(mods.changed:connect(function() if not modal.closed then schedule() end end), "UI mod manager")
		modal.scrim.Destroying:Connect(unsubscribe)
		sync(); refresh(false)
		return modal
	end
	local clear = dispose.add(function()
		alive = false
		if opened and not opened.closed then opened.close() end
		if draft and draft.owner and not draft.owner.closed then draft.owner.close() end
		opened, draft, refreshOpen, refreshDraft, controllerBusy = nil, nil, nil, nil, false
	end, "UI mod forms")
	if env.root then env.root.Destroying:Connect(clear) end
	return M
end
