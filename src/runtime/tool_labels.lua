-- What a tool call is doing, in words. The raw tool name stays in the details;
-- a row of internal identifiers tells a reader nothing about the work.
return function(env)
	local util = env.require("runtime/util")
	local M = {}
	-- Past forms for a summary, and the glyph that stands for the kind of work. `%s` is
	-- the count with its noun; a group without a noun counts only when it repeats.
	local GROUPS = {
		script = { "ran %s", "script", icon = "terminal" }, read = { "read %s", "file", icon = "document" },
		edit = { "edited %s", "file", icon = "pencil" }, change = { "made %s", "game change", icon = "wrench" },
		web = { "looked up %s", "page", icon = "globe" }, remote = { "used %s", "remote", icon = "plug" },
		agent = { "delegated %s", "task", icon = "bot" }, ask = { "asked %s", "question", icon = "message" },
		other = { "used %s", "tool", icon = "wrench" }, inspect = { "inspected the game", icon = "search" },
		gui = { "used the interface", icon = "monitor" }, plan = { "updated the plan", icon = "list" },
		memory = { "used memory", icon = "book" }, move = { "moved", icon = "target" },
	}
	local TOOLS = {}
	local function add(group, icon, entries)
		for name, words in pairs(entries) do TOOLS[name] = { group = group, icon = icon, active = words[1], done = words[2] } end
	end
	add("script", "terminal", {
		run_luau = { "Running a script", "Ran a script" }, template_run = { "Running a template", "Ran a template" },
		check_luau = { "Checking a script", "Checked a script" }, script_workflow = { "Updating the script goal", "Updated the script goal" },
		iy_cmd = { "Running an Infinite Yield command", "Ran an Infinite Yield command" },
		iy_script = { "Running a script in Infinite Yield", "Ran a script in Infinite Yield" },
		iy_plugin_build = { "Building a plugin", "Built a plugin" }, iy_plugin_write = { "Writing a plugin", "Wrote a plugin" },
	})
	add("read", "document", {
		file_read = { "Reading a file", "Read a file" }, file_read_many = { "Reading files", "Read files" },
		file_list = { "Listing files", "Listed files" }, file_find = { "Finding files", "Found files" },
		file_search = { "Searching files", "Searched files" }, skills_read = { "Reading a skill", "Read a skill" },
		script_source = { "Reading a game script", "Read a game script" },
	})
	add("edit", "pencil", {
		file_write = { "Writing a file", "Wrote a file" }, file_append = { "Adding to a file", "Added to a file" },
		file_edit = { "Editing a file", "Edited a file" }, file_edit_many = { "Editing files", "Edited files" },
		file_delete = { "Deleting a file", "Deleted a file" }, skills_write = { "Writing a skill", "Wrote a skill" },
	})
	add("inspect", "search", {
		instance_find = { "Finding objects", "Found objects" }, instance_get = { "Inspecting an object", "Inspected an object" },
		instance_get_many = { "Inspecting objects", "Inspected objects" }, instance_query = { "Searching objects", "Searched objects" },
		instance_tagged = { "Finding tagged objects", "Found tagged objects" }, instance_tree = { "Exploring the game tree", "Explored the game tree" },
		class_counts = { "Counting objects", "Counted objects" }, script_list = { "Listing game scripts", "Listed game scripts" },
		game_info = { "Reading game details", "Read game details" }, place_info = { "Reading place details", "Read place details" },
		player_info = { "Inspecting a player", "Inspected a player" }, players_list = { "Listing players", "Listed players" },
		parts_near = { "Looking at nearby parts", "Looked at nearby parts" }, raycast = { "Checking a line of sight", "Checked a line of sight" },
		ray_target = { "Checking the target", "Checked the target" }, performance = { "Measuring performance", "Measured performance" },
		character_state = { "Checking the character", "Checked the character" }, camera_get = { "Checking the camera", "Checked the camera" },
		lighting_get = { "Checking the lighting", "Checked the lighting" }, gui_tree = { "Reading the interface", "Read the interface" },
		gui_text = { "Reading interface text", "Read interface text" }, signal_watch = { "Watching an event", "Watched an event" },
		client_status = { "Checking the client", "Checked the client" }, chat_history = { "Reading game chat", "Read game chat" },
	})
	add("change", "wrench", {
		instance_create = { "Creating an object", "Created an object" }, instance_clone = { "Copying an object", "Copied an object" },
		instance_set = { "Changing an object", "Changed an object" }, instance_attribute = { "Changing an attribute", "Changed an attribute" },
		instance_parent = { "Moving an object", "Moved an object" }, instance_destroy = { "Removing an object", "Removed an object" },
		highlight = { "Highlighting an object", "Highlighted an object" }, lighting_set = { "Changing the lighting", "Changed the lighting" },
		camera_set = { "Moving the camera", "Moved the camera" }, character_set = { "Changing the character", "Changed the character" },
		ui_mod_apply = { "Applying a UI mod", "Applied a UI mod" }, chat_send = { "Sending a chat message", "Sent a chat message" },
	})
	add("move", "target", {
		character_walk = { "Walking", "Walked" }, character_teleport = { "Teleporting", "Teleported" },
		teleport_to_player = { "Teleporting to a player", "Teleported to a player" },
	})
	add("gui", "monitor", {
		gui_click = { "Clicking the interface", "Clicked the interface" }, mouse_click = { "Clicking", "Clicked" },
		key_press = { "Pressing a key", "Pressed a key" }, click_detector_fire = { "Clicking an object", "Clicked an object" },
	})
	add("remote", "plug", {
		remote_fire = { "Firing a remote", "Fired a remote" }, remote_invoke = { "Calling a remote", "Called a remote" },
		remote_watch = { "Watching remotes", "Watched remotes" }, remotes_list = { "Listing remotes", "Listed remotes" },
	})
	add("web", "globe", {
		web_search = { "Searching the web", "Searched the web" }, web_read = { "Reading a web page", "Read a web page" },
		http_get = { "Fetching a page", "Fetched a page" }, http_request = { "Sending a web request", "Sent a web request" },
		json_api = { "Calling an API", "Called an API" }, scripting_docs = { "Reading the docs", "Read the docs" },
		user_lookup = { "Looking up a user", "Looked up a user" },
	})
	add("agent", "bot", {
		dispatch_agent = { "Delegating a task", "Delegated a task" }, agent_followup = { "Following up on a task", "Followed up on a task" },
	})
	add("plan", "list", {
		todo_write = { "Updating the plan", "Updated the plan" }, todo_read = { "Checking the plan", "Checked the plan" },
		micro_goals_update = { "Updating goals", "Updated goals" }, micro_goals_read = { "Checking goals", "Checked goals" },
	})
	add("ask", "message", { ask_user = { "Waiting for your answer", "Asked you" } })
	add("memory", "book", {
		memory_read = { "Recalling a note", "Recalled a note" }, memory_write = { "Saving a note", "Saved a note" },
		memory_forget = { "Forgetting a note", "Forgot a note" }, context_archive = { "Reading earlier context", "Read earlier context" },
		conversation_read = { "Reading a conversation", "Read a conversation" }, conversation_search = { "Searching conversations", "Searched conversations" },
	})
	add("other", "wrench", {
		tool_search = { "Finding the right tool", "Found tools" }, wait = { "Waiting", "Waited" },
		notify = { "Showing a notice", "Showed a notice" }, clipboard_set = { "Copying to the clipboard", "Copied to the clipboard" },
	})

	-- The long tail, by the same groups.
	add("script", "terminal", {
		code_run = { "Running a script", "Ran a script" }, script_test = { "Testing a script", "Tested a script" },
		script_analyze = { "Checking a script", "Checked a script" }, script_result_read = { "Reading a script's output", "Read a script's output" },
		code_action_run = { "Running a saved action", "Ran a saved action" }, project_build = { "Building the project", "Built the project" },
		gravity_plugin_write = { "Writing a Gravity plugin", "Wrote a Gravity plugin" },
	})
	add("read", "document", {
		code_read = { "Reading a script tab", "Read a script tab" }, code_tabs = { "Listing script tabs", "Listed script tabs" },
		code_search = { "Searching scripts", "Searched scripts" }, code_versions = { "Listing script versions", "Listed script versions" },
		code_action_list = { "Listing saved actions", "Listed saved actions" }, code_action_read = { "Reading a saved action", "Read a saved action" },
		code_open_source = { "Opening a game script", "Opened a game script" }, project_map = { "Reading the project", "Read the project" },
		project_patch_read = { "Reading a project patch", "Read a project patch" }, workspace_result_read = { "Reading a full result", "Read a full result" },
		instance_result_read = { "Reading a full result", "Read a full result" }, skills_list = { "Listing skills", "Listed skills" },
		template_list = { "Listing templates", "Listed templates" }, ui_library_docs = { "Reading the UI library guide", "Read the UI library guide" },
		ui_mod_list = { "Listing UI mods", "Listed UI mods" }, ui_mod_read = { "Reading a UI mod", "Read a UI mod" },
		gravity_plugin_read = { "Reading a Gravity plugin", "Read a Gravity plugin" }, iy_plugin_read = { "Reading a plugin", "Read a plugin" },
		evidence = { "Reading saved evidence", "Read saved evidence" },
	})
	add("edit", "pencil", {
		code_write = { "Writing a script tab", "Wrote a script tab" }, code_edit = { "Editing a script tab", "Edited a script tab" },
		code_propose = { "Proposing a script change", "Proposed a script change" }, code_action_save = { "Saving an action", "Saved an action" },
		code_extract_source = { "Saving a script's source", "Saved a script's source" }, project_patch = { "Preparing a project patch", "Prepared a project patch" },
		project_patch_apply = { "Applying a project patch", "Applied a project patch" }, project_patch_restore = { "Undoing a project patch", "Undid a project patch" },
		project_patch_discard = { "Discarding a project patch", "Discarded a project patch" }, project_scaffold = { "Setting up a project", "Set up a project" },
		explorer_export = { "Saving an object list", "Saved an object list" }, ui_mod_save = { "Saving a UI mod", "Saved a UI mod" },
		ui_mod_import = { "Importing a UI mod", "Imported a UI mod" }, ui_mod_export = { "Exporting a UI mod", "Exported a UI mod" },
		ui_mod_delete = { "Deleting a UI mod", "Deleted a UI mod" }, skills_install = { "Installing a skill", "Installed a skill" },
		skills_delete = { "Deleting a skill", "Deleted a skill" },
	})
	add("inspect", "search", {
		explorer_state = { "Checking the explorer", "Checked the explorer" }, explorer_children = { "Listing child objects", "Listed child objects" },
		explorer_search = { "Searching objects", "Searched objects" }, explorer_properties = { "Reading properties", "Read properties" },
		changes_list = { "Listing recent changes", "Listed recent changes" }, changes_read = { "Reading a change", "Read a change" },
		agent_status = { "Checking on a task", "Checked on a task" }, chat_loop_status = { "Checking the chat loops", "Checked the chat loops" },
		gravity_status = { "Checking Gravity", "Checked Gravity" }, gravity_shapes = { "Listing Gravity shapes", "Listed Gravity shapes" },
		gravity_parts = { "Listing Gravity parts", "Listed Gravity parts" }, iy_status = { "Checking Infinite Yield", "Checked Infinite Yield" },
		iy_cmds = { "Finding Infinite Yield commands", "Found Infinite Yield commands" }, iy_value = { "Reading an Infinite Yield value", "Read an Infinite Yield value" },
		iy_players = { "Matching players", "Matched players" },
	})
	add("change", "wrench", {
		instance_edit_many = { "Changing objects", "Changed objects" }, changes_undo = { "Undoing a change", "Undid a change" },
		ui_mod_disable = { "Turning off a UI mod", "Turned off a UI mod" }, gravity_launch = { "Starting Gravity", "Started Gravity" },
		gravity_control = { "Controlling Gravity", "Controlled Gravity" }, gravity_configure = { "Changing Gravity settings", "Changed Gravity settings" },
		gravity_shape = { "Changing the Gravity shape", "Changed the Gravity shape" }, gravity_target = { "Changing the Gravity target", "Changed the Gravity target" },
		gravity_part_control = { "Controlling Gravity parts", "Controlled Gravity parts" },
	})
	add("remote", "plug", {
		remotes_state = { "Checking remote capture", "Checked remote capture" }, remotes_capture = { "Changing remote capture", "Changed remote capture" },
		remotes_calls = { "Listing remote calls", "Listed remote calls" }, remote_capture_read = { "Reading a remote call", "Read a remote call" },
		remote_capture_bytes = { "Reading a remote value", "Read a remote value" }, remotes_filter = { "Filtering remote capture", "Filtered remote capture" },
		remote_replay_prepare = { "Preparing a remote replay", "Prepared a remote replay" }, remote_replay = { "Replaying a remote call", "Replayed a remote call" },
		remotes_export = { "Exporting remote calls", "Exported remote calls" }, remotes_import = { "Importing remote calls", "Imported remote calls" },
		remote_rule = { "Changing a remote rule", "Changed a remote rule" }, remote_caller_source = { "Reading a remote's caller", "Read a remote's caller" },
		remote_script_prepare = { "Preparing a remote script", "Prepared a remote script" }, remote_script_export = { "Saving a remote script", "Saved a remote script" },
		remote_result_read = { "Reading a full result", "Read a full result" },
	})
	add("web", "globe", {
		http_result_read = { "Reading a full response", "Read a full response" }, roblox_version = { "Checking the Roblox version", "Checked the Roblox version" },
		iy_plugin_search = { "Searching for plugins", "Searched for plugins" }, iy_plugin_info = { "Reading about a plugin", "Read about a plugin" },
	})
	add("memory", "book", {
		conversation_list = { "Listing conversations", "Listed conversations" }, obsidian_vaults = { "Listing Obsidian vaults", "Listed Obsidian vaults" },
		obsidian_list = { "Listing Obsidian notes", "Listed Obsidian notes" }, obsidian_search = { "Searching Obsidian", "Searched Obsidian" },
		obsidian_read = { "Reading an Obsidian note", "Read an Obsidian note" }, obsidian_metadata = { "Reading note details", "Read note details" },
		obsidian_links = { "Reading note links", "Read note links" }, obsidian_backlinks = { "Finding linked notes", "Found linked notes" },
		obsidian_create = { "Creating an Obsidian note", "Created an Obsidian note" }, obsidian_update = { "Updating an Obsidian note", "Updated an Obsidian note" },
		obsidian_append = { "Adding to an Obsidian note", "Added to an Obsidian note" }, vault_list = { "Listing Master Vault", "Listed Master Vault" },
		vault_read = { "Reading from Master Vault", "Read from Master Vault" }, vault_save = { "Saving to Master Vault", "Saved to Master Vault" },
		vault_delete = { "Deleting from Master Vault", "Deleted from Master Vault" }, vault_import = { "Importing into Master Vault", "Imported into Master Vault" },
		vault_export = { "Exporting from Master Vault", "Exported from Master Vault" },
	})
	add("other", "wrench", {
		conversation_rename = { "Naming the conversation", "Named the conversation" }, code_select = { "Switching script tabs", "Switched script tabs" },
		explorer_select = { "Selecting an object", "Selected an object" }, gravity_keybind = { "Changing a Gravity key", "Changed a Gravity key" },
		gravity_favorite = { "Changing Gravity favorites", "Changed Gravity favorites" }, iy_control = { "Controlling Infinite Yield", "Controlled Infinite Yield" },
		iy_plugin_install = { "Installing a plugin", "Installed a plugin" }, iy_plugin_uninstall = { "Removing a plugin", "Removed a plugin" },
		chat_agent = { "Starting a chat agent", "Started a chat agent" }, auto_chat = { "Starting auto-chat", "Started auto-chat" },
		quiz_bot = { "Starting a quiz", "Started a quiz" }, auto_reply = { "Starting auto-replies", "Started auto-replies" },
		chat_loop_stop = { "Stopping a chat loop", "Stopped a chat loop" }, net_capture = { "Changing request capture", "Changed request capture" },
		net_capture_read = { "Reading captured requests", "Read captured requests" }, net_capture_result_read = { "Reading a full result", "Read a full result" },
		evidence_clear = { "Clearing saved evidence", "Cleared saved evidence" }, support_bundle = { "Preparing a problem report", "Prepared a problem report" },
	})

	function M.describe(name)
		name = tostring(name or "tool")
		local known = TOOLS[name]
		if known then return known end
		local words = util.trim(name:gsub("^mcp__", ""):gsub("[_%-%.]+", " "))
		if words == "" then words = "tool" end
		return { group = "other", icon = "wrench", active = "Using " .. words, done = "Used " .. words }
	end

	-- "Ran 3 scripts, read a file", and the glyph of whatever there was most of. Counts
	-- maps a group to its calls.
	function M.summary(counts, limit)
		local rows = {}
		for group, count in pairs(counts) do
			if GROUPS[group] and count > 0 then rows[#rows + 1] = { group = group, count = count } end
		end
		table.sort(rows, function(a, b)
			if a.count == b.count then return a.group < b.group end
			return a.count > b.count
		end)
		local parts = {}
		for index, row in ipairs(rows) do
			if index > (limit or 3) then break end
			local words, count = GROUPS[row.group], row.count
			if words[2] then parts[index] = string.format(words[1], count == 1 and "a " .. words[2] or util.pluralise(count, words[2]))
			else parts[index] = words[1] .. (count > 1 and " " .. util.pluralise(count, "time") or "") end
		end
		if #rows > #parts then parts[#parts + 1] = "and more" end
		return (table.concat(parts, ", "):gsub("^%l", string.upper)), rows[1] and GROUPS[rows[1].group].icon
	end
	return M
end
