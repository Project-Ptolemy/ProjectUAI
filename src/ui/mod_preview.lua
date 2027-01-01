-- The same declarative panels serve inert reviews and the active mod workspace.
-- Source reviews compile only; script execution belongs to the application controller.
return function(env)
	local util = env.require("runtime/util")
	local document = env.require("runtime/ui_mod_document")
	local mods = env.require("runtime/ui_mods")
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local C = env.require("ui/controls")
	local M = {}
	local appearanceOrder = { "theme", "accent", "density", "fontScale", "interfaceFont", "codeFont", "codeTheme", "transcriptWidth" }
	local function label(parent, name, text, order, role, color)
		return P.text(parent, { name = name, text = text or "", role = role or "small", color = color,
			wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
	end
	-- The colours a mod asks for, as a small tile: its page with its accent on it.
	function M.swatch(parent, spec, props)
		local look = spec and spec.appearance or {}
		local accent, ground = theme.swatch(look)
		local size = props and props.size or theme.size.control
		local tile = P.frame(parent, { name = "UiModSwatch", size = UDim2.fromOffset(size, size), bg = ground,
			radius = theme.radius.md, layoutOrder = props and props.layoutOrder })
		P.stroke(tile, theme.color.border)
		if spec and spec.kind == "script" then
			local glyph = P.frame(tile, { size = UDim2.fromOffset(theme.size.icon, theme.size.icon), anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5) })
			env.require("ui/icons").draw("code", glyph, theme.size.icon, theme.color.textSecondary)
			return tile
		end
		local inset = math.floor(size / 4)
		for index, share in ipairs({ 1, 0.6 }) do
			P.frame(tile, { size = UDim2.fromOffset(math.floor((size - inset * 2) * share), theme.size.track), bg = index == 1 and accent or theme.color.textTertiary,
				radius = theme.radius.pill, anchor = Vector2.new(0, 0.5), position = UDim2.fromOffset(inset, math.floor(size * (index == 1 and 0.4 or 0.62))) })
		end
		return tile
	end
	local function owned(parent, name, props)
		local root = P.column(parent, { name = name, auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.sm, layoutOrder = props and props.layoutOrder })
		local handle = { root = root, alive = true }
		root.Destroying:Connect(function() handle.alive = false end)
		function handle.destroy()
			if not handle.alive then return end
			handle.alive = false; root:Destroy()
		end
		return handle
	end
	local function metricText(value)
		if type(value) == "number" then
			if value ~= value or math.abs(value) > 9007199254740991 then return "Unavailable" end
			return util.formatNumber(value)
		end
		if type(value) ~= "string" or not util.validUtf8(value) then return "Unavailable" end
		return util.ellipsis(util.sanitise(value), 160)
	end
	function M.renderVisual(parent, spec, props)
		props = props or {}
		local handle = owned(parent, "UiModPanels", props)
		local clean, why = document.validate(spec)
		if not clean or clean.kind ~= "visual" then
			label(handle.root, "UiModPanelsError", why or "This mod does not declare visual panels.", 1, "small", theme.color.warn)
			function handle.refresh() end
			return handle
		end
		handle.spec, handle.panels = clean, {}
		local metrics, bars, preview = {}, {}, props.preview == true
		for order, panel in ipairs(clean.panels) do
			if not props.panelId or props.panelId == panel.id then
				local card = P.card(handle.root, { name = "UiModPanel_" .. panel.id, layoutOrder = order,
					gap = theme.space.sm, padding = theme.space.md })
				handle.panels[panel.id] = card
				label(card, "UiModPanelTitle_" .. panel.id, panel.title, 1, "bodyStrong")
				if panel.description ~= "" then label(card, "UiModPanelDescription_" .. panel.id, panel.description, 2, "caption", theme.color.textSecondary) end
				-- Readouts and buttons that follow each other share a line; everything else has its own.
				local group, groupKind, inGroup
				local function grouped(kind, order)
					if groupKind ~= kind then
						group = P.row(card, { name = kind == "metric" and "UiModMetrics" or "UiModActions", auto = "Y", wrap = true,
							size = UDim2.new(1, 0, 0, 0), gap = kind == "metric" and theme.space.sm or theme.space.xs, alignY = "Top", layoutOrder = order })
						groupKind, inGroup = kind, 0
					end
					inGroup = inGroup + 1
					return group, inGroup
				end
				local function neighbours(index)
					local count = 1
					for step = -1, 1, 2 do
						local at = index + step
						while panel.widgets[at] and panel.widgets[at].type == "metric" do count, at = count + 1, at + step end
					end
					return count
				end
				-- One filled button per page: the first message it offers to send.
				local lead
				for index, widget in ipairs(panel.widgets) do if widget.type == "prompt" then lead = index; break end end
				for index, widget in ipairs(panel.widgets) do
					local itemOrder = index + 2
					if widget.type == "metric" then
						local line, place = grouped("metric", itemOrder)
						local columns = math.min(neighbours(index), 3)
						local tile = P.column(line, { name = "UiModMetric_" .. widget.id, auto = "Y", gap = theme.space.hair,
							size = UDim2.new(1 / columns, -math.ceil(theme.space.sm * (columns - 1) / columns), 0, 0),
							bg = theme.color.surfaceOverlay, radius = theme.radius.md, padding = theme.space.sm, layoutOrder = place })
						label(tile, "UiModMetricLabel_" .. widget.id, widget.label, 1, "caption", theme.color.textSecondary)
						local value = label(tile, "UiModMetricValue_" .. widget.id,
							preview and "Live value" or "Unavailable", 2, "bodyStrong")
						metrics[#metrics + 1] = { selector = widget.selector, label = value }
					elseif widget.type == "action" or widget.type == "prompt" then
						local line, place = grouped("action", itemOrder)
						local act = widget.type == "action" and props.navigate or props.send
						local value = widget.type == "action" and widget.action or widget.body
						P.button(line, { name = "UiModAction_" .. widget.id, text = widget.label,
							variant = index == lead and "primary" or "secondary", size = "sm", layoutOrder = place,
							enabled = not preview and type(act) == "function",
							onClick = function() if handle.alive and not preview and type(act) == "function" then act(value) end end })
					else
						groupKind = nil
						if widget.type == "text" then label(card, "UiModText_" .. widget.id, widget.body, itemOrder)
						elseif widget.type == "heading" then label(card, "UiModHeading_" .. widget.id, widget.label, itemOrder, "label", theme.color.textSecondary)
						elseif widget.type == "progress" then
							local holder = P.column(card, { name = "UiModProgress_" .. widget.id, auto = "Y", size = UDim2.new(1, 0, 0, 0),
								gap = theme.space.xs, layoutOrder = itemOrder })
							local head = P.row(holder, { auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.sm, layoutOrder = 1 })
							P.text(head, { text = widget.label, role = "small", auto = "Y", wrap = true, size = UDim2.new(0, 0, 0, 0), flex = "Fill", layoutOrder = 1 })
							local value = P.text(head, { name = "UiModProgressValue_" .. widget.id, text = preview and "Live" or "", role = "caption",
								color = theme.color.textSecondary, auto = "X", layoutOrder = 2 })
							local bar = C.progress(holder, { value = preview and 0.6 or 0 })
							bar.instance.LayoutOrder = 2
							bars[#bars + 1] = { selector = widget.selector, label = value, bar = bar }
						end
					end
				end
			end
		end
		function handle.refresh()
			if not handle.alive or preview then return end
			for _, item in ipairs(metrics) do
				local ok, value = false, nil
				if type(props.metric) == "function" then ok, value = pcall(props.metric, item.selector) end
				item.label.Text = ok and metricText(value) or "Unavailable"
			end
			for _, item in ipairs(bars) do
				local ok, share, words = false, nil, nil
				if type(props.metric) == "function" then ok, share, words = pcall(function()
					return props.metric(item.selector .. "_fraction"), props.metric(item.selector)
				end) end
				share = ok and type(share) == "number" and share == share and math.max(0, math.min(share, 1)) or 0
				item.bar.set(share)
				-- The bar already says how full it is, so the words stay to one short fact.
				item.label.Text = ok and item.selector == "goals" and metricText(words) or string.format("%d%%", math.floor(share * 100 + 0.5))
			end
		end
		handle.refresh()
		return handle
	end
	function M.render(parent, record, props)
		props = props or {}
		local handle = owned(parent, "UiModPreview", props)
		handle.reviewComplete = false
		local clean, why = document.validate(type(record) == "table" and (record.spec or record) or nil)
		if not clean then
			handle.reviewReason = why or "This mod definition could not be displayed."
			label(handle.root, "UiModPreviewError", tostring(why), 1, "small", theme.color.warn)
			return handle
		end
		handle.reviewComplete = true
		handle.spec = clean
		local savedVersion = record.spec and record.version
		label(handle.root, "UiModPreviewIdentity", clean.name .. " / " .. clean.id
			.. (savedVersion and (" / saved version " .. tostring(savedVersion)) or " / draft"), 1, "bodyStrong")
		if clean.description ~= "" then label(handle.root, "UiModPreviewDescription", clean.description, 2) end
		local sources = { "Source: " .. tostring(props.sourceLabel or "Portable UI mod definition") }
		if clean.author then sources[#sources + 1] = "Author: " .. clean.author end
		for _, source in ipairs(clean.sources) do sources[#sources + 1] = source.label .. (source.url and (" / " .. source.url) or "") end
		label(handle.root, "UiModPreviewSources", table.concat(sources, "\n"), 3, "caption", theme.color.textSecondary)
		if clean.kind == "script" then
			label(handle.root, "UiModPreviewScope", "This Lua source runs with the executor's permissions. It receives the full client environment and an owned scope, and can access the game, client, files and network. Disable releases registered resources and supplied cleanup; external changes and native work may remain.", 4)
			local called, compiled, reason, diagnostic = pcall(mods.checkScript, clean)
			local check = type(diagnostic) == "table" and util.copy(diagnostic) or { compilerAvailable = false, executed = false }
			check.ok = called and compiled == true
			check.error = reason or check.error or (not called and "The compile check stopped unexpectedly." or nil)
			handle.check = check
			local result = check.ok and "Compile check passed. Source has not run."
				or (check.compilerAvailable == false and "Compile check unavailable: " or "Compile check failed: ") .. tostring(check.error or "Unknown compiler result")
			label(handle.root, "UiModCompileResult", result, 5, "caption", check.ok and theme.color.textSecondary or theme.color.warn)
			local sourceLabel = label(handle.root, "UiModSourceLabel", "Complete Lua source / " .. tostring(#clean.source) .. " bytes", 6, "label")
			handle.source = P.field(handle.root, { name = "UiModPreviewSource", text = clean.source, multiline = true,
				height = theme.size.controlLarge * 6, role = "mono", syntax = false, readOnly = true, layoutOrder = 7 })
			local retained, shown = pcall(handle.source.get)
			handle.reviewComplete = retained and shown == clean.source
			if not handle.reviewComplete then
				handle.reviewReason = "This host changed or shortened the displayed source. Export the complete Lua source for inspection; Apply uses the exact saved revision."
				sourceLabel.Text = "Lua source / " .. tostring(#clean.source) .. " original bytes / incomplete native display"
				label(handle.root, "UiModReviewIncomplete", handle.reviewReason, 9, "caption", theme.color.warn)
			end
			P.button(handle.root, { name = "UiModSelectSource", text = "Select source", variant = "ghost", size = "sm",
				layoutOrder = 8, onClick = function() if handle.alive then handle.source.selectAll() end end })
		else
			label(handle.root, "UiModPreviewScope", "Preview only. Appearance preferences apply inside Project UAI. Panel actions open the named client pages after Apply.", 4, "caption", theme.color.textSecondary)
			local appearance = {}
			for _, key in ipairs(appearanceOrder) do if clean.appearance[key] ~= nil then appearance[#appearance + 1] = key .. ": " .. tostring(clean.appearance[key]) end end
			label(handle.root, "UiModPreviewAppearance", #appearance > 0 and ("Requested appearance\n" .. table.concat(appearance, "\n")) or "No appearance overrides.", 5, "caption", theme.color.textSecondary)
			handle.visual = M.renderVisual(handle.root, clean, { preview = true, layoutOrder = 6 })
		end
		return handle
	end
	return M
end
