-- Infinite Yield: run commands, look after plugins, browse the community store and
-- script the live engine. Everything goes through the same runtime the agent's tools
-- use, so what is done here is what the agent sees, and the other way round.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local caps = env.require("runtime/caps")
	local iy = env.require("runtime/iy")
	local native = env.require("runtime/iy_native")
	local store = env.require("runtime/iy_store")
	local plugins = env.require("runtime/iy_plugins")
	local builder = env.require("runtime/iy_builder")
	local control = env.require("runtime/iy_control")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local page = env.require("ui/panels/page")
	local overlay = env.require("ui/overlay")
	local icons = env.require("ui/icons")
	local M = {}
	local PAGE = 40
	local unpackValues = table.unpack or unpack
	local OUTCOMES = {
		finished = { "Finished", "good" }, running = { "Still running", "info" }, repeating = { "Repeating", "info" },
		accepted = { "Sent", "neutral" }, failed = { "Failed", "bad" },
	}

	local function clear(holder)
		for _, child in ipairs(holder:GetChildren()) do
			if child:IsA("GuiObject") then child:Destroy() end
		end
	end

	-- An icon on its own small tile, the way a list says what kind of thing a row is.
	local function badge(parent, icon, tone, order)
		local side = theme.size.control
		local tile = P.frame(parent, { name = "IconTile", size = UDim2.fromOffset(side, side), bg = theme.color.surfaceActive,
			radius = theme.radius.md, layoutOrder = order })
		local slot = P.frame(tile, { size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
			anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5) })
		icons.draw(icon, slot, theme.size.icon, tone or theme.color.textSecondary)
		return tile
	end

	function M.new(parent)
		local panel, alive, visible = {}, true, true
		local tab, busy, commandFilter, shown = "commands", false, "", PAGE
		local commandList, commandCount
		local scroll = P.scroll(parent, { name = "InfiniteYieldPanel", size = UDim2.fromScale(1, 1), padding = page.padding() })
		local body = P.column(scroll.instance, { name = "InfiniteYieldBody", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.lg })

		-- Engine ----------------------------------------------------------------

		local engine = P.card(body, { name = "IyEngine", gap = theme.space.sm, padding = theme.space.md, layoutOrder = 1 })
		local stateRow = P.row(engine, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 1 })
		badge(stateRow, "infinity", theme.color.accent, 0)
		local dot = P.statusDot(stateRow, { layoutOrder = 1 })
		local stateText = P.text(stateRow, { name = "IyState", text = "", role = "bodyStrong", wrap = true, auto = "Y",
			size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 2 })
		local stateNote = P.text(engine, { name = "IyStateNote", text = "", role = "small", color = theme.color.textSecondary,
			wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		local modes
		modes = C.segmented(engine, { name = "IyPanelMode", layoutOrder = 3, value = iy.getMode(),
			options = { { value = "off", label = "Off" }, { value = "hidden", label = "Hidden" }, { value = "visible", label = "With GUI" } },
			onChange = function(value) iy.setMode(value) end })
		local load
		local function start(after)
			if busy then return end
			busy = true
			load.setBusy(true)
			clock.spawn(function()
				local ok, ready, why = pcall(iy.ensure)
				busy = false
				if not alive then return end
				load.setBusy(false)
				if not ok or not ready then overlay.toast("Could not load Infinite Yield: " .. tostring(ok and why or ready), "warn", 6) end
				panel.refresh()
				if ok and ready and after then after() end
			end)
		end
		-- Beside the state it changes, where it costs no row of its own.
		load = P.button(stateRow, { name = "LoadInfiniteYield", text = "Load Infinite Yield", icon = "download", variant = "primary", size = "sm",
			layoutOrder = 3, onClick = function() start() end })

		-- Command bar ------------------------------------------------------------

		local bar = P.column(body, { name = "IyBar", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 2 })
		local line = P.row(bar, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 1 })
		local command, runButton, outcome
		local function paintOutcome(text, tone)
			outcome.Text, outcome.TextColor3 = text, theme.toneColor(tone or "neutral")
			outcome.Visible = text ~= ""
		end
		local running = 0
		local function run(text)
			local clean, why = control.command(text)
			if not clean then paintOutcome(why, "warn"); return end
			if not iy.isLoaded() then start(function() run(clean) end); return end
			running = running + 1
			local mine = running
			paintOutcome("Running " .. clean .. "…", "neutral")
			clock.spawn(function()
				local ok, result, problem = pcall(native.run, clean)
				if not alive or mine ~= running then return end
				if not ok then paintOutcome("Failed: " .. tostring(result), "bad"); return end
				if not result then paintOutcome(problem, "bad"); return end
				local label = OUTCOMES[result.status]
				local lines = { label[1] .. ": " .. clean }
				if result.reply then lines[#lines + 1] = result.reply end
				for _, notice in ipairs(result.notices) do lines[#lines + 1] = notice end
				paintOutcome(table.concat(lines, "\n"), label[2])
			end)
		end
		command = P.field(line, { name = "IyCommand", placeholder = "Command, such as speed 50", size = UDim2.new(0, 0, 0, math.max(theme.size.control, responsive.minTarget())),
			flex = "Fill", layoutOrder = 1, onSubmit = function(text) run(text) end })
		runButton = P.button(line, { name = "RunIyCommand", text = "Run", icon = "play", variant = "primary", layoutOrder = 2,
			onClick = function() run(command.get()) end })
		outcome = P.text(bar, { name = "IyOutcome", text = "", role = "small", wrap = true, auto = "Y", visible = false,
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		outcome.Visible = false
		local recent = P.row(bar, { name = "IyRecent", auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 3 })
		local function paintRecent()
			clear(recent)
			local seen, count = {}, 0
			for _, entry in ipairs(native.history) do
				if not seen[entry.command] and count < 5 then
					seen[entry.command], count = true, count + 1
					local text = entry.command
					P.button(recent, { name = "Recent", text = util.ellipsis(text, 28), icon = "refresh", size = "sm", variant = "secondary", layoutOrder = count,
						onClick = function() command.set(text); run(text) end })
				end
			end
			recent.Visible = count > 0
		end

		-- Tabs -------------------------------------------------------------------

		local content
		local paint = {}
		-- Four labels already fill a phone's width; an icon there would cut them off.
		local pictured = not responsive.isNarrow()
		panel.tabs = C.segmented(body, { name = "IyTabs", fill = true, layoutOrder = 3, value = tab, options = {
			{ value = "commands", label = "Commands", icon = pictured and "terminal" or nil },
			{ value = "plugins", label = "Plugins", icon = pictured and "puzzle" or nil },
			{ value = "store", label = "Store", icon = pictured and "store" or nil },
			{ value = "script", label = "Script", icon = pictured and "code" or nil },
		}, onChange = function(value)
			tab = value
			clear(content)
			paint[tab]()
		end })
		content = P.column(body, { name = "IyContent", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.md, layoutOrder = 4 })

		local function unloaded(icon, text)
			page.empty(content, { name = "IyUnloaded", icon = icon, title = "Infinite Yield is not loaded", text = text, layoutOrder = 1 })
		end
		-- One row: a main line, a quieter one, and what can be done with it on the right.
		local function entryRow(list, props)
			return list.row(function(host, order)
				local row = P.row(host, { name = props.name, auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs,
					padding = { right = theme.space.xs }, layoutOrder = order })
				local main = P.rowButton(row, { name = "Main", auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill",
					gap = theme.space.md, padding = { x = theme.space.md, y = theme.space.sm }, layoutOrder = 1, onClick = props.onClick })
				badge(main.row, props.icon, props.iconColor, 1)
				local words = P.column(main.row, { name = "Words", auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", gap = theme.space.hair, layoutOrder = 2 })
				P.text(words, { text = props.title, role = "label", wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
				if props.note and props.note ~= "" then
					P.text(words, { text = props.note, role = "caption", color = props.noteColor or theme.color.textTertiary, wrap = true, auto = "Y",
						size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
				end
				if props.actions then props.actions(row) end
				return row
			end)
		end

		-- Commands
		local function paintCommands()
			clear(commandList)
			local needle, matches = util.trim(commandFilter):lower(), {}
			for _, entry in ipairs(native.commands()) do
				if needle == "" or (entry.signature .. " " .. entry.name .. " " .. table.concat(entry.aliases, " ") .. " "
					.. entry.description .. " " .. (entry.plugin or "")):lower():find(needle, 1, true) then matches[#matches + 1] = entry end
			end
			commandCount.Text = util.pluralise(#matches, "command")
			if #matches == 0 then return end
			local list = page.list(commandList, { layoutOrder = 1 })
			for index = 1, math.min(shown, #matches) do
				local entry = matches[index]
				local note = util.ellipsis(entry.description, 200)
				if entry.plugin then note = note .. (note ~= "" and " · " or "") .. entry.plugin end
				entryRow(list, { name = "Command", icon = entry.plugin and "puzzle" or "terminal", title = entry.signature, note = note,
					-- Filling the bar leaves room for arguments; the button runs it as it is.
					onClick = function()
						command.set(entry.name .. " ")
						scroll.instance.CanvasPosition = Vector2.new(0, 0)
						command.focus()
					end,
					actions = function(row)
						P.iconButton(row, { name = "RunCommand", icon = "play", diameter = theme.size.control, layoutOrder = 2,
							onClick = function() command.set(entry.name); scroll.instance.CanvasPosition = Vector2.new(0, 0); run(entry.name) end })
					end })
			end
			if #matches > shown then
				P.button(commandList, { name = "MoreCommands", text = "Show more", variant = "ghost", size = "sm", layoutOrder = 2,
					onClick = function() shown = shown + PAGE; paintCommands() end })
			end
		end
		function paint.commands()
			if not iy.isLoaded() then unloaded("terminal", "Load it to browse and run its commands."); return end
			local filter = clock.debounce(function() if alive and tab == "commands" and commandList.Parent then shown = PAGE; paintCommands() end end, 0.15)
			P.field(content, { name = "IyCommandSearch", placeholder = "Search commands", text = commandFilter, layoutOrder = 1,
				onChange = function(text) commandFilter = text; filter() end })
			commandCount = P.text(content, { name = "IyCommandCount", text = "", role = "caption", color = theme.color.textTertiary, layoutOrder = 2 })
			commandList = P.column(content, { name = "IyCommandList", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 3 })
			paintCommands()
		end

		-- Plugins
		local function edit(name)
			local source, why = plugins.read(name)
			if not source then overlay.toast(why, "warn", 5); return end
			local editor = env.require("ui/iy_plugin_editor")
			local spec = builder.open(source)
			if spec then editor.form(spec, true) else editor.source(name, source) end
		end
		local function act(work)
			clock.spawn(function()
				local ok, done, text = pcall(work)
				if not ok then done, text = false, done end
				if not alive then return end
				overlay.toast(tostring(text), done and "good" or "warn", done and 3 or 6)
			end)
		end
		function paint.plugins()
			local actions = P.row(content, { auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 1 })
			local create
			create = P.button(actions, { name = "NewIyPlugin", text = "Make a plugin", icon = "plus", variant = "primary", size = "sm", layoutOrder = 1,
				onClick = function()
					local editor = env.require("ui/iy_plugin_editor")
					local options = {}
					if editor.draft then
						options[1] = { label = "Continue what you left", value = "draft", icon = "pencil" }
						options[2] = { divider = true }
					end
					for _, starter in ipairs(builder.starters) do options[#options + 1] = { label = starter.label, value = starter.id } end
					options[#options + 1] = { divider = true }
					options[#options + 1] = { label = "Write the source", value = "source", icon = "code" }
					overlay.menu({ target = create.instance, options = options, onSelect = function(value)
						if value == "draft" then editor.resume(); return end
						if value == "source" then editor.source(nil, plugins.template); return end
						for _, starter in ipairs(builder.starters) do
							if starter.id == value then editor.form(util.deepCopy(starter.spec), false) end
						end
					end })
				end })
			if not (caps.fn.readfile and caps.fn.writefile) then
				P.text(content, { text = "This host cannot save files, so plugins cannot be made or installed here.", role = "small",
					color = theme.color.warn, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
				return
			end
			local names, live, counts = store.listInstalled(), {}, {}
			for _, name in ipairs(iy.isLoaded() and iy.value("PluginsTable") or {}) do live[name] = true end
			for _, entry in ipairs(iy.cmdsTable() or {}) do
				if type(entry) == "table" and entry.PLUGIN then counts[entry.PLUGIN] = (counts[entry.PLUGIN] or 0) + 1 end
			end
			table.sort(names)
			local list
			for _, name in ipairs(names) do
				-- IY keeps its own settings in a file with the same ending.
				if name:lower() ~= "iy_fe.iy" then
					list = list or page.list(content, { layoutOrder = 3 })
					entryRow(list, { name = "Plugin", icon = "puzzle", iconColor = live[name] and theme.color.success or nil, title = name,
						note = live[name] and "Loaded · " .. util.pluralise(counts[name] or 0, "command") or "Not loaded",
						noteColor = live[name] and theme.color.success or nil,
						onClick = function() edit(name) end,
						actions = function(row)
							local more
							more = P.iconButton(row, { name = "PluginActions", icon = "ellipsis", diameter = theme.size.control, layoutOrder = 2, onClick = function()
								overlay.menu({ target = more.instance, options = {
									{ label = "Edit", value = "edit", icon = "pencil" },
									{ label = live[name] and "Reload" or "Load", value = "load", icon = "refresh" },
									{ label = "Show its commands", value = "commands", icon = "list", disabled = not live[name] },
									{ divider = true },
									{ label = "Remove and delete", value = "remove", icon = "trash", tone = "bad" },
								}, onSelect = function(value)
									if value == "edit" then edit(name)
									elseif value == "commands" then
										commandFilter = name
										panel.open("commands")
									elseif value == "load" then
										act(function()
											local source, why = plugins.read(name)
											if not source then return false, why end
											local result
											result, why = plugins.write({ plugin = name, source = source, overwrite = true })
											if not result then return false, why end
											return true, "Loaded " .. result.name
										end)
									else
										overlay.confirm({ title = "Delete " .. name .. "?", description = "Its commands are removed and the file is deleted from your workspace.",
											confirmText = "Delete", danger = true, onConfirm = function()
												act(function()
													if not iy.isLoaded() then
														local ready, why = iy.ensure()
														if not ready then return false, why end
													end
													local ok, text = store.uninstall(name)
													return ok, ok and "Deleted " .. text or text
												end)
											end })
									end
								end })
							end })
						end })
				end
			end
			if not list then
				page.empty(content, { name = "NoPlugins", icon = "puzzle", title = "No plugins yet",
					text = "Make your own commands here, ask the agent for one, or install one from the store.", layoutOrder = 3 })
			end
		end

		-- Store
		local query, order, lookup = "", "relevance", 0
		local function install(entry)
			local name = store.localName(entry.file.name)
			local present = false
			for _, value in ipairs(name and store.listInstalled() or {}) do if value == name then present = true end end
			overlay.confirm({ title = (present and "Replace " .. name or "Install " .. entry.name) .. "?",
				description = "This downloads a script" .. (entry.author ~= "" and " by " .. entry.author or "") .. " and runs it in your game."
					.. (#entry.scripts > 0 and " It also fetches code from another address." or "") .. " Install only plugins you trust.",
				confirmText = present and "Replace" or "Install", onConfirm = function()
					act(function() return store.install(entry.id, nil, { overwrite = present }) end)
				end })
		end
		local function details(entry)
			local modal = overlay.modal({ title = entry.name, width = theme.size.modalWide, height = theme.size.modalCode, scroll = true })
			if not modal then return end
			local column = P.column(modal.content, { name = "StoreDetails", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.md, layoutOrder = 1 })
			local function fact(parent, icon, text, order, color, role)
				local row = P.row(parent, { name = "Fact", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = order })
				local slot = P.frame(row, { size = UDim2.fromOffset(theme.size.icon, theme.size.icon), layoutOrder = 1 })
				icons.draw(icon, slot, theme.size.icon, color or theme.color.textTertiary)
				P.text(row, { text = text, role = role or "small", color = color or theme.color.textSecondary, wrap = true, auto = "Y",
					size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 2 })
				return row
			end
			local facts = P.column(column, { name = "StoreFacts", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 0 })
			fact(facts, "user", entry.author ~= "" and entry.author or "Unknown author", 1)
			if entry.date ~= "" then fact(facts, "calendar", entry.date:sub(1, 10), 2) end
			if entry.file then fact(facts, "document", entry.file.name, 3) end
			P.text(column, { name = "StoreDescription", text = entry.description ~= "" and env.require("ui/markdown").plain(entry.description) or "The author gave no description.",
				role = "small", color = theme.color.textSecondary, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
			for index, usage in ipairs(entry.usage) do
				if not entry.description:find(usage, 1, true) then
					fact(column, "terminal", usage, 1 + index, nil, "monoSmall")
				end
			end
			for index, url in ipairs(entry.scripts) do
				fact(column, "download", "Fetches code from " .. url, 100 + index, theme.color.warn).Name = "RemoteScript"
			end
			local pages, listed = {}, {}
			for _, url in ipairs({ entry.post, unpackValues(entry.links) }) do
				if url ~= "" and not listed[url] then listed[url] = true; pages[#pages + 1] = url end
			end
			for index, url in ipairs(pages) do
				local row = fact(column, "globe", url, 200 + index)
				if caps.clipboard then
					P.iconButton(row, { name = "CopyLink", icon = "copy", diameter = theme.size.controlSmall, layoutOrder = 3, onClick = function()
						local ok, why = env.require("runtime/clipboard").write(url)
						overlay.toast(ok and "Link copied" or why, ok and "good" or "warn", 2)
					end })
				end
			end
			if not entry.file then return end
			local view
			view = P.button(modal.footer, { name = "ViewStoreSource", text = "View source", icon = "code", variant = "ghost", size = "sm", layoutOrder = 1, onClick = function()
				view.setBusy(true)
				clock.spawn(function()
					local ok, source, why = pcall(store.source, entry)
					if modal.closed then return end
					view.setBusy(false)
					if not ok or not source then overlay.toast(tostring(ok and why or source), "warn", 5); return end
					-- A text label holds far less than the largest plugin.
					overlay.code({ title = entry.file.name, code = #source > 60000 and source:sub(1, 60000) .. "\n-- The rest is not shown." or source })
				end)
			end })
			P.button(modal.footer, { name = "InstallDetails", text = "Install", icon = "download", variant = "primary", size = "sm", layoutOrder = 2,
				onClick = function() modal.close(); install(entry) end })
		end
		function paint.store()
			local results
			local function search()
				lookup = lookup + 1
				local mine = lookup
				clear(results)
				P.text(results, { text = "Searching…", role = "small", color = theme.color.textTertiary })
				clock.spawn(function()
					local ok, found, why = pcall(store.search, query, nil, { sort = order == "relevance" and query == "" and "newest" or order })
					if not alive or mine ~= lookup or tab ~= "store" or not results.Parent then return end
					clear(results)
					if not ok or not found then
						page.empty(results, { text = tostring(ok and why or found), action = "Try again", onAction = search })
						return
					end
					if #found == 0 then page.empty(results, { text = "No plugin matches." }); return end
					P.text(results, { text = util.pluralise(#found, "plugin"), role = "caption", color = theme.color.textTertiary, layoutOrder = 1 })
					local list = page.list(results, { layoutOrder = 2 })
					for index = 1, math.min(#found, PAGE) do
						local entry = found[index]
						local facts = {}
						if entry.author ~= "" then facts[1] = "by " .. entry.author end
						if entry.date ~= "" then facts[#facts + 1] = entry.date:sub(1, 10) end
						if not entry.file then facts[#facts + 1] = "no file to install" end
						local about = util.ellipsis(entry.description:gsub("[%s#*`>_~|]+", " "), 140)
						entryRow(list, { name = "StorePlugin", icon = entry.file and "store" or "info", title = entry.name, note = table.concat(facts, " · ") .. (util.trim(about) ~= "" and "\n" .. util.trim(about) or ""),
							onClick = function() details(entry) end,
							actions = entry.file and function(row)
								-- On a phone the words need the width more than the button does.
								if responsive.isNarrow() then
									P.iconButton(row, { name = "Install", icon = "download", diameter = theme.size.control, layoutOrder = 2, onClick = function() install(entry) end })
								else
									P.button(row, { name = "Install", text = "Install", icon = "download", size = "sm", variant = "secondary", layoutOrder = 2, onClick = function() install(entry) end })
								end
							end or nil })
					end
					if #found > PAGE then
						P.text(results, { text = "Showing the first " .. PAGE .. ". Search to narrow the list.", role = "caption", color = theme.color.textTertiary,
							wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 3 })
					end
				end)
			end
			local later = clock.debounce(function() if alive and tab == "store" and results.Parent then search() end end, 0.3)
			P.field(content, { name = "IyStoreSearch", placeholder = "Search community plugins", text = query, layoutOrder = 1,
				onChange = function(text) query = text; later() end })
			C.segmented(content, { name = "IyStoreOrder", value = order, layoutOrder = 2,
				options = { { value = "relevance", label = "Best match" }, { value = "newest", label = "Newest" }, { value = "name", label = "Name" } },
				onChange = function(value) order = value; search() end })
			results = P.column(content, { name = "IyStoreResults", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 3 })
			search()
		end

		-- Script
		local script, printed = "return getPlayer(\"others\", speaker)", ""
		function paint.script()
			P.text(content, { text = "Runs Luau inside Infinite Yield. Its functions and settings, such as execCmd, getPlayer, notify and prefix, are plain names, and speaker is you.",
				role = "small", color = theme.color.textSecondary, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
			P.field(content, { name = "IyScript", text = script, multiline = true, role = "mono", height = theme.size.promptTextarea, layoutOrder = 2,
				onChange = function(text) script = text end })
			local output, runScript
			runScript = P.button(content, { name = "RunIyScript", text = "Run script", icon = "play", variant = "primary", size = "sm", layoutOrder = 3, onClick = function()
				runScript.setBusy(true)
				clock.spawn(function()
					local ok, result, why, before = pcall(function()
						local ready, reason = iy.ensure()
						if not ready then return nil, reason end
						return native.eval(script)
					end)
					if not alive then return end
					local lines = {}
					if not ok then lines[1] = tostring(result)
					else
						for _, text in ipairs(result and result.output or before or {}) do lines[#lines + 1] = text end
						if result then for _, value in ipairs(result.values) do lines[#lines + 1] = "=> " .. value end
						else lines[#lines + 1] = tostring(why) end
					end
					printed = #lines > 0 and util.truncate(table.concat(lines, "\n"), 12000) or "Ran; nothing printed or returned."
					if output.Parent then output.Text, output.Parent.Visible = printed, true; runScript.setBusy(false) end
				end)
			end })
			local shell = P.column(content, { name = "IyScriptOutput", auto = "Y", size = UDim2.new(1, 0, 0, 0), bg = theme.color.codeSurface,
				radius = theme.radius.md, padding = theme.space.md, layoutOrder = 4 })
			output = P.text(shell, { name = "Output", text = printed, role = "monoSmall", color = theme.color.codeText, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0) })
			shell.Visible = printed ~= ""
		end

		-- Updates ----------------------------------------------------------------

		local wasLoaded
		local function paintState()
			local loaded, mode = iy.isLoaded(), iy.getMode()
			local text, note, tone = "Not loaded", "It loads by itself the first time a command needs it.", "neutral"
			if mode == "off" then
				text, note = "Off", "Choose Hidden or With GUI to use it."
			elseif loaded then
				tone = "good"
				text = "Ready · " .. util.pluralise(#(iy.cmdsTable() or {}), "command")
				note = iy.source == "internal" and (mode == "visible" and "Its own window is on screen." or "Its own window is hidden.")
					or "Using the copy you started."
			elseif not caps.exec then
				tone, note = "warn", "This host cannot load it. One you start yourself still works."
			elseif iy.loadError then
				tone, text, note = "warn", "Could not load", tostring(iy.loadError)
			end
			stateText.Text, stateNote.Text = text, note
			dot.BackgroundColor3 = theme.toneColor(tone)
			modes.set(mode)
			load.instance.Visible = mode ~= "off" and not loaded and caps.exec
			bar.Visible = mode ~= "off"
			runButton.setEnabled(mode ~= "off")
			return loaded
		end
		function panel.refresh()
			if not alive or not visible then return end
			local loaded = paintState()
			paintRecent()
			-- A repaint would drop what is being typed, so only lists that moved redraw.
			if tab == "plugins" or loaded ~= wasLoaded and tab == "commands" then
				clear(content)
				paint[tab]()
			elseif tab == "commands" and loaded and commandList and commandList.Parent then paintCommands() end
			wasLoaded = loaded
		end
		function panel.open(id)
			if not paint[id] then return end
			tab = id
			panel.tabs.set(id)
			clear(content)
			paint[id]()
		end
		local queue, cancelQueue = clock.debounce(function() panel.refresh() end, 0)
		local release = iy.changed:connect(function(kind)
			if not alive or not visible then return end
			-- A command moves the recent list, not the engine or its plugins.
			if kind == "command" or kind == "script" then paintRecent() else queue() end
		end)
		function panel.setVisible(value)
			visible = value == true
			if visible then panel.refresh() end
		end
		function panel.destroy()
			if not alive then return end
			alive = false
			cancelQueue()
			release()
			scroll.instance:Destroy()
		end
		wasLoaded = paintState()
		paintRecent()
		paint[tab]()
		return panel
	end
	return M
end
