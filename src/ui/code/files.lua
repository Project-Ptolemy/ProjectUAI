return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local common = env.require("ui/code/common")
	local forms = env.require("ui/code/forms")
	local files = env.require("runtime/code_files")
	local store = env.require("runtime/code_store")
	local util = env.require("runtime/util")
	local M = {}
	function M.saveDocument(doc, saveAs, done)
		if not doc then return end
		local binding = files.binding(doc.id)
		local function save(path)
			local result, why = files.save(doc.id, path)
			if not result then return nil, why end
			files.reveal((files.binding(doc.id) or {}).path)
			env.require("ui/overlay").toast("Saved " .. result.path, "good")
			if done then done(result) end
			return true
		end
		if binding and not saveAs then common.message(save()); return end
		forms.form("Save source file", { { key = "path", label = "File under " .. files.root, required = true, default = binding and binding.path or "files/" .. doc.name } }, function(data) return save(data.path) end, { key = "code-save-file:" .. doc.id, submit = "Save" })
	end
	function M.new(parent, navigate)
		local root = P.frame(parent, { name = "WorkspaceFiles", size = UDim2.fromScale(1, 1), bg = theme.color.surface, clip = true })
		local view = files.view
		local handle = { root = root, alive = true, visible = true }
		local bar = common.toolbar(root)
		bar.root.BackgroundColor3, bar.root.BackgroundTransparency = theme.color.surface, 0
		local list, refresh
		local function fileMenu(button)
			common.menu(button, "Workspace files", { { label = "New file", value = "new" }, { label = "New folder", value = "folder" },
				{ label = "Refresh files", value = "refresh" }, { label = "Delete selected entry", value = "delete" },
				{ label = "Collapse folders", value = "collapse" }, { label = "Reveal active file", value = "reveal" }, { label = "Open by path…", value = "path" } }, function(action)
				if action == "collapse" then view.expanded = { [""] = true }; refresh()
				elseif action == "reveal" then local binding = files.binding(store.activeId()); if binding then files.reveal(binding.path); refresh(); list.focusKey("file:" .. binding.path) end
				elseif action == "folder" then handle.create(true)
				elseif action == "new" then handle.create(false)
				elseif action == "refresh" then view.pages = {}; refresh()
				elseif action == "delete" then handle.deleteSelected()
				else forms.form("Open workspace file", { { key = "path", label = "File under " .. files.root, required = true, default = "files/" } }, function(data) return handle.open(data.path) end, { submit = "Open" }) end
			end)
		end
		bar.add("", function() handle.create(false) end, { icon = "plus", iconOnly = true, name = "NewWorkspaceFile" })
		bar.add("", function() handle.deleteSelected() end, { icon = "trash", iconOnly = true, name = "DeleteWorkspaceEntry" })
		bar.add("Refresh", function() view.pages = {}; refresh() end, { tight = true, name = "RefreshWorkspaceFiles" })
		bar.add("", fileMenu, { icon = "ellipsis", iconOnly = true, right = true, name = "WorkspaceFilesMenu" })
		local filterTop = common.barHeight() + theme.space.sm
		local filter = common.filter(root, { name = "WorkspaceFileSearch", placeholder = "Filter files", text = view.query or "", onChange = function(text) view.query = text; if refresh then refresh() end end }, filterTop)
		local top = filterTop + common.controlHeight() + theme.space.xs
		local footerHeight = common.captionHeight()
		local hint = P.text(root, { name = "WorkspaceFileStatus", text = "Select a file to open", role = "caption", color = theme.color.textTertiary, truncate = true, position = UDim2.new(0, common.textInset(), 1, -footerHeight), size = UDim2.new(1, -common.textInset() * 2, 0, footerHeight) })
		local function load(path)
			local result, why = files.children(path)
			view.pages[path] = { items = result or {}, error = why, limit = 200 }
			return view.pages[path]
		end
		local function toggle(row)
			if not row.isDir then return end
			view.expanded[row.path] = not view.expanded[row.path]
			if view.expanded[row.path] then load(row.path) end
			refresh()
		end
		function handle.open(path)
			local result, why = files.open(path); if not result then return nil, why end
			files.reveal(path); navigate("Editor"); refresh(); return result
		end
		function handle.create(folder)
			local base = view.selected and ((view.selected == "" or files.isDir(view.selected)) and view.selected or view.selected:match("^(.*)/[^/]+$")) or "files"
			forms.form(folder and "New workspace folder" or "New workspace file", { { key = "path", label = "Path under " .. files.root, required = true, default = (base ~= "" and base .. "/" or "") .. (folder and "New folder" or "Untitled.lua") } }, function(data)
				local result, why = files.create(data.path, folder); if not result then return nil, why end
				files.reveal(result.path); refresh()
				if not folder then return handle.open(result.path) end
				return true
			end, { key = "workspace-new", submit = "Create" })
		end
		-- One confirmed delete path for the toolbar, Workspace menu and context menu.
		-- Directory rows never render a close glyph: × on a folder reads as closing a
		-- tab, not deleting a directory from disk.
		local function deleteEntry(path, name, isDir)
			if not path or path == "" then
				env.require("ui/overlay").toast("Choose a file or folder to delete", "info", 2)
				return
			end
			local overlay = env.require("ui/overlay")
			overlay.confirm({
				title = "Delete " .. tostring(name or path) .. "?",
				description = isDir
					and "This removes the folder and everything inside it from the workspace on disk."
					or "This removes the file from the workspace on disk. A copy open in the library stays until it is closed.",
				danger = true, confirmText = "Delete",
				onConfirm = function()
					local result, why = files.delete(path)
					if not common.message(result, why) then return end
					refresh()
					overlay.toast("Deleted " .. (result.isDir and "folder " or "file ") .. result.path, "good", 2)
				end,
			})
		end
		function handle.deleteSelected()
			deleteEntry(view.selected, view.selected and view.selected:match("[^/]+$"), view.selected and files.isDir(view.selected))
		end
		list = common.virtualList(root, { name = "WorkspaceFileTree", position = UDim2.fromOffset(0, top), size = UDim2.new(1, 0, 1, -top - footerHeight), dense = true,
			glyph = function(row) return row.path ~= nil and (row.isDir and "folder" or row.name:lower():match("%.lua[u]?$") and "code" or "document") or nil end,
			indent = function(row) return row.depth or 0 end,
			chevron = function(row) if row.isDir then return view.expanded[row.path] and "open" or "closed" end end,
			onToggle = toggle,
			onSelect = function(row)
				if row.more then view.pages[row.more].limit = view.pages[row.more].limit + 200; refresh(); return end
				if row.path == nil then return end
				view.selected = row.path
				if row.isDir then toggle(row) else common.message(handle.open(row.path)) end
			end,
			onDoubleClick = function(row) if row.path and not row.isDir then common.message(handle.open(row.path)) end end,
			onContextMenu = function(row, _, button)
				if not row.path then return end
				view.selected = row.path; refresh()
				local choices = { { label = "Copy path", value = "path" } }
				if row.isDir then choices[#choices + 1] = { label = "New file here", value = "new" }; choices[#choices + 1] = { label = "Refresh folder", value = "refresh" }
				else choices[#choices + 1] = { label = "Open file", value = "open" } end
				choices[#choices + 1] = { label = "Delete", value = "delete", tone = "bad" }
				common.menu(button, row.name, choices, function(action)
					if action == "path" then common.copy(files.root .. "/" .. row.path)
					elseif action == "new" then handle.create(false)
					elseif action == "refresh" then load(row.path); refresh()
					elseif action == "delete" then deleteEntry(row.path, row.name, row.isDir)
					else common.message(handle.open(row.path)) end
				end)
			end })
		local function showBinding()
			local id = store.activeId(); local binding = files.binding(id)
			hint.Text = binding and (files.root .. "/" .. binding.path .. (files.dirty(id) and " · unsaved changes" or "")) or "Select a file to open"
		end
		refresh = function()
			if not handle.alive or not handle.visible then return end
			local rows, match = {}, env.require("runtime/search").compile(view.query)
			local function append(row, depth)
				if #rows >= 4000 or depth > 24 then return end
				local matches = row.isDir or match(row.name, row.path)
				if matches then
					local item = util.copy(row); item.label, item.depth, item.selected = item.name, depth, item.path == view.selected; rows[#rows + 1] = item
				end
				if row.isDir and view.expanded[row.path] then
					local branch = view.pages[row.path] or load(row.path)
					if branch.error then rows[#rows + 1] = { id = "error:" .. row.path, label = branch.error, depth = depth + 1, inert = true, color = theme.color.textSecondary }
					else
						for index = 1, math.min(#branch.items, branch.limit) do append(branch.items[index], depth + 1) end
						if #branch.items == 0 then rows[#rows + 1] = { id = "empty:" .. row.path, label = "Empty folder", depth = depth + 1, inert = true, color = theme.color.textTertiary } end
						if #branch.items > branch.limit then rows[#rows + 1] = { id = "more:" .. row.path, more = row.path, label = "Load more files…", depth = depth + 1 } end
					end
				end
			end
			append({ id = "file:", path = "", name = files.root, isDir = true }, 0)
			list.set(rows, true)
			showBinding()
		end
		-- Rows come from disk, not from open documents, so only a file change or a
		-- newly revealed file rebuilds them.
		local shownFile = view.selected
		local off = store.changed:connect(function(event)
			if not handle.alive or not handle.visible or event.kind == "source" then return end
			if event.kind == "file_saved" or shownFile ~= view.selected then shownFile = view.selected; refresh() else showBinding() end
		end)
		function handle.setVisible(visible)
			visible = visible == true
			local wasVisible = handle.visible
			handle.visible = visible
			root.Visible = visible
			bar.root.Visible = visible
			filter.shell.Visible = visible
			hint.Visible = visible
			if not visible then
				if wasVisible then view.y = list.root.CanvasPosition.Y end
				if list.setVisible then list.setVisible(false) else list.visible = false end
				return
			end
			if list.setVisible then list.setVisible(true) else list.visible = true end
			-- Layout calls this on every pass. Read the disk again only when the pane
			-- actually returns to the screen.
			if wasVisible then return end
			view.pages = {}
			refresh()
			if view.y then pcall(function() list.root.CanvasPosition = Vector2.new(0, view.y) end) end
		end
		function handle.destroy() handle.alive = false; view.y = list.root.CanvasPosition.Y; off(); root:Destroy() end
		handle.list, handle.refresh, handle.toolbar = list, refresh, bar
		refresh(); list.root.CanvasPosition = Vector2.new(0, view.y or 0)
		return handle
	end
	return M
end
