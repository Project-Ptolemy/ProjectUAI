-- Markdown skills: Claude Code / Anthropic-style .md playbooks.
--
-- A skill is a frontmatter header and a body of instructions. The header is
-- one line of description; the body can be anything from a rule of thumb to a
-- whole playbook of Luau patterns. They live as plain .md files under
-- skills/ in the app folder, so a user can drop one in by hand and an agent
-- can write one with the file functions -- both paths converge here.
--
-- The environment carries the enabled inventory, not the bodies. Every
-- conversation reads relevant or explicitly requested bodies, using resumable
-- tool reads so a long playbook is not silently truncated by the result cap.
--
-- Frontmatter is the same shape Claude Code uses, so a repo of existing
-- playbooks is usable without conversion:
--
--   ---
--   name: Ponytail
--   description: Senior developer mindset. Prevents over-engineering.
--   ---
--   [body]
--
-- `name` is optional -- the filename is the fallback. Text before the opening
-- marker is ignored; anything after the closing marker is the body.
return function(env)
	local util = env.require("runtime/util")
	local fsx = env.require("runtime/fsx")
	local config = env.require("runtime/config")
	local signal = env.require("runtime/signal")
	local clock = env.require("runtime/clock")

	local READ_CAP = 12000
	local INDEX_CAP = 3072
	local INDEX_TTL_MS = 5000
	local indexText, indexAt, revision = nil, nil, 0
	local function invalidate()
		indexText, indexAt, revision = nil, nil, revision + 1
	end

	local M = {
		changed = signal.new("skills"),
	}

	local DIR = { scope = "skills" }

	-- Frontmatter ------------------------------------------------------------

	-- Pulls the `key: value` pairs out of a leading --- block. Lenient by
	-- design: these files are written by people and by models, and a malformed
	-- header should cost the description, not the whole skill. Returns the
	-- parsed header and the body -- everything after the closing marker, or
	-- the whole text when there is no frontmatter at all.
	local function parseFrontmatter(text)
		local source = tostring(text or ""):gsub("^\u{FEFF}", "")
		local header = {}

		-- The opening marker: a line that is only dashes at the very top.
		local afterOpen = source:match("^%s*%-%-%-%s*\r?\n(.*)$")
		if not afterOpen then return header, source end

		-- The closing marker: the next line that is only dashes.
		-- or the last one, for a file that is only a header.
		local closeStart, closeEnd = afterOpen:find("\n%s*%-%-%-[ \t]*\r?\n")
		if not closeStart then closeStart, closeEnd = afterOpen:find("\n%s*%-%-%-%s*$") end
		if not closeStart then return header, source end

		local block = afterOpen:sub(1, closeStart - 1)
		local body = afterOpen:sub(closeEnd + 1)

		-- Enough YAML for real skill files: plain and quoted values, and `>` or `|`
		-- blocks whose text is on the indented lines below the key. A plain value may
		-- also run on over lines that are indented further than its key.
		local open, depth
		for line in (block .. "\n"):gmatch("(.-)\r?\n") do
			local indent = #line:match("^%s*")
			local indented = indent > 0 and (not depth or indent > depth)
			local key, value = line:match("^([%w%-_]+)%s*:%s*(.-)%s*$")
			if not key and not (open and indented) then key, value = line:match("^%s*([%w%-_]+)%s*:%s*(.-)%s*$") end
			if open and (indented or util.trim(line) == "") then
				local text = util.trim(line)
				if text ~= "" then header[open] = header[open] and header[open] .. " " .. text or text end
			elseif key then
				open, depth = nil, nil
				local quote, inner = value:match("^([\"'])(.*)%1$")
				if value:match("^[>|][%+%-%d]*$") then open, depth = key:lower(), indent
				elseif quote == '"' then value = util.decode(value) or inner
				elseif quote then value = inner:gsub("''", "'") end
				if not open and value ~= "" then
					header[key:lower()] = tostring(value)
					if not quote then open, depth = key:lower(), indent end
				end
			end
		end
		return header, body
	end

	local function safeName(raw)
		local text = util.trim(tostring(raw or "")):gsub("%.md$", "")
		if text == "" then return nil, "no name given" end
		-- The filename becomes a path the model hands back later, so the same
		-- rules as any other file path apply.
		local clean, err = fsx.sanitise(text .. ".md")
		if not clean then return nil, err end
		return clean:gsub("%.md$", "")
	end

	-- Catalogue ---------------------------------------------------------------

	-- Explicit inventory/body reads stay fresh. Only the bounded prompt string
	-- is cached, so retained source cannot grow with the number/size of skills.
	local function catalogue()
		local out = {}
		if not fsx.enabled then return out end
		local entries = fsx.list("", DIR)
		if type(entries) ~= "table" then return out end
		for _, entry in ipairs(entries) do
			if not entry.isDir and tostring(entry.name):sub(-3):lower() == ".md" then
				local base = tostring(entry.name):sub(1, -4)
				local content, readErr = fsx.read(entry.name, DIR)
				if type(content) == "string" then
					local header = parseFrontmatter(content)
					out[#out + 1] = {
						file = entry.name,
						name = util.trim(header.name or base),
						description = util.trim(header.description or ""),
						enabled = M.isEnabled(entry.name),
						size = #content,
					}
				else
					out[#out + 1] = {
						file = entry.name,
						name = base,
						description = "",
						enabled = M.isEnabled(entry.name),
						size = 0,
						unreadable = tostring(readErr),
					}
				end
			end
		end
		table.sort(out, function(a, b)
			if util.lower(a.name) == util.lower(b.name) then return a.file < b.file end
			return util.lower(a.name) < util.lower(b.name)
		end)
		return out
	end
	function M.list()
		invalidate()
		return catalogue()
	end

	function M.find(name)
		local wanted = util.lower(util.trim(tostring(name or "")))
		if wanted == "" then return nil end
		local byFile = wanted:sub(-3) == ".md" and wanted or (wanted .. ".md")
		local byName = util.lower(util.trim(tostring(name)))
		local list = M.list()
		for _, skill in ipairs(list) do
			if util.lower(skill.file) == byFile then return skill end
		end
		for _, skill in ipairs(list) do
			if util.lower(skill.name) == byName then return skill end
		end
		return nil
	end

	-- The complete body. Tool callers apply their own resumable slice; other
	-- callers may keep using read() for its existing bounded display string.
	function M.readBody(name)
		local skill = M.find(name)
		if not skill then return nil, "no skill named '" .. tostring(name) .. "'" end
		if not M.isEnabled(skill.file) then
			return nil, "the '" .. skill.name .. "' skill is switched off in Settings"
		end
		local content, err = fsx.read(skill.file, DIR)
		if not content then return nil, err end
		local _, body = parseFrontmatter(content)
		return body, skill
	end

	function M.read(name, limit)
		local body, skill = M.readBody(name)
		if body == nil then return nil, skill end
		local text, truncated = util.truncate(body, tonumber(limit) or READ_CAP)
		return string.format("%s (%d characters%s):\n%s",
			skill.name, #body, truncated and ", trimmed" or "", text)
	end

	-- Enabled ------------------------------------------------------------------
	--
	-- On by default, because the file-drop path should not need a second step:
	-- a user who dropped a playbook in wants it available. The switch the
	-- settings pane flips is per file, and disabling is what needs a stored
	-- entry -- an absent entry means enabled.

	function M.isEnabled(file)
		local stored = config.get("skills.disabled", {})
		return type(stored) == "table" and stored[tostring(file)] ~= true
	end

	function M.setEnabled(file, enabled)
		local list = config.get("skills.disabled", {})
		if type(list) ~= "table" then list = {} end
		list = util.copy(list)
		if enabled == false then
			list[tostring(file)] = true
		else
			list[tostring(file)] = nil
		end
		config.set("skills.disabled", list)
		invalidate()
		M.changed:fire(tostring(file), enabled ~= false)
	end

	-- Writing -------------------------------------------------------------------

	-- Writes a skill from parts. The frontmatter is rebuilt rather than
	-- trusted so a saved skill always carries a header the catalogue can
	-- parse -- whatever wrote the body, `list` can always describe it.
	function M.save(name, description, body)
		local clean, err = safeName(name)
		if not clean then return false, err end
		local header = "name: " .. clean .. "\n"
		-- One line, or the rest would end up as broken header fields.
		local descriptionText = util.trim(tostring(description or ""):gsub("%s+", " "))
		if descriptionText ~= "" then
			descriptionText = util.ellipsis(descriptionText, 400)
			-- Read back as YAML, a leading quote or block mark would not be part of the text.
			if descriptionText:find("^[\"'>|]") then descriptionText = util.encode(descriptionText) end
			header = header .. "description: " .. descriptionText .. "\n"
		end
		local file = "---\n" .. header .. "---\n\n" .. tostring(body or "")
		local ok, writeErr = fsx.write(clean .. ".md", file, DIR)
		if not ok then return false, writeErr end
		invalidate()
		M.changed:fire(clean .. ".md", true)
		return true, clean .. ".md"
	end

	function M.remove(name)
		local skill = M.find(name)
		if not skill then return false, "no skill named '" .. tostring(name) .. "'" end
		local ok, err = fsx.delete(skill.file, DIR)
		if not ok then return false, err end
		-- Drop its switch too, so a later file of the same name does not
		-- inherit an off state it never earned.
		M.setEnabled(skill.file, true)
		M.changed:fire(skill.file, nil)
		return true, skill.file
	end

	-- GitHub ---------------------------------------------------------------------
	--
	-- "install ponytail from github" resolves to a raw.githubusercontent URL
	-- and lands in skills/ like any local file. Owner/repo, full GitHub URLs
	-- and raw URLs are accepted; a bare name is not, because guessing an owner
	-- would install a stranger's playbook on a hunch. The default filename is
	-- SKILL.md, the convention of Anthropic-style skill repos.
	function M.fromGitHub(ref, path)
		local text = util.trim(tostring(ref or ""))
		if text == "" then return false, "no repository given" end

		local raw, name
		if text:find("^https://") or text:find("^http://") then
			raw = text:gsub("^http://", "https://"):gsub("[?#].*$", "")
			-- A repository or folder page is what people copy from the address bar.
			local owner, repo, rest = raw:match("^https://github%.com/([^/]+)/([^/]+)(.*)$")
			if owner then
				local branch, folder = rest:match("^/tree/([^/]+)/?(.-)/?$")
				if rest == "" or rest == "/" then branch, folder = "HEAD", "" end
				if branch then
					raw = string.format("https://raw.githubusercontent.com/%s/%s/%s/%sSKILL.md",
						owner, repo:gsub("%.git$", ""), branch, folder ~= "" and folder .. "/" or "")
				end
			end
			raw = raw
				:gsub("^https://github%.com/([^/]+)/([^/]+)/blob/(.+)$", "https://raw.githubusercontent.com/%1/%2/%3")
			if not raw:find("^https://raw%.githubusercontent%.com/") then
				return false, "give a github.com URL or owner/repo"
			end
		else
			local owner, repo = text:match("^([%w%.%-_]+)/([%w%.%-_]+)$")
			if not owner then
				return false, "give the repository as owner/repo or a GitHub URL"
			end
			local wanted = util.trim(tostring(path or ""))
			if wanted == "" then wanted = "SKILL.md" end
			-- HEAD is the default branch, whatever the repository calls it.
			raw = string.format("https://raw.githubusercontent.com/%s/%s/HEAD/%s",
				owner, repo, wanted)
		end
		name = tostring(raw:match("[^/]+$")):gsub("%.[mM][dD]$", "")
		-- Skill repositories call the file SKILL.md; its folder has the name.
		if name:lower() == "skill" then
			local repo, inside = raw:match("^https://[^/]+/[^/]+/([^/]+)/(.+)/[^/]+$")
			name = inside and inside:match("/([^/]+)$") or repo or name
		end

		local http = env.require("net/http")
		local res, err = http.send({
			url = raw,
			method = "GET",
			identity = "browser",
			tag = "skills",
			attempts = 2,
		})
		if not res then return false, "could not reach the repository: " .. tostring(err) end
		if not res.ok then
			return false, string.format(
				"the repository answered HTTP %d; the repository may be private, or the file may be at another path",
				res.status)
		end
		local content = tostring(res.body or "")
		if util.trim(content) == "" then return false, "the file was empty" end

		local header, body = parseFrontmatter(content)
		-- A title may use characters that a filename cannot.
		local skillName = util.trim((header.name or name or "skill"):gsub('[%c<>:"/\\|%?%*]+', " "):gsub("%s+", " "):gsub("[%. ]+$", ""))
		if skillName == "" then skillName = name end
		local description = header.description or ("Installed from " .. text)
		-- A file that already had frontmatter keeps its body; one that did not
		-- is saved whole, so nothing is thrown away on a headerless paste.
		local ok, saveErr = M.save(skillName, description, (body ~= "" and body or content))
		if not ok then return false, saveErr end
		return true, skillName
	end

	-- The prompt line --------------------------------------------------------------

	-- Include filenames so even duplicate display names can be read unambiguously.
	function M.indexBlock()
		if not fsx.enabled then return nil end
		local now = clock.ms()
		if indexAt and now >= indexAt and now - indexAt < INDEX_TTL_MS then return indexText end
		local mine = revision
		local list = catalogue()
		local lines, bytes, omitted = {}, 0, 0
		for _, skill in ipairs(list) do
			if skill.enabled then
				local description = skill.description ~= "" and skill.description or "no description"
				local line = "- " .. util.ellipsis(skill.name:gsub("%s+", " "), 80) .. " [" .. skill.file .. "]: "
					.. util.ellipsis(description:gsub("%s+", " "), 100)
				if bytes + #line + 1 <= INDEX_CAP - 100 then
					lines[#lines + 1] = line
					bytes = bytes + #line + 1
				else
					omitted = omitted + 1
				end
			end
		end
		if omitted > 0 then lines[#lines + 1] = tostring(omitted) .. " more enabled skills; use skills_list for the complete inventory." end
		local text = #lines > 0 and table.concat(lines, "\n") or nil
		-- A save or policy change during a yielding host read invalidates this scan.
		if mine == revision then indexText, indexAt = text, now end
		return text
	end
	local disconnect = config.changed:connect(function(path)
		if path == nil or path == "skills" or tostring(path):sub(1, 15) == "skills.disabled" then invalidate() end
	end)
	env.require("runtime/dispose").add(function() disconnect(); invalidate() end, "skill prompt inventory")

	M.READ_CAP = READ_CAP
	M.DIR = DIR

	return M
end
