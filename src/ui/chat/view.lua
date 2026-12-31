-- The transcript.
--
-- Subscribe before replay, retain the reader's position, and release rows when
-- their activity leaves bounded history. Layout changes never own conversation data.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local message = env.require("ui/chat/message")

	local M = {}

	function M.new(parent, props)
		props = props or {}

		local navigator, stepPrompt
		local scroll = P.scroll(parent, {
			name = "Transcript",
			size = props.size or UDim2.new(1, 0, 1, 0),
			gap = theme.space.lg,
			padding = { x = theme.space.page, y = theme.space.lg },
			fade = false,
		})

		local view = {
			scroll = scroll,
			order = 0,
			tools = {},
			agents = {},
			working = nil,
			tasks = nil,
			-- The line that collects work now. Words close it: later work starts below them.
			run = nil,
			agentHandle = nil,
			session = nil,
			unsubscribe = nil,
			pinned = true,
			rows = {},
			runs = {},
			-- Retained prompts in reading order, for the navigator.
			prompts = {},
			generation = 0,
			lastRenderedId = 0,
		}
		local destroyed, adjusting, layoutQueued = false, false, false
		local visible = props.visible ~= false
		local reading, chunkReading
		local previousY = 0
		local unread, unreadFailures = 0, 0
		local viewport = env.require("ui/chat/viewport").new(scroll, { defer = function() return view.replaying end })
		props = util.copy(props); props.viewport = viewport
		view.viewport = viewport
		viewport.setVisible(visible)

		-- Rows grouped by the transcript child that holds them. Rebuilt only after
		-- rows change, so scrolling never walks the whole conversation.
		local rowsRevision, indexed, indexedRevision = 0, {}, -1
		local function rowsChanged() rowsRevision = rowsRevision + 1 end
		local function branchRows()
			if indexedRevision == rowsRevision then return indexed end
			indexed, indexedRevision = {}, rowsRevision
			-- A line of work stands for many events; the newest of them names its place.
			local known = {}
			for id, handle in pairs(view.rows) do
				local root = handle.root
				local entry = known[root]
				if entry then entry.id = math.max(entry.id, id)
				else
					local branch = root
					while branch and branch.Parent ~= scroll.instance do branch = branch.Parent end
					if branch then
						known[root] = { id = id, root = root }
						indexed[branch] = indexed[branch] or {}
						table.insert(indexed[branch], known[root])
					end
				end
			end
			return indexed
		end

		local function track(handle, event)
			if not handle or not handle.root or not event or not event.transcriptId then return handle end
			local id = event.transcriptId
			local previous = view.rows[id]
			if previous == handle then return handle end
			if previous and previous.transcriptIds then previous.transcriptIds[id] = nil end
			-- Several retained events can share a row. One destruction listener per row
			-- avoids keeping one for every expired fragment; a step uses its line's own.
			handle.transcriptIds = handle.transcriptIds or {}
			if handle.run then handle.run.ids[id] = handle
			elseif not handle.tracked then
				handle.tracked = true
				handle.root.Destroying:Connect(function()
					for tracked in pairs(handle.transcriptIds) do
						if view.rows[tracked] == handle then view.rows[tracked] = nil end
					end
					rowsChanged()
					handle.transcriptIds = {}
				end)
			end
			handle.transcriptIds[id] = true
			view.rows[id] = handle
			rowsChanged()
			return handle
		end
		local function setThoughtChunks(handle, chunks)
			handle.thoughtChunks = chunks
			local text, truncated = {}, false
			for _, chunk in ipairs(chunks) do
				text[#text + 1] = chunk.text
				truncated = truncated or chunk.truncated == true
			end
			handle.run.setThought(handle, table.concat(text, "\n\n"), truncated)
		end
		local function dropWelcome()
			local card = view.welcomeCard
			if not card then return end
			view.welcomeCard = nil
			pcall(function() card:Destroy() end)
			if props.onHome then props.onHome(nil) end
		end
		-- Tracking is local to this view. No shared renderer or other chat is mutated.
		local builders = message
		local message = {}
		for name, builder in pairs(builders) do
			local renderer, rendererName = builder, name
			message[name] = function(...)
				local handle = renderer(...)
				if rendererName == "toolRun" then
					view.runs[handle.root] = handle
					handle.root.Destroying:Connect(function()
						view.runs[handle.root] = nil
						for id, step in pairs(handle.ids) do if view.rows[id] == step then view.rows[id] = nil; rowsChanged() end end
						if view.run == handle then view.run = nil end
					end)
				elseif rendererName == "agent" or rendererName == "user" or rendererName == "notice" then track(handle, view.renderingEvent) end
				return handle
			end
		end

		local function remember()
			local state = { pinned = view.pinned, y = scroll.instance.CanvasPosition.Y }
			chunkReading = not view.pinned and viewport.anchor() or nil
			if not view.pinned then
				local best, bestRoot, distance
				local rows = viewport.rows() or {}
				local origin = scroll.instance.AbsolutePosition.Y
				local function topOf(node) return node.AbsolutePosition.Y - origin end
				local firstTop = rows[1] and topOf(rows[1].node)
				local varied = firstTop ~= nil and topOf(rows[#rows].node) ~= firstTop
				-- Rows are in reading order. Find the first one still on screen, then
				-- look only as far as the closest candidate.
				local low, high = 1, #rows + 1
				while low < high do
					local middle = math.floor((low + high) / 2)
					local node = rows[middle].node
					if topOf(node) + node.AbsoluteSize.Y > 0 then high = middle else low = middle + 1 end
				end
				local index = branchRows()
				for position = math.max(1, low - 1), #rows do
					local branch = rows[position].node
					if distance and topOf(branch) > distance then break end
					for _, entry in ipairs(index[branch] or {}) do
						local root = entry.root
						local top, shown, ancestor = topOf(root), root.Visible, root.Parent
						while shown and ancestor and ancestor ~= scroll.instance do
							if ancestor:IsA("GuiObject") and not ancestor.Visible then shown = false end
							ancestor = ancestor.Parent
						end
						if shown and ancestor == scroll.instance and root.AbsoluteSize.Y > 0 then
							if top ~= firstTop then varied = true end
							local gap = math.max(0, top)
							if top + root.AbsoluteSize.Y > 0 and (not distance or gap < distance
								or (gap == distance and bestRoot and root:IsDescendantOf(bestRoot))) then
								best, bestRoot, distance = { id = entry.id, offset = top }, root, gap
							end
						end
					end
				end
				-- Until native layout has measured distinct rows, retain the pixel offset.
				if best and (varied or best.offset < 0) then state.anchor, state.offset = best.id, best.offset end
			end
			reading = state
			if view.session then view.session.viewState = util.copy(state) end
			return state
		end

		local function move(y)
			local previous = adjusting
			adjusting = true
			y = math.max(0, y)
			if math.abs(scroll.instance.CanvasPosition.Y - y) >= 0.5 then
				scroll.instance.CanvasPosition = Vector2.new(0, y)
			end
			previousY = scroll.instance.CanvasPosition.Y
			adjusting = previous
		end

		local latest = P.button(parent, {
			name = "Latest",
			text = theme.handheld and "Latest" or "Jump to latest",
			variant = "secondary",
			icon = "chevron",
			iconDirection = "down",
			radius = theme.radius.pill,
			size = "sm",
			-- Out of the middle on a phone, where it covered the buttons under a reply.
			anchor = Vector2.new(theme.handheld and 1 or 0.5, 1),
			position = UDim2.new(theme.handheld and 1 or 0.5, theme.handheld and -theme.space.page or 0, 1, -theme.space.sm),
			zIndex = theme.z.raised,
			onClick = function() view.toLatest() end,
		})
		function view.toLatest()
			view.pinned, view.promptFocus = true, nil
			reading, chunkReading = nil, nil
			unread, unreadFailures = 0, 0
			move(math.max(scroll.instance.AbsoluteCanvasSize.Y - scroll.instance.AbsoluteWindowSize.Y, 0))
			view.repin()
		end
		latest.instance.Visible = false
		local latestText
		local function updateLatest()
			local shown = not view.pinned and not view.welcomeCard
			if shown and not latest.instance.Visible then P.pop(latest.instance) end
			latest.instance.Visible = shown
			local counts = {}
			if unread > 0 then counts[#counts + 1] = util.pluralise(unread, "new message") end
			if unreadFailures > 0 then counts[#counts + 1] = util.pluralise(unreadFailures, "failure") end
			local text = theme.handheld and (#counts > 0 and table.concat(counts, ", ") or "Latest") or #counts > 0 and (table.concat(counts, ", ") .. " - Jump to latest") or "Jump to latest"
			if text ~= latestText then latestText = text; latest.setText(text) end
		end

		-- The prompt that owns the top of the page. A step can land near the end,
		-- where the page cannot scroll far enough; remember what was asked for.
		local function promptIndex()
			local prompts = view.prompts
			-- Following the end always reads the newest prompt, including after a send.
			if view.pinned then view.promptFocus = nil; return #prompts end
			if view.promptFocus then
				for index, prompt in ipairs(prompts) do if prompt.id == view.promptFocus then return index end end
				view.promptFocus = nil
			end
			local edge = scroll.instance.CanvasPosition.Y + theme.space.lg + 1
			local low, high = 1, #prompts + 1
			while low < high do
				local middle = math.floor((low + high) / 2)
				local top = viewport.top(prompts[middle].root)
				if top and top <= edge then low = middle + 1 else high = middle end
			end
			return math.max(1, low - 1)
		end
		local function syncNavigator()
			local prompts = view.prompts
			-- Short windows and short conversations keep every line for the words.
			local room = parent.AbsoluteSize.Y
			local wanted = props.navigator ~= false and #prompts > 3 and not view.welcomeCard
				and (room <= 0 or room >= navigator.height * 6)
			if navigator.setVisible(wanted) then
				local size, taken = props.size or UDim2.new(1, 0, 1, 0), wanted and navigator.height or 0
				scroll.instance.Position = UDim2.fromOffset(0, taken)
				scroll.instance.Size = UDim2.new(size.X.Scale, size.X.Offset, size.Y.Scale, size.Y.Offset - taken)
			end
			if not wanted then return end
			local index = promptIndex()
			local range = scroll.instance.AbsoluteCanvasSize.Y - scroll.instance.AbsoluteWindowSize.Y
			navigator.set(index, #prompts, prompts[index].text,
				view.pinned and 1 or range > 0 and scroll.instance.CanvasPosition.Y / range or 0)
		end
		navigator = env.require("ui/chat/navigator").new(parent, {
			onStep = function(direction) stepPrompt(direction) end,
			onCurrent = function() local prompt = view.prompts[promptIndex()]; if prompt then view.jumpToPrompt(prompt.id) end end,
			onOutline = function() view.openOutline() end,
		})

		-- Use the layout's measured height rather than a circular automatic canvas
		-- calculation through deeply nested automatic-height activity cards.
		scroll.instance.AutomaticCanvasSize = Enum.AutomaticSize.None
		local function syncLayout()
			if destroyed or not visible or not scroll.instance.Parent then return end
			local previous = adjusting
			adjusting = true
			local height = scroll.layout.AbsoluteContentSize.Y
			local pad = scroll.instance:FindFirstChildOfClass("UIPadding")
			if pad then height = height + pad.PaddingTop.Offset + pad.PaddingBottom.Offset end
			if scroll.layout.AbsoluteContentSize.Y > 0 or view.order == 0 then
				local wanted = math.ceil(math.max(0, height))
				if scroll.instance.CanvasSize.Y.Offset ~= wanted then scroll.instance.CanvasSize = UDim2.fromOffset(0, wanted) end
			end
			if view.pinned then
				move(view.welcomeCard and 0 or math.max(scroll.instance.AbsoluteCanvasSize.Y - scroll.instance.AbsoluteWindowSize.Y, 0))
			elseif reading then
				local y = reading.y or 0
				local handle = reading.anchor and view.rows[reading.anchor]
				local chunkY = chunkReading and viewport.restoreAnchor(chunkReading)
				if chunkY then y = chunkY
				elseif handle and handle.root.Parent then
					if reading.reveal then
						reading.reveal = nil
						local offset = viewport.offset(handle.root)
						if offset then y = math.max(0, offset - (reading.offset or 0)); reading.y = y end
					else
						y = scroll.instance.CanvasPosition.Y + handle.root.AbsolutePosition.Y
							- scroll.instance.AbsolutePosition.Y - (reading.offset or 0)
					end
				end
				move(y)
			end
			updateLatest()
			adjusting = previous
			viewport.wake()
			syncNavigator()
		end

		local function follow(force)
			if destroyed or not visible then return end
			if force then view.pinned = true; reading, chunkReading = nil, nil; unread, unreadFailures = 0, 0 end
			if layoutQueued then return end
			layoutQueued = true
			clock.delay(0, function()
				if destroyed then return end
				syncLayout(); layoutQueued = false
			end)
		end
		scroll.layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function() follow() end)
		scroll.instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() follow() end)
		scroll.instance:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(function() follow() end)
		scroll.instance:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(function() follow() end)

		-- Restoring a window preserves whether the reader was following new output.
		function view.repin()
			updateLatest()
			follow()
		end

		scroll.instance:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			local y = scroll.instance.CanvasPosition.Y
			local upward, moved = y < previousY - 0.5, y ~= previousY
			previousY = y
			-- With deferred signals, move() has already returned when its own change
			-- arrives. That echo is not the reader scrolling.
			if destroyed or adjusting or not visible or not moved then return end
			-- Even a small upward scroll means read here. A generous bottom threshold
			-- otherwise grabs the wheel back and snaps the reader down on the next row.
			-- Replay slices can arrive during a native swipe. Programmatic moves already
			-- carry adjusting; replay must not suppress the reader's changed position.
			-- The welcome card follows its top only until the reader scrolls its content.
			view.pinned = view.welcomeCard and y <= theme.space.hair
				or (not view.welcomeCard and not upward and scroll.atBottom(theme.space.hair))
			if view.pinned then unread, unreadFailures = 0, 0 end
			view.promptFocus = nil
			updateLatest()
			remember()
			syncNavigator()
		end)

		-- Where reading stopped: one line above the first reply that arrived while the
		-- reader was elsewhere. It stays until the next prompt or a later gap.
		local unreadMark
		local function clearUnreadMark()
			if unreadMark then unreadMark:Destroy(); unreadMark = nil end
		end
		local function markUnread(reply)
			clearUnreadMark()
			unreadMark = P.row(scroll.instance, { name = "UnreadMark", size = UDim2.new(1, 0, 0, theme.text.caption.height),
				gap = theme.space.sm, layoutOrder = reply.root.LayoutOrder - 1 })
			for order = 1, 3, 2 do
				P.frame(unreadMark, { name = "Line", size = UDim2.new(0, 0, 0, theme.stroke.hair), flex = "Fill",
					bg = theme.color.accentMuted, layoutOrder = order })
			end
			P.text(unreadMark, { name = "UnreadLabel", text = "New", role = "caption", color = theme.color.accent, auto = "X",
				size = UDim2.new(0, 0, 1, 0), layoutOrder = 2 })
		end

		-- Every other order stays free, so the unread mark fits above a row that a
		-- preview created earlier.
		local function nextOrder()
			view.order = view.order + 2
			return view.order
		end

		-- Rows that arrive while someone watches slide in; replayed history does not.
		local function arriving()
			local options = util.copy(props)
			options.enter = not view.replaying
			return options
		end

		local function openRun()
			if not view.run then
				view.run = message.toolRun(scroll.instance, nextOrder(), view.turnAt or (view.renderingEvent and view.renderingEvent.at))
				if view.replaying then view.run.pause() end
			end
			return view.run
		end

		-- A line that collected nothing was only a status, and leaves with it.
		local function closeRun(at, stopped)
			local run = view.run
			view.run = nil
			if not run then return end
			if #run.steps > 0 then run.complete(at, stopped) else run.root:Destroy() end
		end

		-- Anything the agent says ends the work above it, so a conversation reads in the
		-- order it happened: words, the work they led to, and the next words.
		local function speak(at, said)
			at = at or clock.ms()
			local worked = view.run and #view.run.steps > 0
			closeRun(at)
			-- Until something was done or said, the clock counts from the question.
			if view.turnAt and (said or worked) then view.turnAt = at end
		end

		local function showsThoughts() return config.get("ui.showReasoning", true) ~= false end

		-- Thinking belongs above the words it led to, also when it arrives after them.
		local function thinkingRun()
			local preview = view.preview
			if not preview or not preview.textHandle then return openRun() end
			if not preview.above or not preview.above.root.Parent then
				preview.above = message.toolRun(scroll.instance, preview.textHandle.root.LayoutOrder - 1, preview.startedAt)
				preview.above.complete()
			end
			return preview.above
		end

		local function appendThought(event)
			local preview = view.preview
			local step = preview and preview.id == event.streamId and preview.thought or nil
			if step then preview.thought = nil end
			local run = step and step.run or thinkingRun()
			step = step or run.thought or run.think()
			run.thought = step
			local chunks = step.thoughtChunks or {}
			local store = view.session and view.session.transcript
			local source = event.transcriptId and store and store.get(event.transcriptId) or event
			chunks[#chunks + 1] = { id = event.transcriptId, text = source.text, truncated = source.textTruncated }
			setThoughtChunks(step, chunks)
			track(step, event)
		end

		local function agentFor(event)
			if not event.id then return nil end
			view.agents[event.id] = view.agents[event.id] or openRun().delegate(event)
			return view.agents[event.id]
		end

		-- A retry, a switch or a compaction: a step of the turn it happened in.
		local function note(event, tone, text)
			if view.run or view.turnAt then track(openRun().note(tone, text), event)
			else message.notice(scroll.instance, { tone = tone, text = text }, nextOrder()) end
		end

		local function clearWorking()
			if view.working then
				pcall(function() view.working.root:Destroy() end)
				view.working = nil
			end
		end

		-- Transient rows always belong at the end of the transcript, so they take orders
		-- no real row will reach. Otherwise work that starts while one is up sorts below it.
		local TASKS_ORDER = 2147483647
		local WORKING_ORDER = TASKS_ORDER - 1

		local function showStatus(text)
			-- The answer is there; saving it is not worth a line under it.
			if view.answered then return end
			if view.turnAt then openRun().set(text); return end
			if not view.working then
				local request = view.session and view.session.liveRequest
				view.working = message.working(scroll.instance, WORKING_ORDER, request and request.at)
			end
			view.working.set(text)
		end

		-- Delegated tasks can outlive the call and the turn that started them.
		local function syncTasks()
			local count = view.replaying and 0 or util.count(view.agents)
			if count == 0 then
				if view.tasks then view.tasks.root:Destroy(); view.tasks = nil end
				return
			end
			view.tasks = view.tasks or message.tasks(scroll.instance, TASKS_ORDER, props.onTasks)
			view.tasks.set(count)
		end

		local function clearPreview()
			local preview = view.preview; view.preview = nil
			if not preview then return end
			if preview.textHandle then
				preview.textHandle.root:Destroy()
				-- Nothing was said after all, so the work above is still the current work.
				local above, below = preview.above, view.run
				if above and above.root.Parent and not (below and #below.steps > 0) then
					if below then below.root:Destroy() end
					view.run = above
				end
			end
			if preview.thought then
				local run = preview.thought.run
				run.drop(preview.thought)
				if #run.steps == 0 and not (view.run == run and view.turnAt) then
					if view.run == run then view.run = nil end
					run.root:Destroy()
				end
			end
		end

		local function showPreview(event)
			if not event.streamId then return end
			if view.preview and view.preview.id ~= event.streamId then clearPreview() end
			if not view.preview then view.preview = { id = event.streamId } end
			local preview = view.preview
			view.model = event.model or view.model
			-- Older preview producers only supplied an aggregate limit flag.
			local reasoningLimited = event.reasoningLimited == true or (event.reasoningLimited == nil and event.limited == true)
			local textLimited = event.textLimited == true or (event.textLimited == nil and event.limited == true)
			if util.trim(event.reasoning or "") ~= "" and showsThoughts() then
				preview.thought = preview.thought or thinkingRun().think()
				local suffix = reasoningLimited and "\n\n[Reasoning preview shortened.]" or ""
				preview.thought.run.setThought(preview.thought, event.reasoning .. suffix, reasoningLimited)
			end
			local writing = util.trim(event.text or "") ~= ""
			if writing then
				if not preview.textHandle then
					preview.startedAt = view.turnAt
					preview.above = view.run and #view.run.steps > 0 and view.run or nil
					speak()
					preview.textHandle = message.agent(scroll.instance, "", nextOrder(), view.model, arriving())
				end
				preview.textHandle.setModel(view.model)
				local suffix = textLimited and "\n\n[Reply preview shortened; waiting for the completed response.]" or ""
				preview.textHandle.stream(event.text .. suffix)
			end
			showStatus(writing and "Writing" or "Thinking")
			follow()
		end

		local function showWelcome()
			local dock = props.homeDock and props.homeDock() or nil
			props.dock = dock
			view.welcomeCard = env.require("ui/panels/home").card(scroll.instance, nextOrder(), props)
			if props.onHome then props.onHome(view.welcomeCard, dock ~= nil) end
		end

		function view.empty()
			view.generation = view.generation + 1
			if view.replay then view.replay.events, view.replay.pending = {}, {} end
			view.replaying, view.replay = false, nil
			clearPreview()
			dropWelcome()
			scroll.clear()
			view.order = 0
			view.lastRenderedId = 0
			view.tools = {}
			view.agents = {}
			view.working, view.tasks = nil, nil
			view.run, view.turnAt, view.answered = nil, nil, nil
			view.agentHandle = nil
			view.recovery, view.suggestions = nil, nil
			view.model = nil
			view.pinned = true
			view.rows, view.runs, view.prompts = {}, {}, {}
			view.promptFocus = nil; rowsChanged(); unreadMark = nil
			view.historyNotice, view.issue, view.retentionRevision = nil, nil, nil
			reading, chunkReading = nil, nil
			unread, unreadFailures = 0, 0
			adjusting = true
			scroll.instance.CanvasSize = UDim2.fromOffset(0, 0)
			move(0)
			adjusting = false
			latest.instance.Visible = false
		end


		-- The empty conversation shows the greeting and activity card. Provider setup
		-- stays beside the composer, where it remains visible after messages exist.
		function view.greeting()
			if destroyed or not visible then return end
			dropWelcome()
			showWelcome()
			move(0)
		end

		-- Bound the live rows as well as the saved log. A delegated task keeps the call
		-- that started it until its own report has left the history.
		local function prune()
			local store = view.session and view.session.transcript
			if not store or view.retentionRevision == store.revision then return end
			-- At the history limit every new event releases an old one. Visit only the
			-- rows that left; a view that fell behind checks everything once.
			local gone = view.retentionRevision and store.removedSince(view.retentionRevision)
			local complete = gone == nil
			view.retentionRevision = store.revision
			if complete then
				gone = {}
				for id in pairs(view.rows) do if not store.get(id) then gone[#gone + 1] = id end end
			end
			local touched = {}
			for _, id in ipairs(gone) do
				local handle = view.rows[id]
				if handle then
					view.rows[id] = nil; rowsChanged()
					handle.transcriptIds[id] = nil
					if handle.run then
						handle.run.ids[id] = nil
						touched[handle.run.root] = handle.run
						if handle.thoughtChunks and next(handle.transcriptIds) then
							local kept = {}
							for _, chunk in ipairs(handle.thoughtChunks) do
								if not chunk.id or store.get(chunk.id) then kept[#kept + 1] = chunk end
							end
							setThoughtChunks(handle, kept)
						end
						handle.run.release(handle)
					elseif handle.root.Parent and not next(handle.transcriptIds) then handle.root:Destroy() end
				end
			end
			for root, run in pairs(complete and view.runs or touched) do
				if not (view.run == run and view.turnAt) and #run.steps == 0 then
					if view.run == run then view.run = nil end
					root:Destroy(); view.runs[root] = nil
				end
			end
			local first = 1
			while view.prompts[first] and not store.get(view.prompts[first].id) do first = first + 1 end
			if first > 1 then view.prompts = util.slice(view.prompts, first) end
			for id, handle in pairs(view.tools) do if not handle.root.Parent then view.tools[id] = nil end end
			for id, handle in pairs(view.agents) do if not handle.root.Parent then view.agents[id] = nil end end
			if view.run and view.run.thought and not view.run.thought.list then view.run.thought = nil end
			if view.agentHandle and not view.agentHandle.root.Parent then view.agentHandle = nil end
			local notes = {}
			if store.omitted.conversation > 0 then notes[#notes + 1] = "Older messages reached the saved-history limit. Recent messages remain available." end
			if store.omitted.activity + store.omitted.lifecycle > 0 then notes[#notes + 1] = "Older activity details were removed to keep this conversation responsive." end
			if store.recovered > 0 then notes[#notes + 1] = "Some messages were recovered from saved context." end
			if #notes > 0 then
				if not view.historyNotice then
					view.historyNotice = P.text(scroll.instance, { name = "HistoryNotice", role = "caption", wrap = true,
						auto = "Y", color = theme.color.textTertiary, layoutOrder = -2 })
				end
				view.historyNotice.Text = table.concat(notes, " ")
			end
			follow()
		end

		-- One-tap answers under the newest reply, while it is still the newest.
		local function clearSuggestions()
			if view.suggestions then view.suggestions:Destroy(); view.suggestions = nil end
		end
		local function suggest()
			clearSuggestions()
			local actions, log = props.actions, view.session and view.session.log
			if not actions or not log or config.get("ui.suggestReplies", true) == false then return end
			local reply
			for index = #log, 1, -1 do
				local kind = log[index].kind
				if kind == "assistant:text" then reply = log[index]; break end
				if kind == "user" or kind == "error" or kind == "abort" then return end
			end
			if not reply or reply.intermediate == true then return end
			local options = env.require("runtime/reply_options").parse(reply.text)
			if #options == 0 then return end
			local row = P.row(scroll.instance, { name = "SuggestedReplies", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				wrap = true, gap = theme.space.xs, layoutOrder = view.order + 1 })
			view.suggestions = row
			for index, option in ipairs(options) do
				local chip = P.button(row, { name = "SuggestedReply", text = option.label, raw = true, variant = "secondary", size = "sm",
					radius = theme.radius.pill, layoutOrder = index,
					onClick = function() if actions.send(option.send) then clearSuggestions() end end })
				if not view.replaying then P.pop(chip.instance) end
			end
			follow()
		end
		local function clearRecovery()
			local actions = view.recovery
			view.recovery = nil
			if actions then pcall(function() actions:Destroy() end) end
		end
		-- Loading older history can render an old failure after a newer reply.
		local function newest(event)
			return not event.transcriptId or event.transcriptId > view.lastRenderedId
		end
		local function recoverable(event, options, order)
			if newest(event) then
				clearRecovery()
				options.onContinue, options.onModel = props.onContinue, props.onModel
				options.onRetry = props.actions and function() props.actions.retryLast() end or nil
			end
			local handle = message.notice(scroll.instance, options, order)
			if handle.actions then view.recovery = handle.actions end
		end
		-- One event in, one row out. Anything not listed is deliberately ignored:
		-- the log carries more than a transcript should show.
		function view.render(event)
			if destroyed or not visible then return end
			view.renderingEvent = event
			-- Home gives way to whatever the conversation says first. A reply can come
			-- before any prompt, and would otherwise share Home's short strip.
			if view.welcomeCard and (event.kind == "assistant:text" or event.kind == "assistant:preview")
				and util.trim(event.text or event.reasoning or "") ~= "" then dropWelcome() end
			if (event.kind == "user" or event.kind == "turn:start") and newest(event) then clearRecovery(); clearSuggestions() end
			if event.kind == "user" or event.kind == "turn:start" or event.kind == "request:start" or event.kind == "tool:call" then view.answered = nil end
			if event.kind == "user" then
				clearPreview()
				clearWorking()
				closeRun(event.at)
				view.turnAt = view.turnAt and event.queued == true and (event.at or clock.ms()) or nil
				if view.welcomeCard then
					dropWelcome()
				end
				view.agentHandle = nil
				clearUnreadMark()
				local outline = env.require("runtime/conversation_outline")
				local options = util.copy(props)
				options.sentAt, options.startsTurn = outline.when(event.at), #view.prompts > 0
				options.eventId, options.enter = event.transcriptId, not view.replaying
				local handle = message.user(scroll.instance, event.text, nextOrder(), options)
				if event.transcriptId then
					view.prompts[#view.prompts + 1] = { id = event.transcriptId, root = handle.root,
						text = outline.prompt(event.text) }
				end
				follow(not view.replaying)
			elseif event.kind == "turn:start" then
				view.turnAt = event.at or clock.ms()
				if not view.replaying then showStatus("Working"); follow() end
			elseif event.kind == "turn:end" then
				clearPreview()
				clearWorking()
				closeRun(event.at)
				view.turnAt = nil
				if not view.replaying then suggest() end
				follow()
			elseif event.kind == "status" then
				if event.text and event.text ~= "Ready" then
					showStatus(event.text)
					follow()
				elseif event.text == "Ready" then
					clearPreview()
					clearWorking()
				end
			elseif event.kind == "request:start" then
				clearPreview()
				view.model = event.model or event.provider
				-- Buffered HTTP provides no frames while the request is pending.
				showStatus("Waiting for " .. tostring(event.provider))
				follow()
			elseif event.kind == "assistant:preview" then
				showPreview(event)
			elseif event.kind == "assistant:complete" then
				clearPreview()
			elseif event.kind == "request:done" and event.error then
				clearPreview()
			elseif event.kind == "assistant:reasoning" then
				if util.trim(event.text or "") == "" or not showsThoughts() then return end
				appendThought(event)
				follow()
			elseif event.kind == "assistant:text" then
				local trimmed = util.trim(event.text or "")
				if trimmed ~= "" and trimmed ~= "..." and trimmed ~= "…" then
					clearWorking()
					view.model = event.model or view.model
					local update = event.intermediate == true
					local preview = view.preview
					local handle = preview and preview.id == event.streamId and preview.textHandle or nil
					speak(event.at, true)
					if handle then
						preview.textHandle = nil
						if update then handle.setUpdate() end
						handle.finish(event.text, view.model, event.outputTokens, event.requestMs)
						track(handle, event)
					else
						local options = arriving()
						options.update = update
						handle = message.agent(scroll.instance, event.text, nextOrder(), view.model, options)
						handle.setRequestMetrics(event.outputTokens, event.requestMs)
					end
					if not update then
						view.agentHandle = handle
						view.answered = event.final == true or nil
						handle.setEvent(event.transcriptId)
						if not view.replaying and not view.pinned then
							if unread == 0 then markUnread(handle) end
							unread = unread + 1
						end
					end
					follow()
				end
			elseif event.kind == "tool:call" then
				local run = openRun()
				run.thought = nil
				local step = run.call(event)
				track(step, event)
				view.tools[event.id or util.uid("tool")] = step
				follow()
			elseif event.kind == "tool:progress" then
				local step = event.id and view.tools[event.id]
				-- Older hosts may emit unaddressed progress. It is only unambiguous
				-- when a single call is open; never copy it onto unrelated parallel work.
				if not event.id and util.count(view.tools) == 1 then
					local _, only = next(view.tools)
					step = only
				end
				if step then step.run.progress(step, event.text) end
			elseif event.kind == "tool:result" or event.kind == "tool:error" then
				local failed = event.kind == "tool:error" or event.ok == false
				local step = view.tools[event.id] or openRun().call({ name = event.name })
				step.run.finish(step, event)
				track(step, event)
				if event.id then view.tools[event.id] = nil end
				if failed and not view.replaying and not view.pinned then unreadFailures = unreadFailures + 1 end
				follow()
			elseif event.kind == "subagent:start" then
				-- Part of the call that started it while that call is still open. A follow-up
				-- in the background has none and becomes a step of its own.
				local host = event.call and view.tools[event.call] or nil
				view.agents[event.id] = host and not host.agent and host.run.delegate(event, host) or openRun().delegate(event)
				track(view.agents[event.id], event)
				follow()
			elseif event.kind == "subagent:status" then
				local agent = view.agents[event.id]
				if agent then agent.update(event.text) end
			elseif event.kind == "subagent:text" then
				local agent = agentFor(event)
				if agent then track(agent.say(event.text), event) end
			elseif event.kind == "subagent:tool" then
				local agent = agentFor(event)
				if agent then track(agent.call(event), event) end
			elseif event.kind == "subagent:tool:done" then
				local agent = agentFor(event)
				if agent then track(agent.finish(event), event) end
				if event.ok == false and not view.replaying and not view.pinned then unreadFailures = unreadFailures + 1; follow() end
			elseif event.kind == "subagent:done" then
				local agent = agentFor(event)
				if agent then
					agent.report(event)
					track(agent, event)
					view.agents[event.id] = nil
					follow()
				end
			elseif event.kind == "request:retry" then
				note(event, "warn", string.format("%s: %s, retrying in %.1fs (attempt %d of %d)",
					tostring(event.provider), tostring(event.reason), event.wait or 0, event.attempt or 1, event.attempts or 1))
				-- A provider can ask for a minute. Say so, or the wait reads as a hang.
				if not view.replaying and (tonumber(event.wait) or 0) >= 2 then
					showStatus(string.format("Waiting %ds to retry %s", math.ceil(event.wait), tostring(event.provider)))
				end
				follow()
			elseif event.kind == "provider:switch" then
				note(event, "warn", string.format("%s failed, trying %s", tostring(event.from), tostring(event.to)))
				follow()
			elseif event.kind == "model:route" then
				note(event, "info", event.text or ("Selected model: " .. tostring(event.model) .. "."))
				follow()
			elseif event.kind == "compact" then
				local before, after = tonumber(event.before), tonumber(event.after)
				local text = "Older turns were summarised to stay inside the context budget."
				if before and after and before > after then
					text = string.format("Compacted context: about %s to %s tokens.",
						util.formatNumber(before), util.formatNumber(after))
				end
				note(event, "info", text)
				follow()
			elseif event.kind == "error" then
				clearPreview()
				clearWorking()
				closeRun(event.at)
				view.turnAt = nil
				recoverable(event, {
					tone = event.code == "output_limit" and "warn" or "bad",
					text = tostring(event.message),
				}, nextOrder())
				if not view.replaying and not view.pinned then unreadFailures = unreadFailures + 1 end
				follow()
			elseif event.kind == "abort" then
				clearPreview()
				clearWorking()
				closeRun(event.at, true)
				view.turnAt = nil
				recoverable(event, { tone = "warn", text = "Stopped." }, nextOrder())
				follow()
			elseif event.kind == "cleared" then
				view.empty()
				view.greeting()
			end
		end

		local function render(event)
			local ok, err = pcall(view.render, event)
			if ok and not view.replaying then ok, err = pcall(syncTasks) end
			if event.transcriptId then view.lastRenderedId = math.max(view.lastRenderedId, event.transcriptId) end
			view.renderingEvent = nil
			if not ok then
				env.require("runtime/log").warn("ui", "transcript row failed: " .. tostring(event.kind), err)
				if not view.issue then
					view.issue = P.text(scroll.instance, { name = "TranscriptIssue", role = "caption", wrap = true,
						auto = "Y", color = theme.color.warn, layoutOrder = -1,
						text = "A row could not be displayed. Use Message options > Refresh conversation to redraw it." })
				end
				if event.text and (event.kind == "user" or event.kind == "assistant:text") then
					track({ root = P.text(scroll.instance, { name = "RecoveredText", text = event.text, role = "body",
						wrap = true, auto = "Y", layoutOrder = nextOrder() }) }, event)
				elseif event.kind == "tool:result" or event.kind == "tool:error" then
					local failed = event.kind == "tool:error" or event.ok == false
					track({ root = P.text(scroll.instance, { name = "RecoveredToolResult", text = tostring(event.name or "Tool") .. ": " .. tostring(event.text or event.error or "No result text retained."),
						role = "monoSmall", wrap = true, auto = "Y", color = failed and theme.color.danger or theme.color.textSecondary, layoutOrder = nextOrder() }) }, event)
					if failed and not view.replaying and not view.pinned then unreadFailures = unreadFailures + 1; follow() end
				end
			end
		end

		local function saveReading()
			if not view.session then return end
			if reading then
				view.session.viewState = util.copy(reading); view.session.viewState.pinned = view.pinned
			else remember() end
		end

		local function settleLive(session)
			if view.run then view.run.resume() end
			if session.busy then
				clearSuggestions()
				showStatus(session.status or "Working")
				if session.livePreview then render(session.livePreview)
				else
					clearPreview()
					if session.liveRequest then render(session.liveRequest) end
				end
				if session.transcript then for _, event in ipairs(session.transcript.live()) do render(event) end end
				-- The retained request starts before rate admission. Its replay must
				-- not overwrite the current waiting status with provider activity.
				if session.status == "Waiting for request rate limit" then showStatus(session.status) end
			else
				clearPreview(); clearWorking()
				closeRun(session.updatedAt); view.turnAt = nil
				suggest()
				for id, step in pairs(view.tools) do step.run.stale(step); view.tools[id] = nil end
				-- A background task keeps working after the turn that started it.
				for id, agent in pairs(view.agents) do
					if not (props.isTaskRunning and props.isTaskRunning(id)) then agent.run.stale(agent); view.agents[id] = nil end
				end
			end
			syncTasks()
		end

		-- Subscribe before the snapshot so no event can fall between the two. A full
		-- replay rebuilds every retained row. Returning to a suspended view copies
		-- only unseen events into the queue, so unchanged history takes no replay
		-- slices and the existing text remains ready immediately.
		local function startReplay(session, incremental)
			view.replaying = true
			local mine = view.generation
			local replay = { events = {}, cursor = 1, pending = {}, incremental = incremental == true }
			view.replay = replay
			-- New durable events queue in order; transient preview/progress is
			-- reconciled from current state at the end.
			view.unsubscribe = session.events:connect(function(event)
				if destroyed or view.session ~= session then return end
				if event.kind == "cleared" then
					render(event); follow(); return
				end
				-- The end of this conversation was replaced. Draw what is left and
				-- follow the message that takes its place.
				if event.kind == "rewound" then
					view.pinned = true; reading, chunkReading = nil, nil
					view.refresh(); return
				end
				if view.replaying then
					if event.kind == "user" then view.pinned = true; reading, chunkReading = nil, nil; unread, unreadFailures = 0, 0 end
					if event.transcriptId then
						local saved = session.transcript and session.transcript.get(event.transcriptId) or event
						if saved then replay.pending[#replay.pending + 1] = saved end
						if #replay.pending > 1024 and session.transcript then
							local kept = {}
							for _, pending in ipairs(replay.pending) do if session.transcript.get(pending.transcriptId) then kept[#kept + 1] = pending end end
							replay.pending = kept
						end
					end
				else render(event); prune() end
			end)
			if incremental then
				for _, event in ipairs(session.log or {}) do
					if not event.transcriptId or event.transcriptId > view.lastRenderedId then
						replay.events[#replay.events + 1] = util.copy(event)
					end
				end
			else replay.events = session.transcript and session.transcript.snapshot() or util.slice(session.log or {}, 1) end
			if #(session.log or {}) == 0 and not view.welcomeCard then view.greeting() end
			local function batch()
				if destroyed or not visible or view.generation ~= mine or view.session ~= session then return end
				local started, processed = clock.ms(), 0
				while processed < 12 do
					if replay.cursor > #replay.events then
						if #replay.pending == 0 then
							replay.events, replay.pending = {}, {}
							view.replaying, view.replay = false, nil
							settleLive(session); prune(); follow(); return
						end
						replay.events, replay.pending, replay.cursor = replay.pending, {}, 1
						replay.incremental = false
					end
					local event = replay.events[replay.cursor]
					replay.cursor, processed = replay.cursor + 1, processed + 1
					-- An incremental replay skips rows that survived the release: their
					-- geometry and content are already measured or mounted.
					local tracked = replay.incremental and event.transcriptId and view.rows[event.transcriptId]
					if not tracked and (not event.transcriptId or not session.transcript or session.transcript.get(event.transcriptId)) then render(event) end
					if destroyed or view.generation ~= mine then return end
					if clock.since(started) >= 6 then break end
				end
				prune(); follow()
				clock.delay(0, batch)
			end
			batch()
		end

		function view.attach(session, force)
			if destroyed then return end
			if view.session and view.session ~= session and view.session.setViewed then view.session.setViewed(view, false) end
			if session and session.setViewed then session.setViewed(view, visible) end
			if session and view.session == session and not force then
				-- A paused view (hidden window or another panel) returns through an
				-- incremental replay. It must not tear down its measured rows first.
				if visible and not view.unsubscribe then
					reading = session.viewState and util.copy(session.viewState) or reading
					view.pinned = not reading or reading.pinned ~= false
					startReplay(session, true)
					return
				end
				if not view.replaying then
					if session.busy then showStatus(session.status or "Working") else clearWorking() end
				end
				view.repin(); return
			end
			saveReading()
			if view.unsubscribe then view.unsubscribe(); view.unsubscribe = nil end
			-- One conversation gives way to another behind a short cover, not a cut.
			if visible and session and view.session and view.session ~= session then P.unveil(parent, theme.color.canvas) end
			view.empty(); view.session = session
			if not session then view.greeting(); return end
			reading = session.viewState and util.copy(session.viewState) or nil
			view.pinned = not reading or reading.pinned ~= false
			if not visible then return end
			startReplay(session, false)
		end

		function view.refresh() view.attach(view.session, true) end
		function view.jumpTo(id)
			if destroyed or not view.session or not view.session.transcript.get(id) then return false end
			view.pinned, view.promptFocus = false, nil
			chunkReading = nil
			reading = { pinned = false, anchor = id, reveal = true, offset = theme.space.sm, y = scroll.instance.CanvasPosition.Y }
			view.session.viewState = util.copy(reading)
			syncLayout()
			follow()
			-- Point at the destination briefly; a jump otherwise looks like a cut.
			local target = view.rows[id] and view.rows[id].root
			if target and target.Parent then
				if view.jumpMark then view.jumpMark:Destroy() end
				local mark = P.stroke(target, theme.color.accent, theme.stroke.focus)
				mark.Name = "JumpMark"; view.jumpMark = mark
				clock.delay(0.9, function()
					if mark.Parent then P.animate(mark, "hover", { Transparency = 1 }) end
				end)
				clock.delay(1.4, function()
					mark:Destroy()
					if view.jumpMark == mark then view.jumpMark = nil end
				end)
			end
			return true
		end

		function view.jumpToPrompt(id)
			if not view.jumpTo(id) then return false end
			view.promptFocus = id; syncNavigator()
			return true
		end
		-- Back first returns to the start of the answer being read, then leaves it.
		stepPrompt = function(direction)
			local prompts, index = view.prompts, promptIndex()
			if #prompts == 0 or destroyed or not visible then return false end
			if direction > 0 then
				if index >= #prompts then view.toLatest(); return true end
				return view.jumpToPrompt(prompts[index + 1].id)
			end
			local top = viewport.top(prompts[index].root)
			local inside = view.promptFocus == nil and top and scroll.instance.CanvasPosition.Y - top > theme.space.lg
			return view.jumpToPrompt(prompts[inside and index or math.max(1, index - 1)].id)
		end
		view.stepPrompt = stepPrompt
		function view.openOutline()
			local session = view.session
			if not session then return nil end
			local current = view.prompts[promptIndex()]
			return env.require("ui/chat/outline").open(session, current and current.id, function(id)
				if view.session == session then view.jumpToPrompt(id) end
			end)
		end

		-- Coming back from a hidden window or another panel keeps the measured
		-- spacers and reconciles only the events that arrived while the view was
		-- released. A conversation cleared while hidden has no retained rows left to
		-- trust, so it takes the full rebuild; the transcript is empty, so that costs
		-- nothing. A switched session has already been emptied by attach.
		local function resume()
			local session = view.session
			if not session then view.attach(nil, true); return end
			if view.lastRenderedId > 0 and session.transcript then
				local retained = false
				for id in pairs(view.rows) do if session.transcript.get(id) then retained = true; break end end
				-- Clear may have been followed by new messages while hidden. No old row
				-- survives that reset; never display the old conversation beside the new.
				if not retained then view.attach(session, true); return end
			elseif view.order > 0 and #(session.log or {}) == 0 then view.attach(session, true); return end
			startReplay(session, true)
		end

		function view.setVisible(value)
			value = value == true
			if destroyed or visible == value then return end
			saveReading()
			visible = value
			if view.session and view.session.setViewed then view.session.setViewed(view, value) end
			viewport.setVisible(value)
			if view.run then if value then view.run.resume() else view.run.pause() end end
			-- Keep the bounded rendered reading window, expanded sections and live
			-- preview intact. Pause subscriptions and drawing until this view returns.
			if not value then
				if view.unsubscribe then view.unsubscribe(); view.unsubscribe = nil end
				clearWorking()
				view.generation = view.generation + 1
				view.replaying, view.replay = false, nil
			else resume() end
		end
		local function cleanup()
			if destroyed then return end
			if view.session and view.session.setViewed then view.session.setViewed(view, false) end
			saveReading(); destroyed = true
			view.generation = view.generation + 1
			if view.replay then view.replay.events, view.replay.pending = {}, {} end
			view.replaying, view.replay = false, nil
			if view.unsubscribe then view.unsubscribe(); view.unsubscribe = nil end
			viewport.destroy()
			view.rows, view.runs, view.tools, view.agents = {}, {}, {}, {}
			view.preview, view.working, view.tasks, view.agentHandle, view.run = nil, nil, nil, nil, nil
			view.prompts, indexed = {}, {}
			pcall(function() latest.instance:Destroy(); navigator.root:Destroy() end)
		end
		scroll.instance.Destroying:Connect(cleanup)
		function view.destroy()
			cleanup()
			pcall(function() scroll.instance:Destroy() end)
		end

		return view
	end

	return M
end
