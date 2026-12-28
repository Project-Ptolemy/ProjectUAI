-- The Main or Beta question asked by a plain run of the released loader.
-- Run after bundling: luajit test/channel.lua
-- The question is commented out in init.lua. Remove this line when restoring it.
do print("channel: skipped, the question is off"); return end
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local envMock = require("env")
local passed = 0
local function check(label, value) assert(value, label); passed = passed + 1 end

local BETA = "-- Project UAI 9.9.9 -- test\nlocal __UAI_BUILD = \"beta-build\"\nlocal args = ...\nbetaRuns = (betaRuns or 0) + 1\n"
	.. "return { beta = true, args = args, build = __UAI_BUILD }\n"

-- The same bundle as each branch ships it, whichever branch this runs on.
local file = assert(io.open("dist/uai.lua", "rb")); local shipped = file:read("*a"); file:close()
local bundles = {}
for _, channel in ipairs({ "stable", "beta" }) do
	local body, count = shipped:gsub('local CHANNEL = "%a+"', 'local CHANNEL = "' .. channel .. '"')
	assert(count == 1, "one channel per bundle")
	bundles[channel] = os.tmpname()
	file = assert(io.open(bundles[channel], "wb")); file:write(body); file:close()
end

local function launch(options)
	options = options or {}
	local h = envMock.new({ channel = options.channel or false, context = options.context })
	if options.viewport then h.setViewport(options.viewport[1], options.viewport[2]) end
	local requests, state = {}, {}
	h.http.handler = function(entry)
		requests[#requests + 1] = entry.url
		return { StatusCode = options.status or 200, Body = options.body or BETA }
	end
	if options.saved then h.sandbox.writefile("UAI/channel.txt", options.saved) end
	h.sched.spawn(function() state.handle, state.why = h.boot(bundles[options.build or "stable"]); state.returned = true end)
	return h, state, requests
end
local function card(h) return h.coreGui:FindFirstChild("UAI_Channel") end
local function fetched(requests)
	for _, url in ipairs(requests) do if url:find("ProjectUAI/beta/dist/uai.lua", 1, true) then return true end end
	return false
end
local function pick(h, id) h.click(h.byName("Channel_" .. id, card(h))) end

for _, size in ipairs({ { 1280, 720 }, { 844, 390 }, { 320, 480 } }) do
	local h, state = launch({ viewport = { size[1], size[2] } })
	h.settle(0.3)
	check("a plain run asks first", card(h) and not state.returned and h.byName("UAI_Window") == nil)
	check("Main and Beta are both offered", h.byName("Channel_stable", card(h)) and h.byName("Channel_beta", card(h)))
	check("the card says what happens by itself", h.byName("ChannelNote", card(h)).Text:find("Main starts in", 1, true))
	pick(h, "stable"); h.settle(3)
	check("Main starts this build", state.handle and state.handle.alive and state.handle.env.info.channel == "stable")
	check("the card is gone", card(h) == nil)
	check("the answer is remembered", h.sandbox.readfile("UAI/channel.txt") == "stable")
	check("no asynchronous errors", #h.errors() == 0)
	state.handle.unload()
end
do
	local h, state, requests = launch()
	h.settle(0.3)
	pick(h, "beta"); h.settle(2)
	check("Beta runs the downloaded build once", state.handle and state.handle.beta and h.sandbox.betaRuns == 1 and fetched(requests))
	check("Beta leaves nothing of Main behind", card(h) == nil and h.screen() == nil and h.sandbox.UAI == nil)
	check("Beta is remembered and the guard is released", h.sandbox.readfile("UAI/channel.txt") == "beta" and h.sandbox.__ProjectUAIChosen == nil)
end
do
	local h, state = launch({ saved = "beta\n" })
	h.settle(0.3)
	check("the last answer is the default", h.byName("ChannelNote", card(h)).Text:find("Beta starts in", 1, true))
	h.settle(12)
	check("it starts without anyone there", state.handle and state.handle.beta)
end
for _, case in ipairs({ { body = "404: Not Found" }, { body = "-- Project UAI 9.9.9\nlocal broken" }, { body = "-- Project UAI 9 __UAI_BUILD\nlocal = 1" } }) do
	local h, state = launch({ body = case.body })
	h.settle(0.3)
	pick(h, "beta"); h.settle(4)
	check("a failed download starts Main", state.handle and state.handle.alive and state.handle.env.info.channel == "stable" and card(h) == nil)
	state.handle.unload()
end
do
	local h, state = launch({ channel = "beta" })
	h.settle(2)
	check("UAI_CHANNEL answers the question", state.handle and state.handle.beta)
	h, state = launch({ channel = "Main" })
	h.settle(2)
	check("and accepts Main", state.handle and state.handle.alive)
	state.handle.unload()
	h, state = launch({ context = { ui = false } })
	h.settle(2)
	check("a script with its own context is never asked", state.returned and state.handle.alive and card(h) == nil)
	state.handle.unload()
end
do
	local h, state = launch()
	h.settle(0.3)
	local second
	h.sched.spawn(function() second = { h.boot(bundles.stable) } end)
	h.settle(0.3)
	check("a second run does not open a second card", second and second[1] == nil and not state.returned)
	pick(h, "stable"); h.settle(3)
	check("the first card still works", state.handle and state.handle.alive)
	state.handle.unload()
end
do
	local h, state = launch({ build = "beta" })
	h.settle(3)
	check("a beta build starts without asking", state.handle and state.handle.alive and card(h) == nil and state.handle.env.info.channel == "beta")
	state.handle.unload()
end
for _, path in pairs(bundles) do os.remove(path) end
print("channel: " .. passed .. " checks passed")
