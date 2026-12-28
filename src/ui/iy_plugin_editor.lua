-- The plugin maker. `form` edits a described plugin one command at a time; `source`
-- edits any .iy file as text. Both check before saving, and a refused save leaves the
-- editor open with everything that was typed.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local builder = env.require("runtime/iy_builder")
	local plugins = env.require("runtime/iy_plugins")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local overlay = env.require("ui/overlay")
	local M = {}
	local KINDS = {
		{ value = "once", label = "Once" }, { value = "toggle", label = "On/off" },
		{ value = "repeat", label = "Repeat" }, { value = "event", label = "Event" },
	}
	local ABOUT = {
		once = "Runs the code each time.",
		toggle = "Runs the code to switch on. An un-command switches it off.",
		["repeat"] = "Runs the code again and again until its un-command stops it.",
		event = "Runs the code each time the signal fires. Its values are event[1], event[2] and so on.",
	}

	local function labelled(parent, label, hint, order)
		local column = P.column(parent, { name = "Row_" .. label, auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xxs, layoutOrder = order })
		P.text(column, { text = label, role = "label", layoutOrder = 1 })
		if hint then
			P.text(column, { name = "Hint", text = hint, role = "caption", color = theme.color.textTertiary, wrap = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		end
		return column
	end

	-- `work` returns a result or nil and a reason. Success closes the editor.
	local function footer(modal, problem, extra, work)
		if extra then P.button(modal.footer, { name = extra.name, text = extra.text, variant = "ghost", size = "sm", layoutOrder = 1, onClick = extra.run }) end
		local save, only
		local function submit(load, button)
			problem.Visible = false
			save.setEnabled(false); only.setEnabled(false); button.setBusy(true)
			clock.spawn(function()
				local ok, result, why = pcall(work, load)
				if modal.closed then return end
				button.setBusy(false); save.setEnabled(true); only.setEnabled(true)
				if not ok or not result then
					problem.Text, problem.Visible = tostring(ok and why or result), true
					modal.scroll.instance.CanvasPosition = Vector2.new(0, 0)
					return
				end
				modal.close(true)
				local text = result.loaded and "Loaded " .. result.name .. ": " .. table.concat(result.commands, ", ") or "Saved " .. result.plugin
				if result.renamed then text = text .. ". Infinite Yield already had " .. table.concat(result.renamed, ", ") end
				overlay.toast(text, "good", 5)
			end)
		end
		only = P.button(modal.footer, { name = "SavePlugin", text = "Save only", variant = "secondary", size = "sm", layoutOrder = 2,
			onClick = function() submit(false, only) end })
		save = P.button(modal.footer, { name = "SaveLoadPlugin", text = "Save and load", variant = "primary", size = "sm", layoutOrder = 3,
			onClick = function() submit(true, save) end })
	end

	local function open(title, description, onClose)
		local modal = overlay.modal({ title = title, description = description, width = theme.size.modalWide, height = theme.size.modalTall,
			scroll = true, onClose = onClose })
		if not modal then return nil end
		local body = P.column(modal.content, { name = "PluginEditor", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.lg, layoutOrder = 1 })
		local problem = P.text(body, { name = "PluginProblem", text = "", role = "small", color = theme.color.danger, wrap = true, auto = "Y",
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 0 })
		problem.Visible = false
		return modal, body, problem
	end

	function M.source(name, source, resumed)
		local file, first = name, not resumed and source or nil
		local modal, body, problem = open(name and "Edit " .. name or "New plugin", "Luau that returns a plugin table.", function()
			if source ~= first then M.draft = { source = source, name = name } end
		end)
		if not modal then return nil end
		M.draft = nil
		if not name then
			P.field(labelled(body, "File name", nil, 1), { name = "PluginFile", placeholder = "myplugin", layoutOrder = 3, onChange = function(text) file = text end })
		end
		P.field(labelled(body, "Source", nil, 2), { name = "PluginSource", text = source, multiline = true, role = "mono",
			height = theme.size.modalCode, layoutOrder = 3, onChange = function(text) source = text end })
		footer(modal, problem, nil, function(load)
			return plugins.write({ plugin = file or "", source = source, overwrite = name ~= nil, load = load })
		end)
		return modal
	end

	-- Closing without saving keeps the work as `M.draft` until the next editor opens.
	function M.resume()
		local draft = M.draft
		if not draft then return nil end
		if draft.spec then return M.form(draft.spec, draft.existing, true) end
		return M.source(draft.name, draft.source, true)
	end

	-- `existing` is true for a plugin that is already on disk.
	function M.form(spec, existing, resumed)
		local collect, dirty = nil, resumed
		local modal, body, problem = open(existing and "Edit " .. spec.name or "Make a plugin",
			"Each command becomes one you can run, bind to a key or give to the agent.", function()
				if dirty then M.draft = { spec = collect(), existing = existing } end
			end)
		if not modal then return nil end
		M.draft = nil
		local function changed() dirty = true end
		-- What is typed, as typed: aliases and arguments stay text until they are saved.
		local draft = { name = spec.name, description = spec.description or "", setup = spec.setup or "", commands = {} }
		local function adopt(item)
			return { name = item.name or "", aliases = table.concat(item.aliases or {}, ", "), description = item.description or "",
				kind = item.kind or "once", arguments = builder.formatArguments(item.arguments), limits = item.arguments or {},
				code = item.code or "", off = item.off or "", signal = item.signal or "", interval = tostring(item.interval or 0.1) }
		end
		for index, item in ipairs(spec.commands) do draft.commands[index] = adopt(item) end
		collect = function()
			local out = { name = draft.name, file = existing and spec.file or nil, description = draft.description, setup = draft.setup, commands = {} }
			for index, item in ipairs(draft.commands) do
				local aliases = {}
				for word in item.aliases:gmatch("[^,%s]+") do aliases[#aliases + 1] = word end
				local arguments = builder.parseArguments(item.arguments)
				-- Limits have no place in the short form, so keep the ones an argument had.
				for _, argument in ipairs(arguments) do
					for _, known in ipairs(item.limits) do
						if known.name == argument.name and known.type == argument.type then argument.min, argument.max = known.min, known.max end
					end
				end
				out.commands[index] = { name = item.name, aliases = aliases, description = item.description, kind = item.kind,
					arguments = arguments, code = item.code, off = item.off, signal = item.signal, interval = item.interval }
			end
			return out
		end

		P.field(labelled(body, "Plugin name", nil, 1), { name = "PluginName", text = draft.name, layoutOrder = 3, onChange = function(text) changed(); draft.name = text end })
		P.field(labelled(body, "Description", nil, 2), { name = "PluginDescription", text = draft.description, placeholder = "What it is for",
			layoutOrder = 3, onChange = function(text) changed(); draft.description = text end })
		local holder = P.column(body, { name = "PluginCommands", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.md, layoutOrder = 3 })
		local paint

		local function commandCard(item, index)
			local card = P.card(holder, { name = "PluginCommand", layoutOrder = index })
			local top = P.row(card, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 1 })
			local title = P.text(top, { text = item.name ~= "" and item.name or "New command", role = "bodyStrong", truncate = true,
				size = UDim2.new(0, 0, 0, theme.text.bodyStrong.height), flex = "Fill", layoutOrder = 1 })
			if #draft.commands > 1 then
				P.iconButton(top, { name = "RemoveCommand", icon = "trash", diameter = theme.size.control, layoutOrder = 2, onClick = function()
					overlay.confirm({ title = "Remove " .. (item.name ~= "" and item.name or "this command") .. "?", description = "Its code goes with it when you save.",
						confirmText = "Remove", danger = true, onConfirm = function()
							for position, value in ipairs(draft.commands) do if value == item then changed(); table.remove(draft.commands, position); break end end
							if not modal.closed then paint() end
						end })
				end })
			end
			P.field(labelled(card, "Command", nil, 2), { name = "CommandName", text = item.name, placeholder = "One word", layoutOrder = 3, onChange = function(text)
				changed()
				item.name = text
				title.Text = text ~= "" and text or "New command"
			end })
			P.field(labelled(card, "Other names", nil, 3), { name = "CommandAliases", text = item.aliases, placeholder = "Optional, separated by commas",
				layoutOrder = 3, onChange = function(text) changed(); item.aliases = text end })
			P.field(labelled(card, "What it does", nil, 4), { name = "CommandDescription", text = item.description, placeholder = "Shown in the command list",
				layoutOrder = 3, onChange = function(text) changed(); item.description = text end })
			P.field(labelled(card, "Arguments", "Names your code can use, such as target:player, speed:number=16, reason:text?", 5), { name = "CommandArguments",
				text = item.arguments, placeholder = "None", layoutOrder = 3, onChange = function(text) changed(); item.arguments = text end })
			local kind = labelled(card, "Runs", nil, 6)
			local about = P.text(kind, { name = "KindAbout", text = ABOUT[item.kind], role = "caption", color = theme.color.textTertiary, wrap = true, auto = "Y",
				size = UDim2.new(1, 0, 0, 0), layoutOrder = 4 })
			local interval = labelled(card, "Seconds between runs", nil, 7)
			P.field(interval, { name = "CommandInterval", text = item.interval, layoutOrder = 3, onChange = function(text) changed(); item.interval = text end })
			local signal = labelled(card, "Signal", nil, 8)
			P.field(signal, { name = "CommandSignal", text = item.signal, placeholder = "game:GetService(\"RunService\").Heartbeat", role = "mono",
				layoutOrder = 3, onChange = function(text) changed(); item.signal = text end })
			P.field(labelled(card, "Code", "state is shared by every command, track(item) is cleaned up when the command stops, and tell(title, text) shows a notice.", 9),
				{ name = "CommandCode", text = item.code, multiline = true, role = "mono", height = theme.size.promptTextarea, layoutOrder = 3,
					onChange = function(text) changed(); item.code = text end })
			local off = labelled(card, "Code when it stops", nil, 10)
			P.field(off, { name = "CommandOff", text = item.off, multiline = true, role = "mono", height = theme.size.promptTextarea, placeholder = "Optional",
				layoutOrder = 3, onChange = function(text) changed(); item.off = text end })
			local function arrange()
				about.Text = ABOUT[item.kind]
				interval.Visible, signal.Visible, off.Visible = item.kind == "repeat", item.kind == "event", item.kind ~= "once"
			end
			C.segmented(kind, { name = "CommandKind", options = KINDS, value = item.kind, fill = true, layoutOrder = 3, onChange = function(value) changed(); item.kind = value; arrange() end })
			arrange()
		end
		paint = function()
			for _, child in ipairs(holder:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			for index, item in ipairs(draft.commands) do commandCard(item, index) end
		end
		paint()
		P.button(body, { name = "AddPluginCommand", text = "Add a command", icon = "plus", variant = "secondary", size = "sm", layoutOrder = 4, onClick = function()
			draft.commands[#draft.commands + 1] = adopt({})
			commandCard(draft.commands[#draft.commands], #draft.commands)
		end })
		P.field(labelled(body, "Code when the plugin loads", "Optional. Runs once, before any command.", 5), { name = "PluginSetup", text = draft.setup, multiline = true,
			role = "mono", height = theme.size.promptTextarea, layoutOrder = 3, onChange = function(text) changed(); draft.setup = text end })

		footer(modal, problem, { name = "PreviewPlugin", text = "View source", run = function()
			local result, why = builder.build(collect(), { preview = true })
			if not result then problem.Text, problem.Visible = why, true; modal.scroll.instance.CanvasPosition = Vector2.new(0, 0); return end
			problem.Visible = false
			overlay.code({ title = result.plugin, code = result.source })
		end }, function(load) return builder.build(collect(), { overwrite = existing, load = load }) end)
		return modal
	end
	return M
end
