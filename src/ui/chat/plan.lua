-- Full task details remain reachable when the compact plan strip truncates them.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local todo = env.require("ui/chat/todo")
	local snapshots = env.require("runtime/todo_snapshot")
	local M = {}
	function M.open(session)
		if not session then return nil end
		local modal = overlay.modal({ title = "Conversation plan", description = session.title, width = theme.size.modalWide, scroll = true, fitContent = true })
		if not modal then return nil end
		local status = P.text(modal.content, { name = "PlanStatus", text = "", role = "caption", color = theme.color.textTertiary,
			wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
		local body = P.column(modal.content, { name = "FullPlan", auto = "Y", size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.xs, layoutOrder = 2 })
		local copy
		local function refresh()
			if modal.closed then return end
			for _, child in ipairs(body:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			local items, done, dropped = snapshots.items(session.todos), 0, 0
			for _, item in ipairs(items) do
				if item.status == "done" then done = done + 1 elseif item.status == "dropped" then dropped = dropped + 1 end
			end
			status.Text = #items == 0 and "No task plan yet. UAI writes one when a request takes several steps."
				or string.format("%d of %d complete", done, #items - dropped) .. (dropped > 0 and string.format("  ·  %d skipped", dropped) or "")
			todo.rows(body, items, true)
			if copy then copy.setEnabled(#items > 0) end
		end
		local unsubscribe = env.require("agent/state").todosChanged:connect(function(_, owner) if owner == session then refresh() end end)
		modal.scrim.Destroying:Connect(unsubscribe)
		P.button(modal.footer, { text = "Close", variant = "ghost", size = "sm", layoutOrder = 1, onClick = modal.close })
		copy = P.button(modal.footer, { name = "CopyPlan", text = "Copy plan", variant = "secondary", size = "sm", layoutOrder = 2, onClick = function()
			local ok, why = env.require("runtime/clipboard").write(snapshots.text(session.todos))
			overlay.toast(ok and "Task plan copied." or tostring(why), ok and "info" or "warn")
		end })
		refresh()
		return modal
	end
	return M
end
