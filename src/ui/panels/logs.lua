-- Logs panel: the request history and the application log.
--
-- Two views over the same question -- what did this thing just do -- kept separate
-- because they answer different halves of it. Requests explain a provider failure;
-- the log explains everything else.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local caps = env.require("runtime/caps")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local page = env.require("ui/panels/page")
	local overlay = env.require("ui/overlay")
	local http = env.require("net/http")
	local log = env.require("runtime/log")
	local deadlineHelp = env.require("ui/deadline_help")
	local search = env.require("runtime/search")
	local textUtil = env.require("runtime/code_text")

	local M = {}

	local LEVEL_TONE = { debug = "neutral", info = "neutral", warn = "warn", error = "bad" }
	local DETAIL_LIMIT = 65536
	local PREVIEW_LIMIT = 480

	local function safe(value, limit)
		if value == nil then return "Not recorded" end
		local kind = type(value)
		if kind ~= "string" and kind ~= "number" and kind ~= "boolean" then return "Not recorded" end
		local text = log.redact(tostring(value))
		limit = limit or 2048
		if #text > limit then return util.truncate(text, limit) .. "\n[Remaining text omitted from this detail view.]" end
		return text
	end

	-- The list is a scan of events; selected details retain the complete snapshot.
	-- Bound both bytes and lines so one stack trace cannot bury the next event.
	local function preview(value)
		local text = safe(value, DETAIL_LIMIT)
		local limit, start = math.min(#text, PREVIEW_LIMIT), 1
		for line = 1, 4 do
			local newline = text:find("\n", start, true)
			if not newline then break end
			if line == 4 then limit = math.min(limit, newline - 1) end
			start = newline + 1
		end
		if limit < #text then return textUtil.slice(text, 1, limit + 1) .. "\nOpen details for more." end
		return text
	end

	local function safeUrl(value)
		local text = tostring(value or "")
		text = text:gsub("(https?://)[^/@]+@", "%1[redacted]@")
		text = text:gsub("([?&])([^=&#]+)=([^&#]*)", function(prefix, key, content)
			local decoded = key:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end):lower()
			if decoded:find("key", 1, true) or decoded:find("token", 1, true) or decoded:find("secret", 1, true)
				or decoded:find("password", 1, true) or decoded:find("credential", 1, true)
				or decoded:find("signature", 1, true) or decoded == "auth" or decoded == "authorization" or decoded == "sig" then
				content = "[redacted]"
			end
			return prefix .. key .. "=" .. content
		end)
		return safe(text, 8192)
	end

	-- A dialog owns only selected, sanitized fields. Transport response snippets,
	-- headers and request bodies never enter its snapshot or clipboard export.
	local function requestDetails(entry)
		local status = tonumber(entry.status) or 0
		local ms, bytes = tonumber(entry.ms), tonumber(entry.bytes)
		local fields = {
			{ "Time", safe(entry.stamp) }, { "Method", safe(entry.method) }, { "URL", safeUrl(entry.url) },
			{ "HTTP status", status > 0 and tostring(status) or "No HTTP response" },
			{ "Duration", ms and (util.formatDuration(ms) .. " (" .. tostring(ms) .. " ms)") or "Not recorded" },
			{ "Response size", bytes and (util.formatNumber(bytes) .. " bytes") or "Not recorded" },
			{ "Transport", safe(entry.via) }, { "Tag", safe(entry.tag) }, { "Identity", safe(entry.identity) },
		}
		local agent = "Not recorded"
		if entry.uaSent == true then agent = "Sent"
		elseif entry.uaSent == false then agent = entry.identity == "none" and "Not requested" or "Not sent" end
		fields[#fields + 1] = { "User-Agent", agent }
		local dropped = {}
		if type(entry.droppedHeaders) == "table" then
			for index = 1, math.min(32, #entry.droppedHeaders) do dropped[#dropped + 1] = safe(entry.droppedHeaders[index], 128) end
			if #entry.droppedHeaders > 32 then dropped[#dropped + 1] = "Additional names omitted" end
		end
		fields[#fields + 1] = { "Dropped headers", #dropped > 0 and table.concat(dropped, ", ") or "Not recorded" }
		for _, field in ipairs({ { "Attempt", "attempt" }, { "Server", "server" }, { "Trace ID", "trace" }, { "Mitigation", "mitigated" } }) do
			fields[#fields + 1] = { field[1], safe(entry[field[2]]) }
		end
		fields[#fields + 1] = { "Transport error", entry.error and safe(entry.error, DETAIL_LIMIT) or "No transport error recorded" }
		return fields
	end

	local function logDetails(entry)
		return {
			{ "Time", safe(entry.stamp) }, { "Level", safe(entry.level) }, { "Source", safe(entry.source) },
			{ "Message", safe(entry.message, DETAIL_LIMIT) },
			{ "Detail", entry.detail ~= nil and safe(entry.detail, DETAIL_LIMIT) or "No additional detail recorded" },
		}
	end

	-- Copy the same request evidence this panel shows, without including bodies or
	-- credentials from transport records. The application log has a separate export.
	local function requestExport()
		local lines = {}
		for index = #http.history, 1, -1 do
			local entry = http.history[index]
			lines[#lines + 1] = string.format("%s %s %s -> %s (%s)",
				tostring(entry.stamp or ""), tostring(entry.method or "GET"), safeUrl(entry.url),
				tostring(entry.status or 0), util.formatDuration(entry.ms or 0))
			local details = { tostring(entry.tag or "http"), tostring(entry.via or "unknown"),
				util.formatNumber(entry.bytes or 0) .. " bytes",
				"identity: " .. tostring(entry.identity or "none") }
			if entry.identity ~= "none" then
				details[#details + 1] = entry.uaSent and "user-agent sent" or "user-agent dropped"
			end
			if entry.attempt then details[#details + 1] = "attempt " .. tostring(entry.attempt) end
			if entry.server then details[#details + 1] = "server " .. tostring(entry.server) end
			if entry.trace then details[#details + 1] = "trace " .. tostring(entry.trace) end
			if entry.mitigated then details[#details + 1] = "mitigated " .. tostring(entry.mitigated) end
			lines[#lines + 1] = "  " .. table.concat(details, " | ")
			if entry.error then lines[#lines + 1] = "  " .. tostring(entry.error) end
		end
		return log.redact(table.concat(lines, "\n"))
	end

	function M.new(parent)
		local panel = { view = "requests" }
		local filter, problemsOnly = "", false
		local function inspect(entry, kind)
			if panel.detail and not panel.detail.closed then panel.detail.close() end
			local fields = kind == "requests" and requestDetails(entry) or logDetails(entry)
			local title = kind == "requests" and "Request details" or "Log details"
			local dialog
			dialog = overlay.modal({ title = title, width = theme.size.modalWide,
				onClose = function() if panel.detail == dialog then panel.detail = nil end end })
			if not dialog then return end
			panel.detail = dialog
			dialog.card.Name = kind == "requests" and "RequestDetails" or "LogDetails"
			local deadline = kind == "requests" and deadlineHelp.matches(entry.error)
				or kind ~= "requests" and (entry.level == "warn" or entry.level == "error")
					and (deadlineHelp.matches(entry.message) or deadlineHelp.matches(entry.detail))
			if deadline then deadlineHelp.new(dialog.content, 0) end
			local lines = { title }
			for index, field in ipairs(fields) do
				lines[#lines + 1] = field[1] .. ": " .. field[2]
				local row = P.column(dialog.content, { name = "DetailField" .. tostring(index), size = UDim2.new(1, 0, 0, 0),
					auto = "Y", gap = theme.space.xxs, layoutOrder = index })
				P.text(row, { name = "FieldName", text = field[1], role = "label", color = theme.color.textTertiary,
					size = UDim2.new(1, 0, 0, 0), auto = "Y", layoutOrder = 1 })
				P.text(row, { name = "FieldValue", text = field[2], role = "monoSmall", wrap = true,
					size = UDim2.new(1, 0, 0, 0), auto = "Y", layoutOrder = 2 })
			end
			local exported = table.concat(lines, "\n\n")
			if caps.clipboard then
				P.button(dialog.footer, { name = "CopyDetail", text = "Copy details", variant = "secondary", size = "sm", layoutOrder = 1,
					onClick = function(button)
						local ok, copied = pcall(caps.fn.clipboard, exported)
						ok = ok and copied ~= false
						button.setText(ok and "Copied" or "Retry")
						if not ok then overlay.toast("Could not copy details", "bad", 3) end
						clock.delay(2, function() if not dialog.closed then button.setText("Copy details") end end)
					end })
			end
			local failed = kind == "requests" and (entry.error or (tonumber(entry.status) or 0) >= 400) or kind ~= "requests" and entry.level == "error"
			if failed then
				P.button(dialog.footer, { name = "ReportEntry", text = "Report this problem", variant = "primary", size = "sm", layoutOrder = 3,
					onClick = function()
						local problem = kind == "requests" and (entry.error or "HTTP " .. tostring(entry.status)) or entry.message
						dialog.close()
						env.require("ui/report").open({ problem = problem })
					end })
			end
			P.button(dialog.footer, { name = "CloseDetails", text = "Close", variant = "ghost", size = "sm", layoutOrder = 2,
				onClick = function() dialog.close() end })
		end

		local column = P.column(parent, {
			name = "LogsPanel",
			size = UDim2.new(1, 0, 1, 0),
			gap = 0,
		})

		local head = P.column(column, {
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.md,
			padding = { x = page.padding(), top = page.padding(), bottom = theme.space.sm },
			layoutOrder = 1,
		})

		local scroll
		local function render() end

		page.header(head, { caption = "Requests and application events from this session. Select one for its details.", layoutOrder = 1 })
		C.segmented(head, {
			layoutOrder = 2,
			options = {
				{ value = "requests", label = "Requests" },
				{ value = "log", label = "Log" },
			},
			value = panel.view,
			onChange = function(value)
				panel.view = value
				render()
				scroll.instance.CanvasPosition = Vector2.new(0, 0)
			end,
		})

		P.field(head, { name = "DiagnosticsSearch", placeholder = "Search host, status, tool or message", layoutOrder = 3,
			onChange = function(value)
				filter = util.trim(value); render()
				if scroll then scroll.instance.CanvasPosition = Vector2.new(0, 0) end
			end })
		local actions = P.row(head, { size = UDim2.new(1, 0, 0, 0), auto = "Y", wrap = true, gap = theme.space.xs, layoutOrder = 4 })
		local countLabel = P.text(actions, {
			text = "",
			role = "caption",
			color = theme.color.textTertiary,
			layoutOrder = 1,
		})
		countLabel.Size = UDim2.fromOffset(0, theme.text.caption.height + theme.space.hair)
		countLabel.AutomaticSize = Enum.AutomaticSize.X
		-- A growing spacer rather than a hardcoded reserve on the label: the buttons
		-- are auto-width and grow with the text scale, so any fixed number is either
		-- short of the right edge or overlapping them.
		P.spacer(actions, { grow = true, size = UDim2.new(0, 0, 0, 1), layoutOrder = 2 })

		local problemsButton
		problemsButton = P.button(actions, { name = "ProblemsOnly", text = "Problems only", variant = "ghost", size = "sm", layoutOrder = 3,
			onClick = function()
				problemsOnly = not problemsOnly
				problemsButton.setVariant(problemsOnly and "primary" or "ghost")
				render()
				scroll.instance.CanvasPosition = Vector2.new(0, 0)
			end })
		problemsButton.instance.LayoutOrder = 3
		local reportButton = P.button(actions, { name = "ReportProblem", text = "Report a problem", variant = "secondary", size = "sm", layoutOrder = 3,
			onClick = function() env.require("ui/report").open() end })
		reportButton.instance.LayoutOrder = 4
		if caps.clipboard then
			local copy = P.button(actions, {
				name = "CopyDiagnostics",
				text = "Copy",
				variant = "ghost",
				size = "sm",
				layoutOrder = 3,
				onClick = function(button)
					local exported = panel.view == "requests" and requestExport() or log.export()
					local ok, copied = pcall(caps.fn.clipboard, exported)
					ok = ok and copied ~= false
					button.setText(ok and "Copied" or "Retry")
					if not ok then overlay.toast("Could not copy diagnostics", "bad", 3) end
					clock.delay(2, function()
						if button.instance.Parent then button.setText("Copy") end
					end)
				end,
			})
			copy.instance.LayoutOrder = 5
		end
		local clear = P.button(actions, {
			name = "ClearDiagnostics",
			text = "Clear",
			variant = "ghost",
			size = "sm",
			layoutOrder = 4,
			onClick = function()
				if panel.view == "requests" then http.clearHistory() else log.clear() end
				render()
			end,
		})
		clear.instance.LayoutOrder = 6

		local listHolder = P.frame(column, { name = "LogListHolder", size = UDim2.new(1, 0, 0, 0),
			flex = "Fill", layoutOrder = 2 })
		scroll = P.scroll(listHolder, {
			name = "LogList",
			size = UDim2.new(1, 0, 1, 0),
			gap = theme.space.sm,
			padding = { x = page.padding(), bottom = page.padding() },
			layoutOrder = 2,
		})

		local function requestRow(host, entry, order)
			local tone = "good"
			if entry.error then
				tone = "bad"
			elseif entry.status >= 400 then
				tone = entry.status == 429 and "warn" or "bad"
			elseif entry.status == 0 then
				tone = "warn"
			end

			local item = P.rowButton(host, {
				name = "RequestEntry", vertical = true, auto = "Y", size = UDim2.new(1, 0, 0, 0),
				radius = theme.radius.md,
				layoutOrder = order,
				gap = theme.space.xxs,
				padding = theme.space.md,
				onClick = function() inspect(entry, "requests") end,
			})
			local card = item.row
			local top = P.row(card, { name = "RequestSummary", size = UDim2.new(1, 0, 0, 0),
				auto = "Y", gap = theme.space.xs, layoutOrder = 1 })
			P.statusDot(top, { color = theme.toneColor(tone), diameter = theme.size.dot, layoutOrder = 1 })
			local title = P.text(top, {
				name = "RequestTitle",
				text = string.format("%s %s", entry.method, entry.tag or ""),
				role = "monoSmall",
				-- Fills rather than reserving 150 for a dot and a 96px meta column,
				-- which left thirty-five pixels stranded on every card.
				size = UDim2.new(0, 0, 0, theme.text.monoSmall.height),
				flex = "Fill",
				truncate = true,
				layoutOrder = 2,
			})
			local meta = P.text(top, {
				name = "RequestStatus",
				text = string.format("%s %s", entry.status > 0 and tostring(entry.status) or "-",
					util.formatDuration(entry.ms or 0)),
				role = "caption",
				color = theme.toneColor(tone),
				align = "Right",
				auto = "X",
				layoutOrder = 3,
			})

			local url = P.text(card, {
				name = "RequestUrl",
				text = preview(safeUrl(entry.url)),
				role = "caption",
				color = theme.color.textSecondary,
				wrap = true,
				auto = "Y",
				layoutOrder = 2,
			})
			url.Size = UDim2.new(1, 0, 0, 0)

			local bits = {
				entry.via or "?",
				string.format("%s bytes", util.formatNumber(entry.bytes or 0)),
				entry.identity or "claude",
			}
			if entry.identity ~= "none" and not entry.uaSent then
				bits[#bits + 1] = "user-agent dropped by transport"
			end
			if entry.droppedHeaders and #entry.droppedHeaders > 0 then
				bits[#bits + 1] = "dropped: " .. table.concat(entry.droppedHeaders, ", ")
			end
			if entry.attempt and entry.attempt > 1 then
				bits[#bits + 1] = "attempt " .. tostring(entry.attempt)
			end
			-- The evidence for a bodyless refusal. `server` and a trace id say the
			-- response came from an edge rather than from the API, and `cf-mitigated`
			-- says so outright, which is the difference between a key problem and a
			-- filter problem.
			if entry.server then bits[#bits + 1] = "server " .. tostring(entry.server) end
			if entry.mitigated then bits[#bits + 1] = "mitigated " .. tostring(entry.mitigated) end
			if entry.trace then bits[#bits + 1] = tostring(entry.trace) end
			if entry.status >= 400 and (entry.bytes or 0) == 0 then
				bits[#bits + 1] = "empty body"
			end
			local detail = P.text(card, {
				name = "RequestEvidence",
				text = preview(table.concat(bits, "  |  ")),
				role = "caption",
				color = theme.color.textTertiary,
				wrap = true,
				auto = "Y",
				layoutOrder = 3,
			})
			detail.Size = UDim2.new(1, 0, 0, 0)

			if entry.error then
				local err = P.text(card, {
					name = "RequestError",
					text = preview(entry.error),
					role = "caption",
					color = theme.color.danger,
					wrap = true,
					auto = "Y",
					layoutOrder = 4,
				})
				err.Size = UDim2.new(1, 0, 0, 0)
			end
			return item.instance
		end

		local function logRow(host, entry, order)
			local tone = LEVEL_TONE[entry.level] or "neutral"
			local item = P.rowButton(host, {
				name = "LogEntry", vertical = true, auto = "Y", size = UDim2.new(1, 0, 0, 0),
				radius = theme.radius.md,
				gap = theme.space.xxs,
				padding = theme.space.md,
				layoutOrder = order,
				onClick = function() inspect(entry, "log") end,
			})
			local row = item.row
			local metadata = P.row(row, {
				name = "Metadata",
				size = UDim2.new(1, 0, 0, 0),
				auto = "Y",
				gap = theme.space.sm,
				layoutOrder = 1,
			})
			P.text(metadata, { name = "Level", text = entry.level or "info", role = "caption", auto = "X",
				color = theme.toneColor(tone), layoutOrder = 1 })
			P.text(metadata, {
				name = "Source", text = safe(entry.source), role = "caption",
				color = theme.color.textSecondary, truncate = true,
				size = UDim2.new(0, 0, 0, theme.text.caption.height),
				flex = "Fill", layoutOrder = 2,
			})
			P.text(metadata, {
				name = "Timestamp", text = entry.stamp or "", role = "monoSmall",
				color = theme.color.textTertiary, auto = "X", layoutOrder = 3,
			})
			P.text(row, {
				name = "Message", text = preview(entry.message), role = "small",
				color = entry.level == "error" and theme.color.danger or theme.color.textSecondary,
				wrap = true, auto = "Y", layoutOrder = 2,
			})
			if entry.detail then
				P.text(row, {
					name = "Detail", text = preview(entry.detail), role = "monoSmall",
					color = theme.color.textTertiary, wrap = true, auto = "Y", layoutOrder = 3,
				})
			end
			return item.instance
		end

		render = function()
			if not column.Parent then return end
			local position = scroll.instance.CanvasPosition
			scroll.clear()
			if panel.view == "requests" then
				local match, entries, filtered = search.compile(filter), {}, filter ~= "" or problemsOnly
				for index = #http.history, 1, -1 do
					local entry = http.history[index]
					local failed = entry.error or (tonumber(entry.status) or 0) >= 400 or entry.status == 0
					if (failed or not problemsOnly) and match(safeUrl(entry.url), entry.status, entry.tag, entry.method, entry.via, entry.error) then entries[#entries + 1] = entry end
				end
				countLabel.Text = util.pluralise(#entries, "request") .. (filtered and (" matched / " .. #http.history .. " kept") or " kept")
				if #entries == 0 then
					page.empty(scroll.instance, { icon = not filtered and "globe" or nil, title = not filtered and "No requests yet" or nil, text = filter == "" and problemsOnly
						and "No failed requests. Turn off Problems only to see the rest."
						or filtered and "No matching requests. Try fewer words, an HTTP status or a provider host."
						or "They appear here with their status and duration after you send a message.", layoutOrder = 1 })
					return
				end
				local list = page.list(scroll.instance, { layoutOrder = 1 })
				for _, entry in ipairs(entries) do
					list.row(function(host, order) requestRow(host, entry, order) end)
				end
			else
				local entries, filtered = util.reverse(log.filter(problemsOnly and "warn" or nil, filter)), filter ~= "" or problemsOnly
				countLabel.Text = util.pluralise(#entries, "line") .. (filtered and (" matched / " .. #log.entries .. " kept") or " kept")
				if #entries == 0 then
					page.empty(scroll.instance, { icon = not filtered and "list" or nil, title = not filtered and "No log entries yet" or nil, text = filter == "" and problemsOnly
						and "No warnings or errors. Turn off Problems only to see the rest."
						or filtered and "No matching log entries. Try a source, level or a word from the details."
						or "Application events appear here as they occur.", layoutOrder = 1 })
					return
				end
				local list = page.list(scroll.instance, { layoutOrder = 1 })
				for _, entry in ipairs(entries) do
					list.row(function(host, order) logRow(host, entry, order) end)
				end
			end
			scroll.instance.CanvasPosition = position
		end

		render()
		panel.refresh = render
		-- Hidden, the panel only notes that it is behind: a busy turn would otherwise
		-- rebuild every row for each request nobody is looking at.
		local visible, stale = true, false
		-- Coalesce a burst while retaining its final entry. A leading-only throttle
		-- silently left the last requests absent until another event happened.
		local refreshLater, cancelRefresh = clock.debounce(function()
			if visible then render() else stale = true end
		end, 0.2)
		function panel.setVisible(value)
			visible = value == true
			if visible and stale then stale = false; render() end
		end
		panel.unsubscribeLog = log.changed:connect(function()
			if panel.view == "log" then refreshLater() end
		end)
		panel.unsubscribeHttp = http.changed:connect(function()
			if panel.view == "requests" then refreshLater() end
		end)
		column.Destroying:Connect(function()
			if panel.detail and not panel.detail.closed then panel.detail.close() end
			cancelRefresh()
			pcall(panel.unsubscribeLog)
			pcall(panel.unsubscribeHttp)
		end)
		return panel
	end

	return M
end
