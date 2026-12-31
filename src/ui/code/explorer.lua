return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local common = env.require("ui/code/common")
	local forms = env.require("ui/code/forms")
	local overlay = env.require("ui/overlay")
	local explorer = env.require("runtime/explorer")
	local refs = env.require("runtime/instance_refs")
	local sources = env.require("runtime/script_sources")
	local values = env.require("runtime/values")
	local fields = env.require("runtime/instance_fields")
	local edits = env.require("runtime/instance_edits")
	local store = env.require("runtime/code_store")
	local clock = env.require("runtime/clock")
	local util = env.require("runtime/util")
	local instanceIcons = env.require("ui/instance_icons")
	local M = {}
	function M.new(parent, navigate)
		local root, surface, surfaceScroll = common.surface(parent, { name = "NativeExplorer", size = UDim2.fromScale(1, 1), clip = true },
			function() return common.barHeight() * 4 + theme.text.caption.height * 2 + theme.space.sm * 2 + common.controlHeight() * 3 end)
		local view = explorer.view
		view.pages, view.section = view.pages or {}, view.section or "properties"
		-- A stored root can outlive its object. Fall back to the default root rather than
		-- showing an unusable tree.
		local function ensureRoot()
			local current = view.root
			if current == "nil" or current == "bookmarks" or (current and refs.resolve(current)) then return false end
			local id = refs.id(game)
			view.root = id and refs.resolve(id) and id or refs.id(workspace)
			if view.searchRoot == current then view.searchRoot = nil end
			view.notice = current ~= nil and "That root is no longer available, so the view was reset." or nil
			return view.root ~= current
		end
		ensureRoot()
		-- Runtime errors lead with a machine code; people only need the sentence.
		local function plain(why)
			local text = tostring(why or "Objects could not be read"):gsub("^[%l_]+: ", "")
			return text:sub(1, 1):upper() .. text:sub(2)
		end
		local handle = { root = surface, surfaceScroll = surfaceScroll, alive = true, visible = true }
		local treeHost = P.frame(root, { name = "Hierarchy", clip = true })
		local detailHost = P.frame(root, { name = "Inspector", clip = true })
		local treeBar, detailBar = common.toolbar(treeHost), common.toolbar(detailHost)
		local treeList, propertyList, refresh, layout, refreshProperties, observerOff, primary, menuButton
		local parentButton, filterButton, clearSearchButton, multiButton, clearSelectionButton, subtreeButton
		local detailSnapshot, selectedCopy, busy = nil, {}, false
		local detailSelection, detailParents, sourceGeneration = nil, {}, 0
		local searchGeneration, debounceGeneration = 0, 0
		local dirtyBranches, selectingRow = {}, false
		local search, changingSearch
		local function searchRequested()
			return util.trim(store.workspace.explorerQuery or "") ~= "" or (view.class and view.class ~= "") or (view.tag and view.tag ~= "")
		end
		local function setSearchText(text)
			changingSearch = true
			if search and search.get() ~= text then search.set(text) end
			store.workspace.explorerQuery = text
			changingSearch = false
		end
		local function clearSearch()
			searchGeneration, debounceGeneration = searchGeneration + 1, debounceGeneration + 1
			if view.query then explorer.cancelQuery(view.query.queryId) end
			view.query, view.class, view.tag, view.searchRoot, view.error, view.pattern, busy = nil, nil, nil, nil, nil, false, false
			setSearchText("")
			store.preference("explorerQuery", "")
		end
		local function held(name)
			local ok, down = pcall(function() return env.uis:IsKeyDown(Enum.KeyCode[name]) end)
			return ok and down
		end
		local status = P.text(treeHost, { name = "ExplorerStatus", text = "", color = theme.color.textTertiary, role = "caption", truncate = true })
		local function page(key, more, focusId)
			if key ~= view.root and key ~= "nil" and key ~= "bookmarks" and not refs.resolve(key) then
				-- An expanded branch was destroyed; its parent row goes with the next page.
				explorer.expanded[key], view.pages[key] = nil, nil; return
			end
			local old = view.pages[key]
			local result, why = explorer.children((key ~= "nil" and key ~= "bookmarks") and key or nil, more and old and old.nextCursor or nil, 50, (key == "nil" or key == "bookmarks") and key or nil, focusId)
			if not result then view.error = plain(why); status.Text = view.error; return end
			local merged, mergeWhy = explorer.mergePage(more and old or nil, result, 4000)
			if not merged then view.error = plain(mergeWhy); return end
			view.pages[key], view.error = merged, nil
			view.pages[key].at = clock.ms()
			local count = util.count(view.pages)
			if count > 64 then
				local oldest
				for id, item in pairs(view.pages) do if id ~= key and id ~= view.root and (not oldest or item.at < view.pages[oldest].at) then oldest = id end end
				if oldest then view.pages[oldest] = nil end
			end
			return view.pages[key]
		end
		local function chooseSource(id, decompile, refreshSource)
			sourceGeneration = sourceGeneration + 1; local generation = sourceGeneration
			common.work(function() return env.require("tools/source_documents").open({ instanceId = id, focus = true, decompile = decompile, refresh = refreshSource },
				{ requestOwner = handle, runtimeEpoch = refs.epoch, aborted = function() return not handle.alive or not handle.visible or generation ~= sourceGeneration end }) end,
				function() if handle.alive and generation == sourceGeneration then navigate("Editor") end end)
		end
		local function reveal(key)
			local object = refs.resolve(key); if not object then return end
			local chain, current = {}, object.Parent
			while current and #chain < 64 do chain[#chain + 1] = refs.id(current); current = current.Parent end
			if current then view.error = "Reveal path exceeds the 64-level limit"; status.Text = view.error; return end
			clearSearch(); view.root = chain[#chain] or "nil"
			for i = #chain, 1, -1 do explorer.expanded[chain[i]] = true; page(chain[i], false, chain[i - 1] or key) end
			if #chain == 0 then page("nil") end
		end
		local function pick()
			common.message(env.require("ui/code/world_picker").start(function(key)
				if not handle.alive then return end
				reveal(key); view.detail = true; refresh(); refreshProperties(); layout(); treeList.focusKey(key)
			end))
		end
		local function navigateRoot(key)
			view.root, view.detail, view.notice = key, false, nil
			clearSearch(); page(key); refresh(); layout()
		end
		local function searchOptions(id)
			forms.form("Search objects", {
				{ key = "name", label = "Name", default = store.workspace.explorerQuery },
				{ key = "class", label = "Class (optional)", default = view.class },
				{ key = "tag", label = "Tag (optional)", default = view.tag },
				{ key = "scope", label = "Scope", type = "choice", choices = { "Current root", "Selected subtree", "Game" }, default = "Current root" },
				{ key = "pattern", label = "Use Lua pattern", type = "boolean", default = view.pattern },
			}, function(data)
				if data.scope == "Selected subtree" and (not id or not refs.resolve(id)) then return nil, "Select an object before searching its subtree." end
				view.class, view.tag, view.pattern = data.class, data.tag, data.pattern
				view.searchRoot = data.scope == "Selected subtree" and id or data.scope == "Game" and refs.id(game) or view.root
				store.preference("explorerQuery", data.name); handle.search(data.name); return true
			end, { key = "explorer-search" })
		end
		local function selectedInfo(snapshot, parents)
			local valid, why = explorer.validateSelection(snapshot)
			if not valid then return nil, why end
			return util.copy(snapshot.selectedIds), util.copy(parents)
		end
		local function performHierarchy(action, snapshot, observedParents)
			local ids, parents = selectedInfo(snapshot, observedParents); if not common.message(ids, parents) or #ids == 0 then return end
			local function apply(args)
				args.expectedParents, args.selection = parents, snapshot
				local result = edits.hierarchyMany(action, ids, args)
				common.message(result); view.pages = {}; page(view.root); refresh(); refreshProperties(); return result.ok, result.text
			end
			if action == "delete" or action == "detach" then
				overlay.confirm({ title = (action == "delete" and "Delete " or "Detach ") .. util.pluralise(#ids, "selected object") .. "?", description = "These exact objects are bound to this action. Hierarchy operations are outside supported Undo.", danger = true, confirmText = action == "delete" and "Delete" or "Detach", onConfirm = function() apply({}) end })
			elseif action == "reparent" then forms.form("Move selected objects", { { key = "parentId", label = "Destination object reference", required = true, default = view.moveTarget } }, function(data) view.moveTarget = data.parentId; return apply(data) end, { key = "explorer-move", description = "Copy the destination object's reference from its More menu before moving." })
			else apply({ parentIds = parents }) end
		end
		local function addField(kind)
			local ids = util.copy(explorer.selectedIds); if #ids == 0 then return end
			forms.form(kind == "attribute" and "Add attribute" or "Add tag", { { key = "key", label = "Exact name", required = true }, { key = "type", label = "Value type", type = "choice", choices = kind == "tag" and { "boolean" } or forms.types } }, function(data)
				local operations = {}
				for _, id in ipairs(ids) do
					local object, why = refs.resolve(id); if not object then return nil, why end
					local ok, before = fields.read(object, kind, data.key); if not ok then return nil, "Field unavailable" end
					operations[#operations + 1] = { instanceId = id, kind = kind, key = data.key, expected = values.node(before) }
				end
				local function write(value)
					for _, op in ipairs(operations) do op.value = value end
					local result = edits.apply(operations); refreshProperties(); return result.ok, result.text
				end
				if kind == "tag" then return write(values.node(true)) end
				clock.delay(0, function() forms.typed({ kind = data.type }, "Attribute value", write, { key = "attribute:" .. data.key }) end)
				return true
			end, { key = "explorer-new-" .. kind })
		end
		local function actionsMenu(button, clickedId)
			local actionSelection, actionParents = detailSelection or explorer.state(), util.copy(detailParents)
			local id = clickedId or actionSelection.primaryId; local object = id and refs.resolve(id)
			local options = {
				{ label = view.selectMode and "Finish multiple selection" or "Select multiple objects", value = "multi" },
				{ label = "Game roots", value = "game" }, { label = "Session bookmarks", value = "bookmarks" }, { label = "Nil / unparented objects", value = "nil" },
				{ label = "Search options…", value = "search" }, { label = "World picker…", value = "pick" },
			}
			if object then
				for _, pair in ipairs({ { "Copy object reference", "reference" }, { "Copy diagnostic path", "path" }, { "Parent / breadcrumb", "parent" }, { "Bookmark object", "bookmark" }, { "Remove bookmark", "unbookmark" }, { "Rename", "rename" }, { "Move…", "reparent" }, { "Detach…", "detach" }, { "Create child…", "create" }, { "Duplicate", "duplicate" }, { "Delete…", "delete" }, { "Add attribute…", "attribute" }, { "Add tag…", "tag" }, { "Export metadata…", "export" }, { "Ask AI about selection", "ask" } }) do options[#options + 1] = { label = pair[1], value = pair[2] } end
			end
			if object then
				local capability = sources.capabilities(id)
				if capability.supported then
					options[#options + 1] = { label = "Open source · " .. capability.status, value = "source" }
					options[#options + 1] = { label = "Refresh source snapshot", value = "refreshSource" }
					if capability.decompile then options[#options + 1] = { label = "Decompile script", value = "decompile" } end
				end
				if object:IsA("RemoteEvent") or object:IsA("RemoteFunction") or object.ClassName == "UnreliableRemoteEvent" then options[#options + 1] = { label = "View in Remotes", value = "remotes" } end
				options[#options + 1] = { label = "Reveal path", value = "revealPath" }
			end
			common.menu(button or menuButton, "Explorer actions", options, function(action)
				if action == "refreshTree" then view.pages = {}; if view.query then handle.search(store.workspace.explorerQuery) else page(view.root); refresh() end
				elseif action == "status" then overlay.toast(status.Text, "info", 5)
				elseif util.startsWith(action, "section:") then view.section, view.detail = action:sub(9), true; refreshProperties(); layout()
				elseif action == "multi" then explorer.setSelectionMode(explorer.selectionMode == "multiple" and "replace" or "multiple"); view.selectMode = explorer.selectionMode == "multiple"; refresh()
				elseif action == "game" or action == "bookmarks" or action == "nil" then navigateRoot(action == "game" and refs.id(game) or action)
				elseif action == "search" then searchOptions(id)
				elseif action == "pick" then pick()
				elseif action == "reference" then common.copy(id)
				elseif action == "path" then common.copy(refs.describe(object).displayPath)
				elseif action == "bookmark" or action == "unbookmark" then common.message(explorer.bookmark(id, action == "unbookmark"))
				elseif action == "parent" then if object.Parent then navigateRoot(refs.id(object.Parent)) end
				elseif action == "source" or action == "decompile" or action == "refreshSource" then chooseSource(id, action == "decompile", action == "refreshSource")
				elseif action == "revealPath" then reveal(id); refresh(); treeList.focusKey(id)
				elseif action == "remotes" then if object:IsA("RemoteEvent") or object:IsA("RemoteFunction") or object.ClassName == "UnreliableRemoteEvent" then
					local capture = env.require("runtime/remote_capture"); capture.select(nil)
					capture.view.remoteId, capture.view.record, capture.view.argumentDraft, capture.view.detail = id, nil, nil, true
					navigate("Remotes")
				else common.message(nil, "Choose a RemoteEvent or RemoteFunction") end
				elseif action == "ask" then common.ask("Inspect Explorer selection " .. id .. " (selection revision " .. explorer.selectionRevision .. ").")
				elseif action == "attribute" or action == "tag" then addField(action)
				elseif action == "rename" then
					local expected = values.node(object.Name)
					forms.form("Rename object", { { key = "name", label = "Name", default = object.Name, required = true } }, function(data) local result = edits.apply({ { instanceId = id, kind = "property", key = "Name", expected = expected, value = values.node(data.name) } }); return result.ok, result.text end, { key = "rename:" .. id })
				elseif action == "create" then forms.form("Create child", { { key = "class", label = "Class", default = "Folder", required = true }, { key = "name", label = "Name", default = "New object", required = true } }, function(data) data.parentId, data.selection = id, actionSelection; local result = edits.hierarchy("create", data); page(id); refresh(); return result.ok, result.text end, { key = "create:" .. id })
				elseif action == "export" then
					local ids = util.copy(explorer.selectedIds)
					forms.form("Export selected metadata", { { key = "depth", label = "Descendant depth (0 for selected only)", type = "number", min = 0, max = 8, default = 0 }, { key = "destination", label = "File under workspace files (optional)" } }, function(data)
						common.work(function() return env.require("runtime/native_exports").explorer(ids, { depth = data.depth, destination = data.destination ~= "" and data.destination or nil }) end, function(result) overlay.toast("Exported " .. result.path, "good") end); return true
					end)
				else performHierarchy(action, actionSelection, actionParents) end
			end)
		end
		primary = treeBar.add("Game roots", function(button)
			local options = { { label = "Game", value = refs.id(game) }, { label = "Bookmarks", value = "bookmarks" }, { label = "Nil objects", value = "nil" } }
			local chain, object = {}, refs.resolve(view.searchRoot or view.root)
			while object and object ~= game and #chain < 64 do chain[#chain + 1] = { label = object.Name, value = refs.id(object) }; object = object.Parent end
			for index = #chain, 1, -1 do options[#options + 1] = chain[index] end
			common.menu(button, "Hierarchy root and ancestors", options, navigateRoot)
		end, { flex = true, name = "ExplorerRoot" })
		parentButton = treeBar.add("Up", function()
			local object = refs.resolve(view.searchRoot or view.root)
			if object and object.Parent then navigateRoot(refs.id(object.Parent)) end
		end, { name = "ExplorerParent", tight = true })
		treeBar.add("Pick", pick, { name = "PickWorldObject", tight = true })
		treeBar.add("Refresh", function() view.pages = {}; if view.query then handle.search(store.workspace.explorerQuery) else page(view.root); refresh() end end, { tight = true })
		menuButton = treeBar.add("", actionsMenu, { icon = "ellipsis", iconOnly = true, name = "ExplorerActions" })
		local searchTop = common.barHeight() + theme.space.sm
		search = common.filter(treeHost, { name = "ExplorerSearch", placeholder = "Search name", text = store.workspace.explorerQuery or "", onChange = function(text)
			if changingSearch then return end
			store.workspace.explorerQuery = text; debounceGeneration = debounceGeneration + 1; local generation = debounceGeneration
			clock.delay(0.3, function() if handle.alive and handle.visible and generation == debounceGeneration and handle.search then handle.search(text) end end)
		end, onSubmit = function(text) debounceGeneration = debounceGeneration + 1; handle.search(text) end }, searchTop)
		local searchBar = common.toolbar(treeHost, { name = "ExplorerSearchActions", divider = false })
		searchBar.root.Position = UDim2.fromOffset(0, searchTop + common.controlHeight())
		filterButton = searchBar.add("Filters", function() searchOptions(explorer.primaryId) end, { name = "ExplorerFilters", tight = true })
		clearSearchButton = searchBar.add("Clear search", function() clearSearch(); page(view.root); refresh() end, { name = "ExplorerClearSearch", tight = true })
		multiButton = searchBar.add("Select multiple", function() explorer.setSelectionMode(explorer.selectionMode == "multiple" and "replace" or "multiple") end, { name = "ExplorerSelectMultiple", tight = true })
		clearSelectionButton = searchBar.add("Clear selection", function() common.message(explorer.select({}, "clear")) end, { name = "ExplorerClearSelection", tight = true })
		subtreeButton = searchBar.add("Focus subtree", function() if explorer.primaryId then navigateRoot(explorer.primaryId) end end, { name = "ExplorerFocusSubtree", tight = true })
		-- Only the narrow layout hides the inspector, so only it needs a way in.
		local inspectButton = searchBar.add("Inspect", function() view.detail = true; refreshProperties(); layout() end, { name = "InspectSelection", tight = true })
		local top, footerHeight = searchTop + common.controlHeight() + common.barHeight(), common.captionHeight()
		status.Position, status.Size = UDim2.new(0, common.textInset(), 1, -footerHeight), UDim2.new(1, -common.textInset() * 2, 0, footerHeight)
		treeList = common.virtualList(treeHost, { name = "InstanceTree", dense = true, position = UDim2.fromOffset(0, top), size = UDim2.new(1, 0, 1, -top - footerHeight),
			label = function(row) return row.label end,
			onFocus = function(row) if row.instanceId then explorer.focus(row.instanceId) end end,
			icon = function(row) return row.instanceId and row.className or nil end,
			indent = function(row) return row.depth or 0 end,
			chevron = function(row)
				if view.query or not row.instanceId or row.hasChildren == false then return nil end
				return explorer.expanded[row.instanceId] and "open" or "closed"
			end,
			onToggle = function(row)
				if not row.instanceId then return end
				local key = row.instanceId
				if explorer.expanded[key] then
					explorer.collapse(key)
					view.pages[key] = nil
				else
					explorer.expanded[key] = true
					page(key)
				end
				refresh()
			end,
			onDoubleClick = function(row)
				if not row.instanceId then return end
				local key = row.instanceId
				local object = refs.resolve(key)
				if object and (object:IsA("LuaSourceContainer") or object:IsA("Script") or object:IsA("LocalScript") or object:IsA("ModuleScript")) then
					chooseSource(key)
				else view.detail = true; layout(); refreshProperties() end
			end,
			onContextMenu = function(row, rowIndex, button)
				if not row.instanceId then return end
				if not row.selected then
					selectingRow = true; local result, why = explorer.select({ row.instanceId }); selectingRow = false
					if not common.message(result, why) then return end
					refresh(); refreshProperties()
				end
				actionsMenu(button or menuButton, row.instanceId)
			end,
			onSelect = function(row, rowIndex, button)
				if row.more then if view.query then handle.search(nil, true) else page(row.more, true); refresh() end; return end
				if not row.instanceId then return end
				local key = row.instanceId
				local modifier = held("LeftControl") or held("RightControl") or held("LeftMeta") or held("RightMeta")
				local range = held("LeftShift") or held("RightShift")
				local mode, ids = "replace", { key }
				if range and explorer.anchorId then
					local anchor
					for i, item in ipairs(treeList.items) do if item.instanceId == explorer.anchorId then anchor = i; break end end
					if anchor then
						ids = {}; for i = math.min(anchor, rowIndex), math.max(anchor, rowIndex) do local id = treeList.items[i].instanceId; if id then ids[#ids + 1] = id end end
						if modifier then mode = "add" end
					end
				elseif view.selectMode or modifier then mode = "add"; for _, id in ipairs(explorer.selectedIds) do if id == key then mode = "remove" end end end
				selectingRow = true; local result, why = explorer.select(ids, mode, detailSelection or explorer.state(), { clickedId = key, focusId = key, primaryId = mode ~= "remove" and key or nil, range = range }); selectingRow = false
				if not common.message(result, why) then return end
				view.anchorId = explorer.anchorId
				if not view.query and not modifier and not range and not view.selectMode then
					if row.hasChildren and not explorer.expanded[key] then explorer.expanded[key] = true; page(key)
					elseif row.hasChildren == false then view.detail = true end
				end
				refresh(); refreshProperties(); layout()
		end })
		local backButton = detailBar.add("Back", function() view.detail = false; layout() end, { tight = true })
		local sectionButton = detailBar.add("Inspector", nil, { static = true, flex = true, name = "InspectorTitle" })
		local sourceButton = detailBar.add("Source", function() if explorer.primaryId then chooseSource(explorer.primaryId) end end, { name = "OpenInstanceSource", tight = true })
		detailBar.add("", actionsMenu, { icon = "ellipsis", iconOnly = true, name = "DetailActions" })
		local sectionTabs = env.require("ui/code/tabs").new(detailHost, { name = "InspectorSections", position = UDim2.fromOffset(0, common.barHeight()), size = UDim2.new(1, 0, 0, common.barHeight()), onSelect = function(section) view.section = section; refreshProperties() end })
		local identityIcon = Instance.new("ImageLabel", detailHost)
		identityIcon.Name, identityIcon.BackgroundTransparency, identityIcon.BorderSizePixel = "DetailIcon", 1, 0
		identityIcon.Size = UDim2.fromOffset(theme.size.iconLarge, theme.size.iconLarge)
		local identityTop, identityHeight = common.barHeight() * 2 + theme.space.xs, theme.text.caption.height * 2 + theme.space.xs
		identityIcon.Position = UDim2.fromOffset(common.textInset(), identityTop + math.floor((identityHeight - theme.size.iconLarge) / 2))
		identityIcon.ScaleType, identityIcon.Visible = Enum.ScaleType.Fit, false
		local identityInset = common.textInset() + theme.size.iconLarge + theme.space.sm
		local identity = P.text(detailHost, { name = "InspectorIdentity", text = "", role = "caption", truncate = true, position = UDim2.fromOffset(identityInset, identityTop), size = UDim2.new(1, -identityInset - common.textInset(), 0, identityHeight) })
		local detailEmpty = common.empty(detailHost, { name = "InspectorEmpty", text = "Select an object to see its fields.", y = common.barHeight() * 2 + theme.space.md, visible = false })
		local propertyTop = identityTop + identityHeight + theme.space.xs
		local propertySearch = common.filter(detailHost, { name = "PropertySearch", placeholder = "Filter field names or values", text = view.propertyQuery or "", onChange = function(text) view.propertyQuery = text; refreshProperties() end }, propertyTop)
		local detailTop = propertyTop + common.controlHeight() + theme.space.xs
		propertyList = common.virtualList(detailHost, { name = "InstanceProperties", dense = true, position = UDim2.fromOffset(0, detailTop), size = UDim2.new(1, 0, 1, -detailTop), label = function(row) return row.key or row.label end, value = function(row) return row.valueText end, onSelect = function(row, _, button)
			if not row.key then return end
			local snapshot, ids = detailSnapshot, util.copy(selectedCopy)
			local first = row.observations[1].value
			local options = { { label = "Inspect value", value = "inspect" }, { label = "Copy value", value = "copy" }, { label = "Copy field name", value = "copyName" } }
			if row.writable then options[#options + 1] = { label = "Edit field", value = "edit" } end
			if row.kind == "attribute" or row.kind == "tag" then options[#options + 1] = { label = "Remove " .. row.kind, value = "remove" } end
			if first.kind == "Instance" then options[#options + 1] = { label = "Reveal reference", value = "reveal" } end
			if row.key == "Source" then options[#options + 1] = { label = "Open source", value = "source" } end
			common.menu(button or sectionButton, row.key, options, function(action)
				if action == "copyName" then common.copy(row.key); return end
				if action == "copy" then
					local lines = {}; for _, observation in ipairs(row.observations) do lines[#lines + 1] = (#ids > 1 and observation.instanceId .. ": " or "") .. values.format(observation.value) end
					common.copy(table.concat(lines, "\n")); return
				end
				if action == "source" then chooseSource(ids[1]); return end
				if action == "reveal" then common.message(explorer.select({ first.instanceId })); return end
				if action == "inspect" then local lines = {}; for _, observation in ipairs(row.observations) do lines[#lines + 1] = observation.instanceId .. "\n" .. values.format(observation.value) end; overlay.code({ title = row.key, code = table.concat(lines, "\n\n") }); return end
				local function apply(value)
					local operations = {}
					for _, id in ipairs(ids) do
						local expected, why = explorer.expected(snapshot, id, row.kind, row.key); if not expected then return nil, why end
						operations[#operations + 1] = { instanceId = id, kind = row.kind, key = row.key, expected = expected, value = value }
					end
					local result = edits.apply(operations); refreshProperties(); return result.ok, result.text
				end
				if action == "remove" then local value = { kind = "nil" }; if row.kind == "tag" then value = values.node(false) end; local ok, why = apply(value); common.message(ok, why)
				else forms.typed(first, "Edit " .. row.key .. (#ids > 1 and (" on " .. #ids .. " objects") or ""), apply, { key = "property:" .. ids[1] .. ":" .. row.key, description = "Current: " .. (row.mixed and "Mixed values" or values.format(first)) }) end
			end)
		end })
		refreshProperties = function()
			if not handle.alive or not handle.visible or not propertyList then return end
			detailSelection = explorer.state()
			selectedCopy, detailParents = util.copy(detailSelection.selectedIds), {}
			for _, key in ipairs(selectedCopy) do
				local selectedObject = refs.resolve(key)
				if selectedObject then pcall(function() detailParents[key] = values.node(selectedObject.Parent) end) end
			end
			sectionButton.setText("Inspector" .. (#selectedCopy > 1 and (" · " .. #selectedCopy) or ""))
			sectionTabs.set({ { id = "properties", label = "Properties" }, { id = "attributes", label = "Attributes" }, { id = "tags", label = "Tags" } }, view.section)
			inspectButton.instance.Visible = #selectedCopy > 0 and not detailHost.Visible
			sourceButton.instance.Visible = false
			local empty = #selectedCopy == 0
			detailEmpty.Visible, propertySearch.shell.Visible, identity.Visible = empty, not empty, not empty
			if empty then propertyList.set({}); identityIcon.Visible = false; return end
			local object = refs.resolve(explorer.primaryId); local info = object and refs.describe(object)
			local capability = object and sources.capabilities(explorer.primaryId)
			sourceButton.instance.Visible = capability ~= nil and capability.supported
			if capability and capability.supported then sourceButton.setText(capability.source and "Source" or capability.decompile and "Decompile" or "Unavailable"); sourceButton.setEnabled(capability.source or capability.decompile) end
			identityIcon.Visible = info ~= nil
			if info then instanceIcons.paint(identityIcon, info.className) end
			identity.Text = info and (info.name .. " · " .. info.className .. "\n" .. util.ellipsis(info.displayPath, 180)) or "Selected object is no longer available"
			local result, why = explorer.properties(selectedCopy, view.section)
			if not result then propertyList.set({ { label = plain(why), inert = true } }); return end
			detailSnapshot = result.snapshotId
			local items, needle = {}, util.lower(view.propertyQuery or "")
			for _, row in ipairs(result.items) do
				row.valueText = (row.mixed and "Mixed values" or values.format(row.observations[1].value)) .. (row.writable and "" or "  · read only")
				if needle == "" or util.lower(row.key):find(needle, 1, true) or util.lower(row.valueText):find(needle, 1, true) then
					row.id = row.kind .. ":" .. row.key
					items[#items + 1] = row
				end
			end
			if #items == 0 then items[1] = { label = needle ~= "" and "No matching fields" or "No " .. view.section .. (view.section == "properties" and " can be read." or ". Add one from the menu above."), inert = true } end
			propertyList.set(items, true)
		end
		refresh = function()
			if not handle.alive or not handle.visible then return end
			local rows, selected, seen, rowLimit = {}, {}, {}, false
			if ensureRoot() then page(view.root) end
			view.selectMode = explorer.selectionMode == "multiple"
			for _, id in ipairs(explorer.selectedIds) do selected[id] = true end
			local function append(items, depth)
				for _, item in ipairs(items or {}) do
					if #rows >= 3999 then rowLimit = "4,000-row display limit reached; narrow the search or choose a nearer root"; return end
					if depth >= 64 then rowLimit = "64-level display limit reached; choose a nearer root"; return end
					local row = util.copy(item); row.selected = selected[item.instanceId]; row.depth = math.min(depth, 12)
					row.label = (view.query and item.className and item.className ~= "" and item.name ~= item.className) and (item.name .. "  ·  " .. item.className) or item.name
					rows[#rows + 1] = row
					if not view.query and explorer.expanded[item.instanceId] and not seen[item.instanceId] then
						seen[item.instanceId] = true; local branch = view.pages[item.instanceId] or page(item.instanceId)
						if branch then
							append(branch.items, depth + 1)
							if branch.nextCursor then
								if #rows < 3999 then rows[#rows + 1] = { more = item.instanceId, label = "Load more children…", depth = math.min(depth + 1, 12) }
								else rowLimit = "4,000-row display limit reached; narrow the search or choose a nearer root" end
							end
						end
					end
				end
			end
			local result = view.query or view.pages[view.root]
			if result then
				append(result.items, 0)
				if result.nextCursor then
					if #rows < 3999 then rows[#rows + 1] = { more = view.root, label = "Load more…" }
					else rowLimit = "4,000-row display limit reached; narrow the search or choose a nearer root" end
				end
			end
			if result and result.uiTruncated then rowLimit = "4,000-row display limit reached; narrow the search or choose a nearer root" end
			if rowLimit then rows[#rows + 1] = { label = rowLimit, limited = true, inert = true, flat = true } end
			if #rows == 0 then rows[1] = { label = busy and "Searching…" or view.query and "Nothing matches this search." or "No objects here.", inert = true, flat = true } end
			-- Counts that are zero say nothing, so the line only grows when something is off.
			local parts = {}
			if busy then parts[#parts + 1] = "Searching…" elseif view.selectMode then parts[#parts + 1] = "Selecting several" end
			local function count(value, text) if (value or 0) > 0 then parts[#parts + 1] = value .. " " .. text end end
			count(#explorer.selectedIds, "selected")
			if view.query then
				parts[#parts + 1] = #(result.items or {}) .. " of " .. tostring(result.total or "?") .. (result.totalKnown and " found" or "+ found (partial)")
				parts[#parts + 1] = (result.scanned or 0) .. " scanned"
				if result.reason and result.reason ~= "complete" then parts[#parts + 1] = result.reason end
				count(result.unreadable, "unreadable")
			elseif result then
				local shown = #(result.items or {})
				parts[#parts + 1] = shown < (result.total or shown) and (shown .. " of " .. result.total .. " children") or (shown == 1 and "1 child" or shown .. " children")
				if result.complete == false then parts[#parts + 1] = "Partial results" end
				count(result.filtered, "filtered"); count(result.unreadable, "unreadable")
				count(result.limited, "omitted (20,000-child limit)")
				count(result.omittedBefore, "earlier children omitted around the revealed object")
			end
			if view.notice then table.insert(parts, 1, view.notice) end
			status.Text = view.error and (view.error .. " · Refresh to retry") or table.concat(parts, " · ")
			if rowLimit then status.Text = status.Text .. " · " .. rowLimit end
			local filters = {}
			if view.class and view.class ~= "" then filters[#filters + 1] = "[class: " .. view.class .. "]" end
			if view.tag and view.tag ~= "" then filters[#filters + 1] = "[tag: " .. view.tag .. "]" end
			if view.query then filters[#filters + 1] = view.pattern and "[Lua pattern]" or "[Literal]" end
			if #filters > 0 then status.Text = status.Text .. " " .. table.concat(filters, " ") end
			local currentRoot = view.searchRoot or view.root
			local object = refs.resolve(currentRoot)
			local rootName = currentRoot == "nil" and "Nil objects" or currentRoot == "bookmarks" and "Bookmarks" or object == game and "Game" or object and object.Name or "Choose a root"
			primary.setText((view.query and "Search: " or "") .. rootName)
			parentButton.setEnabled(object ~= nil and object.Parent ~= nil)
			clearSearchButton.instance.Visible = busy or view.query ~= nil or (store.workspace.explorerQuery or "") ~= "" or #filters > 0
			filterButton.setText(#filters > 0 and "Filters active" or "Filters")
			multiButton.setText(view.selectMode and "Done selecting" or "Select multiple")
			clearSelectionButton.instance.Visible = #explorer.selectedIds > 0
			subtreeButton.instance.Visible = explorer.primaryId ~= nil
			treeList.set(rows, true)
		end
		function handle.search(text, more)
			if more and busy then return end
			searchGeneration = searchGeneration + 1; local generation = searchGeneration; busy = true
			if not more then if view.query then explorer.cancelQuery(view.query.queryId) end; view.error = nil; setSearchText(text or ""); store.preference("explorerQuery", text or ""); view.query = nil end
			if not more and not searchRequested() then busy, view.searchRoot = false, nil; page(view.root); refresh(); return end
			ensureRoot()
			if view.searchRoot and not refs.resolve(view.searchRoot) then view.searchRoot = nil end
			local queryRoot = view.searchRoot or view.root
			if queryRoot == "nil" or queryRoot == "bookmarks" then queryRoot = refs.id(game) end
			view.searchRoot = queryRoot
			local query = { generation = generation, name = text or store.workspace.explorerQuery, class = view.class, tag = view.tag ~= "" and view.tag or nil, pattern = view.pattern, rootId = queryRoot, limit = 100, cursor = more and view.query and view.query.nextCursor or nil }
			clock.spawn(function()
				local result, why = explorer.query(query, { aborted = function() return not handle.alive or not handle.visible or generation ~= searchGeneration end })
				if not handle.alive or generation ~= searchGeneration then return end; busy = false
				if not result then view.error = plain(why); refresh(); return end
				local merged, mergeWhy = explorer.mergePage(more and view.query or nil, result, 4000)
				view.query, view.error = merged, not merged and plain(mergeWhy) or nil
				refresh()
			end)
			-- A large game takes several frames; the old rows stay until there are new ones.
			if busy and generation == searchGeneration then status.Text = "Searching…"; clearSearchButton.instance.Visible = true end
		end
		local divider = env.require("ui/code/splitter").new(root, function(position)
			view.treeWidth = math.max(common.pixels(240), math.min(root.AbsoluteSize.X - common.pixels(280), position.X - root.AbsolutePosition.X)); layout()
		end)
		layout = function()
			local wide = root.AbsoluteSize.X >= common.pixels(620)
			local width = math.max(common.pixels(240), math.min(root.AbsoluteSize.X - common.pixels(280), view.treeWidth or root.AbsoluteSize.X * 0.42))
			treeHost.Visible, detailHost.Visible = wide or not view.detail, wide or view.detail == true
			treeHost.Size = wide and UDim2.new(0, width, 1, 0) or UDim2.fromScale(1, 1)
			detailHost.Position, detailHost.Size = UDim2.fromOffset(wide and width + theme.stroke.hair or 0, 0), UDim2.new(1, wide and -width - theme.stroke.hair or 0, 1, 0)
			inspectButton.instance.Visible = not wide and #explorer.selectedIds > 0
			backButton.instance.Visible, divider.root.Visible = not wide, wide and handle.visible
			divider.root.Position, divider.root.Size = UDim2.fromOffset(width, 0), UDim2.new(0, theme.space.xs, 1, 0)
		end
		local queued = false
		local function queue()
			if queued or not handle.visible then return end; queued = true
			clock.delay(0.1, function()
				queued = false
				if handle.alive and handle.visible then
					local dirty = dirtyBranches; dirtyBranches = {}
					for key in pairs(dirty) do if key == view.root or explorer.expanded[key] then page(key) end end
					refreshProperties(); refresh()
				end
			end)
		end
		local function observe()
			if observerOff then observerOff(); observerOff = nil end
			if handle.visible then observerOff = explorer.observe(explorer.selectedIds, function()
				for _, id in ipairs(explorer.selectedIds) do local object = refs.resolve(id); if object and object.Parent then dirtyBranches[refs.id(object.Parent)] = true end end
				explorer.reconcileSelection(); queue()
			end) end
		end
		local off = explorer.changed:connect(function(event)
			if event.kind == "selection" then
				if not selectingRow and explorer.primaryId then reveal(explorer.primaryId); view.detail = true; refresh(); layout(); treeList.focusKey(explorer.primaryId) end
				refreshProperties(); observe(); queue()
			elseif event.kind == "selection_mode" then refresh()
			elseif event.kind == "branch" then dirtyBranches[event.parentId] = true; queue() end
		end)
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
		function handle.setVisible(visible)
			if visible == handle.visible then return end
			handle.visible = visible; treeList.visible, propertyList.visible = visible, visible; observe()
			if visible then explorer.reconcileSelection(); ensureRoot(); page(view.root); if searchRequested() then handle.search(store.workspace.explorerQuery) end; queue(); refresh(); refreshProperties(); layout()
			else searchGeneration = searchGeneration + 1; sourceGeneration = sourceGeneration + 1; sources.cancel(handle); busy = false; env.require("ui/code/world_picker").stop() end
			divider.root.Visible = visible and root.AbsoluteSize.X >= common.pixels(620)
		end
		local function cleanup()
			if not handle.alive then return false end
			handle.alive = false; sourceGeneration = sourceGeneration + 1; sources.cancel(handle)
			view.y = treeList.root.CanvasPosition.Y; off(); if observerOff then observerOff() end
			divider.destroy(); env.require("ui/code/world_picker").stop(); return true
		end
		function handle.destroy() if cleanup() then surface:Destroy() end end
		surface.Destroying:Connect(cleanup)
		handle.list, handle.more, handle.refresh = treeList, actionsMenu, function() refresh(); refreshProperties() end
		if explorer.primaryId and not view.pages[view.root] and not view.query and not searchRequested() then reveal(explorer.primaryId) end
		if not view.pages[view.root] then page(view.root) end
		refresh(); refreshProperties(); observe(); layout(); treeList.root.CanvasPosition = Vector2.new(0, view.y or 0)
		if searchRequested() then handle.search(store.workspace.explorerQuery) end
		return handle
	end
	return M
end
