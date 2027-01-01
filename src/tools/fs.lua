-- Files, scoped to the client's own folder.
--
-- Everything lives under one app folder so an uninstall is one delete, and the
-- path parser rejects `..` outright -- a path here arrives from a model, and
-- letting it walk up into the executor's workspace is the kind of thing that only
-- looks harmless until it deletes something.
return function(env)
	local util = env.require("runtime/util")
	local fsx = env.require("runtime/fsx")
	local H = env.require("tools/helpers")
	local W = env.require("tools/workspace")

	local READ_CAP = 6000

	-- The agent's workspace. Everything the file tools touch lives under files/, so
	-- model-authored output never lands beside the client's own config.json, sessions/
	-- or stats.json -- a root with all of both mixed in it is the mess this fixes.
	-- The scope is one option on every fsx call rather than a prefix on every path,
	-- so a model that writes 'notes/plan.txt' gets files/notes/plan.txt without
	-- having to know the prefix exists.
	local SCOPE = { scope = "files" }

	local tools = {
		{
			name = "file_list",
			examples = { { title = "Browse an authoring folder", arguments = { path = "files/MyProject", limit = 20 },
				note = "Replace MyProject with the current game folder or a path already returned by the tools." } },
			risk = "read",
			needs = { "fs" },
			description = "List files in a workspace directory. Returned files/ paths can be used unchanged with every file tool. Start with the current game path from the environment; omit path for all games.",
			parameters = {
				type = "object",
				properties = {
					path = { type = "string", description = "Subfolder, relative to your workspace. Omit for the root of it." },
					offset = { type = "integer", minimum = 1, description = "Resume with the returned nextOffset; default 1." },
					limit = { type = "integer", minimum = 1, maximum = 200, description = "Entries per page, default 60; also bounded by the result budget." },
				},
				required = {},
			},
			run = function(args)
				local path, why, canonical = fsx.workspacePath(args.path or "", true)
				if not path then return H.fail(why) end
				local entries, err = fsx.list(path, SCOPE)
				if err and #entries == 0 then return H.fail(err) end
				if #entries == 0 then
					return "Nothing in " .. canonical .. "."
				end
				local cap, offset = H.resultBudget(), args.offset or 1
				local rows, page, used = {}, {}, 0
				local header = string.format("%d entries under %s (paths reusable unchanged):\n", #entries, canonical)
				if err then header = "Incomplete listing: " .. err .. "\n" .. header end
				local index = offset
				while index <= #entries and #rows < (args.limit or 60) do
					local entry = entries[index]
					local row = "files/" .. entry.path .. (entry.isDir and "/" or "")
					if #header + used + #row + 70 > cap then break end
					rows[#rows + 1] = row
					page[#page + 1] = { path = "files/" .. entry.path, isDir = entry.isDir }
					used, index = used + #row + 1, index + 1
				end
				if #rows == 0 and index <= #entries then return H.fail("increase the result budget to fit a file path") end
				local nextOffset = index <= #entries and index or nil
				return { text = header .. table.concat(rows, "\n") .. (nextOffset and ("\nContinue with offset=" .. nextOffset .. " using the same path.") or ""),
					data = { path = canonical, entries = page, total = #entries, nextOffset = nextOffset, complete = err == nil, warning = err } }
			end,
		},
		{
			name = "file_read",
			risk = "read",
			needs = { "fs" },
			description = "Read a contiguous slice of a workspace file or saved paste. Use file_read_many for several known files or slices. Read by line (start, count) around a line an error named, or by byte offset. The result names its lines and a continuation offset when more remains.",
			parameters = {
				type = "object",
				properties = {
					path = { type = "string", description = "Path relative to your workspace, e.g. 'notes/plan.txt'. Pasted long messages are under 'pastes/'." },
					-- The ceiling is what a model may ask for, not what it gets: whatever
					-- comes back is still cut to `agent.resultCap`. Twenty thousand was
					-- below every setting of that slider, which made a long file
					-- unreadable in one call even when the budget had room for it.
					limit = { type = "integer", description = "Maximum bytes in this slice. Default 6000; also bounded by the tool result budget.", minimum = 200, maximum = 64000 },
					offset = { type = "integer", minimum = 1, description = "1-based byte offset. Use the continuation offset from the previous result to read the rest." },
					start = H.LINES.start, count = H.LINES.count,
				},
				required = { "path" },
			},
			run = function(args)
				-- The tools' own scope first, then pastes: a pasted block is the one file
				-- the user places rather than the agent, so it is reachable by the bare
				-- name the toast showed without the agent having to know where it lives.
				local content, err, resolved = W.read(args.path)
				if not content then return H.fail(err) end
				local budget = resolved and util.startsWith(resolved, "pastes/") and (READ_CAP + 220) or nil
				local result = H.readSlice(resolved or args.path, content, args, READ_CAP, budget)
				if result.data then result.data.path = resolved end
				return result
			end,
		},
		{
			name = "file_edit",
			risk = "write",
			needs = { "fs" },
			description = "Replace exact text in a workspace file without rewriting the whole file. Read it first. Refuses a missing match, and an ambiguous one unless replace_all is true, and says which lines came close. Refuses an edit if the file changed while it was being prepared. Files and edited output are limited to 2 MB.",
			parameters = {
				type = "object",
				properties = {
					path = { type = "string" },
					old_text = { type = "string", minLength = 1, description = "Exact existing text to replace, including whitespace. Must not be empty." },
					new_text = { type = "string", description = "Replacement text; empty deletes the matched text." },
					replace_all = { type = "boolean", description = "Replace all non-overlapping occurrences. Default false requires exactly one match." },
				},
				required = { "path", "old_text", "new_text" },
			},
			run = function(args, ctx)
				return W.edit(args.path, { args }, ctx)
			end,
		},
		{
			name = "file_write",
			risk = "write",
			needs = { "fs" },
			description = "Create a workspace file or replace most of its content (up to 2 MiB per call). Parent folders are created. "
				.. "For existing files, prefer file_edit or file_edit_many for targeted changes. Build large new scripts in small sections with sequential file_write then file_append calls.",
			parameters = {
				type = "object",
				properties = {
					path = { type = "string" },
					content = { type = "string", maxLength = W.MAX_BYTES },
				},
				required = { "path", "content" },
			},
			run = function(args)
				if type(args.content) ~= "string" or #args.content > W.MAX_BYTES then return H.unchanged("content must be a string of at most 2 MiB; use targeted edits for existing files") end
				local path, err, canonical = fsx.workspacePath(args.path)
				if not path then return H.unchanged(err) end
				local ok, result = fsx.write(path, args.content, SCOPE)
				if not ok then return H.fail(result) end
				return { text = string.format("Wrote %d bytes to %s", #args.content, canonical), data = { path = canonical, bytes = #args.content } }
			end,
		},
		{
			name = "file_append",
			risk = "write",
			needs = { "fs" },
			description = "Append up to 2 MiB to a workspace file, creating it if needed. Prefer small additions.",
			parameters = {
				type = "object",
				properties = {
					path = { type = "string" },
					content = { type = "string", maxLength = W.MAX_BYTES },
				},
				required = { "path", "content" },
			},
			run = function(args)
				if type(args.content) ~= "string" or #args.content > W.MAX_BYTES then return H.unchanged("content must be a string of at most 2 MiB") end
				local path, err, canonical = fsx.workspacePath(args.path)
				if not path then return H.unchanged(err) end
				local ok, result = fsx.append(path, args.content, SCOPE)
				if not ok then return H.fail(result) end
				return { text = string.format("Appended %d bytes to %s", #args.content, canonical), data = { path = canonical, bytes = #args.content } }
			end,
		},
		{
			name = "file_delete",
			risk = "danger",
			needs = { "fs" },
			description = "Delete a file or folder from your workspace. This cannot be undone.",
			parameters = {
				type = "object",
				properties = { path = { type = "string" } },
				required = { "path" },
			},
			run = function(args)
				local path, err, canonical = fsx.workspacePath(args.path)
				if not path then return H.fail(err) end
				local ok, result = fsx.delete(path, SCOPE)
				if not ok then return H.fail(result) end
				return "Deleted " .. canonical
			end,
		},
	}
	for _, tool in ipairs(tools) do
		if tool.parameters.properties.path then
			tool.parameters.properties.path.description = "Use the returned files/... path unchanged, or a legacy workspace-relative path. Omit the app/host root."
				.. (tool.name == "file_read" and " Saved inputs also accept explicit pastes/... paths." or "")
		end
	end
	for _, tool in ipairs(env.require("tools/fs_bulk")) do tools[#tools + 1] = tool end
	return tools
end
