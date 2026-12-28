-- File bindings belong to Code. Opening a file never executes it or replaces an
-- edited document; saving checks the disk version that was actually opened.
return function(env)
	local fs = env.require("runtime/fsx")
	local caps = env.require("runtime/caps")
	local store = env.require("runtime/code_store")
	local sources = env.require("runtime/script_sources")
	local M = { root = fs.root, view = { expanded = { [""] = true }, pages = {}, y = 0 }, bindings = {} }
	local function clean(path, allowRoot)
		path = tostring(path or ""):gsub("\\", "/"):gsub("/+$", "")
		if path == fs.root then path = "" elseif path:sub(1, #fs.root + 1) == fs.root .. "/" then path = path:sub(#fs.root + 2) end
		if path == "" and allowRoot then return "" end
		return fs.sanitise(path)
	end
	function M.children(path)
		if not fs.enabled or not caps.fn.listfiles then return nil, "This host does not provide workspace file browsing." end
		local folder, why = clean(path, true); if folder == nil then return nil, why end
		local entries, err = fs.list(folder); if err then return nil, err end
		local prefix = folder == "" and "" or folder .. "/"
		local unique = {}
		for _, entry in ipairs(entries) do
			-- fs.list has already checked each path and whether it is a folder. Asking the
			-- host again for every entry made large folders slow to open.
			local candidate = entry.path
			if candidate then
				-- Some hosts return child names; others return recursive/full paths.
				if folder ~= "" and not candidate:find("/", 1, true) then candidate = prefix .. candidate end
				if candidate:sub(1, #prefix) == prefix then
					local suffix = candidate:sub(#prefix + 1)
					local name, rest = suffix:match("^([^/]+)(.*)$")
					if name then
						local child = prefix .. name
						local directory = rest ~= "" or entry.isDir
						local item = unique[child]
						if not item then item = { id = "file:" .. child, path = child, name = name, isDir = directory, sort = name:lower() }; unique[child] = item
						elseif directory then item.isDir = true end
					end
				end
			end
		end
		local items = {}; for _, item in pairs(unique) do items[#items + 1] = item end
		table.sort(items, function(a, b) if a.isDir ~= b.isDir then return a.isDir end; return a.sort < b.sort end)
		return items
	end
	function M.binding(id) return M.bindings[id] end
	function M.dirty(id)
		local binding, doc = M.bindings[id], store.resolve(id)
		return binding ~= nil and doc ~= nil and doc.source ~= binding.base
	end
	function M.open(path)
		local file, why = clean(path); if not file then return nil, why end
		for id, binding in pairs(M.bindings) do
			if binding.path == file and store.resolve(id) then
				store.workspace.sourceId = nil
				local selected, err = store.select(id); if not selected then return nil, err end
				return { documentId = id, path = file }
			end
		end
		local source, err = fs.read(file); if source == nil then return nil, err end
		if source:find("%z") then return nil, "This file contains binary data. Choose a text or source file." end
		local snapshot, problem = sources.keep(source, "File snapshot · " .. fs.root .. "/" .. file, file:match("[^/]+$"), fs.root .. "/" .. file)
		if not snapshot then return nil, problem end
		local result, openWhy = env.require("tools/source_documents").open({ sourceId = snapshot.id, focus = true })
		if not result then return nil, openWhy end
		if result.documentId then M.bindings[result.documentId] = { path = file, base = source } end
		M.view.selected = file; return result
	end
	function M.save(id, path)
		local doc, why = store.resolve(id); if not doc then return nil, why end
		local binding = M.bindings[doc.id]
		local file, err = clean(path or (binding and binding.path)); if not file then return nil, err or "Choose a file name" end
		if fs.isDir(file) then return nil, "Choose a file name, not a folder." end
		local exists, existenceWhy = fs.probe(file); if exists == nil then return nil, existenceWhy end
		local existing, readWhy = fs.read(file)
		if exists and existing == nil then return nil, readWhy end
		if existing == nil then
			local stillMissing, probeWhy = fs.probe(file)
			if stillMissing ~= false then return nil, probeWhy or readWhy or "The file changed while checking its existence" end
		end
		if binding and binding.path == file then
			-- A file deleted outside the client holds nothing to overwrite, so make it again.
			if existing ~= nil and existing ~= binding.base then return nil, "The file changed on disk. Your draft is kept; reopen a disk copy or save to a different file." end
		elseif existing ~= nil then return nil, "That file already exists. Open it first or choose another name." end
		local source, revision = doc.source, doc.revision
		local saved, saveWhy = fs.write(file, source); if not saved then return nil, saveWhy end
		if fs.read(file) ~= source then return nil, "File verification failed. Your editor draft is still available." end
		M.bindings[doc.id] = { path = file, base = source }
		M.view.selected, M.view.pages = file, {}
		store.changed:fire({ kind = "file_saved", documentId = doc.id, revision = revision })
		return { path = fs.root .. "/" .. file, revision = revision }
	end
	function M.create(path, folder)
		local file, why = clean(path); if not file then return nil, why end
		local exists, probeWhy = fs.probe(file); if exists == nil then return nil, probeWhy end
		if exists or fs.isDir(file) then return nil, "That name is already in use." end
		if folder then
			if not fs.ensure(fs.root .. "/" .. file) then return nil, "This host could not create the folder." end
		else
			local saved, err = fs.write(file, ""); if not saved then return nil, err end
			if fs.read(file) ~= "" then return nil, "The new file could not be verified." end
		end
		M.view.pages = {}; return { path = file, isDir = folder == true }
	end
	function M.isDir(path)
		local file = clean(path); if not file or file == "" then return false end
		return fs.isDir(file)
	end
	function M.reload(id)
		local doc, why = store.resolve(id); if not doc then return nil, why end
		local binding = M.bindings[doc.id]
		if not binding then return nil, "This script has no workspace file binding" end
		if M.dirty(doc.id) then return nil, "Save the current draft to another file before reloading from disk" end
		local revision, path = doc.revision, binding.path
		local source, err = fs.read(path); if source == nil then return nil, err end
		if source:find("%z") then return nil, "The disk file now contains binary data; the editor draft was kept" end
		if M.bindings[doc.id] ~= binding or store.resolve(doc.id) ~= doc or doc.revision ~= revision then return nil, "The document or file binding changed while reading; the current draft was kept" end
		local nextBinding = { path = path, base = source }
		M.bindings[doc.id] = nextBinding
		local updated, problem = store.update(doc.id, source, { expected_revision = revision, origin = "disk_reload", label = "Before reload from disk" })
		if not updated then if M.bindings[doc.id] == nextBinding then M.bindings[doc.id] = binding end; return nil, problem end
		if M.bindings[doc.id] == nextBinding and store.resolve(doc.id) == doc then store.changed:fire({ kind = "file_saved", documentId = doc.id, revision = doc.revision }) end
		return { path = fs.root .. "/" .. path, revision = doc.revision }
	end
	-- Deleting a workspace entry. The root is never deletable, and a binding whose
	-- file is gone is dropped so a later save cannot report a change against a file
	-- that no longer exists.
	function M.delete(path)
		local file, why = clean(path)
		if not file or file == "" then return nil, why or "Choose a file or folder to delete." end
		local directory = fs.isDir(file)
		local removed, err = fs.delete(file); if not removed then return nil, err end
		for id, binding in pairs(M.bindings) do
			if binding.path == file or binding.path:sub(1, #file + 1) == file .. "/" then M.bindings[id] = nil end
		end
		M.view.pages, M.view.selected = {}, nil
		return { path = file, isDir = directory }
	end
	function M.reveal(path)
		local file = clean(path); if not file then return end
		M.view.expanded[""] = true
		local walk = ""
		local parent = file:match("^(.*)/[^/]+$") or ""
		for part in parent:gmatch("[^/]+") do walk = walk == "" and part or walk .. "/" .. part; M.view.expanded[walk] = true end
		M.view.selected = file
	end
	return M
end
