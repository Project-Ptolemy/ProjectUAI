-- Tool and runtime contracts: engine readback, infinite values, long calls, queued
-- evidence, plugin store matching and skill files. Synthetic hosts only.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Tool internals")
local case, check = suite.case, suite.check
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local function float32(value)
	local mantissa, exponent = math.frexp(value)
	return math.ldexp(math.floor(mantissa * 2 ^ 24 + 0.5) / 2 ^ 24, exponent)
end
-- An engine object that stores what it is given the way Roblox does.
local function engine(values, store)
	return setmetatable({}, { __index = values, __newindex = function(_, key, value) values[key] = store(key, value) end })
end

case("a number the engine keeps in 32 bits is not reported as a failed write", function()
	local f = F.new()
	local H = f.env.require("tools/helpers")
	local target = engine({ WalkSpeed = 16, Health = 100, Jump = false }, function(key, value)
		if key == "Health" then return math.min(value, 100) end
		if key == "Jump" then return false end
		return type(value) == "number" and float32(value) or value
	end)
	local result = H.writeProperties(target, { { property = "WalkSpeed", value = 16.7 } }, "Character", nil)
	check("16.7 is applied", result.ok and result.data.failed == 0 and has(result.text, "WalkSpeed = 16.7 (was 16)"))
	target.Health = 50
	check("a value the engine changed is a failure", not H.writeProperties(target, { { property = "Health", value = 250 } }, "Character", nil).ok)
	check("a consumed jump is a success", H.writeProperties(target, { { property = "Jump", value = true, momentary = true } }, "Character", nil).ok)
	check("colours tolerate eight bits", H.sameValue(f.h.sandbox.Color3.new(0.5, 0.2, 0), f.h.sandbox.Color3.new(128 / 255, 51 / 255, 0)))
	check("different colours differ", not H.sameValue(f.h.sandbox.Color3.new(0.5, 0.2, 0), f.h.sandbox.Color3.new(0.52, 0.2, 0)))
	check("different numbers differ", not H.sameValue(16.7, 16.71) and not H.sameValue(1, "1"))
	f.close()
end)

case("values are shown in a form that can be written back", function()
	local f = F.new()
	local legacy = f.env.require("runtime/legacy_values")
	check("no exponent for ordinary numbers", legacy.show(12345.678) == "12345.678" and legacy.show(-54321.5) == "-54321.5")
	check("rounding noise is trimmed", legacy.show(float32(16.7)) == "16.7")
	check("small values keep their digits", legacy.show(0.00012345) == "0.0001234" or legacy.show(0.00012345) == "0.0001235")
	f.h.sandbox.BrickColor = { new = function(name)
		local known = { ["Bright red"] = 21, [21] = "Bright red" }
		if type(name) == "number" then return setmetatable({ Name = known[name] or "Medium stone grey", Number = known[name] and name or 194 }, { __type = "BrickColor" }) end
		return setmetatable({ Name = known[name] and name or "Medium stone grey", Number = known[name] or 194 }, { __type = "BrickColor" })
	end }
	local current = f.h.sandbox.BrickColor.new("Bright red")
	check("a known name", legacy.coerce("Bright red", current).Name == "Bright red")
	check("a palette number", legacy.coerce("21", current).Name == "Bright red")
	local value, why = legacy.coerce("Blurple", current)
	check("an unknown name is refused, not turned grey", value == nil and has(why, "Blurple"))
	f.close()
end)

case("a path may be written the way a script writes it", function()
	local f = F.new(); local paths = f.env.require("runtime/instance_paths")
	local I, player, ws = f.h.sandbox.Instance, f.h.localPlayer, f.h.services.Workspace
	rawset(f.h.services.Players, "GetChildren", function() return {} end)
	-- As in the engine, only a real service name is a service.
	local lookup = f.h.sandbox.game.GetService
	rawset(f.h.sandbox.game, "GetService", function(self, name)
		if not f.h.services[name] then error("'" .. name .. "' is not a valid Service name", 0) end
		return lookup(self, name)
	end)
	local folder = I.new("Folder", ws); folder.Name = "Shop"
	local odd = I.new("Folder", folder); odd.Name = "Door: main (old)"
	local part = I.new("Part", odd); part.Name = "it's"
	local function same(path, wanted) local found, why = paths.resolve(path); check(path .. " " .. tostring(why or ""), found == wanted) end
	same("game.Players.LocalPlayer", player); same("Players.LocalPlayer", player)
	same('game:GetService("Players").LocalPlayer', player)
	same("game:GetService('Workspace'):WaitForChild(\"Shop\", 5)", folder)
	same('workspace:FindFirstChild("Shop"):FindFirstChild("Door: main (old)")', odd)
	same("workspace.Shop.Door: main (old)", odd); same("workspace['Shop']['Door: main (old)']", odd)
	same(paths.pathOf(part), part); same("workspace.Shop.Parent", ws)
	for _, path in ipairs({ 'workspace:Destroy("Shop")', "workspace:GetChildren()", 'workspace:FindFirstChild("Shop"', "workspace['Shop'", 'workspace:FindFirstChild("Gone")' }) do
		check(path .. " is refused", paths.resolve(path) == nil)
	end
	f.close()
end)

case("moving something keeps the way it faces", function()
	local f = F.new()
	local legacy = f.env.require("runtime/legacy_values")
	local Vector3 = f.h.sandbox.Vector3
	-- The shared mock CFrame has no rotation, so this one carries a heading.
	local meta = { __type = "CFrame" }
	local function frame(position, heading) return setmetatable({ Position = position, heading = heading }, meta) end
	meta.__sub = function(a, b) return frame(a.Position - b, a.heading) end
	meta.__add = function(a, b) return frame(a.Position + b, a.heading) end
	local moved = legacy.moved(frame(Vector3.new(1, 2, 3), 90), Vector3.new(10, 20, 30))
	check("the heading survives", moved.heading == 90 and moved.Position == Vector3.new(10, 20, 30))
	local set = legacy.coerce("4, 5, 6", frame(Vector3.new(1, 2, 3), 45))
	check("a CFrame set from text keeps it too", set.heading == 45 and set.Position == Vector3.new(4, 5, 6))
	local object = legacy.coerce({ x = 4, y = 5, z = 6 }, frame(Vector3.new(1, 2, 3), 45))
	check("and one set from an object", object and object.heading == 45)
	f.close()
end)

case("a value with a missing or unreadable part is refused, not zeroed", function()
	local f = F.new()
	local legacy = f.env.require("runtime/legacy_values")
	local Vector3, Vector2, Color3, UDim2 = f.h.sandbox.Vector3, f.h.sandbox.Vector2, f.h.sandbox.Color3, f.h.sandbox.UDim2
	local current = Vector3.new(1, 2, 3)
	check("a list of numbers works", legacy.coerce({ 4, 5, 6 }, current) == Vector3.new(4, 5, 6))
	check("so does an object", legacy.coerce({ X = 4, y = 5, z = "6" }, current) == Vector3.new(4, 5, 6))
	for name, input in pairs({ partial = { y = 50 }, empty = {}, word = { x = "a", y = 1, z = 2 }, mixed = { 1, "b", 3 }, short = { 1 } }) do
		local value, why = legacy.coerce(input, current)
		check(name .. " is refused with a reason", value == nil and type(why) == "string")
	end
	check("a Vector2 needs both parts", legacy.coerce({ x = 1 }, Vector2.new(0, 0)) == nil)
	check("a colour needs all three", legacy.coerce({ r = 255 }, Color3.new(1, 1, 1)) == nil)
	local size = legacy.coerce({ xScale = 1 }, UDim2.new(0, 5, 0, 5))
	check("a UDim2 may give one part", size and size.X.Scale == 1 and size.X.Offset == 0 and size.Y.Scale == 0)
	check("but not none", legacy.coerce({ width = 1 }, UDim2.new(0, 5, 0, 5)) == nil)
	f.close()
end)

case("gradients, particle curves and slices are set from text", function()
	local f = F.new()
	local legacy, S = f.env.require("runtime/legacy_values"), f.h.sandbox
	local curve = legacy.coerce("1, 0", S.NumberSequence.new(0, 0))
	check("two numbers are the start and the end", curve and curve.Keypoints[1].Value == 1 and curve.Keypoints[2].Value == 0)
	local flat = legacy.coerce("0.5", S.NumberSequence.new(0, 0))
	check("one number fills it", flat and flat.Keypoints[1].Value == 0.5 and flat.Keypoints[2].Value == 0.5)
	check("a word is refused", legacy.coerce("fade", S.NumberSequence.new(0, 0)) == nil)
	local current = S.ColorSequence.new(S.Color3.new(1, 1, 1))
	for name, text in pairs({ hex = "#ff0000, #0000ff", rgb = "255, 0, 0; 0, 0, 255" }) do
		local colours = legacy.coerce(text, current)
		check(name .. " gives two colours", colours and colours.Keypoints[1].Value.R == 1 and colours.Keypoints[2].Value.B == 1 and colours.Keypoints[2].Value.R == 0)
	end
	local one = legacy.coerce("0, 255, 0", current)
	check("one colour fills it", one and one.Keypoints[1].Value.G == 1 and one.Keypoints[2].Value.G == 1)
	check("three colours are refused with the form to use", select(2, legacy.coerce("#ff0000, #00ff00, #0000ff", current)):find("two", 1, true) ~= nil)
	local slice = legacy.coerce("4, 5, 6, 7", S.Rect.new(0, 0, 0, 0))
	check("a slice takes four numbers", slice and slice.Min.X == 4 and slice.Max.Y == 7)
	f.close()
end)

case("a long walk is asked for again and a cancelled one stops", function()
	local f = F.new(); f.tools({ "character" })
	local character = f.h.localPlayer.Character
	local root = character:FindFirstChild("HumanoidRootPart")
	local calls = {}
	local Vector3 = f.h.sandbox.Vector3
	local position, humanoid = root.Position, {}
	humanoid.Parent = character
	humanoid.MoveTo = function(_, target) calls[#calls + 1] = target end
	local shadow = setmetatable({ FindFirstChildOfClass = function(_, class) return class == "Humanoid" and humanoid or nil end,
		FindFirstChildWhichIsA = function(_, class) return class == "Humanoid" and humanoid or nil end,
		FindFirstChild = function(_, name) if name == "Humanoid" then return humanoid end; return root end }, { __index = character })
	f.env.plr = setmetatable({ Character = shadow }, { __index = f.h.localPlayer })
	f.loaded["tools/character"] = nil
	f.tools({ "character" })
	local result = f.dispatch("character_walk", { position = "500, 5, 0", timeout = 20 }, nil, 25)
	check("the walk ran its full time", not result.ok and has(result.text, "timeout"))
	check("the engine was asked again before its eight second limit", #calls >= 3)
	calls = {}
	local stop = false
	local ctx = { env = f.env, session = {}, aborted = function() return stop end }
	f.h.sched.spawn(function() f.registry.dispatch({ id = "walk", name = "character_walk", arguments = '{"position":"500, 5, 0","timeout":20}' }, ctx) end)
	f.h.sched.advance(1); stop = true; f.h.sched.advance(1)
	check("stopping makes the character stand still", calls[#calls] == position)
	local above = f.dispatch("character_walk", { position = string.format("%g, %g, %g", position.X, position.Y + 40, position.Z), timeout = 20 }, nil, 25)
	check("a target overhead ends the wait early and says why", not above.ok and has(above.text, "40.0 studs higher") and above.data.status == "height")
	f.close()
end)

case("a field that is infinite can be edited", function()
	local f = F.new()
	local edits, values, refs = f.env.require("runtime/instance_edits"), f.env.require("runtime/values"), f.env.require("runtime/instance_refs")
	local part = f.h.sandbox.Instance.new("NumberValue"); part.Value = math.huge
	local id = refs.id(part)
	local done = edits.apply({ { instanceId = id, key = "Value", expected = values.node(part.Value), value = values.node(100) } })
	check("infinity can be replaced", done.ok and part.Value == 100)
	check("infinity is still refused as a new value", not edits.apply({ { instanceId = id, key = "Value", expected = values.node(100), value = values.node(math.huge) } }).ok)
	local node = values.node(f.h.sandbox.Vector3.new(math.huge, 0, -math.huge))
	check("an infinite vector travels by name", node.components[1] == "infinity" and node.components[3] == "-infinity")
	local ok, back = values.decodeNode(node, { allowSpecial = true })
	check("and compares equal", ok and back == f.h.sandbox.Vector3.new(math.huge, 0, -math.huge))
	check("but is never sent", not values.decodeNode(node))
	local vague = edits.apply({ { instanceId = id, key = "Value", expected = { kind = "opaque", type = "Font" }, value = values.node(1) } })
	check("an incomparable value says so", not vague.ok and has(vague.text, "cannot be compared") and part.Value == 100)
	f.healthy(); f.close()
end)

case("a captured call is measured once and exactly", function()
	local f = F.new()
	local util, store, values = f.env.require("runtime/util"), f.env.require("runtime/remote_store"), f.env.require("runtime/values")
	local encode, count = util.encode, 0
	for _, size in ipairs({ 1, 40, 300, 9000 }) do
		count = 0
		util.encode = function(...) count = count + 1; return encode(...) end
		local token = store.begin({ remoteId = "r", name = "Remote", className = "RemoteEvent", method = "FireServer", direction = "outgoing" }, values.pack(string.rep("x", size)))
		util.encode = encode
		check("one encoding for " .. size, count == 1)
		local record = store.get(token.id)
		check("the size is exact for " .. size, record.bytes == #encode(record))
	end
	f.close()
end)

case("linking captures keeps the byte total honest", function()
	local f = F.new()
	local store = f.env.require("runtime/net_store")
	local parent = store.add({ kind = "http", url = "https://fixture", responseBytes = 10 })
	local child = store.add({ kind = "chunk", source = "return 1" })
	check("linked", store.link(parent.id, child.id, "hash"))
	check("the total is the sum of both records", store.state().bytes == parent.bytes + child.bytes)
	f.close()
end)

case("tool_search gives a tool its own time", function()
	local f = F.new(); f.tools({ "tool_search" })
	local seen
	f.registry.register({ name = "fixture_slow", group = "gravity", risk = "write", timeout = 60, description = "Slow.",
		parameters = { type = "object", properties = {}, required = {} },
		run = function(_, ctx) seen = ctx.callId; f.env.require("runtime/clock").wait(40); return "finished" end })
	local result = f.dispatch("tool_search", { action = "call", name = "fixture_slow", arguments = {} }, nil, 70)
	check("a 40 second tool finishes", result.ok and has(result.text, "finished"))
	check("its progress belongs to the visible call", seen == "fixture-call")
	local tool = f.registry.get("tool_search")
	check("approval time is added when the user is asked", (function()
		f.env.require("runtime/config").set("permissions.mode", "ask")
		return tool.timeout({ action = "call", name = "fixture_slow" }, {}) >= 60 + 180
	end)())
	check("listing keeps the ordinary limit", tool.timeout({ action = "list" }, {}) == nil)
	f.close()
end)

case("evidence shows everything recorded and stays in its conversation", function()
	local f = F.new()
	f.env.require("runtime/config").set("agent.evidence", "all")
	local evidence = f.env.require("runtime/evidence")
	local mine, other = { id = "s-mine" }, { id = "s-other" }
	local last
	for index = 1, 20 do last = evidence.record(mine, "fixture", "result " .. index) end
	local secret = evidence.record(other, "fixture", "private")
	check("a reader sees all twenty at once", evidence.list(mine, { limit = 50 }).total == 20)
	check("and the newest", evidence.read(mine, last).text == "result 20")
	check("another conversation cannot be reached by path", evidence.read(mine, "../s-other/" .. secret) == nil)
	check("its owner still can", evidence.read(other, secret).text == "private")
	local limit = evidence.limits.text
	local long = evidence.record(mine, "fixture", string.rep("a", limit - 1) .. "\226\130\172 tail")
	check("a cut never lands inside a character", evidence.read(mine, long).text == string.rep("a", limit - 1))
	f.healthy(); f.close()
end)

case("a folder deleted outside the client is made again", function()
	local f = F.new()
	local fs, caps = f.env.require("runtime/fsx"), f.env.require("runtime/caps")
	check("first write", fs.write("notes/one.txt", "1", { scope = "files" }))
	local write, folder, gone = caps.fn.writefile, caps.fn.isfolder, true
	local make = caps.fn.makefolder
	caps.fn.isfolder = function(path) if gone and path == "UAI/files/notes" then return false end; return folder(path) end
	caps.fn.makefolder = function(path) if path == "UAI/files/notes" then gone = false; return end; return make(path) end
	caps.fn.writefile = function(path, body) if gone then error("folder does not exist") end; return write(path, body) end
	check("the next write succeeds", fs.write("notes/two.txt", "2", { scope = "files" }))
	check("and is readable", fs.read("notes/two.txt", { scope = "files" }) == "2")
	f.close()
end)

case("a skill file written elsewhere is read correctly", function()
	local f = F.new()
	local fs, skills = f.env.require("runtime/fsx"), f.env.require("runtime/skills")
	local function put(name, text) assert(fs.write(name .. ".md", text, skills.DIR)); return skills.find(name) end
	local folded = put("folded", "---\nname: folded\ndescription: >-\n  Use this for\n  long jobs: always.\nlicense: MIT\n---\n\nBody")
	check("a folded description is joined", folded.description == "Use this for long jobs: always.")
	check("quotes are not part of a value", put("quoted", '---\nname: "Quoted: one"\ndescription: \'It\'\'s fine\'\n---\nBody').name == "Quoted: one"
		and skills.find("quoted").description == "It's fine")
	put("spaced", "---\nname: spaced\n\n---\nBody")
	check("a blank line before the marker leaves no marker in the body", skills.readBody("spaced") == "Body")
	local plain = put("plain", "---\nname: plain\ndescription: Use this for long\n  jobs, such as: exports.\nmetadata:\n  author: someone\n  version: 2\n---\nBody")
	check("a plain description may run on over several lines", plain.description == "Use this for long jobs, such as: exports." and plain.name == "plain")
	check("a file that is only a header has a description", put("header", "---\ndescription: Only this\n---").description == "Only this")
	skills.save("lines", "First\nname: other\n---\nSecond", "Body")
	check("a description of several lines stays one field", skills.find("lines").description == "First name: other --- Second" and has(skills.readBody("lines"), "Body"))
	f.close()
end)

case("skills install from the addresses people copy", function()
	local f = F.new()
	local skills, asked = f.env.require("runtime/skills"), {}
	f.loaded["net/http"] = { send = function(request) asked[#asked + 1] = request.url; return { ok = true, status = 200, body = "Instructions" } end }
	local function install(ref, path) local ok, name = skills.fromGitHub(ref, path); return ok and name, asked[#asked] end
	local name, url = install("some_one/my_skill")
	check("underscores and any default branch", name == "my_skill" and url == "https://raw.githubusercontent.com/some_one/my_skill/HEAD/SKILL.md")
	name, url = install("https://github.com/owner/repo")
	check("a repository page", name == "repo" and url == "https://raw.githubusercontent.com/owner/repo/HEAD/SKILL.md")
	name, url = install("https://github.com/owner/repo/tree/dev/skills/pdf")
	check("a folder page is named after its folder", name == "pdf" and url == "https://raw.githubusercontent.com/owner/repo/dev/skills/pdf/SKILL.md")
	name, url = install("https://github.com/owner/repo/blob/main/tips.md?raw=true")
	check("a file page with a query", name == "tips" and url == "https://raw.githubusercontent.com/owner/repo/main/tips.md")
	f.loaded["net/http"] = { send = function() return { ok = true, status = 200, body = '---\nname: "Docs: read/write"\ndescription: "\\"Safe\\" edits"\n---\nInstructions' } end }
	local titled, saved = skills.fromGitHub("owner/repo")
	check("a title with a colon and a slash still saves", titled and saved == "Docs read write")
	check("a description keeps its leading quote", skills.find("Docs read write").description == '"Safe" edits')
	check("other pages are refused", not skills.fromGitHub("https://github.com/owner/repo/issues") and not skills.fromGitHub("https://example.com/a/b"))
	f.close()
end)

case("the plugin store installs the exact plugin and retries a failed download", function()
	local f = F.new()
	local caps, store, iy = f.env.require("runtime/caps"), f.env.require("runtime/iy_store"), f.env.require("runtime/iy")
	local names, plugins = { "dexter", "dex explorer", "dex tools", "dexa", "dexb", "index", "dex" }, {}
	for index, name in ipairs(names) do plugins[index] = { id = "ID-" .. index, name = name, author = "a", files = { { filename = name:gsub(" ", "") .. ".iy", url = "files/" .. index .. ".iy" } } } end
	local added, files = {}, {}
	f.loaded["net/http"] = { send = function(request)
		if has(request.url, "api.json") then return { ok = true, status = 200, body = f.h.json.encode({ plugins = plugins }) } end
		return { ok = true, status = 200, body = "source of " .. request.url }
	end }
	local ensure, value = iy.ensure, iy.value
	iy.ensure = function() return true end
	iy.value = function(name) return ({ addPlugin = function(file) added[#added + 1] = file end, deletePlugin = function() end })[name] end
	caps.fn.isfile = function(path) return files[path] ~= nil end
	caps.fn.readfile = function(path) return files[path] end
	caps.fn.writefile = function(path, body) files[path] = body end
	local ok, why = store.install("dexter.iy"); check("a file name works", ok and added[1] == "dexter.iy", why)
	check("an ID works in any case", store.install("id-7") and added[2] == "dex.iy")
	check("a vague name still asks", has(select(2, store.install("de")), "several plugins match"))
	caps.fn.delfile = function() error("locked") end
	local removed, problem = store.uninstall("dex.iy")
	check("a file that stays is reported", not removed and has(problem, "could not be deleted"))
	caps.fn.delfile = function(path) files[path] = nil end
	check("a deleted one is not", store.uninstall("dex.iy") and files["dex.iy"] == nil)
	iy.ensure, iy.value = ensure, value
	local attempts = 0
	f.loaded["net/http"] = { send = function() attempts = attempts + 1; return nil, "offline" end }
	f.run(function() iy.ensure(); iy.ensure(); return true end, 1)
	check("calls straight after a failure do not repeat it", attempts == 1)
	f.h.sched.advance(61)
	f.run(function() iy.ensure(); return true end, 1)
	check("a later one tries the download again", attempts == 2)
	f.close()
end)

case("a large export is checked for null quickly", function()
	local f = F.new()
	local transfer = f.env.require("runtime/config_transfer")
	local function problem(body) return select(2, transfer.preview(body)) end
	check("a null value is refused", has(problem('{"format":"x","a":null}'), "Null"))
	check("null inside text is allowed", not has(problem('{"format":"say \\"null\\" null","b":"\\\\"}'), "Null"))
	check("null after an escaped backslash", has(problem('{"b":"\\\\","a":null}'), "Null"))
	check("an unfinished string ends the scan", not has(problem('{"b":"null'), "Null"))
	local parts = {}; for index = 1, 100000 do parts[index] = '"key' .. index .. '":"a value with null in it"' end
	local body, started = "{" .. table.concat(parts, ",") .. "}", os.clock()
	problem(body)
	check("four megabytes stay responsive", os.clock() - started < 5)
	f.close()
end)

case("a support bundle carries the text size in use", function()
	local f = F.new()
	f.env.require("runtime/config").set("ui.fontScale", 1.2)
	local bundle = f.env.require("runtime/support_bundle").build()
	check("the text size is present", has(f.h.json.encode(bundle), '"textScale":1.2'))
	f.close()
end)

case("web results and pages keep their own text", function()
	local f = F.new(); f.tools({ "web" })
	local body, kind = nil, nil
	f.h.http.handler = nil
	local http = f.env.require("net/http")
	local asked
	http.send = function(spec) asked = spec.url; return { ok = true, status = 200, body = body, headers = { ["Content-Type"] = kind } } end
	body = '<a class="result__a" href="https://duckduckgo.com/y.js?ad=1">Advert</a><a class="result__snippet">Buy now</a>'
		.. '<a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fone.invalid%2F%3Fa%3D1%26lt%3B2&amp;rut=x">One</a><a class="result__snippet" href="x">About one</a>'
		.. '<a class="result__a" href="https://two.invalid/">Two</a>'
		.. '<a class="result__a" href="https://three.invalid/">Three</a><a class="result__snippet">About three</a>'
	local rows = f.dispatch("web_search", { query = "x" }).data.results
	check("three real results", #rows == 3)
	check("the advert's text goes with the advert", rows[1].snippet == "About one")
	check("a result without text does not borrow any", rows[2].snippet == nil and rows[3].snippet == "About three")
	check("an address is not decoded twice", rows[1].url == "https://one.invalid/?a=1&lt;2")
	body, kind = "if a <b and c> d then\n    return x\nend", "text/plain; charset=utf-8"
	check("plain text is not treated as tags", has(f.dispatch("web_read", { url = "https://x.invalid/a.lua" }).text, "a <b and c> d then\n    return x"))
	body, kind = "<p>Use &amp;lt; here&hellip;</p><pre class='c'><code>if x then\n    y()\nend</code></pre><p>After</p>", "text/html"
	local page = f.dispatch("web_read", { url = "https://x.invalid/b" }).text
	check("an escaped entity survives", has(page, "Use &lt; here\226\128\166"))
	check("a code sample keeps its shape", has(page, "if x then\n    y()\nend"))
	body = '<title>Index</title><a href="/api/parts#top">Parts &amp; joints</a><A HREF=\'../guide/a.html?x=1&amp;y=2\'><b>A</b> guide</A>'
		.. '<a href="//cdn.invalid/z">Other host</a><a href="?page=2">Next</a><a href="#here">Here</a><a href="mailto:a@b.invalid">Mail</a>'
		.. '<a href="/api/parts">Again</a><a href="/logo"><img src="x.png"></a><a href="https://two.invalid/">Two</a>'
	local first = f.dispatch("web_read", { url = "https://x.invalid/docs/api/index.html?old=1" })
	check("a page says how many links it has", first.ok and first.data.links == 5)
	asked = nil
	local links = f.dispatch("web_read", { page_id = first.data.pageId, links = true })
	check("links come from the page already read", links.ok and asked == nil and links.data.total == 5)
	for _, line in ipairs({ "Parts & joints - https://x.invalid/api/parts", "A guide - https://x.invalid/docs/guide/a.html?x=1&y=2",
		"Other host - https://cdn.invalid/z", "Next - https://x.invalid/docs/api/index.html?page=2", "Two - https://two.invalid/" }) do
		check("a link is a full address: " .. line, has(links.text, line))
	end
	check("a link list continues", f.dispatch("web_read", { page_id = first.data.pageId, links = true, limit = 2, offset = 3 }).data.nextOffset == 5)
	local tried = {}
	http.send = function(spec)
		tried[#tried + 1] = spec.url
		if #tried == 1 then return { ok = true, status = 202, body = "<p>Too busy</p>", headers = {} } end
		return { ok = true, status = 200, headers = {}, body = [[<tr><td><a rel="nofollow" href="https://one.invalid/" class='result-link'>One</a></td></tr>
			<tr><td class='result-snippet'>
				About <b>one</b> </td></tr><tr><td><a href="https://two.invalid/" class='result-link'>Two</a></td></tr>]] }
	end
	rows = f.dispatch("web_search", { query = "x" }).data.results
	check("a search with no answer is tried on the light page", #tried == 2 and #rows == 2 and rows[1].url == "https://one.invalid/")
	check("whose text is read as well", rows[1].snippet == "About one" and rows[2].snippet == nil)
	http.send = function(spec) asked = spec.url; return { ok = true, status = 200, body = body, headers = { ["Content-Type"] = kind } } end
	for _, address in ipairs({ "docs.invalid:8080/a", "localhost:3000", "docs.invalid:8080?q=1" }) do
		asked = nil; f.dispatch("web_read", { url = address })
		check("an address may name a port without a scheme: " .. address, asked == "https://" .. address)
	end
	for _, address in ipairs({ "mailto:one@two.invalid", "tel:5551234", "javascript:alert(1)", "file:///etc/hosts", "docs.invalid:notaport" }) do
		asked = nil
		check("another scheme is still refused: " .. address, not f.dispatch("web_read", { url = address }).ok and asked == nil)
	end
	f.close()
end)

case("moving a provider to its proxy rebuilds the whole model request", function()
	local f = F.new()
	local registry, proxy, chat = f.env.require("provider/registry"), f.env.require("provider/proxy"), f.env.require("provider/chat")
	local record = { id = "fixture", label = "Fixture", baseUrl = "https://first.invalid/v1", apiKey = "k", style = "openai" }
	local headers, calls = chat.headers, {}
	chat.headers = function(snapshot) return { ["X-Built-For"] = snapshot.baseUrl } end
	proxy.new = function() return { recover = function() record.baseUrl = "https://second.invalid/v1"; return true end } end
	f.env.require("net/http").send = function(spec)
		calls[#calls + 1] = spec
		if #calls == 1 then return { ok = false, status = 403, body = "{}" } end
		return { ok = true, status = 200, body = '{"data":[{"id":"m"}]}' }
	end
	local ids = f.run(function() return f.env.require("provider/models").discover(record, { force = true }) end, 5)
	check("the second address is asked", #calls == 2 and has(calls[2].url, "second.invalid"))
	check("with headers made for it", calls[2].headers["X-Built-For"] == "https://second.invalid/v1")
	check("and its models are returned", #ids == 1)
	chat.headers = headers
	f.close()
end)

case("a button that only listens for MouseButton1Click can be pressed", function()
	local f = F.new()
	local caps, fired = f.env.require("runtime/caps"), nil
	caps.available.hooks = true
	local button = f.h.sandbox.Instance.new("TextButton"); button.Name = "Buy"; button.Parent = f.h.sandbox.workspace
	caps.fn.getconnections = function(signal)
		if signal ~= button.MouseButton1Click then return {} end
		return { { Fire = function() fired = true end } }
	end
	f.tools({ "gui" })
	local result = f.dispatch("gui_click", { path = "Workspace.Buy" })
	check("the click reaches its handler", result.ok and fired == true and has(result.text, "MouseButton1Click"))
	check("a named signal is not swapped for another", not f.dispatch("gui_click", { path = "Workspace.Buy", signal = "Activated" }).ok)
	f.close()
end)

case("one protected object does not hide the rest of the tree", function()
	local f = F.new(); local workspace, Instance = f.h.sandbox.workspace, f.h.sandbox.Instance
	local locked = setmetatable({}, { __index = function(_, key) error("The current identity cannot access '" .. key .. "'") end })
	local folder = Instance.new("Folder"); folder.Name = "Vault"; folder.Parent = workspace
	local coin = Instance.new("Part"); coin.Name = "Coin"; coin.Parent = folder
	local children = folder.GetChildren
	rawset(folder, "GetChildren", function(self) local list = children(self); table.insert(list, 1, locked); return list end)
	check("the fixture is protected", folder:GetChildren()[1] == locked)
	f.tools({ "instance", "perf" })
	local found = f.dispatch("instance_find", { name = "coin", root = "Workspace.Vault" })
	check("a later object is found and the gap is reported", found.ok and has(found.text, "Coin") and found.data.complete == false)
	check("its path resolves", f.env.require("runtime/instance_paths").resolve("Workspace.Vault.Coin") == coin)
	check("classes are still counted", has(f.dispatch("class_counts", { root = "Workspace.Vault" }).text, "Part"))
	f.close()
end)

suite.finish()
