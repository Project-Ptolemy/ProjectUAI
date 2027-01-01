-- Words, icons and starting points shared by the vault page, the note view and the chat.
return function(env)
	local M = {}
	M.KINDS = {
		recipe = { label = "Recipe", icon = "list" }, bugfix = { label = "Bug fix", icon = "wrench" },
		remote = { label = "Remote contract", icon = "plug" }, instance = { label = "Instance configuration", icon = "sliders" },
		project = { label = "Project", icon = "folder" }, reference = { label = "Reference", icon = "book" },
	}
	M.STATUSES = { draft = { label = "Draft", tone = "neutral" }, verified = { label = "Verified", tone = "good" },
		outdated = { label = "Outdated", tone = "warn" } }
	function M.kind(value) return M.KINDS[value] or M.KINDS.reference end
	function M.status(value) return M.STATUSES[value] or M.STATUSES.draft end
	function M.scope(document)
		if document.scope == "game" then
			local place = env.require("runtime/place")
			if place.id and place.id > 0 and document.placeId == place.id then return "This game" end
			return "Game " .. tostring(document.placeId)
		end
		if document.scope == "project" then return "Project: " .. tostring(document.project) end
		return "Any game"
	end
	-- How long ago a note was saved, in the fewest words that still say it.
	function M.age(updatedAt)
		if type(updatedAt) ~= "number" or updatedAt <= 0 then return nil end
		local seconds = math.max(0, (env.require("runtime/clock").ms() - updatedAt) / 1000)
		if seconds < 60 then return "just now" end
		if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
		if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
		if seconds < 86400 * 60 then return math.floor(seconds / 86400) .. "d ago" end
		return os.date("!%Y-%m-%d", math.floor(updatedAt / 1000))
	end
	-- Notes that are quick to fill in. Each names the facts that make it useful later.
	M.TEMPLATES = {
		{ id = "facts", label = "Facts about this game", kind = "reference", scope = "game", title = "How this game works",
			content = "## Main systems\n\n- \n\n## Important paths\n\n- `ReplicatedStorage` holds \n\n## Watch out for\n\n- " },
		{ id = "remote", label = "A remote", kind = "remote", scope = "game", title = "Remote: ",
			content = "**Path:** ``\n\n**What it does:** \n\n**Arguments, in order:**\n\n1. \n\n**What comes back:** \n\n**How this was observed:** " },
		{ id = "bugfix", label = "A bug and its fix", kind = "bugfix", scope = "global", title = "",
			content = "## What went wrong\n\n\n## Cause\n\n\n## Fix\n\n```lua\n\n```\n\n## How it was checked\n\n" },
		{ id = "recipe", label = "A recipe to reuse", kind = "recipe", scope = "global", title = "",
			content = "## When to use this\n\n\n## Steps\n\n1. \n\n## Code\n\n```lua\n\n```\n" },
	}
	M.LEARN = "Save the useful facts from this conversation as Master Vault notes: working solutions, exact paths, remotes and mistakes to avoid. "
		.. "Use one note per topic, this game's scope where a fact belongs to it, and draft status. Check vault_list first and update a matching note instead of adding a copy."
	return M
end
