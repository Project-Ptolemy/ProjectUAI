-- The first question of a new start: which language the interface should use. Everyone
-- answers it once, before the password setup. Settings changes the answer later.
return function(env)
	local config = env.require("runtime/config")
	local language = env.require("ui/language")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local overlay = env.require("ui/overlay")
	local icons = env.require("ui/icons")
	local P = env.require("ui/primitives")
	local M = {}
	local opened

	function M.needed() return config.get("ui.languageAsked", false) ~= true end

	-- props.onChoose runs once, after the choice is saved and this has closed.
	function M.open(props)
		if opened and not opened.closed then return opened end
		local modal = overlay.modal({ title = "Choose your language", dismissable = false, bare = true, width = theme.size.modalWide })
		if not modal then return end
		opened = modal
		modal.card.Name = "LanguagePicker"
		local room = not responsive.isPhoneLandscape()
		local intro = P.column(modal.content, { name = "LanguageIntro", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.sm, alignX = "Center", padding = { bottom = theme.space.sm }, layoutOrder = 1 })
		if room then
			icons.brand(P.frame(intro, { name = "LanguageBrand", layoutOrder = 0,
				size = UDim2.fromOffset(theme.size.controlLarge, theme.size.controlLarge) }), theme.size.controlLarge)
		end
		P.text(intro, { name = "LanguageHeading", text = "Choose your language", role = room and "display" or "heading",
			align = "Center", auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
		P.text(intro, { name = "LanguageHint", text = "You can change it later in Settings.", role = "small", align = "Center",
			color = theme.color.textSecondary, auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })

		local chosen = false
		local function choose(id)
			if chosen then return end
			chosen = true
			config.set("ui.languageAsked", true)
			config.set("ui.language", id)
			if opened == modal then opened = nil end
			modal.close(true)
			if props and props.onChoose then props.onChoose() end
		end
		-- The current language, which is Roblox's own on a first start, leads the list.
		local current, options = language.current(), {}
		for _, option in ipairs(language.options()) do
			if option.value ~= "auto" then table.insert(options, option.value == current and 1 or #options + 1, option) end
		end
		local list = P.column(modal.content, { name = "LanguageList", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.xs, layoutOrder = 2 })
		local height = math.max(theme.size.control, responsive.minTarget())
		local row
		for index, option in ipairs(options) do
			-- The suggestion has a line to itself; the others share one between two.
			if index <= 2 or index % 2 == 0 then
				row = P.row(list, { name = "LanguageRow", size = UDim2.new(1, 0, 0, height), gap = theme.space.xs, layoutOrder = index })
			end
			local cell = P.frame(row, { name = "LanguageCell", size = UDim2.new(0, 0, 1, 0), flex = "Fill", layoutOrder = index })
			P.button(cell, { name = "Language_" .. option.value, text = option.label, raw = true, fill = true,
				variant = index == 1 and "primary" or "secondary", onClick = function() choose(option.value) end })
			if index == #options and index % 2 == 0 and index > 1 then
				P.frame(row, { name = "LanguageCell", size = UDim2.new(0, 0, 1, 0), flex = "Fill", layoutOrder = index + 1 })
			end
		end
		modal.relayout()
		return modal
	end
	return M
end
