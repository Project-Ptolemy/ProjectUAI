-- The report people paste in Discord: complete, readable and free of private data.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Problem report")
local case, check = suite.case, suite.check
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local KEY = "odd-looking-credential-77"

local function setup(width, height)
	local f = F.ui(width or 900, height or 650)
	f.tools({ "support_bundle" })
	local config, registry = f.env.require("runtime/config"), f.env.require("provider/registry")
	local record = registry.blank("custom")
	record.id, record.label, record.apiKey, record.baseUrl, record.model, record.enabled = "relay", "My gateway", KEY, "https://relay.example/v1", "gemini-helium", true
	record.headers, record.params = { ["X-Odd"] = "header-credential-55" }, { style = "medium" }
	config.set("providers.list", { record }); registry.setActive("relay"); config.set("agent.retries", 1)
	f.h.http.handler = function()
		return { StatusCode = 400, Body = [[{"error":{"message":"missing thought_signature for ]] .. KEY .. [[ and header-credential-55, player TestPlayer, medium"}}]] }
	end
	f.run(function() return f.env.require("provider/chat").complete(registry.get("relay"), { messages = { { role = "user", content = "PRIVATE_MESSAGE" } }, stream = false }) end, 3)
	local sessions = f.env.require("agent/session")
	local session = sessions.newThread(); sessions.activeId = session.id
	session.emit("user", { text = "PRIVATE_MESSAGE" })
	session.emit("tool:call", { id = "1", name = "run_code", arguments = "PRIVATE_ARGUMENT" })
	session.emit("tool:error", { id = "1", name = "run_code", text = "attempt to index nil with 'Humanoid'", ms = 12 })
	session.emit("assistant:text", { text = "PRIVATE_REPLY" })
	session.emit("error", { message = "the provider rejected the request (400)", fatal = true })
	f.reports, f.session, f.config = f.env.require("runtime/problem_report"), session, config
	function f.copied() return f.clip end
	f.env.require("runtime/caps").fn.clipboard = function(value) f.clip = value end
	f.env.require("runtime/caps").clipboard = true
	return f
end

case("the report explains the failure without private data", function()
	local f = setup()
	local text = f.reports.text({ problem = "the provider rejected the request (400)" })
	for _, part in ipairs({ "https://discord.gg/9xYyyYuKap", "OfflineHarness", "My gateway", "gemini-helium", "HTTP 400", "missing thought_signature",
		"tool run_code", "attempt to index nil", "== Possible causes ==", "Executor lacks hookfunction", "Missing: ", "tool:call run_code", "maxTokens=", "== Log, newest first ==" }) do
		check("the report has " .. part, has(text, part))
	end
	local raw = f.h.json.encode(f.env.require("runtime/support_bundle").build())
	for _, private in ipairs({ KEY, "header-credential-55", "TestPlayer", "PRIVATE_MESSAGE", "PRIVATE_ARGUMENT", "PRIVATE_REPLY" }) do
		check("neither format has " .. private, not has(text, private) and not has(raw, private))
	end
	check("an ordinary word in a request field survives", has(text, "medium"))
	check("the invite is not repeated after every error", select(2, text:gsub("discord%.gg", "")) == 1)
	f.healthy(); f.close()
end)

case("names in any script and Windows account folders are removed", function()
	local f = setup()
	local bundles = f.env.require("runtime/support_bundle")
	for _, name in ipairs({ "\208\157\208\190\208\178\208\176", "*Nova*", "Nova\226\152\133" }) do
		f.env.plr.DisplayName = name
		local shown = bundles.scrubber()("player " .. name .. " joined, then " .. name)
		check("the display name is gone: " .. name, not has(shown, name) and has(shown, "<player> joined"))
	end
	f.env.plr.DisplayName = "Ann"
	local clean = bundles.scrubber()
	check("part of an ordinary word is kept", clean("Annotation by Ann") == "Annotation by <player>")
	check("the whole account folder is removed", clean([[C:\Users\Ada Lovelace\AppData\x.lua]]) == [[C:\Users\<user>\AppData\x.lua]])
	check("text after a path is kept", clean("open /Users/ada and retry") == "open /Users/<user> and retry")
	f.healthy(); f.close()
end)

case("a successful reply's body never enters the report", function()
	local f = setup()
	local http = f.env.require("net/http")
	http.history = { { method = "POST", url = "https://relay.example/v1", status = 200, ms = 1, response = "PRIVATE_BODY" },
		{ method = "POST", url = "https://relay.example/v1", status = 0, ms = 31000, error = "no response", via = "executor" } }
	local text = f.reports.text()
	check("only refusals keep their answer", not has(text, "PRIVATE_BODY"))
	check("a long silence is explained", has(text, "It stopped after 31 seconds"))
	f.healthy(); f.close()
end)

case("the short version always fits one Discord message", function()
	local f = setup()
	local long = string.rep("wörd ```", 2000)
	f.env.require("net/http").history[1].response = long
	local text = f.reports.short({ problem = long, details = long })
	check("it is within the limit", #text <= 2000 and has(text, "gemini-helium"))
	check("nothing inside can end its code block", select(2, text:gsub("```", "")) == 2)
	f.healthy(); f.close()
end)

case("a missing provider, module or conversation still gives a report", function()
	local f = F.new(); f.tools({})
	local text = f.env.require("runtime/problem_report").text()
	check("the report is complete", has(text, "Provider: none") and has(text, "No provider is set up") and has(text, "== Log, newest first =="))
	f.healthy(); f.close()
end)

for _, size in ipairs({ { 320, 568 }, { 900, 650 } }) do
	case("the window copies what it previews at " .. size[1] .. " pixels", function()
		local f = setup(size[1], size[2])
		local h, ui = f.h, f.env.require("ui/report")
		local modal = ui.open({ problem = "the provider rejected the request (400)" })
		local box = h.byName("ReportDetails", modal.card):FindFirstChildOfClass("TextBox")
		h.type(box, "I asked for a script, my key is " .. KEY)
		h.click(h.byName("ReportCopy", modal.card))
		check("the report carries the description", has(f.copied(), "I asked for a script, my key is <secret>") and not modal.closed)
		check("the window says what to do next", has(h.byName("ReportFeedback", modal.card).Text, "paste it in our Discord"))
		h.click(h.byName("ReportCopyShort", modal.card))
		check("the short version is offered", has(f.copied(), "Project UAI problem report") and #f.copied() <= 2000)
		h.click(h.byName("ReportCopyInvite", modal.card))
		check("the invite is copied and its reminder rests", f.copied() == "https://discord.gg/9xYyyYuKap" and f.config.get("ui.communityInvite.snoozedUntil") > 0)
		h.click(h.byName("ReportSave", modal.card))
		local path = h.byName("ReportFeedback", modal.card).Text:match("Saved to (%S+)")
		local saved = path and h.sandbox.readfile("UAI/" .. path)
		check("the file has the same report", saved and has(saved, "I asked for a script") and not has(saved, KEY))
		check("settings are saved beside it", h.json.decode(h.sandbox.readfile("UAI/" .. path:gsub("%.txt$", ".json"))).format == "uai-support")
		f.env.require("runtime/caps").fn.clipboard = function() return false end
		h.click(h.byName("ReportCopy", modal.card))
		check("a refused clipboard leaves the text to select", has(h.byName("ReportFeedback", modal.card).Text, "Could not copy") and h.byName("ReportPreview", modal.card) ~= nil)
		modal.close(); f.h.settle(0.3)
		f.healthy(); f.close()
	end)
end

case("a report is offered when replies keep failing, once", function()
	local f = setup()
	local clock, overlay = f.env.require("runtime/clock"), f.env.require("ui/overlay")
	local now, offers = 1800000000000, {}
	clock.ms = function() return now end
	overlay.toast = function(text, _, _, options) offers[#offers + 1] = options end
	local app = { window = { visible = true } }
	local ui = f.env.require("ui/report")
	local stop = ui.watch(app)
	local function fail(message, fatal) f.session.emit("error", { message = message or "HTTP 500", fatal = fatal ~= false }) end
	fail(); check("one failure is not a pattern", #offers == 0)
	now = now + 11 * 60000; fail(); check("nor are two far apart", #offers == 0)
	fail("The step limit was reached", false); check("limits do not count", #offers == 0)
	fail("FreeUsageLimitError"); check("nor do free-model refusals", #offers == 0)
	fail("HTTP 502"); check("a second quick failure offers a report", #offers == 1 and offers[1].actionText == "Create report")
	fail(); fail(); check("it is not repeated", #offers == 1)
	offers[1].onActivate()
	check("the offer opens the report for that error", has(f.h.byName("ReportPreview"):FindFirstChildOfClass("TextBox").Text, "HTTP 502"))
	stop(); stop = ui.watch(app); fail(); fail(); check("a reload waits too", #offers == 1)
	now = now + 12 * 3600000; f.config.set("ui.notifications", false); fail(); fail(); check("notifications off means no offer", #offers == 1)
	f.config.set("ui.notifications", true); fail(); check("it returns later", #offers == 2)
	stop(); f.healthy(); f.close()
end)

case("the guide shows a picture and plays the video only on request", function()
	local f = setup()
	local caps, http = f.env.require("runtime/caps"), f.env.require("net/http")
	local guide, h = f.env.require("ui/report_guide"), f.h
	caps.fn.customasset = nil
	local modal = f.env.require("ui/report").open()
	check("without custom assets the written steps remain", h.byName("ReportGuide", modal.card) == nil and h.byName("ReportSteps", modal.card) ~= nil)
	caps.fn.customasset = function(path) return "rbxasset://" .. path end
	local file = assert(io.open("assets/report-guide.webm", "rb")); local bytes = file:read("*a"); file:close()
	local fetched, body = 0, bytes:sub(1, 5000)
	http.send = function(spec) fetched = fetched + 1; check("it comes from this repository", spec.url == guide.URL); return { status = 200, body = body } end
	modal = f.env.require("ui/report").open()
	check("opening shows the picture and downloads nothing", has(h.byName("ReportGuidePicture", modal.card).Image, "report-guide.png") and fetched == 0)
	local play = h.byName("ReportGuidePlay", modal.card)
	h.click(play); h.settle(0.3)
	check("a cut-off download is refused", has(h.byName("ReportFeedback", modal.card).Text, "Could not download") and h.byName("ReportGuideVideo", modal.card) == nil)
	body = bytes; h.click(play); h.settle(12)
	check("a host that cannot play it returns to the picture", has(h.byName("ReportFeedback", modal.card).Text, "cannot play") and h.byName("ReportGuidePicture", modal.card).Visible)
	local video
	caps.fn.customasset = function(path)
		h.sandbox.task.delay(0.5, function()
			video = h.byName("ReportGuideVideo", modal.card)
			if video then video.Play, video.IsLoaded = function() end, true end
		end)
		return "rbxasset://" .. path
	end
	h.click(play); h.settle(1)
	check("the video element exists while it plays", video ~= nil and h.byName("ReportGuideVideo", modal.card) == video)
	check("it plays from the saved copy", fetched == 2 and has(video.Video, "report-guide-1.webm") and not h.byName("ReportGuidePicture", modal.card).Visible)
	h.click(play)
	check("it can be stopped", h.byName("ReportGuideVideo", modal.card) == nil and h.byName("ReportGuidePicture", modal.card).Visible)
	h.click(play); modal.close(); h.settle(12)
	f.healthy(); f.close()
end)

suite.finish()
