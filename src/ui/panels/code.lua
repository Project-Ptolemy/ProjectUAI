-- Code owns its navigation and panes. Documents and live services outlive views.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local common = env.require("ui/code/common")
	local tabs = env.require("ui/code/tabs")
	local forms = env.require("ui/code/forms")
	local overlay = env.require("ui/overlay")
	local store = env.require("runtime/code_store")
	local files = env.require("runtime/code_files")
	local runner = env.require("tools/code_runner")
	local capture = env.require("runtime/remote_capture")
	local sources = env.require("runtime/script_sources")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local util = env.require("runtime/util")
	local M = {}
	local destinations = {
		{ id = "Editor", label = "Editor" }, { id = "Files", label = "Files" },
		{ id = "Explorer", label = "Explorer" }, { id = "Remotes", label = "Remote spy" },
		{ id = "Output", label = "Output" }, { id = "History", label = "History" },
		{ id = "Library", label = "Library" }, { id = "Game changes", label = "Game changes" },
	}
	function M.new(parent)
		store.init()
		local root, surface, surfaceScroll = common.surface(parent, { name = "CodeWorkspace", size = UDim2.fromScale(1, 1), clip = true },
			function() return math.max(common.pixels(360), common.barHeight() * 2 + theme.size.codeStatus + common.controlHeight() * 3) end)
		local panel = { root = surface, surfaceScroll = surfaceScroll, alive = true, visible = true }
		local sourceGeneration = 0
		local activeDocument, activeDestination, activeSource = store.activeId(), store.workspace.destination, store.workspace.sourceId
		local function cancelSource()
			sourceGeneration = sourceGeneration + 1; sources.cancel(panel)
		end
		local views, containers, constructing, layingOut = {}, {}, {}, false
		local viewErrors, viewBlocked, setVisibleErrors = {}, {}, {}
		local fallbackNotice, initializing, lastLayoutError = nil, true, nil
		local navigate, layout, sync, paintStatus
		local navigation = tabs.new(root, { name = "CodeDestinations", primary = true, size = UDim2.new(1, 0, 0, common.barHeight()), onSelect = function(id) navigate(id) end })
		local chooseDocument
		local body = P.frame(root, { name = "WorkspaceContent", clip = true })
		P.frame(root, { name = "CodeDestinationRule", size = UDim2.new(1, 0, 0, theme.stroke.hair), position = UDim2.fromOffset(0, common.barHeight() - theme.stroke.hair), bg = theme.color.borderSubtle })
		local status = P.text(root, { name = "CodeStatus", text = "", role = "caption", truncate = true, color = theme.color.textSecondary })
		local positionStatus = P.text(root, { name = "CodePosition", text = "", role = "caption", align = "Right", truncate = true, color = theme.color.textSecondary })
		local statusRule = P.frame(root, { name = "CodeStatusRule", size = UDim2.new(1, 0, 0, theme.stroke.hair), bg = theme.color.borderSubtle })
		local function placeStatus()
			local edge = common.textInset()
			local width = positionStatus.Visible and math.min(root.AbsoluteSize.X * 0.45, math.max(common.pixels(100), P.measureText(positionStatus.Text, { role = "caption" }).X + theme.space.md)) or 0
			status.Position, status.Size = UDim2.new(0, edge, 1, -theme.size.codeStatus), UDim2.new(1, -edge * 2 - width, 0, theme.size.codeStatus)
			positionStatus.Position, positionStatus.Size = UDim2.new(1, -edge - width, 1, -theme.size.codeStatus), UDim2.fromOffset(width, theme.size.codeStatus)
		end
		-- The path belongs to the source below it, so it shares the editor's surface.
		local pathBar = P.frame(root, { name = "CodePathBar", bg = theme.color.codeSurface, clip = true })
		local filePath = P.text(pathBar, { name = "CodeFilePath", text = "", role = "caption", color = theme.color.codeGutter, truncate = true,
			position = UDim2.fromOffset(common.textInset(), 0), size = UDim2.new(1, -common.textInset() * 2, 1, 0) })
		local actionBar = common.toolbar(root, { name = "EditorActions", divider = false })
		local documentTabs, runButton, saveButton, stopButton, moreButton
		local function editor() return views.Editor end
		-- The document strip and path sit inside the body, above the source only, so the
		-- file pane can run the full height beside them.
		local function editorChrome()
			return common.barHeight() + (root.AbsoluteSize.Y < common.pixels(360) and 0 or math.max(theme.text.caption.height, common.pixels(24)))
		end
		local function editorRoom() return body.AbsoluteSize.Y - (store.workspace.destination == "Editor" and editorChrome() or 0) end
		local function newDocument()
			-- Counting alone repeats a name once a script has been deleted.
			local taken, number = {}, #store.list() + 1
			for _, doc in ipairs(store.list()) do taken[doc.name] = true end
			while taken["Untitled " .. number .. ".lua"] do number = number + 1 end
			local doc, why = store.create("Untitled " .. number .. ".lua", "", { select = true })
			if common.message(doc, why) then store.workspace.sourceId = nil; navigate("Editor"); if editor() then editor().gotoLine(1) end end
		end
		chooseDocument = function(button)
			local options = {}
			for _, id in ipairs(store.openIds()) do
				local doc = store.resolve(id)
				if doc then options[#options + 1] = { label = doc.name, value = id,
					detail = files.dirty(id) and "Unsaved file changes" or nil, selected = id == store.activeId() and not store.workspace.sourceId } end
			end
			options[#options + 1] = { label = "New script", value = "new" }
			common.menu(button, "Open scripts", options, function(id)
				if id == "new" then newDocument(); return end
				store.workspace.sourceId = nil; common.message(store.select(id)); navigate("Editor")
			end)
		end
		local function namedVersion()
			local doc = store.active(); if not doc then return end
			forms.form("Save source version", { { key = "name", label = "Version name", required = true, default = "Saved version" } }, function(data) return store.saveVersion(doc.id, data.name) end)
		end
		local function save(saveAs)
			if store.workspace.sourceId then common.message(nil, "Extract a selection before saving an editable copy."); return end
			env.require("ui/code/files").saveDocument(store.active(), saveAs)
		end
		local function find()
			navigate("Editor")
			local target = store.workspace.sourceId and views["Large source"] or editor()
			if target and target.openFind then target.openFind(); return end
			forms.form("Find in script", { { key = "query", label = "Exact text", required = true } }, function(data)
				clock.delay(0, function() if editor() then common.message(editor().find(data.query)) end end); return true
			end, { key = "code-find", submit = "Find" })
		end
		local function workspaceSearch(contents)
			env.require("ui/code/search").open(contents, navigate)
		end
		local function position()
			forms.form("Go to position", { { key = "line", label = "Line number", type = "number", min = 1, required = true },
				{ key = "column", label = "Column (Unicode characters)", type = "number", min = 1, default = 1 } }, function(data)
				local doc = store.active(); if not doc then return nil, "Open a script first" end
				local at, why = env.require("runtime/code_text").position(doc.source, data.line, data.column)
				if not at then return nil, why end
				local revision = doc.revision
				clock.delay(0, function() if panel.alive and editor() and store.active() == doc and doc.revision == revision then editor().gotoLine(data.line, data.column) end end); return true
			end, { submit = "Go", key = "code-position" })
		end
		local function transform(action)
			if store.workspace.sourceId or not editor() then common.message(nil, "Open an editable script first"); return end
			common.message(editor().transform(action))
		end
		local function run()
			if store.workspace.sourceId then common.message(nil, "Extract a selection into an editable script before running."); return end
			local id, why = runner.start(store.activeId())
			if common.message(id, why) then
				store.workspace.outputVisible = true
				if root.AbsoluteSize.X < common.pixels(620) or editorRoom() < common.pixels(250) then navigate("Output") else layout(); sync() end
			end
		end
		local function more(button)
			local options = {
				{ label = "Script-making goal", value = "scriptGoal" },
				{ label = "Create script project", value = "project" },
				{ label = "Quick open script · Ctrl+P", value = "quickOpen" }, { label = "Search workspace source · Ctrl+Shift+F", value = "workspaceSearch" },
				{ label = "Reopen closed script · Ctrl+Shift+T", value = "reopen" },
				{ label = "Switch script", value = "documents" }, { label = "New script", value = "new" },
				{ label = "Open workspace files", value = "file" }, { label = "Save file · Ctrl+S", value = "save" },
				{ label = "Save file as…", value = "saveAs" }, { label = "Save named version", value = "version" },
				{ label = "Rename script", value = "rename" }, { label = "Close script", value = "close" },
				{ label = "Find · Ctrl+F", value = "find" }, { label = "Go to line and column · Ctrl+G", value = "line" },
				{ label = "Toggle line comments", value = "comment" }, { label = "Duplicate selected lines", value = "duplicate" },
				{ label = "Delete selected lines", value = "deleteLines" }, { label = "Trim trailing spaces", value = "trim" },
				{ label = "Indentation to four spaces", value = "spaces" }, { label = "Indentation to tabs", value = "tabs" },
				{ label = "Document details", value = "documentDetails" },
				{ label = "Reload unchanged draft from disk", value = "reloadFile" },
				{ label = "New line", value = "newline" }, { label = "Indent", value = "indent" }, { label = "Outdent", value = "outdent" },
				{ label = "Undo source", value = "undo" }, { label = "Redo source", value = "redo" },
				{ label = "Copy source", value = "copy" }, { label = "Save as action…", value = "action" },
				{ label = store.workspace.filesVisible == false and "Show files pane" or "Hide files pane", value = "filesPane" },
				{ label = store.workspace.outputVisible and "Hide output pane" or "Show output pane", value = "outputPane" },
				{ label = "Extract editable copy / selection", value = "extract" }, { label = "Refresh source snapshot", value = "refreshSource" },
				{ label = "Workspace save details", value = "storageDetails" }, { label = "Retry workspace autosave", value = "workspaceSave" }, { label = "Delete script…", value = "delete" },
			}
			common.menu(button or moreButton, "Editor actions", options, function(action)
				local doc = store.active()
				if action == "documents" then chooseDocument(button or moreButton)
				elseif action == "scriptGoal" then env.require("ui/code/workflow").open()
				elseif action == "project" then env.require("ui/code/project").create(navigate)
				elseif action == "quickOpen" then workspaceSearch(false)
				elseif action == "workspaceSearch" then workspaceSearch(true)
				elseif action == "reopen" then if common.message(store.reopen()) then navigate("Editor") end
				elseif action == "new" then newDocument()
				elseif action == "file" then navigate("Files")
				elseif action == "filesPane" then store.workspace.filesVisible = store.workspace.filesVisible == false; layout()
				elseif action == "outputPane" then
					if root.AbsoluteSize.X < common.pixels(620) or editorRoom() < common.pixels(250) then navigate("Output")
					else store.workspace.outputVisible = not store.workspace.outputVisible; layout() end
				elseif action == "workspaceSave" then local ok, why = store.saveNow(); if common.message(ok, why) then overlay.toast("Workspace saved", "good") end
				elseif action == "storageDetails" then overlay.code({ title = "Workspace storage", code = store.storage.message or store.storage.state })
				elseif action == "refreshSource" then
					if store.workspace.sourceId and views["Large source"] then views["Large source"].refresh(); return end
					local info = doc and doc.sourceInfo or {}
					if not info.instanceId and not info.path then common.message(nil, "Reopen the original script or file to refresh its source."); return end
					cancelSource(); local generation = sourceGeneration
					clock.spawn(function()
						local result, why = env.require("tools/source_documents").open({ instanceId = info.instanceId, path = not info.instanceId and info.path or nil,
						decompile = info.method == "decompiled", refresh = true, focus = true }, { requestOwner = panel,
							aborted = function() return not panel.alive or not panel.visible or generation ~= sourceGeneration or store.activeId() ~= doc.id or store.workspace.destination ~= "Editor" or store.workspace.sourceId ~= nil end })
						if panel.alive and common.message(result, why) then navigate("Editor") end
					end)
				elseif action == "extract" and doc and not store.workspace.sourceId then
					local first, after = 1, #doc.source + 1
					if editor() then local box = editor().box; if box.SelectionStart > 0 and box.CursorPosition > 0 and box.SelectionStart ~= box.CursorPosition then first, after = math.min(box.SelectionStart, box.CursorPosition), math.max(box.SelectionStart, box.CursorPosition) end end
					local copy, why = env.require("tools/source_documents").extract({ documentId = doc.id, first = first, after = after })
					if common.message(copy, why) then navigate("Editor") end
				elseif action == "extract" then common.message(nil, "Use the large source menu to extract the visible page or selection.")
				elseif not doc then common.message(nil, "Open or create a script first.")
				elseif action == "save" or action == "saveAs" then save(action == "saveAs")
				elseif action == "reloadFile" then if common.message(files.reload(doc.id)) then overlay.toast("Reloaded from disk", "good") end
				elseif action == "version" then namedVersion()
				elseif action == "rename" then forms.form("Rename script", { { key = "name", label = "Name", required = true, default = doc.name } }, function(data) return store.rename(doc.id, data.name) end)
				elseif action == "close" then common.message(store.close(doc.id))
				elseif action == "delete" then
					local revision = doc.revision
					overlay.confirm({ title = "Delete " .. doc.name .. "?", description = "This removes the library draft and its history. Workspace files stay on disk.", danger = true, confirmText = "Delete", onConfirm = function()
						local current = store.resolve(doc.id)
						if not current or current.revision ~= revision then common.message(nil, "This script changed after review. Review it again before deleting."); return end
						common.message(store.delete(doc.id))
					end })
				elseif action == "find" then find()
				elseif action == "line" then position()
				elseif action == "documentDetails" then
					local view = store.view(doc.id)
					overlay.code({ title = doc.name, code = env.require("runtime/code_summary").label(doc.source, view.cursor, view.selection) .. "\nRevision " .. doc.revision .. "\n" .. (doc.provenance or "Workspace draft") })
				elseif action == "comment" or action == "duplicate" or action == "trim" or action == "spaces" or action == "tabs" or action == "deleteLines" then transform(action == "deleteLines" and "delete" or action)
				elseif action == "newline" then if editor() and not store.workspace.sourceId then editor().newline() end
				elseif action == "indent" or action == "outdent" then if editor() then editor().indent(action == "outdent") end
				elseif action == "undo" then common.message(store.undoSource(doc.id))
				elseif action == "redo" then common.message(store.redoSource(doc.id))
				elseif action == "action" then env.require("ui/code/library").saveAction(doc)
				elseif action == "copy" then common.copy(doc.source) end
			end)
		end
		documentTabs = tabs.new(root, { name = "OpenDocumentTabs", position = UDim2.fromOffset(0, common.barHeight()),
			onSelect = function(id)
				if id == "new" then newDocument(); return end
				store.workspace.sourceId = nil; common.message(store.select(id)); navigate("Editor")
			end,
			onClose = function(id) if id ~= "new" then common.message(store.close(id)); sync() end end,
			onContextMenu = function(id, _, button)
				if id == "new" then return end
				common.menu(button, "Script tab", { { label = "Close view", value = "close" }, { label = "Close other views", value = "others" }, { label = "Copy script name", value = "name" } }, function(action)
					local doc = store.resolve(id); if not doc then return end
					if action == "name" then common.copy(doc.name)
					elseif action == "close" then common.message(store.close(id))
					else for _, other in ipairs(store.openIds()) do if other ~= id then store.close(other) end end; store.select(id) end
					sync()
				end)
			end })
		runButton = actionBar.add("Run", run, { variant = "primary", name = "RunCode", tight = true, minWidth = common.pixels(52) })
		saveButton = actionBar.add("Save", function() save(false) end, { name = "SaveCodeFile", tight = true, minWidth = common.pixels(56) })
		stopButton = actionBar.add("", function() runner.stop() end, { icon = "stop", iconOnly = true, name = "StopCode" })
		stopButton.instance.Visible = false
		-- Return closes the keyboard on many phones instead of starting a line.
		if responsive.touch then
			actionBar.add("", function() if editor() and not store.workspace.sourceId then editor().newline() end end,
				{ icon = "newline", iconOnly = true, name = "CodeNewLine" })
		end
		moreButton = actionBar.add("", more, { icon = "ellipsis", iconOnly = true, name = "CodeActions" })
		local function destroyView(id)
			local view = views[id]
			views[id] = nil
			if view and view.destroy then pcall(function() view.destroy() end) end
			local host = containers[id]
			containers[id] = nil
			if host then pcall(function() host:Destroy() end) end
		end
		local function clearBlockedViews()
			for key in pairs(viewBlocked) do viewBlocked[key] = nil end
		end
		local function getView(id)
			if views[id] then return views[id] end
			if constructing[id] or viewBlocked[id] then return nil end
			constructing[id] = true
			local ok, created = pcall(function()
				local host = P.frame(body, { name = id, size = UDim2.fromScale(1, 1), bg = theme.color.surface, clip = true, visible = false })
				containers[id] = host
				if id == "Editor" then return env.require("ui/code/editor").new(host, { onStatus = function() if paintStatus then paintStatus() end end }) end
				if id == "Large source" then return env.require("ui/code/large_source").new(host, navigate) end
				if id == "Output" then return env.require("ui/code/output").new(host) end
				if id == "History" or id == "Game changes" then return env.require("ui/code/history").new(host, id == "Game changes", navigate) end
				return env.require("ui/code/" .. id:lower()).new(host, navigate)
			end)
			constructing[id] = nil
			if not ok or type(created) ~= "table" then
				local message = ok and "view constructor returned no handle" or tostring(created)
				if viewErrors[id] ~= message then
					viewErrors[id] = message
					log.warn("code", "view '" .. tostring(id) .. "' failed to build: " .. message)
				end
				viewBlocked[id] = true
				views[id] = nil
				local host = containers[id]
				containers[id] = nil
				if host then pcall(function() host:Destroy() end) end
				return nil
			end
			viewErrors[id], viewBlocked[id] = nil, nil
			views[id] = created
			return created
		end
		local fileDivider = env.require("ui/code/splitter").new(body, function(position)
			store.workspace.filePaneWidth = math.max(common.pixels(200), math.min(root.AbsoluteSize.X * 0.45, position.X - body.AbsolutePosition.X)); layout()
		end)
		local outputDivider = env.require("ui/code/splitter").new(body, function(position)
			store.workspace.outputHeight = math.max(common.pixels(100), math.min(editorRoom() * 0.65, body.AbsolutePosition.Y + body.AbsoluteSize.Y - position.Y)); layout()
		end, true)
		local function placeFallbackNotice(show, inset)
			if show then
				if not fallbackNotice then
					fallbackNotice = P.text(body, { name = "CodeViewFallback", text = "This view could not be displayed. Switch tabs or reopen Code to retry.", role = "small", color = theme.color.textSecondary, bg = theme.color.surface, align = "Center", wrap = true, visible = false, zIndex = 20 })
				end
				local left = (inset or 0) + theme.space.lg
				fallbackNotice.Position = UDim2.fromOffset(left, math.max(theme.space.lg, math.floor(body.AbsoluteSize.Y * 0.3)))
				fallbackNotice.Size = UDim2.new(1, -left - theme.space.lg, 0, math.max(common.pixels(72), theme.text.small.height * 3))
				fallbackNotice.Visible = true
			elseif fallbackNotice then
				fallbackNotice.Visible = false
			end
		end
		local function layoutBody()
			if views["Large source"] and views["Large source"].sourceId ~= store.workspace.sourceId then
				destroyView("Large source")
			end
			local id = store.workspace.destination
			local editing = id == "Editor"
			local barHeight = common.barHeight()
			local compact = root.AbsoluteSize.Y < common.pixels(360)
			local statusHeight = root.AbsoluteSize.Y < barHeight * 3 + theme.size.codeStatus and 0 or theme.size.codeStatus
			status.Visible, statusRule.Visible = statusHeight > 0, statusHeight > 0
			positionStatus.Visible = statusHeight > 0 and editing and root.AbsoluteSize.X >= common.pixels(300)
			saveButton.instance.Visible = root.AbsoluteSize.X >= common.pixels(380)
			documentTabs.root.Visible, actionBar.root.Visible, pathBar.Visible = editing, editing, editing and not compact
			local chrome = editing and editorChrome() or 0
			body.Position, body.Size = UDim2.fromOffset(0, barHeight), UDim2.new(1, 0, 1, -barHeight - statusHeight)
			placeStatus()
			statusRule.Position = UDim2.new(0, 0, 1, -theme.size.codeStatus)
			local actual = editing and store.workspace.sourceId and "Large source" or id
			local dockFiles = editing and root.AbsoluteSize.X >= common.pixels(640) and not compact and store.workspace.filesVisible ~= false
			local dockOutput = editing and root.AbsoluteSize.X >= common.pixels(620) and editorRoom() >= common.pixels(250) and store.workspace.outputVisible == true
			local actualView = getView(actual)
			if initializing and not actualView and viewErrors[actual] then error(viewErrors[actual], 0) end
			if dockFiles then getView("Files") end
			if dockOutput then getView("Output") end
			local wantFiles = dockFiles and views.Files ~= nil and containers.Files ~= nil
			local wantOutput = dockOutput and views.Output ~= nil and containers.Output ~= nil
			local wanted = {}
			if actualView and containers[actual] then wanted[actual] = true end
			if wantFiles then wanted.Files = true end
			if wantOutput then wanted.Output = true end
			for key, view in pairs(views) do
				local target = wanted[key] == true and panel.visible
				if view.setVisible then
					local ok, err = pcall(view.setVisible, target)
					if not ok then
						if not setVisibleErrors[key] then
							setVisibleErrors[key] = true
							log.warn("code", "view '" .. tostring(key) .. "' visibility callback failed: " .. tostring(err))
						end
					else
						setVisibleErrors[key] = nil
					end
				else
					view.visible = target
				end
			end
			-- Re-assert every container's visibility and rect after view callbacks so
			-- a side effect in setVisible can never leave overlapping full-size panes.
			local inset = 0
			fileDivider.root.Visible, outputDivider.root.Visible = wantFiles and panel.visible, wantOutput and panel.visible
			if wantFiles then
				local width = math.max(common.pixels(200), math.min(root.AbsoluteSize.X * 0.4, store.workspace.filePaneWidth or common.pixels(240)))
				containers.Files.Position = UDim2.fromOffset(0, 0)
				containers.Files.Size = UDim2.new(0, width, 1, 0)
				inset = width + theme.stroke.hair
				fileDivider.root.Position, fileDivider.root.Size = UDim2.fromOffset(width, 0), UDim2.new(0, theme.space.xs, 1, 0)
			end
			local actionsWidth = math.min(actionBar.width(), (root.AbsoluteSize.X - inset) * 0.62)
			actionBar.root.Position, actionBar.root.Size = UDim2.new(1, -actionsWidth, 0, barHeight), UDim2.fromOffset(actionsWidth, barHeight)
			documentTabs.root.Position, documentTabs.root.Size = UDim2.fromOffset(inset, barHeight), UDim2.new(1, -inset - actionsWidth, 0, barHeight)
			pathBar.Position, pathBar.Size = UDim2.fromOffset(inset, barHeight * 2), UDim2.new(1, -inset, 0, math.max(0, chrome - barHeight))
			for key, host in pairs(containers) do
				if host and host.Parent then
					host.Visible = wanted[key] == true
					if not (wantFiles and key == "Files") then
						host.Position, host.Size = UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1)
					end
				end
			end
			if editing and wanted[actual] and containers[actual] then
				local mainHost = containers[actual]
				mainHost.Position, mainHost.Size = UDim2.fromOffset(inset, chrome), UDim2.new(1, -inset, 1, -chrome)
				if wantOutput and containers.Output then
					local height = math.max(common.pixels(100), math.min(editorRoom() * 0.55, store.workspace.outputHeight or common.pixels(160)))
					mainHost.Size = UDim2.new(1, -inset, 1, -chrome - height)
					containers.Output.Position, containers.Output.Size = UDim2.new(0, inset, 1, -height), UDim2.new(1, -inset, 0, height)
					outputDivider.root.Position, outputDivider.root.Size = UDim2.new(0, inset, 1, -height), UDim2.new(1, -inset, 0, theme.space.xs)
				end
			end
			placeFallbackNotice(wanted[actual] ~= true, wantFiles and inset or 0)
		end
		local function safeFallbackLayout()
			local id = store.workspace.destination
			local activeKey = (id == "Editor" and store.workspace.sourceId and "Large source") or id
			for key, host in pairs(containers) do
				if host and host.Parent then
					local show = key == activeKey and views[key] ~= nil
					host.Visible = show
					local chrome = show and id == "Editor" and editorChrome() or 0
					if show then host.Position, host.Size = UDim2.fromOffset(0, chrome), UDim2.new(1, 0, 1, -chrome) end
				end
			end
		end
		layout = function()
			if not panel.alive or layingOut then return end
			layingOut = true
			local ok, err = pcall(layoutBody)
			layingOut = false
			if not ok then
				local text = tostring(err)
				if lastLayoutError ~= text then
					lastLayoutError = text
					log.warn("code", "Code layout failed: " .. text)
				end
				pcall(safeFallbackLayout)
				if initializing then error(err, 0) end
			else
				lastLayoutError = nil
			end
		end
		-- The footer follows the caret and the syntax check. Tabs and actions do not, so
		-- moving through a script leaves them alone.
		paintStatus = function()
			if not panel.alive or not panel.visible then return end
			local doc = store.active()
			local states = { saved = "Workspace saved", dirty = "Autosave pending", saving = "Saving workspace…", session_only = "Session only", failed = "Retry required", conflict = "Conflict · external workspace change", protected = "Workspace protected" }
			local text = states[store.storage.state] or store.storage.state
			local at = ""
			if store.workspace.destination == "Editor" and doc then
				local line, column = 1, 1; if editor() then line, column = editor().position() end
				at = "Ln " .. line .. ", Col " .. column
				text = files.dirty(doc.id) and "File has unsaved changes" or text
				if not caps.exec then text = text .. "  ·  Run unavailable" elseif editor() then text = text .. "  ·  " .. editor().syntax end
			elseif store.workspace.destination == "Remotes" then
				local state = capture.state(); text = util.pluralise(state.retained, "retained call") .. "  ·  " .. (state.status == "idle" and "stopped" or state.status) .. (#capture.rules > 0 and ("  ·  " .. util.pluralise(#capture.rules, "traffic rule")) or "")
			end
			status.Text = text
			if positionStatus.Text ~= at then positionStatus.Text = at; placeStatus() end
		end
		sync = function()
			-- Everything here is read again when the panel is shown.
			if not panel.alive or not panel.visible then return end
			local doc = store.active()
			navigation.set(destinations, store.workspace.destination)
			local documents = {}
			for _, id in ipairs(store.openIds()) do
				local item = store.resolve(id)
				if item then documents[#documents + 1] = { id = id, label = item.name .. (files.dirty(id) and " •" or "") } end
			end
			documents[#documents + 1] = { id = "new", label = "New", icon = "plus", action = true, closable = false }
			documentTabs.set(documents, store.activeId())
			runButton.setEnabled(caps.exec and doc ~= nil and not store.workspace.sourceId and not doc.readOnly and not runner.busy())
			stopButton.setEnabled(runner.busy())
			local stopping = runner.busy()
			if stopButton.instance.Visible ~= stopping then stopButton.instance.Visible = stopping; layout() end
			local binding = doc and files.binding(doc.id)
			filePath.Text = store.workspace.sourceId and "Read-only source · extract a selection to edit" or binding and (files.root .. " › " .. binding.path:gsub("/", " › ")) or doc and (doc.provenance or ("Workspace draft › " .. doc.name)) or "No script open"
			paintStatus()
		end
		navigate = function(id)
			local known = false; for _, item in ipairs(destinations) do if item.id == id then known = true; break end end
			if not known then return end
			local moved = store.workspace.destination ~= id
			store.preference("destination", id)
			clearBlockedViews()
			if views["Large source"] and (not store.workspace.sourceId or views["Large source"].sourceId ~= store.workspace.sourceId) then
				destroyView("Large source")
			end
			layout(); sync()
			local host = containers[id]
			if moved and host and host.Parent and host.Visible then
				P.unveil(body, theme.color.surface, { position = host.Position, size = host.Size })
				P.arrive(host, theme.space.md)
			end
		end
		local offStore = store.changed:connect(function(event)
			if activeDocument ~= store.activeId() or activeDestination ~= store.workspace.destination or activeSource ~= store.workspace.sourceId then
				cancelSource()
				activeDocument, activeDestination, activeSource = store.activeId(), store.workspace.destination, store.workspace.sourceId
			end
			sync(); if event.kind == "large_source" or event.kind == "preference" then layout() end
		end)
		local offStorage = store.storageChanged:connect(sync)
		local offRun = runner.changed:connect(function(event) sync(); if event.kind == "rejected" then common.message(nil, event.text) end end)
		local offCapture = capture.changed:connect(sync)
		local function held(name) local ok, result = pcall(function() return env.uis:IsKeyDown(Enum.KeyCode[name]) end); return ok and result end
		local input = env.uis.InputBegan:Connect(function(key, processed)
			if not panel.visible or not panel.alive or not root.Visible then return end
			local app = env.require("ui/app"); if app.panel ~= "code" or (app.window and not app.window.visible) or #overlay.open > 0 then return end
			local focused = env.uis:GetFocusedTextBox()
			if focused and (not editor() or focused ~= editor().box) then return end
			local modifier = held("LeftControl") or held("RightControl") or held("LeftMeta") or held("RightMeta")
			if modifier then
				local editing = store.workspace.destination == "Editor"
				if key.KeyCode == Enum.KeyCode.Return and store.workspace.destination == "Editor" then run()
				elseif key.KeyCode == Enum.KeyCode.S and editing then save(held("LeftShift") or held("RightShift"))
				elseif key.KeyCode == Enum.KeyCode.F and (held("LeftShift") or held("RightShift")) then workspaceSearch(true)
				elseif key.KeyCode == Enum.KeyCode.F and editing then find()
				elseif key.KeyCode == Enum.KeyCode.P then workspaceSearch(false)
				elseif key.KeyCode == Enum.KeyCode.O then navigate("Files")
				elseif key.KeyCode == Enum.KeyCode.G and editing then position()
				elseif key.KeyCode == Enum.KeyCode.T and (held("LeftShift") or held("RightShift")) then if common.message(store.reopen()) then navigate("Editor") end
				elseif key.KeyCode == Enum.KeyCode.Tab then common.message(store.cycle((held("LeftShift") or held("RightShift")) and -1 or 1)); navigate("Editor")
				elseif key.KeyCode == Enum.KeyCode.Slash and editing then transform("comment")
				elseif key.KeyCode == Enum.KeyCode.N then newDocument()
				elseif key.KeyCode == Enum.KeyCode.Z and editing and not focused and not store.workspace.sourceId then if held("LeftShift") or held("RightShift") then common.message(store.redoSource()) else common.message(store.undoSource()) end end
			elseif focused and key.KeyCode == Enum.KeyCode.Tab then editor().indent(held("LeftShift") or held("RightShift"))
			elseif not focused and not processed then
				local view = views[store.workspace.destination]
				if view and view.list then
					if key.KeyCode == Enum.KeyCode.Up or key.KeyCode == Enum.KeyCode.DPadUp then view.list.move(-1)
					elseif key.KeyCode == Enum.KeyCode.Down or key.KeyCode == Enum.KeyCode.DPadDown then view.list.move(1)
					elseif key.KeyCode == Enum.KeyCode.PageUp then view.list.page(-1)
					elseif key.KeyCode == Enum.KeyCode.PageDown then view.list.page(1)
					elseif key.KeyCode == Enum.KeyCode.Home then view.list.edge(false)
					elseif key.KeyCode == Enum.KeyCode.End then view.list.edge(true)
					elseif key.KeyCode == Enum.KeyCode.Left and view.list.toggle then view.list.toggle(false)
					elseif key.KeyCode == Enum.KeyCode.Right and view.list.toggle then view.list.toggle(true)
					elseif key.KeyCode == Enum.KeyCode.Return then view.list.activate() end
				end
			end
		end)
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
		local offResponsive = responsive.changed:connect(layout)
		local rootDestroying = false
		function panel.setVisible(visible)
			panel.visible = visible
			if not visible then cancelSource() else clearBlockedViews() end
			layout()
			local ok, err = pcall(sync)
			if not ok then log.warn("code", "Code sync failed: " .. tostring(err)) end
		end
		function panel.destroy()
			if not panel.alive then return end; panel.alive = false
			input:Disconnect(); offStore(); offStorage(); offRun(); offCapture(); offResponsive(); fileDivider.destroy(); outputDivider.destroy()
			for _, view in pairs(views) do if view.destroy then pcall(function() view.destroy() end) end end
			cancelSource(); store.saveNow(); if not rootDestroying then surface:Destroy() end
		end
		surface.Destroying:Connect(function() rootDestroying = true; panel.destroy() end)
		panel.navigate, panel.views = navigate, views
		layout(); sync(); initializing = false; return panel
	end
	return M
end
