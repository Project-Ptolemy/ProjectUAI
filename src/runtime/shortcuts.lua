-- Pure key policy; the app owns native listeners and lifetime.
return function(env)
	local M = {}
	M.items = {
		-- The one key that works while the window is hidden: a game can lock the mouse to
		-- the middle of the screen, where the launcher cannot be reached.
		{ key = "U", id = "window", label = "Show or hide UAI", display = "Ctrl+Shift+U", shift = true, always = true },
		{ key = "K", id = "commands", label = "Find a command", display = "Ctrl+K" },
		{ key = "N", id = "new", label = "New conversation", display = "Ctrl+Shift+N", shift = true },
		{ key = "P", id = "search", label = "Search conversations", display = "Ctrl+Shift+P", shift = true },
		{ key = "Comma", id = "settings", label = "Open settings", display = "Ctrl+," },
		{ key = "L", id = "focus", label = "Focus message", display = "Ctrl+L" },
		{ key = "O", id = "outline", label = "Conversation outline", display = "Ctrl+Shift+O", shift = true },
		{ key = "Up", id = "promptPrevious", label = "Previous prompt", display = "Ctrl+Up" },
		{ key = "Down", id = "promptNext", label = "Next prompt", display = "Ctrl+Down" },
	}
	-- What the message fields do with Enter; the fields handle these themselves.
	M.writing = {
		{ id = "send", label = "Send message", display = "Enter" },
		{ id = "newline", label = "New line", display = "Shift+Enter" },
		{ id = "sendLines", label = "Send a message with several lines", display = "Ctrl+Enter" },
	}
	function M.resolve(key, modifiers, state)
		modifiers, state = modifiers or {}, state or {}
		if not modifiers.control or modifiers.alt or state.gated or state.disposed then return nil end
		if state.focused or state.processed or state.overlay then return nil end
		for _, entry in ipairs(M.items) do
			if entry.key == key and (modifiers.shift == true) == (entry.shift == true)
				and (entry.always or not state.hidden) then return entry.id end
		end
		return nil
	end
	return M
end
