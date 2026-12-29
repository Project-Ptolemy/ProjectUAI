-- "Report a problem": the diagnostic report, the invite, and where to put them.
--
-- The report is a snapshot from when the window opened, so what is previewed is what
-- is copied. Nothing is uploaded: the person pastes it in Discord themselves.
return function(env)
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")
	local community = env.require("runtime/community")
	local clipboard = env.require("runtime/clipboard")
	local support = env.require("runtime/support")
	local reports = env.require("runtime/problem_report")
	local bundles = env.require("runtime/support_bundle")
	local util = env.require("runtime/util")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local P = env.require("ui/primitives")
	local M = {}
	local current
	local PREVIEW = 8000
	-- Two failures this close together are a problem, not a hiccup.
	local WINDOW, PAUSE = 10 * 60 * 1000, 12 * 60 * 60 * 1000

	-- opts.problem: the error the person was looking at, when there is one.
	function M.open(opts)
		opts = opts or {}
		if current and not current.closed then current.close() end
		local built, bundle = pcall(bundles.build, { problem = opts.problem })
		if not built then
			env.require("runtime/log").warn("report", "could not build the diagnostic report", bundle)
			return env.require("ui/community").open()
		end
		local modal
		modal = overlay.modal({ title = "Report a problem",
			description = "Post this on our Discord and we can find out what went wrong.",
			width = theme.size.modalWide, scroll = true, pinFooter = true, onClose = function() if current == modal then current = nil end end })
		if not modal then return nil end
		current = modal
		local clean = bundles.scrubber()
		local function line(parent, name, text, order, role, color)
			return P.text(parent, { name = name, text = text, role = role or "small", color = color or theme.color.textSecondary,
				wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
		end

		line(modal.content, "ReportQuestion", "What were you doing when it happened?", 1, "label", theme.color.text)
		local details, preview
		local function report()
			local words = util.trim(details and details.get() or "")
			bundle.details = words ~= "" and clean(words) or nil
			return reports.text(nil, bundle)
		end
		local function showPreview()
			local text = report()
			preview.set(#text > PREVIEW and util.truncate(text, PREVIEW, "the copy has everything") or text)
		end
		details = P.field(modal.content, { name = "ReportDetails", multiline = true, role = "small", height = theme.size.control * 2,
			placeholder = "Example: the reply stopped halfway.", layoutOrder = 2 })
		details.instance.FocusLost:Connect(function() if not modal.closed then showPreview() end end)

		local steps = P.card(modal.content, { name = "ReportSteps", padding = theme.space.md, gap = theme.space.xs, layoutOrder = 3 })
		line(steps, "ReportStep", "1. Copy the report.", 1)
		line(steps, "ReportStep", "2. Join our Discord:", 2)
		local invite = P.field(steps, { name = "ReportInvite", text = support.invite, readOnly = true, role = "small", layoutOrder = 3 })
		line(steps, "ReportStep", "3. Paste the report there. If it is too long, post the short version or attach the saved file.", 4)

		local feedback = line(modal.content, "ReportFeedback", "", -1, "small", theme.color.text)
		feedback.Visible = false
		local function say(text)
			if modal.closed then return end
			feedback.Text, feedback.Visible = text, true
			modal.scroll.instance.CanvasPosition = Vector2.new(0, 0)
		end
		env.require("ui/report_guide").add(modal.content, { layoutOrder = 0, say = say })
		local function copy(text, done)
			local ok = clipboard.write(text)
			if ok then say(done) else say("Could not copy. Select the text below, or save the report as a file.") end
			return ok
		end

		line(modal.content, "ReportPrivacy", "Left out: API keys, your Roblox name, chat messages, scripts and files. Included: versions, executor, game, "
			.. "providers, settings, tool names, and error text from tools and providers. Read it before you post.", 5, "caption")
		preview = P.field(modal.content, { name = "ReportPreview", text = "", multiline = true, readOnly = true, role = "monoSmall",
			height = theme.size.control * 5, layoutOrder = 6 })
		showPreview()

		P.button(modal.footer, { name = "ReportSave", text = "Save file", variant = "ghost", size = "sm", layoutOrder = 1,
			onClick = function()
				report()
				local result, why = reports.save(nil, bundle)
				say(result and ("Saved to " .. result.path .. " in your executor's UAI folder.") or "Could not save: " .. tostring(why))
			end })
		P.button(modal.footer, { name = "ReportCopyShort", text = "Copy short", variant = "ghost", size = "sm", layoutOrder = 2,
			onClick = function()
				report()
				copy(reports.short(nil, bundle), "Short version copied. It fits in one Discord message.")
			end })
		P.button(modal.footer, { name = "ReportCopyInvite", text = "Copy invite", variant = "secondary", size = "sm", layoutOrder = 3,
			onClick = function()
				if copy(support.invite, "Invite copied. Open it in your browser or Discord, then come back for the report.") then community.rest("discord")
				else invite.selectAll() end
			end })
		P.button(modal.footer, { name = "ReportCopy", text = "Copy report", variant = "primary", size = "sm", layoutOrder = 4,
			onClick = function() copy(report(), "Report copied. Now paste it in our Discord.") end })
		return modal
	end

	-- Offers a report when replies keep failing. At most once per run and twice a day,
	-- and never for a refusal that a report cannot help with.
	function M.watch(app)
		local sessions = env.require("agent/session")
		local failures, offered = {}, false
		return sessions.anyEvent:connect(function(session, event)
			if offered or not session or session.headless or event.kind ~= "error" or event.fatal == false then return end
			if support.opencodeFreeRefusal(event.message) then return end
			local now = clock.ms()
			failures[#failures + 1] = now
			while failures[1] and now - failures[1] > WINDOW do table.remove(failures, 1) end
			if #failures < 2 or config.get("ui.notifications", true) == false then return end
			local last = tonumber(config.get("ui.reportPrompt.lastShown", 0)) or 0
			if last <= now and now - last < PAUSE then return end
			if not app.window or not app.window.visible then return end
			offered = true
			config.set("ui.reportPrompt.lastShown", now, { quiet = true })
			local problem = event.message
			overlay.toast("Send us a report on Discord and we can help fix it.", "info", 12, {
				title = "Still not working?", actionText = "Create report",
				onActivate = function() M.open({ problem = problem }) end })
		end)
	end

	return M
end
