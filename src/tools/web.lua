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

				local res, err = http.send({
					url = "https://html.duckduckgo.com/html/",
					method = "POST",
					identity = "browser",
					headers = { ["Content-Type"] = "application/x-www-form-urlencoded" },
					body = "q=" .. util.urlEncode(query) .. "&b=&kl=us-en",
					attempts = 2,
					timeout = 20, aborted = ctx and ctx.aborted,
					tag = "tool:web_search",
				})
				if not res then return H.fail(err) end
				if not res.ok then return H.fail("search returned status " .. tostring(res.status)) end
				if cancelled(ctx) then return H.fail("Search cancelled") end
				if #res.body > 2 * 1024 * 1024 then return H.fail("Search response exceeds the 2 MiB inspection limit") end

				local limit = H.limit(args.limit, 5, 10)
				local records = {}
				-- A snippet belongs to the link above it. Counted on their own, every
				-- result after a skipped advert got its neighbour's text.
				local current
				-- Cut at the last closed link: an unclosed one has nothing to find.
				for attributes, title in (res.body:match('^.*</a>') or ''):gmatch('<a%s+([^>]*)>(.-)</a>') do
					local href = attributes:match('href="([^"]*)"') or attributes:match("href='([^']*)'")
					local class = attributes:match('class="([^"]*)"') or attributes:match("class='([^']*)'") or ""
					class = " " .. class .. " "
					if class:find(" result__snippet ", 1, true) then
						if current and not current.snippet then current.snippet = util.ellipsis(toText(title), 260) end
					elseif href and class:find(" result__a ", 1, true) then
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
					limit = { type = "integer", description = "Maximum bytes in this contiguous page, also bounded by the result budget. Default 4000.", minimum = 200, maximum = 64000 },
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
					local text = (looksJson or plain) and util.sanitise(trimmed) or toText(body)
					if text == "" then return "The page returned no readable text." end
					if #text > 4 * 1024 * 1024 then return H.fail("Readable text exceeds the 4 MiB snapshot limit") end

					local title
					element(body, "title", function(value) title = title or value; return "" end)
					serial = serial + 1
					page = { id = "web-page:" .. serial, url = url, title = title and util.ellipsis(toText(title), 200), text = text, at = clock.ms() }
					pages[page.id], order[#order + 1], retained = page, page.id, retained + #text
					prune()
				end
				local result = H.readSlice(page.title or page.url, page.text, args, PAGE_CAP)
				if result.data then result.data.pageId, result.data.url, result.data.title = page.id, page.url, page.title end
				return result
			end,
		},
	}
end
