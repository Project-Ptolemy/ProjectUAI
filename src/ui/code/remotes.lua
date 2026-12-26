return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local common = env.require("ui/code/common")
	local forms = env.require("ui/code/forms")
	local tree = env.require("ui/code/value_tree")
	local overlay = env.require("ui/overlay")
	local capture = env.require("runtime/remote_capture")
	local records = env.require("runtime/remote_store")
	local replay = env.require("tools/remote_replay")
	local explorer = env.require("runtime/explorer")
	local refs = env.require("runtime/instance_refs")
	local sources = env.require("runtime/script_sources")
	local targets = env.require("runtime/remote_targets")
	local values = env.require("runtime/values")
	local store = env.require("runtime/code_store")
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local caps = env.require("runtime/caps")
	local tabs = env.require("ui/code/tabs")
	local M = {}
	function M.new(parent, navigate)
		local root, surface, surfaceScroll = common.surface(parent, { name = "NativeRemotes", size = UDim2.fromScale(1, 1), clip = true },
			function() return common.barHeight() * 5 + theme.text.caption.height * 4 + theme.space.sm + theme.space.md + common.controlHeight() * 3 end)
		local view = capture.view
		view.filter = store.workspace.remoteFilter or view.filter or ""
		view.section, view.expanded = view.section or "summary", view.expanded or {}
		view.drafts = view.drafts or {}
		view.filters = view.filters or {}
		view.mode = view.mode or "Incoming events"
		view.scope, view.backend, view.listMode = view.scope or "Selected remote", view.backend or "auto", view.listMode or "calls"
		if view.remoteId and not view.record then view.scope = "Selected remote" end
		if view.persistent == nil then view.persistent = false end
		view.duration = view.duration or 30
		if view.follow == nil then view.follow = true end
		local handle = { root = surface, surfaceScroll = surfaceScroll, alive = true, visible = true }
		local header = common.toolbar(root, { divider = false })
		local statusButton, startButton, stopButton, menuButton, refresh, refreshDetail, layout, perform
		local guardedRefresh, showFilter, cataloguePage, search, searchGeneration, paintCapture
		local info = P.text(root, { name = "CaptureCoverage", text = "Capture is stopped", role = "caption", color = theme.color.textTertiary, wrap = true, alignY = "Top" })
		local infoRule = P.frame(root, { name = "CaptureRule", bg = theme.color.borderSubtle, size = UDim2.new(1, 0, 0, theme.stroke.hair) })
		local body = P.frame(root, { name = "CaptureBody" })
		local listHost, detailHost = P.frame(body, { name = "Calls", clip = true }), P.frame(body, { name = "CallDetail", clip = true })
		local listBar, detailBar = common.toolbar(listHost, { divider = false }), common.toolbar(detailHost)
		local list, valueView, newCalls, recordHeader, sectionTabs, listTabs, scopeButton, modeButton, lifetimeButton
		local catalogue, catalogueGeneration, catalogueBusy, movingList = nil, 0, false, false
		local selected = view.record
		local sourceGeneration = 0
		local function cancelSource()
			sourceGeneration = sourceGeneration + 1; sources.cancel(handle)
		end
		local function saveDraft()
			if selected and view.argumentDraft then view.drafts[selected.id] = { graph = view.argumentDraft, at = clock.ms(), reboundId = view.reboundId } end
			local ordered = {}; for key, draft in pairs(view.drafts) do if clock.ms() - draft.at > 300000 and (not selected or key ~= selected.id) then view.drafts[key] = nil else ordered[#ordered + 1] = { key = key, at = draft.at } end end
			table.sort(ordered, function(a, b) return a.at < b.at end); for i = 1, math.max(0, #ordered - 20) do view.drafts[ordered[i].key] = nil end
		end
		local function state() return capture.state() end
		local outcomeNames = { pending = "Waiting for result", forwarded = "Sent", returned = "Returned", received = "Received", errored = "Error", blocked = "Blocked", completion_unobserved = "Result unavailable" }
		local function resetFilters()
			view.filters, view.filter, view.follow, view.before = {}, "", true, nil
			store.preference("remoteFilter", "")
			if search then search.set("") end
			forms.discardDraft("calls-filter")
			if view.listMode == "remotes" then cataloguePage() else refresh() end
		end
		local function onlyRemote()
			local id = selected and selected.remoteId or view.remoteId
			if not id then return end
			view.filters, view.filter, view.follow, view.before, view.listMode, view.detail = { remote_id = id }, "", true, nil, "calls", false
			store.preference("remoteFilter", ""); if search then search.set("") end
			forms.discardDraft("calls-filter"); refresh()
		end
		local function optionsForRecord()
			if not selected then return nil end
			if selected.offline and view.reboundId then return { remoteId = view.reboundId, method = selected.method, arguments = view.argumentDraft or selected.arguments } end
			return { recordId = selected.id, recordRevision = selected.revision, arguments = view.argumentDraft }
		end
		local modeIds = { ["UAI calls"] = "uai", ["Incoming events"] = "incoming", ["Outgoing calls"] = "outgoing", ["Incoming and outgoing"] = "combined" }
		local function start()
			local resolved, why = targets.resolve(view.scope, view.remoteId, explorer.state())
			if not common.message(resolved, why) then return end
			local args = { mode = modeIds[view.mode], ids = resolved.ids, rootId = resolved.rootId, backend = view.backend,
				persistent = view.persistent, duration = not view.persistent and (view.duration or 30) or nil, expected_revision = capture.revision }

			common.work(function() return capture.start(args, { origin = "user", aborted = function() return not handle.alive end }) end, function()
				view.follow, view.before, view.listMode = true, nil, "calls"; if handle.alive then refresh() end
			end)
		end
		local function configure()
			local selectionSnapshot, selectedRemote = explorer.state(), view.remoteId
			local startRevision = capture.revision
			forms.form("Start capture", {
				{ key = "mode", label = "Observe", type = "choice", choices = { "Incoming and outgoing", "Outgoing calls", "Incoming events", "UAI calls" }, default = view.mode },
				{ key = "scope", label = "Scope", type = "choice", choices = { "Game subtree", "Selected remote", "Explorer selection", "Selected subtree" }, default = view.scope },
				{ key = "backend", label = "Outgoing backend", type = "choice", choices = { "auto", "namecall", "direct" }, default = view.backend },
				{ key = "lifetime", label = "Stop condition", type = "choice", choices = { "Until stopped", "30 seconds", "60 seconds", "300 seconds" }, default = view.persistent and "Until stopped" or tostring(view.duration or 30) .. " seconds" },
			}, function(data)
				local modes = { ["UAI calls"] = "uai", ["Incoming events"] = "incoming", ["Outgoing calls"] = "outgoing", ["Incoming and outgoing"] = "combined" }
				local resolved, resolveWhy = targets.resolve(data.scope, selectedRemote, selectionSnapshot)
				if not resolved then return nil, resolveWhy end
				local result, why = capture.start({ mode = modes[data.mode], ids = resolved.ids, rootId = resolved.rootId, backend = data.backend,
					persistent = data.lifetime == "Until stopped", duration = tonumber(data.lifetime:match("^%d+")), expected_revision = startRevision })

				if not result then return nil, why end
				view.mode, view.backend, view.scope, view.persistent, view.duration = data.mode, data.backend, data.scope, data.lifetime == "Until stopped", tonumber(data.lifetime:match("^%d+"))
				view.follow, view.before, view.listMode = true, nil, "calls"; refresh(); return true
			end, { key = "capture-start", submit = "Start", description = "Capture observes the chosen scope. Replay and traffic blocking are separate actions." })
		end
		local function review()
			local args = optionsForRecord(); if not args then return end
			local plan, why = replay.prepare(args); if not common.message(plan, why) then return end
			local modal = overlay.modal({ title = "Review replay", description = plan.method .. " · " .. plan.target.name .. " · " .. util.pluralise(plan.arguments.count, "argument") })
			if not modal then return end
			forms.stopControl(modal)
			P.text(modal.content, { color = theme.color.textSecondary, text = plan.target.displayPath .. "\n" .. plan.remoteId .. "\nPrepared arguments are fixed. Replay sends one call.", role = "caption", auto = "Y", wrap = true, layoutOrder = 1 })
			local host = P.frame(modal.content, { size = UDim2.new(1, 0, 0, theme.size.codeOutput * 2), layoutOrder = 2 })
			tree.new(host, { graph = plan.arguments })
			common.button(modal.footer, { text = "Cancel", size = "sm", onClick = function() modal.close() end })
			common.button(modal.footer, { text = "Replay once", size = "sm", variant = "danger", layoutOrder = 2, onClick = function()
				local runner = env.require("tools/code_runner")
				local started, err = runner.operation(plan.method .. " · " .. plan.target.name, function(ctx) return replay.run(plan.id, plan.digest, ctx) end)
				if not common.message(started, err) then return end
				modal.close(true); navigate("Output")
			end })
		end
		local function reviewScript(export)
			local args = optionsForRecord(); if not args then return end
			local reviewed, why = replay.reviewSource(args); if not common.message(reviewed, why) then return end
			local modal = overlay.modal({ title = "Review portable script", description = "Review the remote path and arguments in this runnable Luau." })
			if not modal then return end
			local host = P.frame(modal.content, { size = UDim2.new(1, 0, 0, theme.size.codeOutput * 2) })
			local preview = env.require("ui/code/preview").new(host, reviewed.source, "PortableScriptReview")
			common.button(modal.footer, { text = "Cancel", onClick = function() preview.destroy(); modal.close() end })
			common.button(modal.footer, { text = export and "Export reviewed script" or "Copy reviewed script", variant = "primary", layoutOrder = 2, onClick = function()
				local source, problem = replay.reviewedSource(reviewed.id, reviewed.digest); if not common.message(source, problem) then return end
				if export then common.work(function() return env.require("runtime/native_exports").write(source, "exports/" .. store.id("remote") .. ".lua") end,
					function(result) common.copy(result.path); preview.destroy(); modal.close() end)
				else common.copy(source); preview.destroy(); modal.close() end
			end })
		end
		local function rules(button)
			local choices = {}
			for _, rule in ipairs(capture.rules) do choices[#choices + 1] = { label = "Unblock " .. rule.method .. " · " .. rule.remoteId, value = rule.id } end
			choices[#choices + 1] = { label = "Clear all traffic rules", value = "clear" }
			choices[#choices + 1] = { label = "Block selected remote…", value = "add" }
			common.menu(button or menuButton, "Traffic rules · " .. #capture.rules .. " active", choices, function(action)
				local current = state()
				local args = { revision = current.revision, sessionId = current.sessionId, ruleId = action }
				if action == "add" then
					args.remoteId = selected and selected.remoteId or view.remoteId
					local object, why = refs.resolve(args.remoteId); if not common.message(object, why) then return end
					args.method = object.ClassName == "RemoteFunction" and "InvokeServer" or "FireServer"; args.policy = args.method == "InvokeServer" and "local_error" or nil
					overlay.confirm({ title = "Block " .. object.Name .. "?", danger = true, confirmText = "Block", description = args.method == "InvokeServer" and "Calls to this exact remote will raise a local error. Stop disarms the rule." or "Outgoing events to this exact remote will be suppressed until unblocked or stopped.", onConfirm = function() common.message(capture.setRule("add", args)) end })
				else common.message(capture.setRule(action == "clear" and "clear" or "remove", args)) end
			end)
		end
		local function more(button)
			local choices = { { label = "Capture settings / Start…", value = "start" }, { label = "Capture coverage", value = "coverage" }, { label = "Traffic rules…", value = "rules" }, { label = "Export retained calls", value = "export" }, { label = "Import offline capture…", value = "import" }, { label = "Clear retained calls", value = "clear" }, { label = "Show excluded remotes", value = "excluded" }, { label = "Reset admission filters", value = "filterReset" } }
			if selected or view.remoteId then
				for _, pair in ipairs({ { "Only show calls to this remote", "onlyRemote" }, { "Reveal remote in Explorer", "reveal" }, { "Exclude exact remote from recording", "exclude" }, { "Restore exact remote recording", "include" }, { "Copy reference", "reference" }, { "Ask AI about this", "ask" } }) do choices[#choices + 1] = { label = pair[1], value = pair[2] } end
			end
			if selected then
				for _, pair in ipairs({ { "Copy diagnostic record", "diagnostic" }, { "Inspect caller", "callerInspect" }, { "Open caller source", "caller" },
					{ "Decompile caller", "decompileCaller" }, { "Open caller in Explorer", "callerExplorer" }, { "Export record metadata", "exportOne" }, { "Refresh record", "refresh" } }) do
					choices[#choices + 1] = { label = pair[1], value = pair[2] }
				end
				if selected.direction == "outgoing" then
					for _, pair in ipairs({ { "Edit replay arguments", "draft" }, { "Review replay…", "replay" }, { "Open generated script", "source" },
						{ "Review and copy portable script", "portable" }, { "Review and export portable script", "portableExport" }, { "New empty replay draft", "empty" } }) do choices[#choices + 1] = { label = pair[1], value = pair[2] } end
					if selected.offline then choices[#choices + 1] = { label = "Rebind offline call to current remote…", value = "rebind" } end
				end
			end
			common.menu(button or menuButton, "Remotes actions", choices, function(action) perform(action, button) end)
		end
		perform = function(action, button)
				local id = selected and selected.remoteId or view.remoteId
				if action == "start" then configure()
				elseif action == "pauseResume" then common.message(capture.control(capture.status == "paused" and "resume" or "pause", capture.sessionId, capture.revision))
				elseif action == "viewFilter" then showFilter()
				elseif action == "onlyRemote" then onlyRemote()
				elseif action == "resetViewFilter" then resetFilters()
				elseif action == "calls" or action == "remotes" or action == "latest" then
					view.listMode, view.detail = action == "remotes" and "remotes" or "calls", false
					if action == "latest" then view.follow, view.before = true, nil end
					if action == "remotes" and not catalogue then cataloguePage() end
					refresh(); layout()
				elseif util.startsWith(action, "section:") then
					view.section, view.detail = action:sub(9), true
					if view.section == "draft" and selected then view.argumentDraft = view.argumentDraft or util.deepCopy(selected.arguments) end
					refreshDetail(); layout()
				elseif action == "coverage" then
					overlay.code({ title = "Actual capture coverage", code = capture.coverageText() })
				elseif action == "rules" then rules(button)
				elseif action == "clear" then overlay.confirm({ title = "Clear retained calls?", description = "Capture configuration and traffic rules stay active. Stop ends recording and disarms rules.", confirmText = "Clear", onConfirm = function() common.message(capture.control("clear", capture.sessionId, capture.revision)); selected, view.record, view.argumentDraft = nil, nil, nil; refreshDetail() end })
				elseif action == "export" or action == "exportOne" then common.work(function() return env.require("runtime/native_exports").captures(action == "exportOne" and { selected.id } or nil) end, function(result) common.copy(result.path); overlay.toast("Capture export verified", "good") end)
				elseif action == "import" then forms.form("Open offline capture", { { key = "path", label = "Workspace file reference", required = true } }, function(data) local count, why = env.require("runtime/native_exports").import(data.path); if not count then return nil, why end; view.follow = true; refresh(); return true end, { key = "capture-import", submit = "Open" })
				elseif action == "filterReset" then common.message(capture.setFilter({}, capture.revision))
				elseif action == "excluded" then local names = util.keys(capture.filter.exclude, true); overlay.code({ title = "Admission exclusions (traffic still passes)", code = #names > 0 and table.concat(names, "\n") or "No exclusions" })
				elseif action == "exclude" or action == "include" then
					local exclude = util.copy(capture.filter.exclude); exclude[id] = action == "exclude" or nil
					common.message(capture.setFilter({ include = util.keys(capture.filter.include), exclude = util.keys(exclude), method = capture.filter.method }, capture.revision))
				elseif action == "reveal" then if common.message(explorer.select({ id })) then navigate("Explorer") end
				elseif action == "reference" then common.copy(selected and (selected.id .. " revision " .. selected.revision .. " · " .. id) or id)
				elseif action == "ask" then common.ask(selected and ("Inspect capture " .. selected.id .. " revision " .. selected.revision .. ".") or ("Inspect remote " .. id .. "."))
				elseif action == "draft" then view.argumentDraft = view.argumentDraft or util.deepCopy(selected.arguments); view.section, view.detail = "draft", true; refreshDetail(); layout()
				elseif action == "empty" then overlay.confirm({ title = "Start an empty replay draft?", description = "The captured call is preserved. The new draft begins with zero arguments.", onConfirm = function() view.argumentDraft = { count = 0, slots = {}, nodes = {}, complete = true }; view.section = "draft"; refreshDetail() end })
				elseif action == "replay" then review()
				elseif action == "rebind" then
					if selected.direction == "incoming" then common.message(nil, "Incoming observations cannot be replayed to the server"); return end
					forms.form("Bind offline call", { { key = "remoteId", label = "Current remote reference", type = "reference", required = true, default = explorer.primaryId } }, function(data)
						local object, why = refs.resolve(data.remoteId); if not object then return nil, why end
						local method = object.ClassName == "RemoteFunction" and "InvokeServer" or (object.ClassName == "RemoteEvent" or object.ClassName == "UnreliableRemoteEvent") and "FireServer"
						if method ~= selected.method then return nil, "Remote class does not match the captured method" end
						view.reboundId = data.remoteId; view.argumentDraft = view.argumentDraft or util.deepCopy(selected.arguments); saveDraft(); refreshDetail(); return true
					end, { key = "rebind:" .. selected.id, submit = "Bind", description = "This only binds the draft target. Replace any expired Instance arguments, then review replay separately." })
				elseif action == "refresh" then local record, why = records.get(selected.id); if common.message(record, why) then selected, view.record = record, record; refreshDetail() end
				elseif action == "diagnostic" then if selected then common.copy(util.encode(selected)) end
				elseif action == "callerInspect" then if selected then overlay.code({ title = "Captured caller provenance", code = util.encode(selected.sourceProvenance or selected.caller or {}), language = "json" }) end
				elseif action == "callerExplorer" then
					local caller = selected and selected.caller
					if caller and caller.scriptId and common.message(explorer.select({ caller.scriptId })) then navigate("Explorer") else common.message(nil, "Calling script identity is unavailable") end
				elseif action == "caller" or action == "decompileCaller" then
					local recordId = selected and selected.id; if not recordId then return end
					cancelSource(); local generation = sourceGeneration
					common.work(function() return env.require("tools/source_documents").caller(recordId, { focus = true, decompile = action == "decompileCaller" },
						{ requestOwner = handle, aborted = function() return not handle.alive or not handle.visible or generation ~= sourceGeneration or not selected or selected.id ~= recordId end }) end, function() if handle.alive then navigate("Editor") end end)
				elseif action == "source" then common.work(function()
					local source, why = replay.source(optionsForRecord()); if not source then return nil, why end
					return env.require("tools/source_documents").open({ sourceId = source.id, focus = true })
				end, function() navigate("Editor") end)
				elseif action == "portable" or action == "portableExport" then reviewScript(action == "portableExport")
				end
		end
		local function generatedCode()
			local args = optionsForRecord(); if not args then return nil, "Select an outgoing captured call first." end
			return replay.portable(args)
		end
		local function copyCode()
			if selected and selected.direction == "incoming" then common.copy(util.encode(selected)) else reviewScript(false) end
		end

		statusButton = header.add("Stopped", function() perform("coverage") end, { flex = true, trailing = false, name = "RemoteCaptureStatus" })
		startButton = header.add("Start", function()
			if capture.status == "running" then common.message(capture.control("pause", capture.sessionId, capture.revision))
			elseif capture.status == "paused" then common.message(capture.control("resume", capture.sessionId, capture.revision)) else start() end
		end, { variant = "primary", name = "StartRemoteCapture", tight = true })
		stopButton = header.add("Stop", function() capture.stop("Stopped by user") end, { name = "StopRemoteCapture", tight = true })
		header.add("Clear", function() perform("clear") end, { name = "ClearRemoteCalls", tight = true })
		menuButton = header.add("", more, { icon = "ellipsis", iconOnly = true, name = "RemoteActions" })
		local configBar = common.toolbar(root, { name = "CaptureControls", divider = false })
		local scopeNames = { ["Game subtree"] = "All remotes", ["Selected remote"] = "Selected remote", ["Explorer selection"] = "Explorer selection", ["Selected subtree"] = "Selected subtree" }
		scopeButton = configBar.add("All remotes", function(button)
			local choices = { { label = "All game remotes", value = "Game subtree" }, { label = "Selected remote", value = "Selected remote" }, { label = "Explorer selection", value = "Explorer selection" }, { label = "Selected subtree", value = "Selected subtree" } }
			common.menu(button, "Capture scope", choices, function(value) view.scope = value; refresh() end)
		end, { dropdown = true, shrink = true, name = "RemoteCaptureScope" })
		modeButton = configBar.add("Both directions", function(button)
			common.menu(button, "Capture direction", { { label = "Incoming and outgoing", value = "Incoming and outgoing" }, { label = "Outgoing calls", value = "Outgoing calls" }, { label = "Incoming events", value = "Incoming events" }, { label = "UAI calls only", value = "UAI calls" } }, function(value) view.mode = value; refresh() end)
		end, { dropdown = true, name = "RemoteCaptureMode", tight = true })
		lifetimeButton = configBar.add("30 s", function(button)
			common.menu(button, "Capture duration", { { label = "30 seconds", value = 30 }, { label = "60 seconds", value = 60 }, { label = "5 minutes", value = 300 }, { label = "Until stopped", value = "persistent" } }, function(value)
				view.persistent = value == "persistent"; if not view.persistent then view.duration = value end; refresh()
			end)
		end, { dropdown = true, name = "RemoteCaptureDuration", tight = true })
		configBar.add("", configure, { icon = "sliders", iconOnly = true, name = "RemoteCaptureSettings" })
		showFilter = function()
			local definitions = { { key = "name", label = "Remote name", default = view.filter }, { key = "remote_id", label = "Exact remote reference (optional)", default = view.filters.remote_id or "" } }
			for _, item in ipairs({ { "direction", "Direction", { "All", "outgoing", "incoming" } }, { "method", "Method", { "All", "FireServer", "InvokeServer", "OnClientEvent" } }, { "origin", "Origin", { "All", "hooked_unknown", "unknown", "uai", "replay", "game", "executor", "server" } }, { "outcome", "Outcome", { "All", "pending", "forwarded", "returned", "received", "errored", "blocked", "completion_unobserved" } } }) do
				definitions[#definitions + 1] = { key = item[1], label = item[2], type = "choice", choices = item[3], default = view.filters[item[1]] or "All" }
			end
			forms.form("Filter retained calls", definitions, function(data)
				view.filter = data.name; store.preference("remoteFilter", data.name); if search then search.set(data.name) end
				view.filters.remote_id = util.trim(data.remote_id) ~= "" and util.trim(data.remote_id) or nil
				for _, key in ipairs({ "direction", "method", "origin", "outcome" }) do view.filters[key] = data[key] ~= "All" and data[key] or nil end
				view.follow, view.before, view.listMode = true, nil, "calls"; refresh(); return true
			end, { key = "calls-filter", description = "Filter retained calls without changing what the capture records." })
		end
		cataloguePage = function(morePage)
			catalogueGeneration = catalogueGeneration + 1; local generation = catalogueGeneration
			catalogueBusy = true
			local query = { kind = "remote", rootId = refs.id(game), name = view.filter, limit = 100, cursor = morePage and catalogue and catalogue.nextCursor or nil }
			clock.spawn(function()
				local result, why = explorer.query(query, { aborted = function() return not handle.alive or not handle.visible or generation ~= catalogueGeneration end })
				if not handle.alive or generation ~= catalogueGeneration then return end
				catalogueBusy = false
				if not result then catalogue = { items = {}, error = why }
				else local merged, mergeWhy = explorer.mergePage(morePage and catalogue or nil, result, 4000); catalogue = merged or { items = {}, error = mergeWhy } end
				refresh()
			end)
		end
		listTabs = tabs.new(listHost, { name = "RemoteListTabs", size = UDim2.new(1, 0, 0, common.barHeight()), onSelect = function(mode)
			view.listMode, view.detail = mode, false
			if mode == "remotes" and not catalogue then cataloguePage() end
			refresh(); layout()
		end })
		newCalls = listBar.add("Latest", function()
			view.follow, view.before, view.listMode = true, nil, "calls"; refresh()
		end, { name = "FollowLatestCalls", tight = true })
		local function layoutListHeader()
			local tabsWidth = math.max(common.pixels(100), common.controlHeight() * 2 + common.inset() * 2)
			local width = view.listMode == "calls" and math.min(listBar.width(), math.max(common.controlHeight() + common.inset() * 2, listHost.AbsoluteSize.X - tabsWidth)) or 0
			listBar.root.Visible = width > 0
			listTabs.root.Size = UDim2.new(1, -width, 0, common.barHeight())
			listBar.root.Position, listBar.root.Size = UDim2.new(1, -width, 0, 0), UDim2.fromOffset(width, common.barHeight())
		end
		listHost:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutListHeader)
		searchGeneration = 0
		local filterSize, searchInset, searchTop = common.controlHeight(), common.inset(), common.barHeight() + theme.space.xxs
		search = common.filter(listHost, { name = "RemoteSearch", placeholder = "Search remote names", text = view.filter, onChange = function(text)
			view.filter = text; store.workspace.remoteFilter = text; searchGeneration = searchGeneration + 1; local generation = searchGeneration
			clock.delay(0.15, function()
				if not handle.alive or not handle.visible or generation ~= searchGeneration then return end
				view.follow, view.before = true, nil
				if view.listMode == "remotes" then cataloguePage() else guardedRefresh() end
			end)
		end }, searchTop, filterSize + common.gap())
		local filterButton = common.button(listHost, { name = "FilterRemoteCalls", text = "", icon = "sliders", tight = true, fill = true, variant = "ghost", onClick = showFilter })
		filterButton.instance.Position, filterButton.instance.Size = UDim2.new(1, -searchInset - filterSize, 0, searchTop), UDim2.fromOffset(filterSize, filterSize)
		local filterBar = common.toolbar(listHost, { name = "RemoteViewFilters", divider = false })
		local filterTop = searchTop + filterSize + theme.space.xxs
		filterBar.root.Position = UDim2.fromOffset(0, filterTop)
		local filterSummary = filterBar.add("All retained calls", showFilter, { flex = true, name = "RemoteFilterSummary", tight = true })
		local resetButton = filterBar.add("Reset", resetFilters, { name = "ResetRemoteFilters", tight = true })
		-- The filter strip only exists while a filter does.
		local function placeFilters(active)
			local height = active and common.barHeight() or 0
			filterBar.root.Visible, filterBar.root.Size = active, UDim2.new(1, 0, 0, height)
			local top = filterTop + height + (active and 0 or theme.space.xxs)
			list.root.Position, list.root.Size = UDim2.fromOffset(0, top), UDim2.new(1, 0, 1, -top)
		end
		local function selectRow(row)
			if row.older then view.follow, view.before = false, row.older; refresh(); return end
			if row.more then cataloguePage(true); return end
			cancelSource()
			if row.instanceId then
				saveDraft(); capture.select(nil); selected, view.record, view.argumentDraft = nil, nil, nil
				view.remoteId, view.scope, view.detail = row.instanceId, "Selected remote", true
				refreshDetail(); refresh(); layout(); return
			end
			if not row.id or not row.sequence then return end
			local record, why = records.get(row.id); if not common.message(record, why) then return end
			if not common.message(capture.select(row.id)) then return end
			saveDraft(); selected = record
			local draft = view.drafts[row.id]
			view.record, view.remoteId, view.argumentDraft, view.reboundId = selected, selected.remoteId, draft and draft.graph, draft and draft.reboundId
			view.section, view.detail, view.follow, view.before = "summary", true, false, view.before or records.sequence + 1
			refreshDetail(); refresh(); layout()
		end
		list = common.virtualList(listHost, { name = "RemoteCallList",
			label = function(row) return row.label end, detail = function(row) return row.description end,
			meta = function(row) return row.sequence and ("#" .. row.sequence) or "" end,
			icon = function(row) return row.className end, onSelect = selectRow,
			onContextMenu = function(row, _, button) selectRow(row); if row.remoteId or row.instanceId then more(button) end end })
		list.root:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			view.y = list.root.CanvasPosition.Y
			if not movingList and view.listMode == "calls" and list.root.CanvasPosition.Y + list.root.AbsoluteSize.Y + 12 < list.root.CanvasSize.Y.Offset then
				view.follow, view.before = false, view.before or records.sequence + 1
			end
		end)
		local backButton = detailBar.add("Back", function() view.detail = false; layout() end, { tight = true })
		local copyButton = detailBar.add("Copy code", copyCode, { tight = true, name = "CopyRemoteCode" })
		local openButton = detailBar.add("Open", function() perform("source") end, { tight = true, name = "OpenRemoteCode" })
		local replayButton = detailBar.add("Replay", review, { tight = true, name = "ReviewRemoteReplay" })
		detailBar.add("", more, { icon = "ellipsis", iconOnly = true, right = true, name = "RemoteDetailActions" })
		sectionTabs = tabs.new(detailHost, { name = "RemoteDetailTabs", position = UDim2.fromOffset(0, common.barHeight()), size = UDim2.new(1, 0, 0, common.barHeight()), onSelect = function(section)
			view.section = section
			if section == "draft" and selected then view.argumentDraft = view.argumentDraft or util.deepCopy(selected.arguments) end
			refreshDetail()
		end })
		recordHeader = P.text(detailHost, { name = "RemoteCallIdentity", text = "Select a captured call", role = "caption", truncate = true, position = UDim2.fromOffset(common.textInset(), common.barHeight() * 2), size = UDim2.new(1, -common.textInset() * 2, 0, theme.text.caption.height * 2 + theme.space.md) })
		local detailTop = common.barHeight() * 2 + theme.text.caption.height * 2 + theme.space.md
		local valueHost = P.frame(detailHost, { name = "RemoteValues", position = UDim2.fromOffset(0, detailTop), size = UDim2.new(1, 0, 1, -detailTop), clip = true })
		local function describeSelected()
			if not selected then return end
			local object = selected.remoteId and refs.resolve(selected.remoteId)
			local path = object and refs.describe(object).displayPath or selected.pathAtCapture or selected.name or "Remote"
			recordHeader.Text = "#" .. selected.sequence .. " · " .. selected.method .. " · " .. (outcomeNames[selected.outcome] or selected.outcome) .. (selected.offline and " · offline" or "") .. "\n" .. path
		end
		refreshDetail = function()
			if valueView then valueView.destroy(); valueView = nil end; common.clear(valueHost)
			local outgoing = selected ~= nil and selected.direction == "outgoing"
			if not outgoing and (view.section == "code" or view.section == "draft") then view.section = "arguments" end
			local sections = { { id = "summary", label = "Summary" }, { id = "arguments", label = "Arguments" .. (selected and " (" .. selected.arguments.count .. ")" or "") }, { id = "results", label = "Results" .. (selected and selected.results and " (" .. selected.results.count .. ")" or "") }, { id = "caller", label = "Caller" } }
			if outgoing then sections[#sections + 1] = { id = "code", label = "Code" }; sections[#sections + 1] = { id = "draft", label = "Replay draft" } end
			sectionTabs.set(sections, view.section)
			copyButton.setText(outgoing and "Copy code" or "Copy record")
			copyButton.instance.Visible, openButton.instance.Visible, replayButton.instance.Visible = selected ~= nil, outgoing, outgoing
			local object = not selected and view.remoteId and refs.resolve(view.remoteId) or nil
			-- With nothing selected the pane is one sentence, not a row of dead controls.
			local context = selected ~= nil or object ~= nil
			detailBar.root.Visible, recordHeader.Visible, sectionTabs.root.Visible = context, context, selected ~= nil
			local headerTop = common.barHeight() * (selected and 2 or 1)
			recordHeader.Position = UDim2.fromOffset(common.textInset(), headerTop)
			local valueTop = context and headerTop + theme.text.caption.height * 2 + theme.space.md or 0
			valueHost.Position, valueHost.Size = UDim2.fromOffset(0, valueTop), UDim2.new(1, 0, 1, -valueTop)
			if not selected then
				recordHeader.Text = object and (object.Name .. " · " .. object.ClassName .. "\n" .. refs.describe(object).displayPath) or ""
				local empty = P.scroll(valueHost, { name = "RemoteEmptyState", padding = { x = common.textInset(), y = theme.space.md }, gap = theme.space.md })
				P.text(empty.instance, { text = object and "This remote is the capture scope. Start records it with the settings above." or "Select a call to see its arguments, results and code, or browse the game’s remotes to choose one.", role = "small", wrap = true, auto = "Y", layoutOrder = 1, color = theme.color.textSecondary })
				if object then
					local row = P.row(empty.instance, { name = "RemoteEmptyActions", size = UDim2.new(1, 0, 0, 0), auto = "Y", wrap = true, gap = theme.space.xs, layoutOrder = 2 })
					common.button(row, { name = "ObserveSelectedRemote", text = "Capture settings", layoutOrder = 1, onClick = configure })
					common.button(row, { name = "ShowSelectedRemoteCalls", text = "Show its retained calls", layoutOrder = 2, onClick = onlyRemote })
				else
					common.button(empty.instance, { name = "BrowseGameRemotes", text = "Browse game remotes", layoutOrder = 2, onClick = function() perform("remotes") end })
				end
				return
			end
			describeSelected()
			if view.section == "summary" then
				local summary = P.scroll(valueHost, { name = "RemoteCallSummary", padding = { x = common.textInset(), y = theme.space.xs }, gap = theme.space.sm })
				local order = 0
				local function line(label, text, color)
					order = order + 1
					P.text(summary.instance, { text = label .. ": " .. tostring(text), role = "small", wrap = true, auto = "Y", layoutOrder = order, color = color or theme.color.textSecondary })
				end
				line("Remote", selected.pathAtCapture or selected.name or selected.remoteId)
				line("Direction", selected.direction == "incoming" and "Server to client" or "Client to server")
				line("Outcome", outcomeNames[selected.outcome] or selected.outcome, selected.outcome == "errored" and theme.color.danger or theme.color.text)
				if selected.ms then line("Duration", tostring(math.floor(selected.ms + 0.5)) .. " ms") end
				line("Arguments", selected.arguments.count .. (selected.arguments.complete == false and " · incomplete snapshot" or " · complete snapshot"))
				line("Return values", selected.results and tostring(selected.results.count) or selected.outcome == "pending" and "Waiting for the call to finish" or "Not observed")
				line("Origin", selected.origin or "Unknown")
				if selected.error then line("Error", selected.error, theme.color.danger) end
				if selected.offline then line("Offline capture", "Rebind the replay draft to a current remote before replaying.") end
				line("Reference", selected.id .. " · revision " .. selected.revision)
				local row = P.row(summary.instance, { name = "RemoteSummaryActions", size = UDim2.new(1, 0, 0, 0), auto = "Y", wrap = true, gap = theme.space.xs, layoutOrder = 20 })
				common.button(row, { name = "ShowSelectedRemoteCalls", text = "Only this remote", layoutOrder = 1, onClick = onlyRemote })
				common.button(row, { name = "RevealCapturedRemote", text = "Show in Explorer", layoutOrder = 2, enabled = not selected.offline, onClick = function() perform("reveal") end })
				if selected.caller and selected.caller.scriptId then common.button(row, { name = "OpenCapturedCaller", text = "Open calling script", layoutOrder = 3, onClick = function() perform("caller") end }) end
				return
			end
			if view.section == "code" then
				local source, why = generatedCode()
				valueView = env.require("ui/code/preview").new(valueHost, source or ("-- " .. tostring(why)), "RemoteGeneratedCode"); return
			end
			if view.section == "caller" then
				local caller = selected.caller or {}
				valueView = env.require("ui/code/preview").new(valueHost, "Origin: " .. (selected.origin or "unknown") .. "\nCalling script: " .. (caller.scriptId or "Unavailable") .. "\nProvenance: " .. (caller.provenance or "Not observed"), "RemoteCaller"); return
			end
			if view.section == "draft" then view.argumentDraft = view.argumentDraft or util.deepCopy(selected.arguments) end
			local graph = view.section == "draft" and view.argumentDraft or view.section == "results" and selected.results or selected.arguments
			if view.section == "results" and not selected.results then
				local notice = P.scroll(valueHost, { name = "RemoteResultNotice", padding = { x = common.textInset(), y = theme.space.xs } })
				P.text(notice.instance, { text = selected.error or (selected.outcome == "pending" and "Waiting for the call to return…" or "Return values were not observed for this call."), role = "small", wrap = true, auto = "Y", color = theme.color.textSecondary }); return
			end
			valueView = tree.new(valueHost, { graph = graph, expanded = view.expanded, editable = view.section == "draft", key = selected.id, reveal = navigate, onChange = function(value) view.argumentDraft = value; saveDraft() end })
		end
		paintCapture = function(current)
			current = current or state()
			local active = current.status == "running" or current.status == "paused" or current.status == "starting"
			local names = { idle = "Stopped", stopped = "Stopped", expired = "Expired", starting = "Starting…", running = "Recording", paused = "Paused", faulted = "Failed", disposed = "Stopped" }
			local remaining = active and current.expiresAt and math.max(0, math.ceil((current.expiresAt - clock.ms()) / 1000))
			statusButton.setText((names[current.status] or current.status) .. (remaining and (" · " .. remaining .. "s left") or "") .. (#capture.rules > 0 and (" · " .. util.pluralise(#capture.rules, "rule")) or ""))
			startButton.setText(current.status == "running" and "Pause" or current.status == "paused" and "Resume" or "Start")
			startButton.setEnabled(current.status ~= "starting")
			stopButton.setEnabled(active or #capture.rules > 0)
			scopeButton.setText(scopeNames[view.scope] or "All remotes"); scopeButton.setEnabled(not active)
			local modeNames = { ["Incoming and outgoing"] = "Both directions", ["Outgoing calls"] = "Outgoing", ["Incoming events"] = "Incoming", ["UAI calls"] = "UAI only" }
			modeButton.setText(modeNames[view.mode] or view.mode); modeButton.setEnabled(not active)
			local modes = { uai = "UAI calls only", incoming = "Incoming events", outgoing = "Outgoing calls", combined = "Incoming + outgoing" }
			if active then
				modeButton.setText(modes[current.mode] or current.mode)
				local scoped = current.rootId and refs.resolve(current.rootId) or #current.scopeIds == 1 and refs.resolve(current.scopeIds[1])
				scopeButton.setText(scoped == game and "All remotes" or scoped and scoped.Name or (#current.scopeIds .. " selected remotes"))
			end
			lifetimeButton.setText(active and (remaining and (remaining .. "s left") or "Until stopped") or view.persistent and "Until stopped" or (tostring(view.duration or 30) .. " s"))
			lifetimeButton.setEnabled(not active)
			local summary = active and ((modes[current.mode] or current.mode) .. " · " .. util.pluralise(current.monitored, "incoming remote") .. " · " .. util.pluralise(current.retained, "retained call")) or ("Ready · " .. (scopeNames[view.scope] or view.scope) .. " · " .. (modeNames[view.mode] or view.mode) .. " · " .. util.pluralise(current.retained, "retained call"))
			if current.status == "paused" then summary = (remaining and "Recording paused; the duration timer continues. " or "Recording paused. Resume to observe new calls. ") .. summary end
			if current.status == "expired" then summary = "Capture duration ended. " .. util.pluralise(current.retained, "call") .. " retained for inspection." end
			local filtered = util.count(current.filter.exclude) + util.count(current.filter.include) + (current.filter.method and 1 or 0)
			if filtered > 0 then summary = summary .. " · admission filters active" end
			if current.omitted > 0 then summary = summary .. " · " .. current.omitted .. " omitted" end
			if current.counters.evicted > 0 then summary = summary .. " · " .. current.counters.evicted .. " old calls evicted" end
			if current.status == "faulted" then summary = tostring(capture.reason or "Capture failed. Open settings to choose another backend.") end
			if not active and current.coverage.wrapperStatus:find("retained", 1, true) then summary = summary .. " · Forwarding wrappers retained; recording/rules off" end
			-- The strip is as tall as its text, so new text has to be measured again.
			if info.Text ~= summary then info.Text = summary; if layout then layout() end end
		end
		refresh = function()
			if not handle.alive or not handle.visible then return end
			local current = state()
			local active = current.status == "running" or current.status == "paused" or current.status == "starting"
			paintCapture(current)
			local filterCount = (view.filter ~= "" and 1 or 0) + util.count(view.filters)
			local filterLabel = view.filters.remote_id and "This remote" or view.filters.outcome and (outcomeNames[view.filters.outcome] or view.filters.outcome) or view.filters.direction and (view.filters.direction == "incoming" and "Incoming" or "Outgoing") or "Filtered calls"
			filterSummary.setText(view.listMode == "remotes" and (view.filter == "" and "All game remotes" or "Filtered remotes") or filterCount > 0 and (filterLabel .. " · " .. filterCount .. " filter" .. (filterCount == 1 and "" or "s")) or "All retained calls")
			filterSummary.setEnabled(view.listMode == "calls"); placeFilters(filterCount > 0)
			listTabs.set({ { id = "calls", label = "Calls" }, { id = "remotes", label = "Remotes" } }, view.listMode)
			local items, why = {}, nil
			if view.listMode == "remotes" then
				for _, item in ipairs(catalogue and catalogue.items or {}) do
					local row = util.copy(item); row.label, row.description, row.selected = item.name, item.displayPath, item.instanceId == view.remoteId; items[#items + 1] = row
				end
				if catalogue and catalogue.nextCursor then items[#items + 1] = { id = "more-remotes", more = true, label = "Load more remotes…" } end
				why = catalogue and catalogue.error
				if #items == 0 then items[1] = { id = "empty-remotes", label = catalogueBusy and "Finding remotes…" or why or "No matching remotes found", description = "RemoteEvents and RemoteFunctions appear here.", inert = true, flat = true } end
			else
				local query = util.copy(view.filters); query.name, query.limit = view.filter, 100
				if not view.follow then view.before = view.before or current.newest + 1; query.before_sequence = view.before end
				local page; page, why = records.latest(query)
				if page then
					view.first, view.last = page.first, page.last
					if page.hasOlder then items[#items + 1] = { id = "older:" .. page.first, older = page.first, label = "Load older calls…", description = "Earlier matching calls" } end
					for _, row in ipairs(page.items) do
						row.label = row.name or "Remote"
						row.description = (row.direction == "incoming" and "Incoming · " or "Outgoing · ") .. row.method .. " · " .. util.pluralise(row.argumentCount, "argument") .. " · " .. (outcomeNames[row.outcome] or row.outcome) .. (row.complete == false and " · partial" or "")
						row.selected = selected and row.id == selected.id; items[#items + 1] = row
					end
				end
				if #items == 0 then
					items[1] = { id = "empty-calls", label = why or (current.retained > 0 and "No calls match this filter" or active and "Waiting for remote calls…" or "No captured calls yet"), description = active and "Use the game while recording to see calls here." or "Choose a scope above, then press Start.", inert = true, flat = true }
				end
			end
			movingList = true; list.set(items, true)
			if view.follow and view.listMode == "calls" then
				list.root.CanvasPosition = Vector2.new(0, math.max(0, list.root.CanvasSize.Y.Offset - list.root.AbsoluteSize.Y))
				view.lastSeen = current.newest
			end
			movingList = false
			local unseen = math.max(0, current.newest - (view.lastSeen or current.newest))
			newCalls.setText(view.follow and "Following" or unseen > 0 and ("Latest +" .. unseen) or "Follow paused · Latest")
			layoutListHeader()
			if layout then layout() end
			if selected then
				local live = records.get(selected.id)
				if not live then recordHeader.Text = "This call expired or was cleared.\nIts replay draft is still available."
				elseif live.revision ~= selected.revision then
					selected, view.record = live, live
					if view.section == "results" or view.section == "summary" then refreshDetail() else describeSelected() end
				end
			end
		end
		local divider = env.require("ui/code/splitter").new(body, function(position)
			view.listWidth = math.max(common.pixels(240), math.min(body.AbsoluteSize.X - common.pixels(280), position.X - body.AbsolutePosition.X)); layout()
		end)
		layout = function()
			-- Room allows one strip: scope and direction on the left, the recording actions
			-- on the right. A narrow host stacks the same two groups.
			local bar, width = common.barHeight(), root.AbsoluteSize.X
			local together = width >= common.pixels(760)
			local actionsWidth = together and math.min(width * 0.5, header.width()) or width
			header.root.Position, header.root.Size = UDim2.fromOffset(width - actionsWidth, 0), UDim2.fromOffset(actionsWidth, bar)
			configBar.root.Position, configBar.root.Size = UDim2.fromOffset(0, together and 0 or bar), UDim2.fromOffset(together and width - actionsWidth or width, bar)
			local infoTop, infoWidth = bar * (together and 1 or 2) + theme.space.xxs, math.max(1, width - common.textInset() * 2)
			local infoHeight = math.max(theme.text.caption.height, math.min(theme.text.caption.height * 2, P.measureText(info.Text, { role = "caption", width = infoWidth }).Y))
			local top = infoTop + infoHeight + theme.space.sm
			info.Position, info.Size = UDim2.fromOffset(common.textInset(), infoTop), UDim2.fromOffset(infoWidth, infoHeight)
			infoRule.Position = UDim2.fromOffset(0, top - theme.stroke.hair)
			body.Position, body.Size = UDim2.fromOffset(0, top), UDim2.new(1, 0, 1, -top)
			local wide = root.AbsoluteSize.X >= common.pixels(620)
			local listWidth = math.max(common.pixels(240), math.min(root.AbsoluteSize.X - common.pixels(280), view.listWidth or root.AbsoluteSize.X * 0.4))
			listHost.Visible, detailHost.Visible = wide or not view.detail, wide or view.detail == true
			listHost.Size = wide and UDim2.new(0, listWidth, 1, 0) or UDim2.fromScale(1, 1)
			layoutListHeader()
			detailHost.Position, detailHost.Size = UDim2.fromOffset(wide and listWidth + theme.stroke.hair or 0, 0), UDim2.new(1, wide and -listWidth - theme.stroke.hair or 0, 1, 0)
			backButton.instance.Visible, divider.root.Visible = not wide, wide and handle.visible
			divider.root.Position, divider.root.Size = UDim2.fromOffset(listWidth, 0), UDim2.new(0, theme.space.xs, 1, 0)
		end
		-- A refresh that throws must not take the capture view down with it. It is
		-- driven from the engine's own scheduled threads, where a host that drops
		-- the client's thread identity refuses interface writes; left unguarded,
		-- the first refused write aborts the whole refresh and repeats several
		-- times a second for as long as capture traffic continues. Report each
		-- distinct failure once and keep the rest of the panel usable.
		local lastRefreshError
		guardedRefresh = function(captureOnly)
			local ok, err = pcall(captureOnly and paintCapture or refresh)
			if ok then return end
			local message = tostring(err)
			if message ~= lastRefreshError then
				lastRefreshError = message
				env.require("runtime/log").warn("remotes", "capture view refresh failed", message)
			end
		end
		local queued = false
		local function queue()
			if queued or not handle.visible then return end; queued = true
			clock.delay(0.1, function() queued = false; if handle.alive and handle.visible then guardedRefresh() end end)
		end
		local offRecords, offCapture = records.changed:connect(queue), capture.changed:connect(queue)
		local statusTick = clock.interval(1, function()
			if handle.alive and handle.visible and capture.expiresAt then guardedRefresh(true) end
		end)
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
		function handle.setVisible(visible)
			if handle.visible == visible then return end
			handle.visible, list.visible = visible, visible
			if visible then
				selected = view.record
				if not selected and view.remoteId then view.scope = "Selected remote" end
				refresh(); refreshDetail(); layout()
				if view.listMode == "remotes" then cataloguePage() end
			else
				cancelSource(); saveDraft(); catalogueGeneration = catalogueGeneration + 1; catalogueBusy = false; divider.root.Visible = false
			end
		end
		local function cleanup()
			if not handle.alive then return false end
			handle.alive = false; catalogueGeneration = catalogueGeneration + 1
			cancelSource()
			saveDraft(); view.record = selected; offRecords(); offCapture(); statusTick(); divider.destroy()
			if valueView then valueView.destroy() end; return true
		end
		function handle.destroy() if cleanup() then surface:Destroy() end end
		surface.Destroying:Connect(cleanup)
		handle.list, handle.more, handle.refresh, handle.start, handle.scan = list, more, refresh, start, cataloguePage
		layout(); refresh(); refreshDetail()
		if view.listMode == "remotes" then cataloguePage() end
		if not view.follow then movingList = true; list.root.CanvasPosition = Vector2.new(0, view.y or 0); movingList = false end
		return handle
	end
	return M
end
