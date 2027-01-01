-- The turn loop.
--
-- Send the conversation, run whatever tools come back, repeat until the model
-- answers in prose or a limit stops it. Everything around that -- provider
-- failover, compaction, repeat detection, usage, the event stream -- is here
-- because it all has to interleave with the same loop, and splitting it would
-- mean threading state through five modules to achieve the same thing.
return function(env)
	local util = env.require("runtime/util")
	local config = env.require("runtime/config")
	local clock = env.require("runtime/clock")
	local log = env.require("runtime/log")
	local prompt = env.require("agent/prompt")
	local registry = env.require("agent/registry")
	local usage = env.require("agent/usage")
	local responseRate = env.require("runtime/response_rate")
	local hooks = env.require("agent/hooks")
	local providers = env.require("provider/registry")
	local chat = env.require("provider/chat")
	local stream = env.require("agent/stream")
	local toolCatalog = env.require("provider/tool_catalog")

	local M = {}

	-- A refused repeat usually makes a model change course. One that asks for the same
	-- call this many more times will not, and an unlimited turn has no step limit to end it.
	local REPEAT_REFUSALS = 5

	local function stopped(session)
		session.emit("abort", {})
		session.emit("status", { text = "Ready" })
		return "Stopped."
	end

	local function failed(session, text)
		session.emit("turn:end", { text = text, failed = true })
		session.emit("status", { text = "Ready" })
		return text
	end

	local function argumentSignature(value, depth)
		if type(value) ~= "table" then return util.encode(value) end
		if (depth or 0) > 24 then return util.encode(value) end
		local parts = {}
		for _, key in ipairs(util.keys(value, true)) do
			parts[#parts + 1] = type(key) .. ":" .. util.encode(key) .. ":" .. argumentSignature(value[key], (depth or 0) + 1)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end

	local function callSignature(calls)
		local parts = {}
		for _, call in ipairs(calls or {}) do
			local fn = call["function"] or {}
			local args = type(fn.arguments) == "table" and fn.arguments or util.decode(fn.arguments or "{}")
			-- JSONDecode does not distinguish empty [] and {}. Keep the original
			-- signature in that case rather than refusing a different operation.
			local ambiguous = type(fn.arguments) == "string"
				and (fn.arguments:find("%[%s*%]") or fn.arguments:find("{%s*}"))
			parts[#parts + 1] = tostring(fn.name) .. "(" .. (args and not ambiguous and argumentSignature(args) or tostring(fn.arguments)) .. ")"
		end
		table.sort(parts)
		return table.concat(parts, "|")
	end

	local function waitingForSubagents(calls)
		if #calls == 0 then return false end
		for _, call in ipairs(calls) do
			local fn = call["function"] or {}
			if fn.name ~= "agent_status" then return false end
			local args = type(fn.arguments) == "table" and fn.arguments or util.decode(fn.arguments or "")
			local seconds = type(args) == "table" and args.wait_seconds
			if type(seconds) ~= "number" or seconds < 1 or seconds > 30 or seconds ~= math.floor(seconds) then return false end
		end
		return true
	end

	local function delegationReminder(session)
		local children = env.loadedModules and env.loadedModules["agent/subagent"]
		if not children then return nil end
		local pending = children.pending(session)
		if #pending == 0 then return nil end
		local lines = { "[UAI delegation status] Internal update: " .. #pending .. " subagent task(s) still require coordination." }
		for index = 1, math.min(24, #pending) do
			local record = pending[index]
			lines[#lines + 1] = tostring(record.id) .. ": " .. tostring(record.status)
				.. ((record.status == "running" or record.status == "queued") and "" or " (report not collected)")
		end
		if #pending > 24 then lines[#lines + 1] = tostring(#pending - 24) .. " more; list them with agent_status." end
		lines[#lines + 1] = "Continue your independent work and check subagents periodically with agent_status. "
			.. "Use a bounded wait of 1-30 seconds only when no independent work remains. Read each finished report by exact ID "
			.. "through its final page and incorporate it before the final answer. This is an internal coordination update, not a new user request."
		return table.concat(lines, "\n")
	end

	-- A turn that has been working through its micro-goals goes on to the next one rather
	-- than stopping after each. It never begins a plan that was only written down, never
	-- talks over a question, and asks again only after the board has moved.
	local GOAL_CONTINUATIONS = 24
	local function goalMark(value) return value and (tostring(value.id) .. ":" .. tostring(value.revision)) or nil end
	local function goalWatch(session)
		local micro = env.require("runtime/micro_goals")
		local requested = session.goalTurn == true; session.goalTurn = nil
		local seen, used = not requested and goalMark(session.goals) or nil, 0
		local before = session.goals and micro.counts(session.goals).done or 0
		local boardId = session.goals and session.goals.id
		return function(displayed, offered)
			local value = session.goals
			if not value or session.headless or not offered or used >= GOAL_CONTINUATIONS
				or config.get("agent.goalContinue", true) == false then return nil end
			if goalMark(value) == seen or util.trim(displayed):sub(-1) == "?" then return nil end
			local text, standing = micro.continuation(value)
			if not text then return nil end
			if not requested and not standing.current and (standing.done == 0 or boardId == value.id and standing.done <= before) then return nil end
			return text, standing, function() seen, used = goalMark(value), used + 1 end
		end
	end

	-- One completion, walking the provider chain. Returns result, error, record.
	--
	-- A provider that fails is demoted by the registry and the next one is tried,
	-- so a rate-limited primary does not end the turn. Only when every candidate
	-- has failed does the turn fail, and the message names the first failure --
	-- which is almost always the informative one.
	local function complete(session, requestFor, recoverContext)
		local epoch = session.toolEpoch
		local function aborted() return session.toolEpoch ~= epoch or session.aborted() end
		local chain = providers.chain()
		if #chain == 0 then
			return nil, providers.admissionProblem()
		end

		local firstError
		for index, record in ipairs(chain) do
			if aborted() then return nil, "aborted" end
			if index > 1 then
				session.emit("provider:switch", {
					from = chain[index - 1].label,
					to = record.label,
					reason = firstError,
				})
			end

			local recovered = false
			while true do
				if aborted() then return nil, "aborted" end
				local function prepare()
					local request = requestFor(record)
					-- Hooks may edit nested messages and schemas. Keep those changes out
					-- of saved history, registered tools and later provider attempts.
					if hooks.count("preRequest") > 0 then request = util.deepCopy(request) end
					local payload = { record = record, request = request, session = session }
					hooks.run("preRequest", payload)
					return payload
				end
				local payload = prepare()
				if aborted() then return nil, "aborted" end
				local accounting = session.ctx.observeRequest(payload.request.messages, payload.request.tools, record)
				local maxTokens = payload.request.maxTokens or config.get("agent.maxTokens", 4096)
				local outputCeiling
				local window = env.require("provider/traits").contextWindow(record.model, record)
				if window then
					local available = math.floor(window - session.ctx.pressure(record))
					-- A fallback can have a much smaller window than the provider whose
					-- budget was checked before entering this chain. Give its removable
					-- history the same one recovery opportunity as an API refusal.
					if available < 1 and not recovered and recoverContext and recoverContext(record) then
						recovered = true
						if aborted() then return nil, "aborted" end
						payload = prepare()
						if aborted() then return nil, "aborted" end
						accounting = session.ctx.observeRequest(payload.request.messages, payload.request.tools, record)
						maxTokens = payload.request.maxTokens or config.get("agent.maxTokens", 4096)
						available = math.floor(window - session.ctx.pressure(record))
					end
					if available < 1 then
						firstError = firstError or "The prepared prompt exceeds this model's context window even after compaction. "
							.. "Use a larger-context model or reduce the enabled tools/standing instructions."
						break
					end
					maxTokens = tonumber(maxTokens) or 4096
					if maxTokens ~= maxTokens or maxTokens <= 0 or maxTokens == math.huge then maxTokens = 4096 end
					local margin = math.min(1024, math.floor(window * 0.02))
					outputCeiling = math.max(1, available - margin)
					maxTokens = math.min(maxTokens, outputCeiling)
				end
				local function requestAborted() return aborted() end
				if requestAborted() then return nil, "aborted" end
				local preview = stream.new(session, record.model, requestAborted)

				session.emit("request:start", {
					streamId = preview.id,
					provider = record.label,
					providerId = record.id,
					model = record.model,
					attempt = index,
					messages = #payload.request.messages,
					stream = payload.request.stream,
				})

				local started = clock.ms()
				local result, err, response = chat.complete(record, {
					sessionId = not session.headless and session.id or nil, session = session,
					messages = payload.request.messages,
					tools = payload.request.tools,
					toolChoice = payload.request.toolChoice,
					stream = payload.request.stream,
					temperature = payload.request.temperature,
					maxTokens = maxTokens,
					outputCeiling = outputCeiling,
					extra = payload.request.extra,
					aborted = requestAborted,
					onRetry = function(info)
						if aborted() then return end
						if info.rateLimit then
							if info.phase == "waiting" then session.emit("status", { text = "Waiting for request rate limit" })
							elseif info.phase == "admitted" then session.emit("status", { text = "Waiting for response" }) end
							return
						end
						session.emit("request:retry", {
							provider = record.label,
							attempt = info.attempt,
							attempts = info.attempts,
							wait = info.wait,
							status = info.status,
							reason = info.reason,
						})
					end,
					onFrame = function(frame)
						if aborted() then return end
						preview.feed(frame)
						if payload.request.onFrame then payload.request.onFrame(frame) end
					end,
				})
				local requestMs = clock.since(started)
				local outputTokens = responseRate.outputTokens(result and result.usage)
				preview.close()

				if aborted() then return nil, "aborted" end
				if result then
					session.emit("request:done", {
						streamId = preview.id,
						provider = record.label,
						model = result.model or record.model,
						ms = requestMs,
						streamed = result.streamed,
						via = result.via,
						finishReason = result.stopReason or result.finish,
					})
					local after = { result = result, record = record, session = session }
					hooks.run("postResponse", after)
					if util.trim(after.result.model) == "" then after.result.model = record.model end
					after.result.streamId = preview.id
					after.result.outputTokens, after.result.requestMs = outputTokens, requestMs
					return after.result, nil, record, accounting
				end

				session.emit("request:done", {
					streamId = preview.id,
					provider = record.label,
					model = record.model,
					ms = requestMs,
					error = err,
				})
				if err == "aborted" or session.aborted() then return nil, "aborted" end
				if (response and response.terminal) or env.require("net/http").terminal(err) then return nil, err, record, nil, response end
				-- Recover against the provider that actually refused the prompt, before
				-- failover. A smaller fallback model can have a different window.
				if recovered or not chat.contextOverflow(err) or not recoverContext or not recoverContext(record) then
					firstError = firstError or err
					break
				end
				recovered = true
			end
		end

		return nil, firstError or "every provider failed"
	end

	-- A reply that stopped before its completion marker. Nothing in it was used, so
	-- asking again cannot repeat an action. Lost responses, expired deadlines and
	-- streams in the wrong protocol are different failures and stay final.
	local CUT_OFF_LIMIT = 2
	local function cutOff(err)
		return tostring(err or ""):find("malformed_stream: stream ended before completion; missing", 1, true) ~= nil
	end
	-- Time and size tell a fixed connection limit apart from a random drop.
	local function received(response)
		local ms, body = tonumber(response and response.ms), response and response.body
		if not ms or type(body) ~= "string" then return nil end
		return string.format("after %s with %.1f KB received", util.formatDuration(ms), #body / 1024)
	end

	-- Compaction uses whatever provider is healthy, with no tools and a bounded
	-- handover. Account for its cost separately without teaching the main context
	-- estimator that this small, tool-free prompt was the conversation request.
	local function summariser(session, preferredRecord)
		return function(transcript, maxBytes)
			local epoch = session.toolEpoch
			local record = preferredRecord or providers.active()
			if not record then return nil end
			-- A handover is a working document, not a one-line recap. Let it use up
			-- to 3,072 output tokens when the folded history leaves that much room.
			local maxTokens = math.min(3072, math.max(64, math.floor((maxBytes or 2048) / 4)))
			local function draft(tokens)
				return {
					{ role = "system", content = prompt.compaction(tokens) },
					{ role = "user", content = transcript },
				}
			end
			local messages = draft(maxTokens)
			local window = env.require("provider/traits").contextWindow(record.model, record)
			if window then
				local available = math.floor(window - usage.estimateMessages(messages) - 64)
				if available < 16 then return nil end
				if available < maxTokens then maxTokens = available; messages = draft(maxTokens) end
			end
			if session.toolEpoch ~= epoch or session.aborted() then return nil end
			session.emit("status", { text = "Compacting context" })
			local result = chat.complete(record, { session = session,
				messages = messages,
				temperature = 0,
				maxTokens = maxTokens,
				outputCeiling = maxTokens,
				attempts = 1,
				onRetry = function(info)
					if not info.rateLimit or session.toolEpoch ~= epoch or session.aborted() then return end
					if info.phase == "waiting" then session.emit("status", { text = "Waiting for request rate limit" })
					elseif info.phase == "admitted" then session.emit("status", { text = "Compacting context" }) end
				end,
				aborted = function()
					return session.toolEpoch ~= epoch or session.aborted()
				end,
			})
			if session.toolEpoch ~= epoch or session.aborted() then return nil end
			if result then
				usage.record(result.usage, result.model or record.model, {
					accounting = result.accounting,
					prompt = usage.estimateMessages(messages),
					completion = usage.estimateText(result.content) + usage.estimateText(result.reasoning),
					-- A chat worker compacts on its own schedule, in the middle of the
					-- user's turn. Its tokens still belong to the session total, but
					-- they must not move the counters the conversation is showing.
					background = session.backgroundUsage == true,
				}, record)
				session.emit("usage", { session = usage.session, turn = usage.turn })
			end
			return result and result.finish ~= "length" and result.content or nil
		end
	end

	-- Runs one user prompt to completion. Returns the assistant's final text.
	function M.run(session, text, images)
		local ctx = session.ctx
		local maxTurns = session.maxTurns or config.get("agent.maxTurns", 24)
		local repeatLimit = config.get("agent.repeatLimit", 3)

		-- Unlimited tool calling. Two switches reach this and they are deliberately
		-- separate.
		--
		-- `agent.unlimitedTurns` is for the conversation the user is watching, so a
		-- session carrying its own step budget -- every subagent -- ignores it.
		-- `session.unlimited` is set by whoever created the session, which is how the
		-- dispatcher passes on `agent.subagentUnlimited`: a delegated child is lifted
		-- only when someone has asked for that in those words, because a child is the
		-- one session with nobody's attention on it.
		local unlimited = session.unlimited == true
			or (session.maxTurns == nil and config.get("agent.unlimitedTurns", false) == true)

		-- The wall-clock bound goes with the step limit rather than outliving it. A
		-- fifteen-minute ceiling left standing behind a switch labelled unlimited
		-- stops the same long job at roughly twice the step count and calls it running
		-- out of time -- the same wall wearing a different sign.
		-- Time spent waiting for the user's answer is not the agent's: a question left
		-- open for ten minutes would otherwise end the turn right after the answer.
		-- A subagent keeps the plain clock, because its caller's tool limit does too.
		local userWait = env.require("agent/user_wait")
		userWait.reset(session)
		local budgetEnd = not unlimited and clock.ms() + (session.budgetSeconds or 900) * 1000 or nil
		local function deadlineNow()
			if not budgetEnd or session.headless then return budgetEnd end
			return budgetEnd + userWait.total(session)
		end

		-- Turn totals belong to the turn the user started. A subagent runs this same
		-- loop, so without this guard every dispatch reset the counter the interface is
		-- showing, and a batch of them reset it repeatedly, mid-turn, to whatever the
		-- last child happened to have spent.
		if not session.headless then usage.startTurn() end
		ctx.pushUser(text, images)
		session.emit("turn:start", { turns = unlimited and 0 or maxTurns, unlimited = unlimited })
		-- Checkpoint the prompt before any provider call: a host crash mid-turn
		-- otherwise loses the message and, for a new chat, the whole conversation.
		if session.persist then session.persist() end

		local lastSignature, streak = "", 0
		local finalText = nil
		local cutOffNote
		-- Facts that change by themselves, read once per prompt, so a ticking clock
		-- does not add an update to every step of a long turn.
		local snapshot = {}
		local continueGoals = goalWatch(session)
		local vaultReady = false
		local turn = 0

		while unlimited or turn < maxTurns do
			turn = turn + 1
			local deadline = deadlineNow()
			if session.aborted() then
				return stopped(session)
			end
			if session.consumeQueued and session.consumeQueued(true, deadline) > 0 then lastSignature, streak = "", 0 end
			if session.aborted() then return stopped(session) end
			if deadline and clock.ms() >= deadline then
				session.emit("error", { message = "This turn ran out of time.", fatal = false })
				return failed(session, "I ran out of time on this turn. Ask me to continue if you want me to keep going.")
			end

			session.emit("status", { text = turn == 1 and "Thinking" or ("Working (step " .. turn .. ")") })

			local record = providers.chain()[1]
			-- Build the catalogue once so prompt guidance matches this request's scope.
			local exclude = session.toolExclude
			if session.named or session.headless then
				exclude = util.copy(exclude or {})
				exclude.conversation_rename = true
			end
			local profile = session.toolProfile or config.get("agent.toolProfile", "all")
			local requestToolNames = {}
			for _, tool in ipairs(registry.available({ only = session.toolFilter, groups = session.toolGroups,
				exclude = exclude })) do
				requestToolNames[tool.name] = true
			end
			-- Saved note titles join the prompt; look at the folder once per prompt at most.
			if not vaultReady and not session.headless and requestToolNames.vault_read then
				vaultReady = true
				local okVault, why = pcall(function() env.require("runtime/master_vault").refreshKnown(300000, { aborted = session.aborted }) end)
				if not okVault then log.warn("loop", "vault titles unavailable", why) end
				if session.aborted() then return stopped(session) end
			end
			local definitions = registry.definitions({
				only = session.toolFilter,
				groups = session.toolGroups,
				exclude = exclude,
				profile = profile,
			})
			-- A session may carry its own brief. A subagent does: it answers to the
			-- parent agent rather than to the user, so inheriting the main prompt
			-- would have it write a chat reply instead of a report.
			local systemText, live, promptRecord, promptModel, promptProvider
			local function requestFor(candidate)
				local model, provider = candidate and candidate.model, candidate and candidate.label
				if systemText == nil or candidate ~= promptRecord or model ~= promptModel or provider ~= promptProvider then
					local options = { tools = definitions, model = model, provider = provider, session = session, profile = profile, snapshot = snapshot,
						separateLive = true }
					options.opencodeCompatibility = candidate and candidate.api ~= "anthropic" and providers.isOpencodeZen(candidate) or false
					if type(session.systemPrompt) == "function" then
						systemText, live = session.systemPrompt(options)
					elseif type(session.systemPrompt) == "string" and util.trim(session.systemPrompt) ~= "" then
						systemText, live = session.systemPrompt, nil
					else
						systemText, live = prompt.build(options)
					end
					promptRecord, promptModel, promptProvider = candidate, model, provider
				end
				-- Moving state joins the newest message, so earlier ones stay cacheable.
				local sections = live
				if cutOffNote then
					sections = util.copy(live or {})
					sections[#sections + 1] = { key = "delivery", text = cutOffNote }
				end
				ctx.syncLive(sections)
				return { messages = ctx.wire(systemText), tools = definitions,
					stream = session.stream, onFrame = session.onFrame }
			end
			local request = requestFor(record)

			ctx.observeRequest(request.messages, request.tools, record)
			local before = ctx.tokens()
			local epoch = session.toolEpoch
			local function compactionAborted() return session.toolEpoch ~= epoch or session.aborted() end
			local summarise = config.get("agent.compaction", true) ~= false and summariser(session, record) or nil
			local summary = ctx.compact(summarise, { model = record and record.model, record = record, aborted = compactionAborted })
			if summary then session.emit("compact", { summary = summary, before = before, after = ctx.tokens() }) end
			if compactionAborted() then return stopped(session) end
			if session.consumeQueued and session.consumeQueued(false, deadline) > 0 then request = requestFor(record); lastSignature, streak = "", 0 end
			local function recoverContext(refusedRecord)
				if session.aborted() then return false end
				local prior = ctx.tokens()
				local recoverSummary = config.get("agent.compaction", true) ~= false and summariser(session, refusedRecord) or nil
				local folded = ctx.compact(recoverSummary, { model = refusedRecord.model, record = refusedRecord,
					force = true, aborted = compactionAborted })
				if not folded then return false end
				session.emit("compact", { summary = folded, before = prior, after = ctx.tokens() })
				return true
			end
			local result, err, usedRecord, accounting, response
			local cutOffs = 0
			while true do
				result, err, usedRecord, accounting, response = complete(session, requestFor, recoverContext)
				if result or not cutOff(err) or session.aborted() then break end
				cutOffs = cutOffs + 1
				local detail = received(response)
				if cutOffs > CUT_OFF_LIMIT or deadline and clock.ms() >= deadline then
					if cutOffs > 1 then
						err = tostring(err) .. " UAI tried " .. cutOffs .. " times" .. (detail and "; the last reply stopped " .. detail or "") .. "."
					elseif detail then err = tostring(err) .. " It stopped " .. detail .. "." end
					break
				end
				-- The same request would likely reach the same limit, so the next one asks
				-- for less. The note joins the newest message and leaves the cache intact.
				cutOffNote = string.format("Step %d, attempt %d: the connection cut off your reply before it finished. It was discarded and none of its tool calls ran. "
					.. "For your next reply only, think briefly and send much less: one small complete tool call, "
					.. "with large scripts split into sequential file_write/file_append calls or targeted file_edit edits.", turn, cutOffs)
				session.emit("request:retry", { provider = (usedRecord or record or {}).label or "Provider",
					reason = "reply cut off" .. (detail and " " .. detail or "") .. "; asking for a shorter one",
					wait = 0, attempt = cutOffs + 1, attempts = CUT_OFF_LIMIT + 1 })
			end
			cutOffNote = nil
			record = usedRecord or record

			if not result then
				if err == "aborted" then
					return stopped(session)
				end
				session.emit("error", { message = err, fatal = true })
				return failed(session, "I could not reach a provider. " .. tostring(err))
			end

			local spent = usage.record(result.usage, result.model or (record and record.model), {
				accounting = result.accounting,
				prompt = accounting and (accounting.history + accounting.estimate) or usage.estimateMessages(request.messages),
				completion = usage.estimateText(result.content) + usage.estimateText(result.reasoning),
				-- See the summariser above: a background session pays into the session
				-- total without moving the turn the user is watching.
				background = session.backgroundUsage == true,
			}, record)
			session.emit("usage", { session = usage.session, turn = usage.turn })

			if util.trim(result.reasoning) ~= "" then
				session.emit("assistant:reasoning", { text = result.reasoning, requestId = result.requestId, streamId = result.streamId, model = result.model })
			end
			local displayed = result.content or ""
			local coordination = #result.toolCalls == 0 and delegationReminder(session) or nil
			local executionCalls, immediate, askingUser
			if #result.toolCalls > 0 then
				env.require("provider/tool_calls").settle(result)
				executionCalls, immediate = toolCatalog.resolve(result, definitions)
				if requestToolNames.ask_user and result.finish ~= "length" then
					for index, call in ipairs(executionCalls) do
						if not immediate[index] and (call["function"] or {}).name == "ask_user" then askingUser = true; break end
					end
				end
			end
			local problem, code
			if #result.toolCalls == 0 then
				if result.finish == "length" then
					problem, code = "The provider reached its output limit before finishing this reply.", "output_limit"
				elseif result.finish == "content_filter" then
					displayed = displayed .. "\n\n[The provider filtered part of this reply.]"
				elseif util.trim(displayed) == "" then
					problem, code = "The provider finished without returning an answer or tool call.", "no_answer"
				end
			end
			local goalNote, goalStanding, goalContinued
			if #result.toolCalls == 0 and not coordination and not problem and result.finish ~= "content_filter"
				and (unlimited or turn < maxTurns) and not session.aborted() and not (deadline and clock.ms() >= deadline)
				and not (session.hasQueued and session.hasQueued()) then
				goalNote, goalStanding, goalContinued = continueGoals(displayed, requestToolNames.micro_goals_update)
			end
			if util.trim(displayed) ~= "" then
				local continuing = #result.toolCalls > 0 or coordination ~= nil or goalNote ~= nil
				session.emit("assistant:text", { text = displayed, intermediate = not problem and continuing and not askingUser,
					final = problem ~= nil or (not continuing and not (session.hasQueued and session.hasQueued())),
					requestId = result.requestId, streamId = result.streamId,
					model = result.model, outputTokens = result.outputTokens, requestMs = result.requestMs })
			end
			session.emit("assistant:complete", { streamId = result.streamId })

			-- Calibrate the context estimate against what the provider actually
			-- counted for this prompt, before the reply is stored: the real figure
			-- includes the system prompt and tool schemas the message estimate omits,
			-- so the next compaction check measures true window pressure.
			if spent and not spent.estimated then ctx.calibrate(spent.prompt, accounting) end
			if not problem or util.trim(result.content) ~= "" then ctx.pushAssistant(result) end
			if problem then
				session.emit("error", { message = problem, code = code, fatal = false })
				return failed(session, util.trim(displayed) ~= "" and displayed or problem)
			end

			if #result.toolCalls == 0 then
				if not unlimited and turn >= maxTurns and session.hasQueued and session.hasQueued() then break end
				local followups = session.consumeQueued and session.consumeQueued(true, deadline) or 0
				if session.aborted() then return stopped(session) end
				if deadline and clock.ms() >= deadline and session.hasQueued and session.hasQueued() then
					session.emit("error", { message = "This turn ran out of time.", fatal = false })
					return failed(session, "I ran out of time on this turn. Your queued follow-ups are waiting for Resume.")
				end
				if followups > 0 then
					lastSignature, streak = "", 0
				elseif coordination then
					-- A continuation message keeps Messages-compatible request order;
					-- it is not a user transcript event or a permanent system directive.
					ctx.push({ role = "user", content = coordination, internal = true })
					session.emit("status", { text = "Coordinating subagents" })
				elseif goalNote then
					goalContinued()
					lastSignature, streak = "", 0
					ctx.push({ role = "user", content = goalNote, internal = true })
					session.emit("status", { text = string.format("Continuing goals (%d of %d done)", goalStanding.done, goalStanding.total) })
				else
					finalText = displayed
					break
				end
			else
				-- Identical batches mean the model is stuck. Rather than let it burn the
				-- turn budget, the results are replaced with a refusal that names the
				-- problem, which is enough for most models to change tack.
				local signature = callSignature(executionCalls)
				-- A token-limited batch is never dispatched. It cannot count as an
				-- executed repeat and prevent a later complete version from running.
				if result.finish == "length" or waitingForSubagents(executionCalls) then
					lastSignature, streak = "", 0
				elseif signature == lastSignature then
					streak = streak + 1
				else
					lastSignature, streak = signature, 1
				end

				if streak >= repeatLimit then
					for index, call in ipairs(result.toolCalls) do
						local name = (call["function"] or {}).name or "tool"
						local refusal = "This exact call has already been made " .. tostring(streak) ..
							" times with the same arguments. It will not be run again. Change the approach, or answer with what you already know."
						-- Shown like any other refused call; without it the step looked empty.
						local shown = (executionCalls[index] or call)["function"] or {}
						local tool = registry.get(shown.name)
						session.emit("tool:call", { id = call.id, name = shown.name or name, group = tool and tool.group or nil,
							risk = tool and tool.risk or "read", arguments = shown.arguments })
						session.emit("tool:error", { id = call.id, name = shown.name or name, ok = false,
							error = "repeated call", ms = 0, text = refusal })
						ctx.pushToolResult(call.id, name, refusal)
					end
					session.emit("status", { text = "Breaking a repeat loop" })
					-- Names only: arguments can hold the user's own scripts, and logs get shared.
					local repeated = {}
					for _, call in ipairs(executionCalls) do repeated[#repeated + 1] = tostring((call["function"] or {}).name or "tool") end
					local names = util.ellipsis(table.concat(repeated, ", "), 120)
					log.warn("loop", "repeat limit hit on " .. names)
					if streak >= repeatLimit + REPEAT_REFUSALS then
						if session.persist then session.persist() end
						local note = string.format("Stopped: the model asked for the same call (%s) %d times in a row. "
							.. "Tell it what to do differently, or try another model.", names, streak)
						session.emit("error", { message = note, code = "repeat_loop", fatal = false })
						return failed(session, note)
					end
				else
					for index, call in ipairs(executionCalls) do
						local fn = call["function"] or {}
						local tool = registry.get(fn.name)
						session.emit("tool:call", {
							id = call.id,
							name = fn.name,
							group = tool and tool.group or nil,
							risk = tool and tool.risk or (immediate[index] and "read" or "write"),
							arguments = fn.arguments,
						})
					end

					session.emit("status", { text = result.finish == "length" and "Requesting smaller tool calls"
						or askingUser and #result.toolCalls == 1 and "Waiting for your answer" or #result.toolCalls == 1
						and env.require("runtime/tool_labels").describe((executionCalls[1]["function"] or {}).name).active
						or ("Running " .. util.pluralise(#result.toolCalls, "tool")) })

					-- The transcript sees a result as soon as that call finishes. Keep the
					-- model's results in original call order after the entire batch settles.
					local results
					if result.finish == "length" then
						-- Even a complete first call may depend on a later one that was cut
						-- off. Return a result for every id so the next request can recover.
						results = {}
						for index, call in ipairs(result.toolCalls) do
							results[index] = {
								id = call.id, name = (call["function"] or {}).name or "tool",
								ok = false, error = "truncated arguments", ms = 0,
								text = "The provider cut off this tool batch at its token limit. No calls in this batch ran. "
									.. "Send smaller complete calls; split large scripts into sequential file_write/file_append calls or targeted file_edit edits.",
							}
							session.emit("tool:error", results[index])
						end
					else
						local toolContext = session.toolContext()
						toolContext.requestToolNames = requestToolNames
						results = toolCatalog.runAll(executionCalls, immediate, toolContext, registry, function(outcome)
							session.emit(outcome.ok and "tool:result" or "tool:error", outcome)
						end)
					end

					for index, call in ipairs(result.toolCalls) do
						local outcome = results[index] or {
							id = call.id,
							name = (call["function"] or {}).name or "tool",
							ok = false,
							text = "The tool produced no result.",
						}
						ctx.pushToolResult(call.id, outcome.name, outcome.modelText or outcome.text)
					end
					if session.aborted() then
						if session.persist then session.persist() end
						return stopped(session)
					end
				end
				-- Checkpoint each settled batch (results or repeat refusals). Tools can
				-- run for minutes; a crash on a later step keeps every earlier one, and
				-- ctx.repair() answers any call that never recorded a result.
				if session.persist then session.persist() end
			end
		end

		if finalText == nil then
			session.emit("error", {
				message = "Reached the step limit of " .. tostring(maxTurns) .. ".",
				fatal = false,
			})
			finalText = "I reached this session's step limit before finishing. Tell me to continue and I will pick up where I stopped."
		end

		session.emit("turn:end", { text = finalText })
		session.emit("status", { text = "Ready" })
		return finalText
	end

	-- Compact on demand, outside a turn -- the composer's Compact now action. Uses
	-- the same summariser as the automatic path and forces a pass even when the
	-- conversation is under budget. Failed or non-reducing summaries preserve the
	-- conversation. Returns the summary, before/after estimates, and a no-op reason.
	function M.compact(session)
		local ctx = session.ctx
		local record = providers.active()
		local before = ctx.tokens()
		local epoch = session.toolEpoch
		local summary, reason = ctx.compact(summariser(session, record), { model = record and record.model,
			record = record, force = true, requireSummary = true,
			aborted = function() return session.toolEpoch ~= epoch or session.aborted() end })
		if summary then
			session.emit("compact", { summary = summary, before = before, after = ctx.tokens(), manual = true })
		end
		return summary, before, ctx.tokens(), reason
	end

	return M
end
