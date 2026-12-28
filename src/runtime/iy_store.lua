-- The Infinite Yield plugin store, as a runtime.
--
-- iyplugins.pages.dev publishes a JSON index of community plugins -- several
-- hundred .iy files with names, authors and download paths. This module turns
-- that index into search, details, source, install and uninstall, for the tools in
-- tools/iy and the Infinite Yield panel.
--
-- The site publishes two indexes. `plugins.json` is the whole submission: what the
-- author wrote, how to use it, its links and the scripts it fetches. `api.json` has
-- only names and files, and stands in when the first cannot be read.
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

	local INDEXES = { "https://iyplugins.pages.dev/data/plugins.json", "https://iyplugins.pages.dev/data/api.json" }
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
		local failure
		for _, url in ipairs(INDEXES) do
			local res, err = httpGet(url, "iy-store")
			if not res then failure = "could not reach the store: " .. tostring(err)
			elseif res.status ~= 200 then failure = "the store answered HTTP " .. tostring(res.status)
			else
				local decoded, decodeErr = util.decode(res.body)
				if type(decoded) == "table" and type(decoded.plugins) == "table" then
					M.catalog, M.catalogAt, M.catalogError, M.sources = decoded, clock.ms(), nil, {}
					return decoded, nil
				end
				failure = "the store's index is not the shape expected: " .. tostring(decodeErr)
			end
		end
		M.catalogError = failure
		return nil, failure
	end

	local function text(value) return type(value) == "string" and util.trim(value) or "" end
	local function strings(value)
		local out = {}
		for _, item in ipairs(type(value) == "table" and value or {}) do
			if text(item) ~= "" then out[#out + 1] = text(item) end
		end
		return out
	end

	-- One submission as the client uses it. A submission may carry screenshots and
	-- videos beside the code; `is_plugin` is the store's own flag for which is which.
	local function record(entry)
		if type(entry) ~= "table" then return nil end
		local author = type(entry.author) == "table" and entry.author or { name = entry.author }
		local out = { id = tostring(entry.id or ""), name = text(entry.name), author = text(author.name), username = text(author.username),
			date = text(entry.date), description = text(entry.description), usage = strings(entry.code_blocks), links = strings(entry.links),
			post = text(entry.message_url), scripts = strings(entry.loadstring_urls), plugins = {}, media = {} }
		for _, file in ipairs(type(entry.files) == "table" and entry.files or {}) do
			if type(file) == "table" and text(file.filename) ~= "" and text(file.url) ~= "" then
				local list = file.is_plugin ~= false and out.plugins or out.media
				list[#list + 1] = { name = text(file.filename), url = text(file.url), size = tonumber(file.size) }
			end
		end
		out.file = out.plugins[1]
		return out
	end

	-- Every entry that matches a query, strongest first: the name, the filename, the
	-- author, then what the author wrote. An id matches exactly. `options.author` keeps
	-- one author's work; `options.sort` is relevance, newest, oldest, name or size.
	function M.search(query, limit, options)
		local catalog, err = M.fetchCatalog()
		if not catalog then return nil, err end
		options = options or {}
		local needle, wantedAuthor = util.trim(tostring(query or "")):lower(), util.trim(tostring(options.author or "")):lower()
		local words = {}
		for word in needle:gmatch("%S+") do words[#words + 1] = word end
		local out = {}
		for _, source in ipairs(catalog.plugins) do
			local entry = record(source)
			local by = entry and (entry.author .. " " .. entry.username):lower() or ""
			if entry and (wantedAuthor == "" or by:find(wantedAuthor, 1, true)) then
				local score = 0
				local function all(value)
					for _, word in ipairs(words) do if not value:find(word, 1, true) then return false end end
					return true
				end
				if needle == "" then score = 1
				elseif entry.id:lower() == needle or entry.name:lower() == needle then score = 6
				elseif entry.name:lower():find(needle, 1, true) then score = 5
				elseif entry.file and entry.file.name:lower():find(needle, 1, true) then score = 4
				elseif by:find(needle, 1, true) then score = 3
				elseif all(entry.name:lower() .. " " .. by .. " " .. entry.description:lower()) then score = 2 end
				if score > 0 then
					entry.score = score
					out[#out + 1] = entry
				end
			end
		end
		local sort = options.sort or "relevance"
		table.sort(out, function(a, b)
			if sort == "newest" and a.date ~= b.date then return a.date > b.date end
			if sort == "oldest" and a.date ~= b.date then return a.date < b.date end
			local left, right = a.file and a.file.size or 0, b.file and b.file.size or 0
			if sort == "size" and left ~= right then return left > right end
			if sort == "relevance" and a.score ~= b.score then return a.score > b.score end
			if a.name:lower() ~= b.name:lower() then return a.name:lower() < b.name:lower() end
			-- The same name twice is an upload and its update.
			if a.date ~= b.date then return a.date > b.date end
			return a.id < b.id
		end)
		if limit then for index = #out, limit + 1, -1 do out[index] = nil end end
		return out, nil
	end

	local function iyFunction(name)
		return iy.value(name)
	end

	-- The one submission meant by an id, name or filename. A name used more than once is
	-- its newest upload, and the others come back too so that can be said.
	function M.find(plugin)
		local wanted = util.trim(tostring(plugin or ""))
		if wanted == "" then return nil, "no plugin named" end
		local results, err = M.search(wanted)
		if not results then return nil, err end
		if #results == 0 then return nil, "nothing on the store matches '" .. wanted .. "'" end
		-- An exact name wins wherever it sorts, with or without its extension.
		local needle = wanted:lower()
		local file = needle:gsub("%.iy$", "") .. ".iy"
		for _, exact in ipairs({
			function(item) return item.id:lower() == needle end,
			function(item) return item.name:lower() == needle end,
			function(item) return item.file ~= nil and item.file.name:lower() == file end,
		}) do
			local found, others = nil, {}
			for _, item in ipairs(results) do
				if exact(item) then
					if not found or item.date > found.date then found, item = item, found end
					if item then others[#others + 1] = item end
				end
			end
			if found then return found, nil, others end
		end
		if #results == 1 then return results[1], nil, {} end
		local names = {}
		for index = 1, math.min(#results, 5) do names[#names + 1] = results[index].name .. " (id " .. results[index].id .. ")" end
		return nil, "several plugins match; name one: " .. table.concat(names, ", ")
	end

	local function choose(entry, name)
		if #entry.plugins == 0 then return nil, "'" .. entry.name .. "' has no .iy file on the store" end
		if not name or util.trim(tostring(name)) == "" then return entry.plugins[1] end
		local names = {}
		for _, file in ipairs(entry.plugins) do
			if file.name:lower() == util.trim(tostring(name)):lower() then return file end
			names[#names + 1] = file.name
		end
		return nil, "'" .. entry.name .. "' has no file named " .. tostring(name) .. "; it has " .. table.concat(names, ", ")
	end

	-- IY adds .iy itself and splits commands on spaces, so a name like "V1.1_Tool.iy" or
	-- "speed.IY" is saved in the plain form instead of being refused.
	function M.localName(name)
		local base = util.trim(tostring(name or ""))
		if base:find("[/\\]") then return nil, "a plugin filename cannot contain a path" end
		while base:lower():sub(-3) == ".iy" do base = base:sub(1, -4) end
		return plugins.filename((base:gsub("[^%w_%-]+", "_"):gsub("^_+", ""):sub(1, 80)))
	end

	-- The code itself, without saving or running it.
	function M.source(entry, name)
		local file, why = choose(entry, name)
		if not file then return nil, why end
		M.sources = M.sources or {}
		if M.sources[file.url] then return M.sources[file.url], nil, file end
		local path = file.url:gsub("^/+", ""):gsub("[^%w%-%._~/]", function(char) return string.format("%%%02X", char:byte()) end)
		local res, dlErr = httpGet(SITE .. path, "iy-plugin")
		if not res then return nil, "could not download it: " .. tostring(dlErr) end
		if res.status ~= 200 then return nil, "the download answered HTTP " .. res.status end
		local source = tostring(res.body or "")
		if #source == 0 then return nil, "the download was empty" end
		-- The store's host can answer a missing file with its home page and HTTP 200.
		if source:find("^[%s\239\187\191]*<") then return nil, "the store returned a web page instead of the plugin file" end
		if #source > 2 * 1024 * 1024 then return nil, "plugin source exceeds 2 MiB" end
		-- Kept so that what was read is what gets installed.
		if util.count(M.sources) >= 8 then M.sources = {} end
		M.sources[file.url] = source
		return source, nil, file
	end

	local function registered(name)
		local list = iyFunction("PluginsTable")
		for _, value in ipairs(type(list) == "table" and list or {}) do if value == name then return true end end
		return false
	end
	local function commandsOf(name)
		local out = {}
		for _, command in ipairs(iy.cmdsTable() or {}) do
			if type(command) == "table" and command.PLUGIN == name then out[#out + 1] = tostring(command.NAME) end
		end
		table.sort(out)
		return out
	end

	-- Download, write to the workspace root, register with IY. `options.file` picks one of
	-- several files, `overwrite` replaces an installed copy, `load = false` only saves.
	-- Returns ok, a sentence, and { plugin, id, loaded, commands, bytes, updated }.
	function M.install(plugin, ctx, options)
		options = options or {}
		local function stopped() return ctx and ctx.aborted and ctx.aborted() end
		local load = options.load ~= false
		if iy.getMode() == "off" then return false, "Infinite Yield integration is off in Settings" end
		if load then
			local ready, reason = iy.ensure()
			if not ready then return false, reason end
		end
		local entry, why, others = M.find(plugin)
		if not entry then return false, why end
		local file
		file, why = choose(entry, options.file)
		if not file then return false, why end
		local write, read = caps.fn.writefile, caps.fn.readfile
		if not write or not read then return false, "this host has no filesystem functions, so a plugin cannot be saved" end
		if load and type(iyFunction("addPlugin")) ~= "function" then return false, "IY is loaded but its plugin loader is not reachable" end
		if not caps.fn.isfile then return false, "isfile is required to avoid overwriting an existing plugin" end
		local fileName
		fileName, why = M.localName(file.name)
		if not fileName then return false, why end

		local function current()
			local checked, present = pcall(caps.fn.isfile, fileName)
			if not checked then return nil, "could not check the plugin destination" end
			if not present then return false end
			local readable, existing = pcall(read, fileName)
			if not readable or type(existing) ~= "string" then return nil, "existing plugin is unreadable; refusing to overwrite it" end
			return existing
		end
		local before
		before, why = current()
		if before == nil then return false, why end
		local function report(sentence, bytes, updated)
			local live, commands = registered(fileName), commandsOf(fileName)
			local data = { plugin = fileName, id = entry.id, loaded = live, commands = commands, bytes = bytes, updated = updated, scripts = entry.scripts }
			if #commands > 0 then sentence = sentence .. ". Commands: " .. table.concat(commands, ", ") end
			if others and #others > 0 then
				sentence = sentence .. ". " .. (#others + 1) .. " uploads share this name; this is the newest, id " .. entry.id
			end
			iy.changed:fire("plugins")
			return true, sentence, data
		end
		-- Registers the file on disk and says whether IY took it.
		local function register()
			local ok, loadErr = pcall(function()
				if registered(fileName) then iyFunction("deletePlugin")(fileName) end
				iyFunction("addPlugin")(fileName)
			end)
			if ok and type(iyFunction("PluginsTable")) == "table" and not registered(fileName) then
				ok, loadErr = false, "the plugin failed while starting"
			end
			return ok, tostring(loadErr)
		end

		if before and not options.overwrite then
			if load and not registered(fileName) then
				local ok, loadErr = register()
				if not ok then return false, fileName .. " is already saved, but IY could not load it: " .. loadErr end
				return report(fileName .. " was already saved and is now loaded", #before)
			end
			return report(fileName .. " is already installed; set overwrite to replace it with the store's copy", #before)
		end

		local source
		source, why = M.source(entry, file.name)
		if not source then return false, why end
		if stopped() then return false, "cancelled before writing the plugin" end
		-- A native download can yield long enough for a local editor to change the
		-- destination. Do not overwrite those bytes or register an unverified file.
		if current() ~= before then return false, "plugin destination changed or became unreadable during download; inspect it before retrying" end
		if before == source and (not load or registered(fileName)) then return report(fileName .. " is already up to date", #source) end
		-- A body wildly larger than the index's number is an error page, not a plugin.
		if file.size and #source > file.size * 20 and #source > 50000 then
			log.warn("iy-store", "download was " .. #source .. " bytes, the index said " .. file.size)
		end
		local function restore()
			pcall(function()
				if read(fileName) ~= source then return end
				if before then write(fileName, before) elseif caps.fn.delfile then caps.fn.delfile(fileName) end
			end)
		end
		if not pcall(write, fileName, source) then return false, "could not write " .. fileName .. " to the workspace" end
		local verified, saved = pcall(read, fileName)
		if not verified or saved ~= source then return false, "plugin write could not be verified; it was not loaded" end
		if not load then return report("Saved " .. fileName .. " without loading it", #source, before and true or nil) end
		if stopped() then return false, "plugin was saved but loading was cancelled" end
		local ok, loadErr = register()
		if not ok then
			restore()
			if before then register() end
			return false, "IY could not load " .. fileName .. ": " .. loadErr .. (before and ". The previous copy was put back" or ". The file was removed")
		end
		log.info("iy-store", "installed " .. fileName .. " from the store")
		return report((before and "Updated " or "Installed ") .. fileName, #source, before and true or nil)
	end

	-- Unregister from IY, then remove the file.
	function M.uninstall(plugin)
		if iy.getMode() == "off" then return false, "Infinite Yield integration is off in Settings" end
		local wanted, why = M.localName(plugin)
		if not wanted then return false, why end

		local remover = iyFunction("deletePlugin")
		if type(remover) ~= "function" then
			return false, "IY is not loaded, so its plugin registry is not reachable"
		end

		local ok = pcall(remover, wanted)
		if not ok then return false, "IY could not remove " .. wanted end
		-- A plugin built here leaves a way to stop what it started.
		local cleanup = iy.value("UAIPluginCleanup")
		if type(cleanup) == "table" and type(cleanup[wanted]) == "function" then
			pcall(cleanup[wanted])
			cleanup[wanted] = nil
		end
		iy.changed:fire("plugins")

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
