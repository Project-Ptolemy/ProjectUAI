-- A visual mod as choices instead of JSON. The form edits a plain copy of the definition
-- and hands it back after every change; saving, validating and applying belong to ui/mods.
return function(env)
	local util = env.require("runtime/util")
	local document = env.require("runtime/ui_mod_document")
	local responsive = env.require("ui/responsive")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local M = {}
	local THEMES = { default = "Standard", pitch = "Black and white", newyear = "New Year", lunar = "Lunar New Year", valentine = "Valentine's Day",
		patrick = "St Patrick's Day", easter = "Easter", earthday = "Earth Day", spring = "Spring", pride = "Pride", summer = "Summer",
		peace = "Peace Day", autumn = "Autumn", halloween = "Halloween", diwali = "Diwali", christmas = "Christmas", winter = "Winter" }
	local WIDGETS = { heading = { "Heading", "Names the parts below it", "list" }, text = { "Text", "A note to yourself", "document" },
		metric = { "Live value", "Tokens, players, the model and more", "chart" }, progress = { "Progress bar", "Micro-goals or conversation size", "target" },
		prompt = { "Prompt button", "Sends a message you wrote", "message" }, action = { "Page button", "Opens a page of UAI", "play" } }
	local METRICS = { tokens = "Session tokens", context = "Conversation size", goals = "Micro-goals", tools = "Available tools", requests = "Model requests",
		model = "Model", permissions = "Permission mode", game = "Current game", players = "Players here", notes = "Vault notes" }
	local ACTIONS = { chat = "Chat", new_chat = "New conversation", code = "Code", cowork = "Cowork", vault = "Vault", agents = "Agents", providers = "Providers",
		tools = "Tools", infinite = "Infinite Yield", settings = "Settings", logs = "Logs", micro_goals = "Micro-goals", ui_mods = "UI mods",
		commands = "Commands", shortcuts = "Keyboard shortcuts" }

	function M.slug(name)
		local id = util.lower(tostring(name or "")):gsub("[^a-z0-9]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""):sub(1, 40):gsub("%-+$", "")
		return id ~= "" and id or "my-ui-mod"
	end
	local function unused(taken, stem)
		local index = 1
		while taken[stem .. "-" .. index] do index = index + 1 end
		return stem .. "-" .. index
	end

	-- props: spec, onChange(spec). Returns { root, set(spec), setEnabled(on), destroy }.
	function M.new(parent, props)
		local root = P.column(parent, { name = "UiModForm", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.lg, layoutOrder = props.layoutOrder })
		local handle, spec, enabled = { root = root }, nil, true
		local build
		local function emit() if enabled then props.onChange(spec) end end
		local function caption(host, text, order)
			return P.text(host, { text = text, role = "caption", color = theme.color.textSecondary, auto = "Y", wrap = true,
				size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
		end
		local function section(name, title, order)
			local column = P.column(root, { name = name, auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = order })
			P.text(column, { text = title, role = "bodyStrong", auto = "Y", layoutOrder = 0 })
			return column
		end
		local function slot(host, text, order)
			local column = P.column(host, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xxs, layoutOrder = order })
			caption(column, text, 1)
			return column
		end
		local function input(host, name, value, placeholder, limit, order, assign, extra)
			local field
			field = P.field(host, { name = name, text = value or "", placeholder = placeholder, layoutOrder = order, size = extra and extra.size, flex = extra and extra.flex,
				multiline = extra and extra.multiline, height = extra and extra.multiline and theme.size.controlLarge * 2 or nil,
				onChange = function(text, control)
					if #text > limit or not util.validUtf8(text) then control.set(util.ellipsis(text, limit)); return end
					if not enabled then return end
					assign(text); emit()
				end })
			return field
		end
		-- A value from a short list, as a button that opens the list.
		local function pick(host, name, value, options, order, assign, extra)
			local shown = value
			local function word()
				for _, option in ipairs(options) do if option.value == shown then return option.label end end
				return "Unchanged"
			end
			return P.button(host, { name = name, text = word(), variant = "secondary", trailing = "chevron", align = "Left", fill = not (extra and extra.auto), layoutOrder = order,
				size = extra and extra.size, onClick = function(button)
					if not enabled then return end
					local list = {}
					for _, option in ipairs(options) do
						list[#list + 1] = { value = option.value, label = option.label, detail = option.detail, icon = option.icon, selected = option.value == shown }
					end
					overlay.menu({ target = button.instance, width = theme.size.menuWide, options = list, onSelect = function(chosen)
						if not enabled or not root.Parent then return end
						shown = chosen; button.setText(word()); assign(chosen ~= "" and chosen or nil); emit()
					end })
				end })
		end
		local function named(words, order, first)
			local options = first and { { value = "", label = first } } or {}
			for _, key in ipairs(order) do options[#options + 1] = { value = key, label = words[key] or key } end
			return options
		end

		local function look()
			local host = section("UiModFormLook", "Look", 2)
			local a = spec.appearance
			caption(host, "Anything left on Unchanged keeps your own setting.", 1)
			local accentSlot
			local function showAccent() accentSlot.Visible = a.theme == nil or a.theme == "default" end
			pick(slot(host, "Theme", 2), "UiModFormTheme", a.theme or "", named(THEMES, document.enums.theme, "Unchanged"), 2, function(value) a.theme = value; showAccent() end)
			accentSlot = slot(host, "Accent", 3)
			local accents = P.row(accentSlot, { name = "UiModFormAccents", auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 2 })
			local dots, hex = {}, nil
			local function mark() for key, dot in pairs(dots) do dot.Visible = (a.accent or "") == key end end
			local diameter = math.max(theme.size.control, responsive.minTarget())
			local choices = { "" }; for _, key in ipairs(document.enums.accent) do choices[#choices + 1] = key end
			for index, key in ipairs(choices) do
				local button = P.iconButton(accents, { name = "UiModAccent_" .. (key == "" and "none" or key), icon = key == "" and "minus" or nil,
					variant = "secondary", fillColor = key ~= "" and theme.ACCENTS[key].base or nil, diameter = diameter, layoutOrder = index, onClick = function()
						if not enabled then return end
						a.accent = key ~= "" and key or nil; hex.set(""); mark(); emit()
					end })
				-- The chosen colour carries a dot; its own outline already marks focus.
				dots[key] = P.frame(button.instance, { name = "Chosen", size = UDim2.fromOffset(theme.size.dot, theme.size.dot), visible = false,
					anchor = Vector2.new(0.5, key == "" and 1 or 0.5), position = key == "" and UDim2.new(0.5, 0, 1, -theme.space.xxs) or UDim2.fromScale(0.5, 0.5),
					bg = key == "" and theme.color.text or theme.color.canvas, radius = theme.radius.pill, zIndex = 5 })
			end
			hex = P.field(accents, { name = "UiModFormHex", text = a.accent and a.accent:sub(1, 1) == "#" and a.accent or "", placeholder = "#c792ea", role = "mono",
				size = UDim2.fromOffset(theme.size.controlLarge * 3, diameter), layoutOrder = #choices + 1, onChange = function(text)
					local value = util.lower(util.trim(text))
					if value ~= "" and value:sub(1, 1) ~= "#" then value = "#" .. value end
					if enabled and value == "" and a.accent and a.accent:sub(1, 1) == "#" then a.accent = nil; mark(); emit(); return end
					-- Half a colour is someone still typing, so it changes nothing yet.
					if not enabled or not value:match("^#%x%x%x%x%x%x$") or a.accent == value then return end
					a.accent = value; mark(); emit()
				end })
			mark(); showAccent()
			local density = slot(host, "Spacing", 4)
			C.segmented(density, { name = "UiModFormDensity", value = a.density or "", layoutOrder = 2, onChange = function(value) if enabled then a.density = value ~= "" and value or nil; emit() end end,
				options = { { value = "", label = "Unchanged" }, { value = "comfortable", label = "Comfortable" }, { value = "compact", label = "Compact" } } })
			C.segmented(slot(host, "Text size", 5), { name = "UiModFormScale", value = tostring(a.fontScale or ""), layoutOrder = 2,
				onChange = function(value) if enabled then a.fontScale = tonumber(value); emit() end end,
				options = { { value = "", label = "Unchanged" }, { value = "0.9", label = "Small" }, { value = "1", label = "Normal" }, { value = "1.15", label = "Large" }, { value = "1.3", label = "Largest" } } })
			C.segmented(slot(host, "Transcript width", 6), { name = "UiModFormWidth", value = a.transcriptWidth or "", layoutOrder = 2,
				onChange = function(value) if enabled then a.transcriptWidth = value ~= "" and value or nil; emit() end end,
				options = { { value = "", label = "Unchanged" }, { value = "narrow", label = "Narrow" }, { value = "medium", label = "Medium" }, { value = "wide", label = "Wide" } } })
			local fonts = { { value = "", label = "Unchanged" } }
			for _, key in ipairs(document.enums.interfaceFont) do
				if theme.INTERFACE_FONTS[key] then fonts[#fonts + 1] = { value = key, label = theme.INTERFACE_FONTS[key].label } end
			end
			pick(slot(host, "Typeface", 7), "UiModFormFont", a.interfaceFont or "", fonts, 2, function(value) a.interfaceFont = value end)
		end

		local function total() local count = 0; for _, panel in ipairs(spec.panels) do count = count + #panel.widgets end; return count end
		local function ids()
			local panels, widgets = {}, {}
			for _, panel in ipairs(spec.panels) do panels[panel.id] = true; for _, widget in ipairs(panel.widgets) do widgets[widget.id] = true end end
			return panels, widgets
		end
		local function changed() emit(); build() end
		local function move(list, index, by)
			if list[index + by] then list[index], list[index + by] = list[index + by], list[index]; changed() end
		end
		local function widgetRow(host, panel, index, widget)
			local words = WIDGETS[widget.type]
			local row = P.column(host, { name = "UiModFormWidget_" .. widget.id, auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs,
				bg = theme.color.surfaceOverlay, radius = theme.radius.md, padding = theme.space.sm, layoutOrder = index + 2 })
			local head = P.row(row, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 1 })
			P.text(head, { text = words[1], role = "label", color = theme.color.textSecondary, auto = "Y", size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1 })
			P.iconButton(head, { name = "UiModFormMenu_" .. widget.id, icon = "ellipsis", diameter = theme.size.controlSmall, layoutOrder = 2, onClick = function(button)
				local options = {}
				if index > 1 then options[#options + 1] = { label = "Move up", value = "up" } end
				if index < #panel.widgets then options[#options + 1] = { label = "Move down", value = "down" } end
				options[#options + 1] = { label = "Remove", value = "remove", icon = "trash", tone = "bad" }
				overlay.menu({ target = button.instance, options = options, onSelect = function(value)
					if not enabled then return end
					if value == "remove" then table.remove(panel.widgets, index); changed()
					else move(panel.widgets, index, value == "up" and -1 or 1) end
				end })
			end })
			if widget.label ~= nil then input(row, "UiModFormLabel_" .. widget.id, widget.label, "Label", 100, 2, function(text) widget.label = text end) end
			if widget.type == "metric" then pick(row, "UiModFormSelector_" .. widget.id, widget.selector, named(METRICS, document.metrics), 3, function(value) widget.selector = value end)
			elseif widget.type == "progress" then pick(row, "UiModFormSelector_" .. widget.id, widget.selector, named(METRICS, document.progress), 3, function(value) widget.selector = value end)
			elseif widget.type == "action" then pick(row, "UiModFormAction_" .. widget.id, widget.action, named(ACTIONS, document.actions), 3, function(value) widget.action = value end)
			elseif widget.body ~= nil then
				input(row, "UiModFormBody_" .. widget.id, widget.body, widget.type == "prompt" and "The message to send" or "Text to show", document.limits.body, 3,
					function(text) widget.body = text end, { multiline = true })
			end
		end
		local function add(panel, kind)
			local _, used = ids()
			local widget = { id = unused(used, kind), type = kind }
			if kind == "text" then widget.body = "Write something here."
			elseif kind == "heading" then widget.label = "Heading"
			elseif kind == "metric" then widget.label, widget.selector = METRICS.players, "players"
			elseif kind == "progress" then widget.label, widget.selector = METRICS.goals, "goals"
			elseif kind == "action" then widget.label, widget.action = "Open Vault", "vault"
			else widget.label, widget.body = "Look around", "Describe this game in a few short points." end
			panel.widgets[#panel.widgets + 1] = widget
			changed()
		end
		local function pagesSection()
			local host = section("UiModFormPages", "Pages", 3)
			caption(host, "Your own pages in UI mods, built from live values and buttons. Up to " .. document.limits.panels .. " pages and "
				.. document.limits.widgets .. " items in total.", 1)
			for index, panel in ipairs(spec.panels) do
				local card = P.card(host, { name = "UiModFormPage_" .. panel.id, layoutOrder = index + 1, gap = theme.space.sm, padding = theme.space.md })
				local head = P.row(card, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.xs, layoutOrder = 1 })
				input(head, "UiModFormPageTitle_" .. panel.id, panel.title, "Page title", 100, 1, function(text) panel.title = text end,
					{ size = UDim2.new(0, 0, 0, math.max(theme.size.control, responsive.minTarget())), flex = "Fill" })
				P.button(head, { name = "UiModFormRemovePage_" .. panel.id, text = "Remove page", variant = "ghost", size = "sm", layoutOrder = 2, onClick = function()
					if enabled then table.remove(spec.panels, index); changed() end
				end })
				for position, widget in ipairs(panel.widgets) do widgetRow(card, panel, position, widget) end
				if total() < document.limits.widgets then
					P.button(card, { name = "UiModFormAdd_" .. panel.id, text = "Add item", variant = "secondary", size = "sm", trailing = "chevron", layoutOrder = 100, onClick = function(button)
						local options = {}
						for _, kind in ipairs({ "prompt", "metric", "progress", "action", "heading", "text" }) do
							options[#options + 1] = { value = kind, label = WIDGETS[kind][1], detail = WIDGETS[kind][2], icon = WIDGETS[kind][3] }
						end
						overlay.menu({ target = button.instance, width = theme.size.menuWide, options = options, onSelect = function(kind) if enabled then add(panel, kind) end end })
					end })
				end
			end
			if #spec.panels < document.limits.panels then
				P.button(host, { name = "UiModFormAddPage", text = "Add page", variant = "secondary", size = "sm", layoutOrder = 100, onClick = function()
					if not enabled then return end
					local used = ids()
					spec.panels[#spec.panels + 1] = { id = unused(used, "page"), title = "My page", description = "", widgets = {} }
					changed()
				end })
			end
		end
		local about
		build = function()
			local old = root:FindFirstChild("UiModFormPages"); if old then old:Destroy() end
			pagesSection()
		end
		-- Shows another definition. The fields already on screen belong to the old one.
		function handle.set(value)
			spec = util.deepCopy(value)
			spec.appearance, spec.panels = spec.appearance or {}, spec.panels or {}
			for _, child in ipairs(root:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			about = section("UiModFormAbout", "Name", 1)
			input(about, "UiModFormName", spec.name, "Name", 100, 1, function(text)
				-- A new mod is filed under its name until it is saved once.
				if props.rename then spec.id = props.rename(M.slug(text)) end
				spec.name = text
			end)
			input(about, "UiModFormDescription", spec.description, "What it is for (optional)", 300, 2, function(text) spec.description = text:gsub("[\r\n]+", " ") end)
			look(); build()
		end
		function handle.setEnabled(on) enabled = on ~= false end
		handle.set(props.spec)
		return handle
	end
	return M
end
