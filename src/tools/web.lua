-- The public web: search, and turn a page into readable text.
--
-- These are the one place a browser User-Agent is sent instead of the client's
-- own. It is not a preference: DuckDuckGo's HTML endpoint and most CDNs answer 403
-- to an unfamiliar agent, so a search tool that presented the CLI identity would
-- simply never work.
return function(env)
	local util = env.require("runtime/util")
	local http = env.require("net/http")
	local H = env.require("tools/helpers")
	local clock = env.require("runtime/clock")

	local PAGE_CAP = 4000
	local pages, order, serial, retained = {}, {}, 0, 0
	local function prune()
		while #order > 0 and (#order > 4 or retained > 4 * 1024 * 1024 or clock.ms() - pages[order[1]].at > 300000) do
			local key = table.remove(order, 1); retained = retained - #pages[key].text; pages[key] = nil
		end
	end
	local function cancelled(ctx) return ctx and ctx.aborted and ctx.aborted() end
	env.require("runtime/dispose").add(function() pages, order, retained = {}, {}, 0 end, "Web text pages")

	-- Closing tags that end a line in the readable text. The rest become a space.
	local BREAKS = { p = "\n\n", li = "\n", tr = "\n", div = "\n", dt = "\n", dd = "\n",
		section = "\n\n", article = "\n\n", table = "\n\n", ul = "\n", ol = "\n",
		h1 = "\n\n", h2 = "\n\n", h3 = "\n\n", h4 = "\n\n", h5 = "\n\n", h6 = "\n\n" }

	-- Both scans go forward once. A page with thousands of unclosed tags otherwise has
	-- each of them searched to the end of the page, which can hang the client.
	local function anyCase(name)
		return (name:gsub("%a", function(letter) return "[" .. letter:lower() .. letter:upper() .. "]" end))
	end
	-- Replaces each `opening ... closing` pair. `replace` receives what is between them.
	local function pairsOf(text, opening, closing, replace)
		local out, at = {}, 1
		while true do
			local first, inner = text:find(opening, at)
			if not first then break end
			-- A comment opens at once; a tag opens at its next ">".
			if opening ~= "<!%-%-" then inner = text:find(">", inner + 1, true) end
			if not inner then break end
			local last, finish = text:find(closing, inner + 1)
			-- Every later opening would look for the same missing end.
			if not last then break end
			out[#out + 1] = text:sub(at, first - 1)
			out[#out + 1] = type(replace) == "function" and replace(text:sub(inner + 1, last - 1)) or replace
			at = finish + 1
		end
		if at == 1 then return text end
		out[#out + 1] = text:sub(at)
		return table.concat(out)
	end
	local function element(text, name, replace, edge)
		return pairsOf(text, "<" .. anyCase(name) .. (edge or ""), "</" .. anyCase(name) .. "%s*>", replace)
	end
	-- A tag needs a ">", so nothing after the last one is searched.
	local function tags(text, pattern, replacement)
		local last = text:match("^.*()>")
		if not last then return text end
		return (text:sub(1, last):gsub(pattern, replacement)) .. text:sub(last + 1)
	end

	-- Sanitised at the end, not only at encode time.
	--
	-- A third-party page can be served as Latin-1, CP1252 or nothing at all, and
	-- Roblox's HTTP client hands back the bytes as they arrived. Scrubbing here as well
	-- as in util.encode is not belt-and-braces: this text is also what the transcript
	-- paints, what the Logs panel keeps and what the bridge uploads, and a raw 0xA0 in
	-- a TextLabel is a visible replacement glyph rather than an error anyone can trace.
	local function toText(html)
		-- A code sample keeps its line breaks and indentation.
		local samples = {}
		local text = element((tostring(html):gsub("%z", "")), "pre", function(code)
			samples[#samples + 1] = util.htmlEntities(tags(tags(code, "<[bB][rR]%f[%A][^>]*>", "\n"), "<[^>]+>", ""))
			return "\n\0" .. #samples .. "\0\n"
		end, "%f[%A]")
		text = pairsOf(text, "<!%-%-", "%-%->", " ")
		for _, name in ipairs({ "script", "style", "noscript", "svg" }) do text = element(text, name, " ") end
		text = tags(text, "<[bB][rR]%f[%A][^>]*>", "\n")
			:gsub("</(%w+)%s*>", function(tag) return BREAKS[tag:lower()] end)
		text = tags(text, "<[^>]+>", " ")
		text = util.htmlEntities(text)
		text = text:gsub("[ \t]+", " "):gsub(" ?\n ?", "\n"):gsub("\n\n\n+", "\n\n")
		text = text:gsub("%z(%d+)%z", function(index) return samples[tonumber(index)] or "" end)
		return (util.sanitise(util.trim(text)))
	end

	local function attribute(attributes, name)
		return attributes:match(name .. '%s*=%s*"([^"]*)"') or attributes:match(name .. "%s*=%s*'([^']*)'")
	end
	local LAST_LINK = "^.*</[aA]>"

	-- Reads both result pages: the full one marks a snippet with a link, the light one
	-- with a table cell.
	local function searchResults(body, limit)
		local records = {}
		body = body:gsub("<td([^>]-result%-snippet[^>]*)>(.-)</td>", "<a%1>%2</a>")
		-- A snippet belongs to the link above it. Counted on their own, every
		-- result after a skipped advert got its neighbour's text.
		local current
		-- Cut at the last closed link: an unclosed one has nothing to find.
		for attributes, title in (body:match(LAST_LINK) or ""):gmatch("<a%s+([^>]*)>(.-)</a>") do
			local href = attribute(attributes, "href")
			local class = " " .. (attribute(attributes, "class") or "") .. " "
			if class:find(" result__snippet ", 1, true) or class:find(" result-snippet ", 1, true) then
				if current and not current.snippet then current.snippet = util.ellipsis(toText(title), 260) end
			elseif href and (class:find(" result__a ", 1, true) or class:find(" result-link ", 1, true)) then
				if #records >= limit then break end
				current, href = nil, util.htmlEntities(href)
				-- Results are wrapped in a redirect; the real URL is the uddg param.
				local link = href:match("[?&]uddg=([^&]+)")
				link = link and util.urlDecode(link) or href
				if link:match("^https?://") and not link:find("^https://duckduckgo%.com") then
					current = { title = util.ellipsis(toText(title), 240), url = link }
					records[#records + 1] = current
				end
			end
		end
		return records
	end

	-- A link as an absolute address, or nil for one that opens no page.
	local function absolute(base, href)
		href = util.trim(util.htmlEntities(href)):gsub("#.*$", ""):gsub("%s", "%%20")
		if href == "" then return nil end
		if href:find("^[hH][tT][tT][pP][sS]?://") then return href end
		if href:find("^%a[%w+.-]*:") then return nil end
		local origin, path = base:gsub("[?#].*$", ""):match("^(%a+://[^/]+)(.*)$")
		if not origin then return nil end
		if href:sub(1, 2) == "//" then return origin:match("^%a+:") .. href end
		if href:sub(1, 1) == "?" then return origin .. (path == "" and "/" or path) .. href end
		local target, query = href:match("^([^?]*)(.*)$")
		if target:sub(1, 1) ~= "/" then target = (path:match("^(.*/)") or "/") .. target end
		local parts = {}
		for part in target:gmatch("[^/]+") do
			if part == ".." then parts[#parts] = nil elseif part ~= "." then parts[#parts + 1] = part end
		end
		local folder = #parts > 0 and target:find("/%.?%.?$") and "/" or ""
		return origin .. "/" .. table.concat(parts, "/") .. folder .. query
	end

	-- Readable text has no addresses in it, so a page's links are kept beside it.
	local LINKS = 400
	local function linksOf(html, base)
		local out, seen, at = {}, {}, 1
		-- One forward scan: a page can hold thousands of links that never close.
		while #out < LINKS do
			local _, open = html:find("<[aA]%s", at)
			local inner = open and html:find(">", open, true)
			local last, finish = nil, nil
			if inner then last, finish = html:find("</[aA]%s*>", inner + 1) end
			if not last then break end
			local attributes, label = html:sub(open, inner - 1), html:sub(inner + 1, last - 1)
			at = finish + 1
			local href = attribute(attributes, "[hH][rR][eE][fF]")
			local url = href and #href <= 1000 and absolute(base, href)
			if url and not seen[url] then
				local name = toText(label):gsub("%s+", " ")
				if name ~= "" then
					seen[url] = true
					out[#out + 1] = { url = url, text = util.ellipsis(name, 100) }
				end
			end
		end
		return out
	end

	return {
		{
			name = "web_search",
			examples = { { title = "Find an official API reference", arguments = { query = "Roblox Creator Hub CollectionService GetTagged", limit = 3 },
				note = "Prefer the official API documentation and inspect live host availability separately." } },
			risk = "read",
			needs = { "http" },
			description = "Search the web and return titles, URLs and snippets. Use when the answer depends on something current or outside the game.",
			parameters = {
				type = "object",
				properties = {
					query = { type = "string", minLength = 1, maxLength = 1000 },
					limit = { type = "integer", description = "Results to return, 1-10. Default 5.", minimum = 1, maximum = 10 },
				},
				required = { "query" },
			},
			run = function(args, ctx)
				local query = util.trim(args.query)
				if query == "" then return H.fail("Give a query.") end
				if cancelled(ctx) then return H.fail("Search cancelled") end

				local limit = H.limit(args.limit, 5, 10)
				-- The full page is sometimes refused to a busy address while the light one
				-- still answers, so an empty first answer is worth one more request.
				local records, problem = {}, nil
				for _, page in ipairs({ "https://html.duckduckgo.com/html/", "https://lite.duckduckgo.com/lite/" }) do
					local res, err = http.send({
						url = page,
						method = "POST",
						identity = "browser",
						headers = { ["Content-Type"] = "application/x-www-form-urlencoded" },
						body = "q=" .. util.urlEncode(query) .. "&b=&kl=us-en",
						attempts = 2,
						timeout = 20, aborted = ctx and ctx.aborted,
						tag = "tool:web_search",
					})
					if cancelled(ctx) then return H.fail("Search cancelled") end
					local why
					if not res then why = err
					elseif not res.ok then why = "search returned status " .. tostring(res.status)
					elseif #res.body > 2 * 1024 * 1024 then why = "Search response exceeds the 2 MiB inspection limit"
					else records = searchResults(res.body, limit) end
					problem = problem or why
					if #records > 0 then break end
				end
				if #records == 0 and problem then return H.fail(problem) end

				if #records == 0 then
					return "No results. The search endpoint may be blocking this host; try web_read on a known URL instead."
				end
				local blocks = {}
				for position, record in ipairs(records) do
					blocks[#blocks + 1] = string.format("%d. %s\n   %s\n   %s",
						position, record.title, record.url, record.snippet or "(no snippet)")
				end
				return { text = table.concat(blocks, "\n\n"), data = { results = records, count = #records } }
			end,
		},
		{
			name = "web_read",
			risk = "read",
			needs = { "http" },
			description = "Fetch a web page as readable text or JSON. Returns contiguous UTF-8 pages: continue with page_id and offset without downloading it again. Snapshots last five minutes; four pages / 4 MiB retained. Reading does not execute page scripts.",
			parameters = {
				type = "object",
				properties = {
					url = { type = "string", minLength = 1, maxLength = 4000 },
					page_id = { type = "string", description = "Returned snapshot ID for continuation; provide this or url." },
					offset = { type = "integer", minimum = 1, description = "One-based UTF-8 byte offset from nextOffset." },
					links = { type = "boolean", description = "Return the page's links as text and absolute URLs instead of its text. Use it with page_id to find the next page to read; offset and limit then count links." },
					limit = { type = "integer", description = "Maximum bytes in this contiguous page, also bounded by the result budget. Default 4000.", minimum = 1, maximum = 64000 },
				},
				required = {},
			},
			run = function(args, ctx)
				if (args.url ~= nil) == (args.page_id ~= nil) then return H.fail("Provide url or page_id, not both") end
				if cancelled(ctx) then return H.fail("Page read cancelled") end
				prune()
				local page = args.page_id and pages[args.page_id]
				if args.page_id and not page then return H.fail("Web snapshot expired; fetch the URL again") end
				if not page then
					local url = util.trim(args.url)
					if url == "" then return H.fail("Give a URL") end
					if not url:find("^https?://") then
						-- A port is not a scheme: "example.com:8080/docs" only lacks one.
						local host = url:match("^([%w%.%-]+):%d%d?%d?%d?%d?%f[/?#%z]")
						if not (host and (host == "localhost" or host:find(".", 1, true))) and url:find("^%a[%w+%.%-]*:") then return H.fail("Only HTTP(S) URLs are supported") end
						url = "https://" .. url
					end
					local res, err = http.send({
						url = url,
						method = "GET",
						identity = "browser",
						attempts = 2,
						timeout = 20, aborted = ctx and ctx.aborted,
						tag = "tool:web_read",
					})
					if not res then return H.fail(err) end
					if not res.ok then return H.fail("the page returned status " .. tostring(res.status)) end
					if cancelled(ctx) then return H.fail("Page read cancelled") end

					local body = tostring(res.body)
					if #body > 2 * 1024 * 1024 then return H.fail("Web response exceeds the 2 MiB inspection limit") end
					-- JSON text does not pass through an HTML stripper.
					local trimmed = util.trim(body)
					local looksJson = trimmed:sub(1, 1) == "{" or trimmed:sub(1, 1) == "["
					-- Source code and Markdown are full of "<", and stripping tags from them
					-- deletes whatever stands between one and the next ">".
					local kind = tostring(env.require("net/headers").get(res.headers or {}, "content-type") or ""):lower()
					local plain = kind:find("^text/") and not kind:find("html", 1, true) and not kind:find("xml", 1, true)
						or not kind:find("html", 1, true) and not body:find("<[!/]?%a")
					local markup = not (looksJson or plain)
					local text = markup and toText(body) or util.sanitise(trimmed)
					if text == "" then return "The page returned no readable text." end
					if #text > 4 * 1024 * 1024 then return H.fail("Readable text exceeds the 4 MiB snapshot limit") end

					local title
					element(body, "title", function(value) title = title or value; return "" end)
					serial = serial + 1
					page = { id = "web-page:" .. serial, url = url, links = markup and linksOf(body, url) or {}, title = title and util.ellipsis(toText(title), 200), text = text, at = clock.ms() }
					pages[page.id], order[#order + 1], retained = page, page.id, retained + #text
					prune()
				end
				local result
				if args.links == true then
					result = H.page(page.links, args, util.pluralise(#page.links, "link") .. " on " .. (page.title or page.url) .. ":",
						function(link) return link.text .. " - " .. link.url end, 40, 100)
				else result = H.readSlice(page.title or page.url, page.text, args, PAGE_CAP) end
				if result.data then
					result.data.pageId, result.data.url, result.data.title, result.data.links = page.id, page.url, page.title, #page.links
				end
				return result
			end,
		},
	}
end
