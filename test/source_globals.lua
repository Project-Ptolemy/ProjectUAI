-- Every global the client reads must be one the host provides. A local function used
-- above its declaration compiles to a global read and fails only when that line runs.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local luau, bytecode = require("luau"), require("jit.bc")
local allowed = {}
for name in ([[
	BrickColor CFrame Color3 ColorSequence ColorSequenceKeypoint DateTime Enum Font Instance NumberRange NumberSequence
	NumberSequenceKeypoint OverlapParams RaycastParams Rect TweenInfo UDim UDim2 Vector2 Vector3 WebSocket _G appendfile assert
	bit32 buffer checkcaller cloneref coroutine decompile delfile delfolder error fireclickdetector firesignal firetouchinterest
	fluxus game getcallingscript getconnections getcustomasset getexecutorname getfenv getgenv gethui getidentity getinstances
	getmetatable getnamecallmethod getnilinstances getscriptbytecode getscripts getthreadidentity hookfunction hookmetamethod
	http http_request identifyexecutor ipairs isfile isfolder keypress keyrelease listfiles load loadstring makefolder math
	collectgarbage version mouse1click mouse2click mousemoveabs newcclosure next os pairs pcall print queue_on_teleport rawget rawset readfile request
	require select setclipboard setfenv setfflag setidentity setmetatable setnamecallmethod setthreadidentity string syn table task time toclipboard
	tonumber tostring type typeof unpack utf8 warn websocket workspace writefile]]):gmatch("%S+") do allowed[name] = true end

local files, problems = 0, {}
local listing = assert(io.popen("find src -name '*.lua' | sort"))
for path in listing:lines() do
	local handle = assert(io.open(path, "rb")); local source = handle:read("*a"); handle:close()
	local fn = assert(luau.load(source, path)); files = files + 1
	local sink = { flush = function() end, close = function() end }
	function sink:write(text)
		for name in text:gmatch('G[GS]ET[^;]*; "([^"]+)"') do
			if not allowed[name] then problems[path .. ": " .. name] = true end
		end
	end
	bytecode.dump(fn, sink, true)
end
listing:close()
local names = {}; for name in pairs(problems) do names[#names + 1] = name end; table.sort(names)
for _, name in ipairs(names) do print("FAIL unknown global in " .. name) end
if files < 300 then print("FAIL only " .. files .. " modules were found"); names[#names + 1] = "files" end
print(string.format("Source globals: %d modules, %d failures", files, #names))
if #names > 0 then os.exit(1) end
