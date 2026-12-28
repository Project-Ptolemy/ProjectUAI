-- Outgoing blocking rules driven through the agent's own tools, on synthetic hooks.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("workspace_fixture")
local suite = F.suite("Remote rules")
local case, check = suite.case, suite.check

case("an agent can see and remove the rule it added", function()
	local f = F.new(); local caps = f.env.require("runtime/caps")
	local main, names, hook, forwarded = {}, setmetatable({}, { __mode = "k" }), nil, 0
	local function key() return coroutine.running() or main end
	local function call(object, method, ...) names[key()] = method; return hook(object, ...) end
	caps.fn.getnamecallmethod = function() return names[key()] end
	caps.fn.setnamecallmethod = function(method) names[key()] = method end
	caps.fn.hookmetamethod = function(_, _, closure) hook = closure; return function() forwarded = forwarded + 1 end end
	local nativeNew = f.h.Instance.new
	f.h.sandbox.Instance = { new = function(class, parent)
		local item = nativeNew(class, parent)
		item.FireServer = function(self, ...) return call(self, "FireServer", ...) end
		item.InvokeServer = function(self, ...) return call(self, "InvokeServer", ...) end
		return item
	end }
	f.tools({ "remote_capture" })
	local remote = nativeNew("RemoteEvent"); remote.Name = "Buy"; remote.Parent = f.h.workspace
	local id = f.env.require("runtime/instance_refs").id(remote)
	local function use(name, args)
		local out = f.dispatch(name, args); assert(out.ok, name .. ": " .. tostring(out.text)); return out.data
	end
	local state = use("remotes_capture", { action = "start", mode = "outgoing", backend = "namecall", instance_ids = { id }, persistent = true })
	check("the outgoing capture runs", state.status == "running")
	local function fire() local before = forwarded; call(remote, "FireServer", 1); return forwarded > before end
	check("traffic passes without a rule", fire())
	state = use("remote_rule", { action = "add", session_id = state.sessionId, expected_revision = f.env.require("runtime/remote_capture").revision,
		instance_id = id, method = "FireServer" })
	check("adding a rule names it", state.ruleCount == 1 and state.rules[1].remoteId == id and state.rules[1].method == "FireServer")
	check("the rule blocks the call", not fire())
	state = use("remotes_state", {})
	local rule = state.rules[1].id
	state.rules[1].id = "changed"
	check("the state is a copy", use("remotes_state", {}).rules[1].id == rule)
	state = use("remote_rule", { action = "remove", session_id = state.sessionId, expected_revision = use("remotes_state", {}).revision, rule_id = rule })
	check("the listed ID removes it", state.ruleCount == 0 and #state.rules == 0)
	check("traffic passes again", fire())
	f.env.require("runtime/remote_capture").stop("test"); f.healthy(); f.close()
end)
suite.finish()
