-- Bounded local summaries for the user; no model request or content inference.
return function(env)
	local util = env.require("runtime/util")
	local M = {}
	function M.snapshot(session, folder, usage)
		local messages, replies, latest = 0, 0, nil
		for _, event in ipairs(session.log or {}) do
			if event.kind == "user" then messages = messages + 1; latest = event.text
			elseif event.kind == "assistant:text" then replies = replies + 1 end
		end
		local pending = session.queueSnapshot and session.queueSnapshot() or {}
		local plan = { pending = 0, active = 0, done = 0, dropped = 0 }
		for _, item in ipairs(session.todos or {}) do if plan[item.status] then plan[item.status] = plan[item.status] + 1 end end
		return { id = session.id, title = session.title, folder = folder or "Unknown folder",
			messages = messages, replies = replies, retained = #(session.log or {}), queued = pending.count or 0,
			held = pending.held == true, queueReason = pending.reason, busy = session.busy == true,
			requests = usage and usage.requests or 0, estimated = usage ~= nil and usage.estimated == true,
			tokens = usage and (usage.tokensIn or 0) + (usage.tokensOut or 0) or 0,
			saved = session.ephemeral ~= true, draft = session.draft ~= nil, plan = plan,
			latest = latest and util.ellipsis(tostring(latest):gsub("%s+", " "), 320) or nil }
	end
	-- Label and value pairs in reading order. What is empty is left out: "Queued: 0"
	-- and "Draft: Empty" are lines that say nothing happened.
	function M.fields(value)
		local plan = value.plan
		local steps = plan.done + plan.active + plan.pending
		local out = {}
		local function add(label, text) out[#out + 1] = { label, text } end
		add("Folder", value.folder)
		add("State", value.busy and "Working" or "Idle")
		add("Messages", string.format("%d sent, %s kept", value.messages, value.replies == 1 and "1 reply" or value.replies .. " replies"))
		if value.requests and value.requests > 0 then
			add("Usage", string.format("%s in %s%s", util.pluralise(value.tokens, "token"), util.pluralise(value.requests, "request"),
				value.estimated and " (estimated)" or ""))
		end
		if steps > 0 then add("Plan", string.format("%d of %d complete", plan.done, steps)) end
		if value.queued > 0 then
			add("Up next", util.pluralise(value.queued, "follow-up") .. (value.held and " (paused)" or ""))
		end
		if value.queueReason then add("Paused because", tostring(value.queueReason)) end
		if value.draft then add("Draft", "Kept in the message box") end
		add("History", value.saved and "Saved when file storage is available" or "Not saved")
		if value.latest then add("Last message", value.latest) end
		add("ID", tostring(value.id))
		return out
	end
	function M.text(value)
		local lines = { tostring(value.title) }
		for _, field in ipairs(M.fields(value)) do lines[#lines + 1] = field[1] .. ": " .. field[2] end
		return table.concat(lines, "\n")
	end
	return M
end
