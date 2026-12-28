-- Recent conversations on Home: what is waiting first, then what was open last.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local clock = env.require("runtime/clock")
	local metadata = env.require("runtime/conversation_metadata")
	local sessions = env.require("agent/session")
	local M = {}
	local LIMIT = 4
	local function urgent(session)
		local meta = session.metadata
		return meta.failures > 0 or meta.unread > 0 or session.draft ~= nil or meta.pinned
	end
	function M.build(parent, order)
		local root = P.column(parent, { name = "ContinueConversations", auto = "Y", gap = theme.space.hair,
			size = UDim2.new(1, 0, 0, 0), layoutOrder = order })
		local function render()
			if not root.Parent then return end
			for _, child in ipairs(root:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
			local waiting, rest = {}, {}
			for _, session in ipairs(sessions.list()) do
				if session.id ~= sessions.activeId then
					local into = urgent(session) and waiting or rest
					if urgent(session) or #(session.log or {}) > 0 then into[#into + 1] = session end
				end
			end
			for _, session in ipairs(rest) do waiting[#waiting + 1] = session end
			root.Visible = #waiting > 0
			if #waiting == 0 then return end
			local head = P.row(root, { name = "RecentHead", size = UDim2.new(1, 0, 0, theme.size.controlSmall),
				padding = { left = theme.space.sm }, gap = theme.space.sm, layoutOrder = 0 })
			P.text(head, { text = "Recent", role = "label", color = theme.color.textTertiary, truncate = true,
				size = UDim2.new(0, 0, 0, theme.text.label.height), flex = "Fill", layoutOrder = 1 })
			local all = P.button(head, { name = "BrowseConversations", text = "View all", variant = "ghost", size = "sm", tight = true,
				onClick = function() env.require("ui/conversation_browser").open(env.require("ui/app")) end })
			all.instance.LayoutOrder = 2
			for index = 1, math.min(LIMIT, #waiting) do
				local session = waiting[index]
				local meta = session.metadata
				local row = P.rowButton(root, { name = "Resume_" .. session.id, height = theme.size.row,
					padding = { x = theme.space.sm }, gap = theme.space.sm, radius = theme.radius.md, layoutOrder = index,
					onClick = function() env.require("ui/app").openSession(session.id) end })
				row.icon(meta.pinned and "pin" or session.draft and "pencil" or "message", 1, theme.color.textTertiary)
				row.label(session.title, 2, theme.color.text, "small")
				local note, tone = metadata.waiting(meta, theme.compactShell), theme.color.accent
				if meta.failures > 0 then tone = theme.color.warn end
				if note == "" then
					note, tone = session.draft and "Draft" or clock.describeAge(session.updatedAt), theme.color.textTertiary
				end
				local label = P.text(row.row, { name = "ResumeNote", text = note, role = "caption", color = tone, auto = "X", layoutOrder = 3 })
				label.Size = UDim2.fromOffset(0, theme.text.caption.height)
			end
		end
		local update, cancel = clock.debounce(render, 0.15)
		local unsubscribe = sessions.listChanged:connect(update)
		root.Destroying:Connect(function() cancel(); unsubscribe() end)
		render()
		return root
	end
	return M
end
