-- The archived reference and loader are preserved outside the active tool set.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local h = require("env").new()
local client, why = h.boot("dist/uai.lua")
assert(client, why)
require("password_fixture")(h, client)
h.settle(0.5)
local passed = 0
local function check(label, condition) assert(condition, label); passed = passed + 1; print("ok " .. label) end
local registry = client.env.require("agent/registry")
check("the library reader is absent from the tool registry", registry.get("ui_library_docs") == nil)
check("unrelated GUI and scripting tools remain available", registry.get("gui_tree") and registry.get("scripting_docs"))
check("the standard GET tool has no library example", registry.get("http_get").examples == nil)
local scaffold = registry.get("project_scaffold")
local kinds = scaffold.parameters.properties.kind.enum
check("only the basic project starter is offered", #kinds == 1 and kinds[1] == "basic")
local docs = assert(loadfile("archive/ui-library/ui_library_docs.lua"))()()
check("the offline reference and standalone loader URL are preserved", docs.version == "1.6.0"
	and docs.url == "https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"
	and docs.sections.quickstart and docs.sections.controls and docs.sections.lifecycle)
check("the archived library reference is outside the client bundle",
	not pcall(client.env.require, "runtime/ui_library_docs"))
local prompt = client.env.require("agent/prompt")
local scripting = client.env.require("runtime/script_development_docs")
local sections = {}
for _, name in ipairs(scripting.order) do sections[#sections + 1] = scripting.sections[name] end
for _, source in ipairs({ prompt.build(), prompt.subagent("Create a script UI"), table.concat(sections, "\n") }) do
	check("active instructions omit archived library authoring", not source:find("ui_library_docs", 1, true)
		and not source:find(docs.url, 1, true) and not source:find("Project UAI UI LIB", 1, true))
end
check("client has no uncaught asynchronous errors", #h.errors() == 0)
client.unload()
print("UI library archive: " .. passed .. " checks passed")
