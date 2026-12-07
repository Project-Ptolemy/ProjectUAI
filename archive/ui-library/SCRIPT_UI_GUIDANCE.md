# Archived agent guidance for UI LIB scripts

This section was part of the [agent scripting guide](../../docs/SCRIPT_DEVELOPMENT.md)
through Project UAI 4.2.1. The preserved example uses the published standalone
bundle. For maintenance of an existing integration, see the
[library guide](../../docs/UI_LIBRARY.md).

New script-owned interfaces use **Project UAI UI LIB**. Read `ui_library_docs`
sections `quickstart`, `controls` and `lifecycle`, including continuations, before
authoring. This section explains integration choices; the library tool remains
the authoritative API reference. Read `layout`, `configuration`, `recipes` or
`runtime_integration` only when needed.

The canonical standalone bundle is:

`https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua`

Load it once at the script entry point, then pass the API to any application
modules. Scripts declare tabs, sections, values and domain callbacks. The library
owns ScreenGui/control creation, colors/fonts/spacing, drag/resize/input, local
profile/headshot and the fixed `Project UAI | UI LIB.` attribution. Navigation and
actions have text-only labels. Do not add icon marks, third-party UI loaders,
arbitrary GUI instances or custom styling through exposed GUI handles. Missing
reusable controls belong in the shared library. An explicit request to modify an
existing custom UI may preserve that interface; the agent client's `src/ui` is a
separate established application.

This complete example creates a window and an owned domain folder. The marker is
created only when the user presses the action. All GUI construction stays in the
library, and closing/replacing the window releases the folder:

```lua
local UI = loadstring(game:HttpGet(
	"https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"
))()
local window = UI:CreateWindow({ Id = "example-marker-tools", Title = "Marker tools" })
local tab = window:Tab({ Id = "main", Title = "Main" })
local section = tab:Section({ Title = "Marker" })
local height = section:Slider({
	Id = "marker-height", Text = "Height", Min = 2, Max = 30, Step = 1, Default = 10,
})
local owned = Instance.new("Folder")
owned.Name = "UAIExampleMarkers"
owned.Parent = game:GetService("Workspace")
window:Give(owned)
local marker
section:Button({
	Id = "place-marker", Text = "Place marker", ActionText = "Place",
	Callback = function()
		if not window.Alive then return end
		if not marker or not marker.Parent then
			marker = Instance.new("Part")
			marker.Name = "Marker"
			marker.Anchored = true
			marker.CanCollide = false
			marker.Parent = owned
		end
		marker.Position = Vector3.new(0, height:Get(), 0)
		window:Notify({ Title = "Marker placed", Content = "Created on this client.", Kind = "Success" })
	end,
})
return { windowId = "example-marker-tools", ready = window.Alive }
```

Use stable, unique window and control IDs. Reusing the same window Id replaces
the earlier window and runs its cleanup even when the script loads a fresh UI
bundle. Different IDs coexist. Never delete every ScreenGui or every object whose
name contains a broad keyword as a rerun strategy.

Construction and configuration import are silent by default. A Toggle's Default
does not execute its callback. If the product should start enabled, explicitly
apply the initial domain value after constructing the controls; do not rely on a
callback that did not run. Use `control:Get()` for values and `control:Set(value,
true)` when synchronizing without re-triggering behavior.

Register event connections as `window:Give(signal:Connect(callback))`. Use one
`window:OnDestroy` cleanup for dependent restoration steps. Check `window.Alive`
and a request generation after asynchronous work. Hide/Minimize preserve domain
state and subscriptions; Destroy releases them. Buttons already own their finite
callback tasks. Do not install an indefinite polling worker in a button callback.
Report download/compile failures plainly; do not silently switch UI libraries.
