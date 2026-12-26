-- Project information, reached explicitly from the player's existing menu.
return function(env)
	local caps = env.require("runtime/caps")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local overlay = env.require("ui/overlay")
	local P = env.require("ui/primitives")
	local R = env.require("ui/settingsrows")
	local M = {}
	local REPOSITORY = "https://github.com/Project-Ptolemy/ProjectUAI"
	local current

	function M.open()
		if current and not current.closed then return current end
		local modal = overlay.modal({ title = "Project UAI",
			description = "An open-source AI agent for Roblox. Explore your game, build scripts, and work with your own models and tools.",
			width = theme.size.modalWide, onClose = function() current = nil end })
		if not modal then return nil end
		current = modal
		local support = R.section(modal.content, { name = "ProjectSupport", flat = true, layoutOrder = 1 })
		R.paragraph(support, "Browse the source, follow development or report an issue on GitHub. A star helps others find the project.",
			{ role = "small", color = theme.color.textSecondary, layoutOrder = 1 })
		local link = P.field(support, { name = "ProjectRepository", text = REPOSITORY,
			role = "small", multiline = true,
			height = math.max(responsive.minTarget(), theme.text.small.height * 2 + theme.space.sm * 2), layoutOrder = 2 })
		link.instance.TextEditable = false
		local status = R.paragraph(support, "",
			{ name = "ProjectLinkStatus", color = theme.color.textSecondary, layoutOrder = 3 })
		status.Visible = false
		status:GetPropertyChangedSignal("Text"):Connect(function() status.Visible = status.Text ~= "" end)
		local function copyLink()
			local ok, result = false, nil
			if caps.fn.clipboard then ok, result = pcall(caps.fn.clipboard, REPOSITORY) end
			if ok and result ~= false then
				status.Text = "Repository link copied. Paste it into your browser to visit GitHub."
			else
				status.Text = "Select and copy the repository link above, then open it in your browser."
			end
		end
		P.button(support, { name = "ProjectGitHub", text = "Star us on GitHub", variant = "primary",
			size = not responsive.isMobile() and "sm" or nil, fill = responsive.isMobile(), layoutOrder = 4,
			onClick = function()
				-- Roblox hosts may deny browser access. Keep a usable link in that case.
				local ok, result = pcall(function() return env.guisvc:OpenBrowserWindow(REPOSITORY) end)
				if ok and result ~= false then
					status.Text = "Browser open requested. Choose Star on the repository page to support ProjectUAI."
				else
					copyLink()
				end
			end })
		P.button(modal.footer, { name = "ProjectCopy", text = "Copy link", variant = "secondary", size = "sm", layoutOrder = 2, onClick = copyLink })
		P.button(modal.footer, { name = "ProjectClose", text = "Close", variant = "ghost", size = "sm", layoutOrder = 1,
			onClick = function() modal.close() end })
		return modal
	end

	return M
end
