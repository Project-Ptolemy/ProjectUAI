-- The Infinite Yield plugin store, as a runtime.
--
-- iyplugins.pages.dev publishes a JSON index of community plugins -- several
-- hundred .iy files with names, authors and download paths. This module turns
-- that index into three operations -- search, install, uninstall -- and the
-- tools in tools/iy expose them to the agent. There is deliberately no store
-- UI: the catalog is browsed in conversation, by asking for what is wanted.
--
-- Install mechanics, matching what IY's own `plugin <name>` command does:
--   1. download the .iy source from the store,
--   2. write it into the executor's workspace ROOT by that name -- IY's
--      addPlugin reads `readfile(name)`, an executor-relative path, so the
--      file cannot live in UAI's own folder,
--   3. call IY's addPlugin(name), which loads the file and registers its
--      commands.
-- Uninstall is deletePlugin(name) plus delfile, in that order: unregister
-- first so nothing holds a reference to code that is about to disappear.
return function(env)
	local util = env.require("runtime/util")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local iy = env.require("runtime/iy")
	local plugins = env.require("runtime/iy_plugins")

	local API_URL = "https://iyplugins.pages.dev/data/api.json"
	local SITE = "https://iyplugins.pages.dev/"
	local DOWNLOAD_TIMEOUT = 30
	local CATALOG_STALE_MS = 10 * 60 * 1000

	local M = {
		catalog = nil,
		catalogAt = 0,
		catalogError = nil,
	}

	local function httpGet(url, tag)
		local http = env.require("net/http")
		return http.send({
			url = url,
			method = "GET",
			identity = "browser",
			tag = tag,
			timeout = DOWNLOAD_TIMEOUT * 1000,
			attempts = 2,
		})
	end

	-- The index, fetched at most once every ten minutes. A search tool the
	-- model calls repeatedly in one turn must not re-download half a megabyte
	-- each time; a cache with no expiry would hide new plugins for a session.
	function M.fetchCatalog(force)
		if M.catalog and not force and (clock.ms() - M.catalogAt) < CATALOG_STALE_MS then
			return M.catalog, nil
		end
		local res, err = httpGet(API_URL, "iy-store")
		if not res then
			M.catalogError = err
			return nil, "could not reach the store: " .. tostring(err)
		end
		if res.status ~= 200 then
			M.catalogError = "HTTP " .. res.status
			return nil, "the store answered HTTP " .. res.status
		end
		local decoded, decodeErr = util.decode(res.body)
		if type(decoded) ~= "table" or type(decoded.plugins) ~= "table" then
			return nil, "the store's index is not the shape expected: " .. tostring(decodeErr)
		end
		M.catalog = decoded
		M.catalogAt = clock.ms()
		M.catalogError = nil
		return decoded, nil
	end

	-- The .iy entry of a store record. A submission may carry screenshots and
	-- videos alongside the plugin; `is_plugin` is the store's own flag for
	-- which file is the code.
	local function pluginFile(entry)
		for _, file in ipairs(type(entry.files) == "table" and entry.files or {}) do
			if type(file) == "table" and file.is_plugin ~= false then
				local name = tostring(file.filename or "")
				local url = tostring(file.url or "")
				if name ~= "" and url ~= "" then
					return { name = name, url = url, size = tonumber(file.size) }
				end
			end
		end
		return nil
	end

	-- Every entry that matches a query. Matches the name (strongest), the
	-- author, and the filename; a query that is an id matches exactly.
	function M.search(query, limit)
		local catalog, err = M.fetchCatalog()
		if not catalog then return nil, err end

		local needle = util.trim(tostring(query or "")):lower()
		local out = {}
		for _, entry in ipairs(catalog.plugins) do
			if type(entry) == "table" then
				local name = tostring(entry.name or "")
				local author = tostring(entry.author or "")
				local file = pluginFile(entry)
				local matched = false
				local score = 0
				if needle == "" then
					matched = true
				elseif tostring(entry.id or ""):lower() == needle then
					matched, score = true, 4
				elseif name:lower():find(needle, 1, true) then
					matched, score = true, 3
				elseif file and file.name:lower():find(needle, 1, true) then
					matched, score = true, 2
				elseif author:lower():find(needle, 1, true) then
					matched, score = true, 1
				end
				if matched then
					out[#out + 1] = {
						id = tostring(entry.id or ""),
						name = name,
						author = author,
						score = score,
						file = file,
					}
				end
			end
		end
		-- Stronger matches first, then alphabetical, so "dex" finds
		-- "dexrecontinued" ahead of "indexviewer".
		table.sort(out, function(a, b)
			if a.score ~= b.score then return a.score > b.score end
			return a.name:lower() < b.name:lower()
		end)
		if limit and limit > 0 then
			while #out > limit do table.remove(out) end
		end
		return out, nil
	end

	-- IY's plugin functions are chunk globals like everything else: present in
	-- the shared table after an ambient load, or in the holder after ours.
	local function iyFunction(name)
		return iy.value(name)
	end

	-- Download, write to the workspace root, register with IY.
	function M.install(plugin, ctx)
		local wanted = util.trim(tostring(plugin or ""))
		if wanted == "" then return false, "no plugin named" end

		local ready, reason = iy.ensure()
		if not ready then return false, reason end

		local results, err = M.search(wanted)
		if not results then return false, err end
		if #results == 0 then
			return false, "nothing on the store matches '" .. wanted .. "'"
		end
		-- An exact name wins wherever it sorts, with or without its extension.
		local needle, entry = wanted:lower(), nil
		local file = needle:gsub("%.iy$", "") .. ".iy"
		for _, exact in ipairs({
			function(item) return item.id:lower() == needle end,
			function(item) return item.name:lower() == needle end,
			function(item) return item.file ~= nil and item.file.name:lower() == file end,
		}) do
			for _, item in ipairs(results) do if not entry and exact(item) then entry = item end end
		end
		if not entry and #results == 1 then entry = results[1] end
		if not entry then
			local names = {}
			for index = 1, math.min(#results, 5) do
				names[#names + 1] = results[index].name
			end
			return false, "several plugins match; name one: " .. table.concat(names, ", ")
		end
		if not entry.file then
			return false, "'" .. entry.name .. "' has no .iy file on the store"
		end

		local write = caps.fn.writefile
		local read = caps.fn.readfile
		if not write or not read then
			return false, "this host has no filesystem functions, so a plugin cannot be saved"
		end

		-- Already on disk and registered: a re-install is a no-op, not an error.
		local registered = iyFunction("addPlugin")
		if type(registered) ~= "function" then
			return false, "IY is loaded but its plugin loader is not reachable"
		end
		local fileName, filenameError = plugins.filename(entry.file.name)
		if not fileName or fileName ~= entry.file.name then return false, filenameError or "the store supplied a noncanonical plugin filename" end
		if not caps.fn.isfile then return false, "isfile is required to avoid overwriting an existing plugin" end
		local checked, present = pcall(caps.fn.isfile, fileName)
		if not checked then return false, "could not check the plugin destination" end
		if present then
			local readable, existing = pcall(read, fileName)
			if not readable or type(existing) ~= "string" then return false, "existing plugin is unreadable; refusing to overwrite it" end
			return true, fileName .. " is already installed; load it with plugin " .. fileName:gsub("%.iy$", "")
		end

		local path = entry.file.url:gsub("^/+", ""):gsub(" ", "%%20")
		local res, dlErr = httpGet(SITE .. path, "iy-plugin")
		if not res then return false, "could not download it: " .. tostring(dlErr) end
		if res.status ~= 200 then
			return false, "the download answered HTTP " .. res.status
		end
		local source = tostring(res.body or "")
		if #source == 0 then return false, "the download was empty" end
		-- The store's host can answer a missing file with its home page and HTTP 200.
		if source:find("^[%s\239\187\191]*<") then return false, "the store returned a web page instead of the plugin file" end
		if #source > 2 * 1024 * 1024 then return false, "plugin source exceeds 2 MiB" end
		if ctx and ctx.aborted and ctx.aborted() then return false, "cancelled before writing the plugin" end
		-- A native download can yield long enough for a local editor to create the
		-- destination. Do not overwrite those bytes or register an unverified file.
		local nowChecked, existsNow = pcall(caps.fn.isfile, fileName)
		if not nowChecked or existsNow then return false, "plugin destination changed or became unreadable during download; inspect it before retrying" end

		-- A size sanity check against the index: a body wildly larger than the
		-- catalogue's number is an error page or a redirect, not a plugin.
		if entry.file.size and #source > entry.file.size * 20 and #source > 50000 then
			log.warn("iy-store", "download was " .. #source .. " bytes, the index said " .. entry.file.size)
		end

		local okWrite = pcall(write, fileName, source)
		if not okWrite then return false, "could not write " .. fileName .. " to the workspace" end
		local verified, saved = pcall(read, fileName)
		if not verified or saved ~= source then return false, "plugin write could not be verified; it was not loaded" end
		if ctx and ctx.aborted and ctx.aborted() then return false, "plugin was saved but loading was cancelled" end

		local okLoad, loadErr = pcall(registered, fileName)
		if not okLoad then
			pcall(function()
				if caps.fn.delfile and read(fileName) == source then caps.fn.delfile(fileName) end
			end)
			return false, "saved, but IY could not load it: " .. tostring(loadErr)
		end

		log.info("iy-store", "installed " .. fileName .. " from the store")
		return true, "Saved " .. fileName .. " and requested registration through IY"
	end

	-- Unregister from IY, then remove the file.
	function M.uninstall(plugin)
		if iy.getMode() == "off" then return false, "Infinite Yield integration is off in Settings" end
		local wanted, why = plugins.filename(plugin)
		if not wanted then return false, why end

		local remover = iyFunction("deletePlugin")
		if type(remover) ~= "function" then
			return false, "IY is not loaded, so its plugin registry is not reachable"
		end

		local ok = pcall(remover, wanted)
		if not ok then return false, "IY could not remove " .. wanted end

		local deleted = false
		if caps.fn.delfile then
			local called, answer = pcall(caps.fn.delfile, wanted)
			deleted = called and answer ~= false
		end
		if not deleted then
			local checked, present = pcall(function() return caps.fn.isfile(wanted) end)
			if not checked or present then
				return false, "IY unregistered " .. wanted .. ", but its file could not be deleted from the workspace"
			end
		end
		return true, wanted
	end

	-- What is on disk and registered right now. The registry side is read
	-- through IY's own PluginsTable when it is visible; otherwise the .iy files
	-- in the workspace root are the honest answer for what could be loaded.
	function M.listInstalled()
		local out = {}
		if iy.isLoaded() then
			local table_ = iyFunction("PluginsTable")
			if type(table_) == "table" then
				for _, name in ipairs(table_) do
					out[#out + 1] = tostring(name)
				end
			end
		end
		if caps.fn.listfiles then
			local ok, files = pcall(caps.fn.listfiles, "")
			if ok and type(files) == "table" then
				local seen = {}
				for _, name in ipairs(out) do seen[name] = true end
				for _, path in ipairs(files) do
					local clean = tostring(path):gsub("\\", "/"):gsub("^%.?/", "")
					if clean:sub(-3) == ".iy" and not seen[clean] then
						out[#out + 1] = clean
					end
				end
			end
		end
		return out
	end

	return M
end
