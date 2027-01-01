# Project UAI UI LIB

A standalone Roblox interface library for script-owned tools: one quiet window
with a slim title bar, text navigation, and compact rows that adapt from a
320-pixel phone to a wide desktop. A window contains only what your script
declares. There is no branding, player profile, or built-in settings page.
It does not replace or redesign the agent client's interface.

The source is [ui-lib/](../ui-lib/), the public artifact is
[dist/uai-ui.lua](../dist/uai-ui.lua), and the repository is
[Project-Ptolemy/ProjectUAI](https://github.com/Project-Ptolemy/ProjectUAI).
The library uses text for the window title, navigation, and every action, and
draws its own window-control glyphs (minimize, close, resize); scripts must not
add icons or decorative marks. No uploaded assets are required.

This is the canonical API and application guide for **UI LIB 1.12.0**. For UAI
sessions, custom agent tools, providers, hooks, and the full host lifecycle, use
[Embedding Project UAI](EMBEDDING.md). A complete
[assistant workbench](../examples/embedding/README.md) connects both bundles.

- [Quickstart](#quickstart) and [Embedding](#embedding)
- [Controls](#controls) and [Layout](#layout)
- [Lifecycle](#lifecycle) and [Configuration](#configuration)
- [Moving from 1.7](#moving-from-17) and [1.6](#moving-from-16)
- [Application patterns](#application-patterns) and [Runtime integration](#runtime-integration)
- [Recipes](#recipes), [Performance](#performance), and [Troubleshooting](#troubleshooting)
- [Extending](#extending) and [Development](#development)

## Quickstart

Load the library once in each standalone script. The returned API is independent
of the Project UAI client. The library does not download fonts, icons, or
third-party scripts.

```lua
local UI = loadstring(game:HttpGet(
	"https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"
))()

local window = UI:CreateWindow({
	Id = "my-session-tools",
	Title = "Session tools",
	Subtitle = "Everything you need for this session",
})
local main = window:Tab({ Title = "Main" })
local actions = main:Section({ Title = "Actions" })
local amount = actions:Slider({
	Id = "amount", Text = "Amount", Min = 1, Max = 20, Step = 1, Default = 5,
})
actions:Button({
	Text = "Process selection", ActionText = "Run", Style = "Primary",
	Callback = function()
		-- Your application logic belongs here.
		print("Process", amount:Get())
		window:Notify({ Title = "Finished", Content = "Selection processed.", Kind = "Success" })
	end,
})
return window
```

Use a stable, script-specific window `Id`. Rerunning a script with that same Id
destroys its previous window and calls its registered cleanup functions, even
when it loads a fresh copy of the library. Different Ids coexist. No unrelated
ScreenGui is deleted.

The first tab your script adds opens by default. On mobile, drag the bottom-right
grip to resize the window.

Agents: read `ui_library_docs` sections `quickstart`, `controls`, and `lifecycle`
before writing a script UI. Use declarative tabs, sections, and controls plus
domain logic. Do not create GUI instances, styles, layout arithmetic, drag
handlers, third-party UI loaders, or branding in scripts. Extend
the shared library when a missing reusable component is required. Respect an
explicit user request to work on an existing custom interface.

The `main` URL follows compatible updates to the v1 API. For reproducible releases,
replace `main` with the reviewed Git commit SHA in the raw URL. HTTP and loadstring
must be available in the host; surface their errors instead of silently fetching
a different UI library. In Studio, the bundle can be placed in a ModuleScript
and loaded with `require` from a LocalScript.

## Embedding

### Choose the right bundle

| Need | Entry point |
| --- | --- |
| Script-owned controls without an AI client | `dist/uai-ui.lua` |
| UAI's existing assistant application | `dist/uai.lua` |
| Your controls backed by UAI sessions/tools | Load both, then pass the live client and UI API into a view factory |
| Local Studio UI | Place the UI bundle in a ModuleScript and require it from a LocalScript |
| Browser UI | Use the web bridge; this Roblox library is not a JavaScript package |

Loading UI LIB returns the API without mounting a window. `CreateWindow` mounts
one. It does not depend on `getgenv().UAI`, configure providers, change tool
permissions, or create agent sessions. The full client initially offers password
setup or an explicit Continue without encryption choice. A vault requires unlock
on each execution; a saved unprotected-storage choice skips future prompts.
Pass `{ ui = false, reuse = true }` to keep the normal app hidden after access is granted,
then use `uai.sdk` for owned integrations and request handles. `uai.show(...)`
shows the standard app on demand after any required setup or unlock. There is no
alternate client `Parent` option. See [the embedding SDK guide](EMBEDDING.md).

### Keep downloads at the entry point

Load one UI API in your entry script and pass it to your application modules.
Modules should declare controls and callbacks, not download a second library.
Keep production URLs on one reviewed commit SHA when you need reproducibility.

```lua
local revision = "main" -- Replace with a reviewed commit SHA for a pinned release.
local url = "https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/"
	.. revision .. "/dist/uai-ui.lua"
local ok, source = pcall(function() return game:HttpGet(url) end)
assert(ok and type(source) == "string", "UI library download failed: " .. tostring(source))
local chunk, why = loadstring(source, "@uai-ui")
assert(chunk, "UI library compilation failed: " .. tostring(why))
local UI = chunk()
```

The library's metadata (`UI.Version`, `UI.URL`, `UI.Repository`) identifies its
release and canonical location. `UI.URL` is canonical metadata; it does not
become your commit-pinned download URL automatically. Keep the selected revision
in your host's own release metadata.

### Local ModuleScript setup

Place the **contents** of `dist/uai-ui.lua` in
`ReplicatedStorage/UAIUI` as a ModuleScript, then use a LocalScript:

```lua
local UI = require(game:GetService("ReplicatedStorage"):WaitForChild("UAIUI"))
local playerGui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
local window = UI:CreateWindow({
	Id = "my-game-workbench", Title = "Workbench", Parent = playerGui,
	ToggleKey = false,
})
local main = window:Tab({ Id = "main", Title = "Main" })
main:Section({ Title = "Actions" }):Button({
	Id = "inspect", Text = "Inspect selection", ActionText = "Inspect",
	Callback = function() print("Call your validated application operation here") end,
})
```

This UI path needs no runtime HTTP or `loadstring`. File-backed `SaveConfig` and
`LoadConfig` still require executor filesystem capabilities. A Studio game can
use JSON import/export with its own storage flow. Server-owned effects still
belong behind the game's own validated server APIs.

### Parent means ScreenGui parent

`Parent` chooses where the library creates its ScreenGui. Supply a
PlayerGui/CoreGui-compatible parent. It does not mount controls in an existing
Frame, inherit that Frame's layout rectangle, or create a dockable component.
The library still owns its screen, safe-area layout, overlays, and restore pill.

`window.ScreenGui`, `window.Frame`, and `control.Frame` are exposed for inspection
and tests. Do not reparent, restyle, replace, or use them as custom-content slots
in consumer scripts. There is no public arbitrary-content or docking API.

### Identity and replacement

Use one stable window Id per logical application, such as `myhost-workbench`.
Controls need unique stable Ids **within that window**, even across different
tabs. Two tabs cannot both use `Id = "enabled"` for different controls. Prefix
control IDs by feature (`scan-enabled`, `export-enabled`) when composing modules.

Creating a new window with an existing Id releases the previous one and its
registered resources. Different window IDs coexist. `UI:GetWindow(id)` finds a
live registered window. Use the supplied handles instead of enumerating
ScreenGuis by title or deleting GUI objects by a broad name match.

For a supplied full-client handle, use `uai.show(...)` and `session.send(...)`
with dots. UI LIB uses `window:Show()` and `control:Set(...)` with colons. See
[Runtime integration](#runtime-integration) for the connection between them.

## Controls

Create controls with `section:ControlName({ ... })`. Common options:

| Option | Meaning |
| --- | --- |
| `Id` | Unique string within the window; required for configuration persistence and `window:Get(id)`. |
| `Text` | Visible label. Use short, concrete wording. |
| `Description` | Supporting text that wraps at the available width. |
| `Default` | Initial value. Construction never invokes a callback. |
| `Callback` | Called on a changed value or button press. Errors produce a notification and do not break other controls. |
| `Disabled` / `Visible` | Initial enabled/visible state. |
| `Persist = false` | Exclude this value from exported configuration; use for transient or sensitive inputs. |
| `DependsOn` / `DependsMode` | Show or enable this control only while other controls have given values. See [Dependent controls](#dependent-controls). |

All controls have `Get()`, `Set(value, silent?)`, `Reset(silent?)`,
`SetText(text)`, `SetDescription(text)`, `SetDisabled(boolean)`,
`SetVisible(boolean)`, `OnChanged(callback)`, `GetDefault()`, `IsDefault()`, and `Destroy()`.
`OnChanged` returns an unsubscribe function. Setters return the control.
`Set` invokes value callbacks only when the value changes; `silent = true`
suppresses them. Returned arrays are copies. A disabled control can be updated
programmatically. `Get/Set/Reset/OnChanged` are useful on value controls; use
`Press` for buttons and `SetText/SetDescription` for display-only text.

| Constructor | Options and behavior |
| --- | --- |
| `Button` | `ActionText = "Run"`, `Style = "Primary" / "Danger"` (otherwise secondary), `LoadingText`. `Callback()` runs in an owned task; repeated presses are ignored while it runs. `Press()` returns whether it started; `SetLoading(bool)` controls a loading indicator. `SetActionText(text, loadingText?)` updates action wording. `Confirm = true`, a string, or `{ Title, Content, ConfirmText, CancelText }` asks before running; `Press()` from a script does not ask. |
| `Toggle` | Boolean `Default`; `Callback(enabled)`. Full-size touch target around a compact switch. |
| `Checkbox` | Same boolean API, with explicit On/Off text. |
| `Slider` | `Min = 0`, `Max = 100`, `Step = 1`, `Default`, `Suffix`. `Callback(number)` on changes, `OnCommit(number)` once at gesture end. Values are clamped and rounded relative to Min; Max is reachable even when the step does not divide the range. Arrow/D-pad left/right changes one step; Home/End reaches the endpoints. |
| `RangeSlider` | Two thumbs on one track. `Min = 0`, `Max = 100`, `Step = 1`, `MinGap = 0`, `Default = { low, high }`, `Suffix`. `Callback(low, high)` and `OnCommit(low, high)` as for Slider. `Get()` returns low, high; `SetRange(low, high, silent?)` sets both and refuses a reversed pair or one closer than `MinGap`. `Set` and saved values use `{ Low = n, High = n }`. Return or gamepad A switches the thumb that the arrow keys move. |
| `Input` | String `Default`, `Placeholder`, `MaxLength = 4096` UTF-8 bytes, `MultiLine`, `Lines = 3`, `Live = false`. Commits on focus loss; Live publishes valid edits while preserving the draft/caret until focus loss. `Numeric = true` uses finite numbers and optional `Min/Max`. Invalid drafts show an error while preserving the last valid value. `OnCommit(value)`, `OnSubmit(value)` (Enter), and `Focus()` are available. Optional `Required`, Lua `Pattern`, and `Validate(value)` rules are described below. |
| `Dropdown` | `Options`, `Default`, `Multi = false`, `Searchable = true`, `Placeholder`. Option records accept `Image`, shown as a round profile image at the start of the row and in the closed field for the current selection. `SetOptions(array, silent?)` replaces choices and retains still-valid selections. `Open()` opens the picker. `GetOptions()` returns a copy; `Clear(silent?)` clears selection. Empty options show an empty state. |
| `PlayerDropdown` | A Dropdown of the players in this server with their headshots, kept current as players come and go. The value is a `UserId`; `GetPlayer()` returns the Player or nil, and `GetPlayers()` an array for `Multi = true`. You are left out unless `IncludeSelf = true`. `Filter(player)` returns true for players to list; call `Refresh()` when its answer changes, such as after a team change. A chosen player who leaves is cleared with a callback. Transient unless `Persist = true`. |
| `Segmented` | Single selection among 1–8 `Options`. Same selection, `GetOptions`, `Clear`, and `SetOptions` API as Dropdown; wraps into rows at narrow widths. |
| `Keybind` | `Default = Enum.KeyCode.K` (or `"K"`), `Mode = "Press" / "Hold" / "Toggle"`, `ActiveWhenHidden = false`. `Callback(active, key)` handles activation; `OnChanged(key)` handles rebinding. Hold calls true on press and false on release/cancellation; Toggle alternates until canceled. Click to capture, Escape cancels, Backspace/Delete clears. `Set(nil)` unbinds. Window's toggle key is reserved. `Toggles = "toggle-id"` flips that Toggle or Checkbox on each press, callbacks included; a hidden or disabled one ignores the key. Declare the toggle first. `Listed = false` keeps it out of the [keybind list](#keybind-list). |
| `ColorPicker` | `Default = Color3.fromRGB(...)`, optional `Alpha = 1` or `ShowAlpha = true`. HSV square, hue bar, hex and RGB inputs, preview, Apply/Cancel. Color components must be within 0–1; alpha is clamped to that range. `Callback(color, alpha)` fires on Apply or a changed Set. `Get()` returns color, alpha; `GetAlpha()` and `SetAlpha(alpha, silent?)` are available. |
| `Label` | A wrapping `Text` and optional `Description`. |
| `Paragraph` | `Text` is the title; `Content` (or Description) is the wrapping body. |
| `Divider` | A small section label and separator. Use `Text = ""` for a plain separator. |
| `Badge` | `Default` or `Value` is a status string. `Kind = "Success" / "Warning" / "Danger" / "Secondary"`. Change the string with `Set`, and its tone with `SetKind(kind)`. |
| `Progress` | `Min = 0`, `Max = 100`, `Default` or `Value`. `Set(number)` updates a bounded track and percentage. |
| `NumberInput` | Numeric `Default`, optional `Min/Max`, `Step = 1`. Typed values and Less/More actions clamp and quantize; `StepBy(integer)` commits a bounded number of steps. Shares Input draft validation, `Commit`, `Focus`, and `OnCommit/OnSubmit`; live/multiline editing is disabled. |
| `TextView` | Selectable, read-only `Default` or `Value`, `Code = false`, `Lines = 4` (2–12), `MaxLength = 65536` (up to 262144 bytes). `Append(text)`, `ScrollToEnd()`, and `Copy()`; copy returns `true` or `false, message`. Oversized text is rejected intact. Transient unless `Persist = true`. |
| `ItemList` | Up to 500 `Items = { { Id, Text, Description?, Disabled? } }`; selection is an item Id or `""`. `PageSize = 6` (1–20), `Searchable = true`, `SetItems(items, silent?)`, `GetItems()`, `SetQuery(text)`, `SetPage(number)`, `GetPage()` → page, total pages, matching count. Replacement validates atomically and silently clears a missing selection unless `silent = false`. |
| `ActionGroup` | `Actions = { { Id, Text, Callback, Style?, Disabled?, Confirm? } }` (1–8). Responsive named actions with independent busy states. `Press(id)`, `SetActionEnabled(id, boolean)`, `SetActionText(id, text)`. Actions run in owned tasks and never persist as values. |
| `Callout` | `Text`, `Content`, `Kind = "Info" / "Success" / "Warning" / "Danger"`, optional `ActionText` and `Callback`. `SetKind`, `SetContent`, and optional `Press()` update a semantic message/action. No persisted value. |
| `KeyValue` | Up to 64 `Items = { { Key, Value } }` or `Default`; unique keys and text/finite-number/boolean values. Displays an ordered, wrapping readout. `SetValue(key, value, silent?)` updates one existing row. `Get()` returns copied records with string values. Transient unless `Persist = true`. |
| `Table` | Up to 500 rows in up to 8 sortable columns, with paging. See [Tables](#tables). |
| `Stats` | 1–8 tiles for headline numbers: `Items = { { Id, Text, Value, Detail?, Kind? } }`. `SetStat(id, value, detail?, kind?)` changes one; `Kind` colors its detail line (`Info / Success / Warning / Danger`). Tiles wrap together on narrow pages. `Get()` returns the items. Never persisted. |
| `Chart` | One live series. `Style = "Line" / "Bars"`, `Values`, `Capacity = 60` (2–120 newest samples kept), fixed `Min`/`Max` or a fitted range, `Suffix`, `Format(number)`, `Lines = 2` (height, 1–8), `EmptyText`. `Push(number)`, `Set(array)`, `Clear()`, `Get()`. The newest value shows beside the label; pointing at or touching the plot reads another sample. Never persisted. |
| `Log` | Timestamped lines that follow the newest one until the reader scrolls up. `MaxLines = 200` (up to 500), `Lines = 5` (height, 2–12), `Time = true`, `EmptyText`. `Write(text, kind?)` with `Info / Success / Warning / Danger`; an immediate repeat becomes a count (×2). `SetFilter(kind?)`, `Clear()`, `Get()`, `GetText()`, `Copy()` → `true` or `false, message`, `ScrollToEnd()`. Never persisted. |
| `SortList` | Up to 20 `Items` in an order that matters: Ids, or `{ Id, Text }` records. The value is the array of Ids. Rows drag with a mouse, or by their grip on touch; with a row focused, Left/Right moves it one place and Home/End to either end. `Callback(order)` and `OnCommit(order)` run on drop. `Set` may name only the first few; the rest follow in their own order. `Move(id, position, silent?)`, `SetItems(items, silent?)`, `GetItems()`. A saved order survives items being added or removed. |
| `VectorInput` | One number field per axis. `Default` is a `Vector3` or `Vector2` and decides which; `Min`, `Max` and `Step` apply to every axis. Numbers separated by commas or spaces and pasted into one field fill them all. Text that is not a number returns to the last value. `Callback(vector)`, `OnCommit(vector)`, `OnSubmit(vector)` (Enter), `Focus()`. |
| `CodeInput` | A code editor with line numbers and colors. See [Code editor](#code-editor). |
| `Tree` | Nested items that open in place, loaded up front or on demand. See [Trees](#trees). |

Dropdown/Segmented options are primitive strings, finite numbers, or booleans,
or records such as `{ Label = "Balanced", Value = "balanced", Disabled = false }`.
A record may also carry `Image`, a URL rendered as a round avatar at the start of
a dropdown row and in the closed field for the current selection. Player
headshots work with the built-in
`rbxthumb://type=AvatarHeadShot&id=<UserId>&w=150&h=150` scheme, which the client
resolves without an upload or an HTTP request; a readable initial stays visible
behind the image until it loads. Values must be unique. Dropdowns support up to
500 choices with literal search.
Single-select `Default` and `Get` use one value (or nil for no selection);
multi-select uses an array. Multi-select changes are immediate; Done closes the
picker. A disabled option is displayed but cannot be selected interactively.

Keybinds work across tabs while the window is open. They ignore processed input,
text editing, and open dialogs. Hiding or destroying a window releases active
Hold/Toggle actions. No initialization or configuration import simulates a key
press. A keybind's `Set` updates the binding, not its active state.

### Tables

```lua
local list = section:Table({
	Id = "players", Text = "Players", Searchable = true, PageSize = 8,
	Columns = {
		{ Id = "name", Text = "Name", Width = 2 },
		{ Id = "team", Text = "Team", Optional = true },
		{ Id = "distance", Text = "Distance", Format = function(studs) return math.floor(studs) .. " studs" end },
	},
	Sort = { Column = "distance" },
	Callback = function(rowId) selected = rowId end,
})
list:SetRows({ { Id = "1", name = "Mara", team = "Red", distance = 41.7 } })
list:SetCell("1", "distance", 38)
```

Every row has a unique string `Id` and one field per column Id: text, a finite
number, a boolean, or nil. Sorting uses the real values, so pass numbers as
numbers and word them with `Format`. Pressing a heading sorts by it and pressing
again reverses; `Sortable = false` prevents that for a column. Rows without a
value stay last. Columns whose values are all numbers align right unless `Align`
is set. `Width` is a share of the row, and `Optional = true` columns step aside,
last one first, when the window is narrow.

`PageSize = 8` (1–20), `Searchable = false`, `Placeholder`, `EmptyText`, and
`Selectable = true` are available. The value is the selected row's Id or `""`.
Methods: `SetRows(rows, silent?)`, `GetRows()`, `SetCell(rowId, columnId, value)`,
`SetSort(columnId?, descending?)`, `GetSort()`, `SetQuery(text)`, `SetPage(number)`,
`GetPage()` → page, total pages, matching count. `SetRows` validates the whole
replacement first and quietly clears a selection whose row is gone. Use `SetCell`
for a value that changes often. Transient unless `Persist = true`.

Give rows their own actions with a menu button at the end of each row:

```lua
Actions = {
	{ Text = "Spectate", Callback = function(rowId, row) spectate(row.name) end },
	{ Text = "Remove", Style = "Danger", Visible = function(rowId, row) return row.team == "Red" end,
		Callback = function(rowId) remove(rowId) end },
},
```

Up to 8 actions. `Visible` is checked each time the menu opens. Opening a menu does
not select the row, and an action whose row has left in the meantime does not run.

### Trees

`Tree` shows up to 5000 nested items and draws only the rows in view.

```lua
local tree = section:Tree({
    Id = "files", Text = "Files", Searchable = true, Lines = 8,
    Items = {
        { Id = "maps", Text = "Maps", Children = { { Id = "arena", Text = "Arena", Detail = "2 MB" } } },
        { Id = "remote", Text = "Remote", Children = true },
    },
    Load = function(id) return model:ChildrenOf(id) end,
    Callback = function(id) model:Open(id) end,
})
```

- The value is the chosen item's Id, or `""`. It is transient unless `Persist = true`.
  Pressing a row chooses it; the arrow, or a second press, opens it. With a row focused,
  Right opens and Left closes.
- `Children = true` asks `Load(id)` for an array the first time a branch opens. `Load` may
  wait; the branch shows that it is loading, and a failure can be tried again by
  closing and opening it. `Reload(id)` asks again.
- `Expand(id)`, `Collapse(id)`, `ExpandAll()`, `CollapseAll()`, `GetExpanded()`, and
  `RevealItem(id)`, which opens the way to an item and scrolls to it. `ExpandAll` does not load
  branches. `Expanded = { ids }` opens branches at the start.
- `SetItems(items, silent?)` and `SetChildren(id, items, silent?)` replace items as a whole or not
  at all. Open branches stay open, and a choice that is gone is cleared silently unless
  `silent = false`.
- `GetItem(id)` → `{ Id, Text, Detail, Parent? }`, `GetPath(id)` → Ids from the top down,
  `SetQuery(text)`. Search looks only through items that are loaded.

Ids are unique across the whole tree. The [explorer example](../ui-lib/examples/explorer.lua)
browses live instances.

### Code editor

`CodeInput` edits Luau with line numbers, colors and scrolling in both directions.

```lua
local code = section:CodeInput({
    Id = "code", Text = "Script", Lines = 10,
    Default = 'print("Hello")',
    Callback = function(source) model:SetSource(source) end,
})
code:MarkLine(1, "This line failed")
```

- It has the options and methods of a multiline `Input`: `Live`, `Required`, `Validate`,
  `GetDraft`, `Commit` and so on. `Lines` is 3–24 and `MaxLength` defaults to 65536.
  Call `Commit()` before running the text, so an edit that still has focus counts.
- On commit the text is compiled, never run, where the host has `loadstring`. A mistake
  marks its line and shows the message below, but the value is still accepted.
  `Check = false` turns this off; `Language = "Text"` turns off colors too.
- `MarkLine(line, message?)` marks a line for an error found later, such as while
  running; `MarkLine(nil)` or the next edit clears it. `GetMarkedLine()` → line, message.
- `GoToLine(line)`, `GetLineCount()`, and `Copy()` → `true` or `false, message`.

The [editor example](../ui-lib/examples/editor.lua) runs the text and sends its output to
a `Log`.

### Validated forms

Inputs accept `Required = true`, a Lua `Pattern`, or `Validate(value)` returning
`true` or `false, message`. Validators must be synchronous, pure checks; they may
run during draft validation, programmatic changes, or configuration import.
Exceptions show a generic field error. `RequiredMessage` and `ValidationMessage`
customize built-in errors. A missing or incomplete default may mount without
starting callbacks, so a required form can begin blank. `Reset` restores that
initial value, including a blank required default.

`NumberInput` validates the clamped, step-quantized candidate. A rejected
Less/More action keeps the current value and displays the validator's message.

`input:GetDraft()` returns the current text without committing it. `Validate()`
returns `true` or `false, message` and updates the visible error. `GetError()`
returns that displayed message or nil. `Commit(silent?)` validates and commits,
returning `true, value` or `false, message`; a silent commit skips both change and
commit callbacks. `OnSubmit` runs after a valid Enter commit, never on a disabled
field or invalid draft. In a `MultiLine` field Enter starts a line instead of
submitting; on phones and tablets the library adds that line at the caret and opens
the keyboard again, because Roblox closes it. Programmatic `Set` still rejects invalid values.

For an Apply action, call `window:CommitInputs({ Ids = { "name", "limit" },
FocusInvalid = true })`. Every selected input draft validates before any input
value changes. Failure returns `false, errorsById`; success returns `true, count`.
`FocusInvalid` reveals the first invalid field in stable Id order. Inputs are
committed silently by default; `{ Silent = false }` emits changed-value callbacks
after the full form is ready. It does not simulate Enter or individual OnCommit.
Hidden or disabled inputs are included unless restricted with `Ids`, but an input
that does not apply under its `DependsOn` rule is left out unless you name it.
See the [form recipe](UI_LIBRARY_FORMS.md) and [working example](../ui-lib/examples/forms.lua).

## Layout

`UI:CreateWindow(options)` accepts `Id`, `Title`, `Subtitle`, optional
`Width` / `Height`, `Search = false`, `Theme = "Dark" / "Light"`, `ThemeToggle = false`,
`Palette = "Neutral"`, `Contrast = "Standard"`, `Density = "Comfortable"`,
`Shape = "Rounded"`, `Typography = "Sans"`, `TabHeader = "Hidden"`, `Signature = true`,
`Accent = Color3`, `Colors = { token = Color3 }`, optional `CornerRadius` (0–16),
`TextScale = 1` (0.85–1.5), `ToggleKey = Enum.KeyCode.RightShift`
(false disables it), `DisplayOrder = 80`, `Parent`, `OnDestroy`, and
optional `ReducedMotion`. `History = true` keeps [undo steps](#undo-and-redo-settings). `Finder = true` adds a search button and Ctrl+F that look
through every tab. `Search = true` adds a filter field for the open tab and
`ThemeToggle = true` adds a Light/Dark button. `GameName` is accepted from older
scripts and has no effect.
Supply a PlayerGui/CoreGui-compatible parent only when embedding.
The default parent is gethui, CoreGui, then PlayerGui, with capability detection.
When running under gethui or CoreGui, the library captures the loading thread's
security identity and re-applies it before control updates and scheduled callbacks
so engine events like Heartbeat can update values without losing Plugin capabilities.
Omit Width and Height unless a view needs a particular size. The window is then
660 pixels wide, or 480 while it shows a single tab, and as tall as its fullest
tab, up to 460 pixels; longer pages scroll. A window with
[two-column pages](#two-columns) starts 780 pixels wide, or 660 with a single tab. Content added later can grow the
window, but folding, searching and switching tabs never resize it. Touch windows
also stay within 90% of the screen width and 76% of its height. The safe viewport
always takes priority. An explicit Width or Height retains the requested size
within that viewport, and a size the player drags is kept.

`Subtitle` is a short description beside the title. The thin line between them
continues the edge of the sidebar, and the description starts on the page's column.
It is left out when there is no room.

A window with one visible tab has no navigation. Showing a second tab brings it
back.

The library handles safe insets, viewport/camera replacement, device rotation,
keyboard obstruction, touch targets of at least 44 pixels, mouse dragging,
mouse and touch resizing, wrapped descriptions, independently scrolling tabs, and scroll
reveal for focused fields. It reflows at compact widths rather than shrinking
the interface with UIScale. Navigation becomes a horizontal scrolling tab strip.
Comfortable desktop controls use a 30-pixel target; density and text size can increase it.
Fields, menus, buttons and readouts share one right-hand column. Rows stack their
value below the label when space is tight.

Pages start with their first section, because navigation already names the tab.
`TabHeader = "Simple"` repeats the tab title above it, and Detailed adds live
control/section counts. Headings
scroll with the content so they do not take space from short keyboard layouts.
Sections are headings above plain rows, and fields use quiet inset backgrounds.
Focus and validation states survive theme changes. Text remains native at its
final size throughout transitions; opening a view never scales its contents.

Each page ends with a small "Made with Project UAI" line between two fading
hairlines. It scrolls with the page and takes no space from the window's frame.
`Signature = false` leaves it out.

`window:Tab({ Id?, Title, Group? })` creates a text-only tab. Tabs with the same
`Group` gather under that small heading in the sidebar, in the order the groups
first appear; the narrow tab strip keeps the order without headings.
`tab:SetBadge(value, kind?)` shows a short count or word beside the name, such as
`SetBadge(3, "Warning")`, and `SetBadge(nil)` removes it. Legacy `Icon` options
are ignored, and consumer scripts must not supply new icons. `tab:Select()`, `tab:SetVisible(bool)`,
and `tab:Destroy()` manage it.

`tab:Section({ Title, Description?, Collapsible?, Collapsed?, Column?, DependsOn?, DependsMode?, Action? })`
creates a group. `Action = { Text, Callback, Style?, Confirm? }` puts one small text
action at the end of the heading, such as Reset or Refresh; it runs in an owned task
and ignores presses while it runs. Sections support `SetTitle(text)`, `SetDescription(text)`,
`SetCollapsed(bool)`, `SetVisible(bool)`, and `Destroy()`. Tabs also support
`SetTitle(text)` without changing their stable Id.
With `Search = true`, desktop windows show the field in the title bar and touch or
narrow windows show it above the page. Search filters the active tab's labels, descriptions, and section titles,
reveals matching collapsed sections, and displays a clear empty state.
`window:OpenFinder()` opens the finder from your own button, with or without
`Finder = true`. Choosing a result opens its tab and marks the row briefly.

`window:Command({ Text, Callback, Description?, Group?, Confirm?, Disabled? })` adds an action
that the finder runs by name. It returns a handle with `Run()`, `SetText(text)`,
`SetDisabled(boolean)` and `Destroy()`. Give players a button too for anything they need
often: a command is only found by those who search.

Window methods: `Show()`, `Hide()`, `Minimize()`, `Toggle()`, `Destroy()`,
`SelectTab(idOrTab)`, `GetActiveTab()`, `SetTitle(title, subtitle?)`,
`SetSearch(text)`, `GetSearch()`, `Reveal(controlId, { Highlight = true }?)`, `OpenFinder()`,
`GetState()` → `"Open"`, `"Minimized"`, `"Hidden"` or `"Destroyed"`,
`OnVisibilityChanged(callback)`, `OnTabChanged(callback)`, `Prompt(options)`, `Ask(options)`,
`SetTheme("Dark"|"Light", accent?)`, `GetTheme()`, `GetActivePalette()`, `ToggleTheme()`, `SetTextScale(number)`,
`SetReducedMotion(boolean)`, `Get(controlId)`,
`SetSize(width, height)`, `GetSize()`, `ResetSize()`,
`SetAppearance(options)`, `GetAppearance()`, `ResetAppearance()`.
`Reveal(id)` returns the control after showing its window, tab, section, and row,
expanding its section, clearing search, and scrolling it into view. It does not
activate controls or take text focus. `GetActiveTab()` returns the current tab
handle. `SetSearch` filters with or without a visible field and accepts at most
256 UTF-8 bytes.

`GetSize()` returns the visible width and height in pixels. `SetSize` accepts
finite pixel dimensions, clamped to 280–1600 wide and 240–1200 high, then fits
them to the safe viewport. Dragging the grip uses the same bounds and keeps the
top-left corner fixed. A chosen size survives text changes, rotation, and
keyboard obstruction. `ResetSize()` restores constructor preferences and centers
the window, including automatic mobile fitting for omitted dimensions.

Minimize rolls the window up into its own title bar: the title and a restore
glyph. The bar can be dragged anywhere in the safe viewport and rolls back out on
a click that was not a drag; the window then opens where the bar was left. A
notification that arrives while minimized adds a dot to the bar. Hide removes the
bar too. The close button destroys the window. The resize grip stays in the
bottom-right corner on mouse and touch devices; on touch it has a target of at
least 44 pixels and its own strip, so it never covers controls. Each window has
independent theme and state.

### Two columns

```lua
local left = tab:Section({ Title = "Movement", Column = "Left" })
local right = tab:Section({ Title = "Combat", Column = "Right" })
local below = tab:Section({ Title = "Advanced" }) -- Full width again.
```

Consecutive `Left` and `Right` sections share a row, each column stacking its own
sections. A section without `Column` ends the row. When the page is too narrow
for two readable columns, which includes most portrait phones, the sections
stack in the order you declared them, so declare them in reading order. Controls measure
the column they are in and stack their own value when it is tight.

### Status HUD

`window:Hud(options)` shows a small readout at the top of the screen. It stays
while the window is minimized and takes no input, so use it for the few values a
player needs while playing:

```lua
local hud = window:Hud({
	Items = {
		{ Key = "Target", Value = "Nearest" },
		{ Key = "Status", Value = "Active", Kind = "Success" },
	},
	Detail = "Following 3 players", -- Optional second line.
})
hud:Set("Status", "Paused", "Warning") -- Updates a value, or adds a new key.
hud:Remove("Target")
```

`Place` is `"Top"` (default), `"TopLeft"`, `"TopRight"`, `"Bottom"` or `"BottomLeft"`,
and `SetPlace(place)` moves it. `Items` holds up to six pairs. A `Key` has 1–32 characters; `Value` is a string,
finite number or boolean; `Kind` is `Success`, `Warning`, `Danger` or `Info`.
Methods are `Set(key, value, kind?)`, `Remove(key)`, `SetDetail(text)`,
`SetVisible(boolean)` and `Destroy()`. A window has one HUD: calling `Hud` again
replaces it, and destroying the window releases it. Setting an unchanged value
does no work, but update on events or a slow interval rather than every frame.

### Keybind list

`window:KeybindList({ Place = "Left" })` lists the keys that do something right now,
above the game. A key whose Hold or Toggle is active, or whose `Toggles` target is
on, stands out. The list follows rebinding, `DependsOn` rules and hidden controls;
while the window is minimized or hidden it keeps only keys with
`ActiveWhenHidden = true`. It takes no input, shows at most 12 keys, and stays away on
devices without a keyboard and while the open window covers its place.

`Place` is `"Left"` (default), `"Right"`, `"TopLeft"`, `"TopRight"` or `"BottomLeft"`;
`Title` defaults to "Keybinds". The handle has `SetPlace(place)`,
`SetVisible(boolean)` and `Destroy()`. A window has one list, and calling it again
replaces it.

### Light and Dark modes

Both modes use the same semantic tokens and live bindings. `ThemeToggle = true`
adds a header button left of Minimize that shows the mode it offers: a sun in
Dark and a moon in Light. Without it, switch modes through the API.

`window:GetTheme()` returns the active name and optional custom accent.
`window:ToggleTheme()` preserves that accent while changing modes.
`window:SetTheme("Light", accent)` sets both; omitting the accent restores that
mode's default accent. Custom accents must contain finite RGB components in
0–1; the library chooses black or white foregrounds by sRGB contrast.

Theme changes repaint existing controls, selected/disabled states, focused and
invalid fields, open pickers, dialogs, notifications, and the minimized launcher.
They settle active transitions without changing values, drafts, selection, or
scroll positions. New components inherit the active palette. Each window stays
independent; no shared global theme is applied to other scripts or the UAI client.
Use the existing configuration methods below to retain a chosen mode.

### Appearance settings

Appearance belongs to the script: choose it in `CreateWindow` or change it later
with `SetAppearance`. The library adds no settings page. To let players choose,
declare ordinary controls that call this API. Changes repaint the window, open
pickers, dialogs and the minimized bar immediately.

`GetAppearance()` returns a fresh table containing `Theme`, optional `Accent`,
`Colors` (custom token overrides), `CornerRadius`, `TextScale`, `ReducedMotion`,
`Palette`, `Contrast`, `Density`, `Shape`, `Typography`, and `TabHeader`.
`SetAppearance(options)` accepts any subset of these fields and validates the
complete change before applying it. `Accent = false` restores the default accent.
Supplying `Colors` replaces the whole override map; `Colors = {}` clears it.
Omitted fields keep their current values. `SetTheme` and `ToggleTheme` preserve
custom token overrides, and public setters silently reflect in the settings.

```lua
window:SetAppearance({
	Theme = "Dark",
	Palette = "Ocean",
	Density = "Compact",
	Shape = "Square",
	Typography = "System",
})
```

| Preference | Choices |
| --- | --- |
| Palette | Neutral (default), Graphite (warm), Ocean, Forest, Rose |
| Contrast | Standard, High; High strengthens text, border and status contrast |
| Density | Comfortable, Compact, Spacious; touch targets remain at least 44 pixels |
| Shape | Rounded (8 px), Soft (14 px), Square (0 px); explicit CornerRadius takes precedence and reports Custom when needed |
| Typography | Sans (BuilderSans with Gotham fallback), System (SourceSans), Mono (Code); code readouts stay monospace |
| TabHeader | Hidden (default), Simple, Detailed |

`UI:GetAppearanceOptions()` returns copied choice arrays. `UI:GetPalette(name,
mode?)` returns a copied resolved token map for inspection. Scripts normally
choose semantic preferences rather than supplying colors, fonts or padding.
Palette changes made in the built-in picker reset advanced color overrides;
programmatic `SetAppearance({ Palette = ... })` preserves them. Include
`Accent = false, Colors = {}` to reset them explicitly. The v1 profile format
retains all preferences; older profiles keep current values for omitted fields.
See [appearance recipes](UI_LIBRARY_APPEARANCE.md), [structured readouts](UI_LIBRARY_READOUTS.md),
and [searchable lists and actions](UI_LIBRARY_COLLECTIONS.md).

Supported `Colors` keys are `Canvas`, `Sidebar`, `Chrome`, `Surface`, `Raised`,
`Input`, `Hover`, `Pressed`, `Track`, `Border`, `Subtle`, `Edge`, `Text`, `Secondary`,
`Muted`, `Disabled`, `OnAccent`, `Primary`, `OnPrimary`, `Success`, `Warning`,
`Danger`, `Scrim`, `Selected`, and `AccentSoft`. Set the accent through `Accent`,
which chooses a readable foreground automatically unless `OnAccent` is overridden.
Custom primary actions likewise receive a readable `OnPrimary` unless supplied.
Other color pairs follow the user's choices. All colors require finite RGB
components in 0–1. Rounded window, panel, section, and field surfaces follow the
corner preference; circular avatars, slider thumbs, and switch tracks retain
their functional shapes.

Windows, tabs, pickers, and notifications reveal their contents with a brief
fade at fixed geometry. Tab switches preserve scroll positions and update only
the affected navigation states; rapid selections continue the active fade.
Hover, focus, and toggle transitions reverse from their current value. Hidden
controls settle immediately, and transitions release their resources on completion,
hide, focus loss, replacement, and destruction. With no explicit
`ReducedMotion` option the library follows Roblox's reduced-motion preference
when available. `SetReducedMotion(true)` immediately finishes active transitions.
Dragging only moves the window; it does not remeasure the control list.

## Lifecycle

Register logic resources with `window:Give(resource)`: an RBXScriptConnection,
Instance, task thread, or cleanup function. It returns an early-release function.
`window:OnDestroy(function)` is an alias for registering cleanup. Resources
are released when the window is closed, its ScreenGui is removed, its Id is
replaced, or `UI:DestroyAll()` is called. Cleanup is idempotent.

```lua
local players = game:GetService("Players")
window:Give(players.PlayerAdded:Connect(function(player)
	window:Notify({ Title = "Player joined", Content = player.DisplayName })
end))
window:OnDestroy(function()
	-- Restore temporary application state and stop any domain-level worker.
end)
```

Use event-driven logic. Do not start an unowned infinite task inside a callback.
When run through UAI's managed `run_luau`, tool-owned tasks have the execution
tool's deadline; use owned event connections for UI logic that should continue
after the initial script returns. Dynamic library loading does not extend that
deadline or undo application side effects. A callback should check its own
domain object's lifetime after yielding.

`UI:GetWindow(id)` returns a live handle, `UI:DestroyAll()` closes only library
windows, and `UI.Version` / `UI.URL` / `UI.Repository` identify the release.
GUI instance handles are exposed as `window.ScreenGui`, `window.Frame`, and
`control.Frame` for inspection and testing. Do not style or reparent these in
consumer scripts; doing so breaks the layout and ownership contract.

### Pick an owner for every resource

| Resource | Register | Lifetime |
| --- | --- | --- |
| Roblox service connection | `window:Give(signal:Connect(fn))` | Window |
| Host-model or UAI unsubscribe function | `window:Give(unsubscribe)` | Window |
| Short delayed update | `window:Delay(seconds, callback)` | Window or completion |
| Latest-value debounce | `window:Debounce(seconds, callback)` | Window or cancellation |
| Temporary domain state | One `window:OnDestroy(cleanup)` | Window |
| Shared model or UAI client | Host-owned cleanup outside the view | Host/client, which can outlive the window |

Hide and Minimize retain your subscriptions and application state. Destroy
releases them. The library releases active key holds/toggles when hidden, but
that does not stop an unrelated agent turn or your own domain operation.

The early-release function returned by `Give` normally disposes the resource.
`release(false)` unregisters without disposing. Use the latter when a task has
already completed. Releasing twice is harmless. Cleanup order across independent
resources is not guaranteed; combine dependent teardown steps in one function.

### Own a delayed update

`window:Delay(seconds, callback)` returns an idempotent cancellation function.
`window:Debounce(seconds, callback)` returns `schedule, cancel`; each schedule
replaces the pending call and retains its latest arguments, including nil slots.
Both accept a delay from 0 to 3600 seconds, contain callback errors, and cancel
owned tasks when the window is destroyed or replaced. A retained schedule
function returns false after destruction. Completed tasks leave the cleanup
registry automatically. Hide and Minimize keep scheduled work alive.

```lua
local refreshSoon = window:Debounce(0.06, function()
	-- Read the latest application state and reflect it with silent setters.
	status:Set(model.status, true)
end)
window:Give(model.changed:Connect(refreshSoon))
```

Keep these callbacks short and bounded. Their cancellation is suitable for
scheduled Lua work; use a host operation's own cancellation contract for native
requests that may still be running. See the [lifecycle recipes](UI_LIBRARY_LIFECYCLE.md).

### Guard asynchronous results

A request can finish after the window closes or after a newer request starts.
Keep a generation counter in the view and check it plus `window.Alive` before
applying a result. This is necessary even when the visible initiating button
has been disabled: another model update or teardown can still make work stale.

Do not force-cancel a coroutine suspended inside a native API that may resume it
later. For that kind of work, invalidate the result and let the native call
settle. Short library-owned tasks and a host operation with its own cancellation
contract have different lifetimes. Buttons already run their callbacks in owned
tasks; avoid putting an indefinite polling loop inside one.

Never use closing a view as an implicit command to destroy a shared UAI client
or delete a saved conversation. If your application offers those actions, give
them explicit names and callbacks separate from view cleanup.

## Configuration

Give stateful controls stable Ids. `window:ExportConfig()` returns versioned JSON;
`window:ImportConfig(json, options?)` returns `true, count` or `false, error`.
Imports require the same window Id, validate every known value before changing
any, ignore removed/unknown control Ids, and reject changed control types.
Configuration JSON is limited to 256 KiB. Values marked `Persist = false` are
neither exported nor imported.

Exports also include the window's saved palette,
mode, optional custom accent, color overrides,
corner radius, text scale, and reduced motion in an optional `appearance` field.
Imports validate appearance and all known control values
before changing either, and restore appearance even during silent import.
Version-1 profiles without `appearance` remain supported and leave the current
appearance unchanged. Older theme/accent-only records keep newer preferences,
including following Roblox's motion preference if it has no explicit override.
The returned count still counts restored application controls. Save/load uses
this same format, so appearance persistence needs no separate settings file.

Imports are silent by default: they update controls without starting application
actions. `{ Silent = false }` invokes value callbacks after all values have been
restored. Active Hold/Toggle bindings receive a release (`false`) after the
complete state is restored; imports never send an activation (`true`). Release
callbacks may clean up or destroy their window. Read initial control values
explicitly when your application needs them.

`window:SaveConfig("profile-name")` saves under `ProjectUAI/UI/` and returns
`true, path` or `false, error`. `window:LoadConfig("profile-name", options?)`
reads and imports. Names allow 1–48 letters, digits, underscores, and hyphens.
Files are namespaced per window; paths cannot traverse directories.
Missing executor filesystem functions return a clear error; JSON export/import
works with Roblox HttpService and does not require executor storage.
Nothing is read, saved, or applied automatically unless you call `AutoSave`.
`ListConfigs()` returns `true, sortedNames` or `false, error`, accepting common
relative, absolute, and backslash host listings while ignoring other directories.
`DeleteConfig(name)` returns `true, existed` or `false, error`; absence is harmless.
It deletes only one profile in the current window's namespace. Provide an explicit
user action for deletion, such as the [profile manager example](../ui-lib/examples/profiles.lua).
An incomplete persistent required input prevents export/save until it is valid;
mark intentionally transient fields `Persist = false`. Exports over 256 KiB fail
with a clear error rather than creating a profile that cannot be imported.
See [profile storage and troubleshooting](UI_LIBRARY_PROFILES.md).

### Keep settings saved automatically

Call `window:AutoSave(name, options?)` once, after declaring every control:

```lua
local ok, restored, skipped = window:AutoSave("default")
if not ok then print("Settings are not saved: " .. restored) end
```

It restores that profile, then writes it again one second after the last change
to a saved value or to the appearance, and when the window closes. It returns
`true, restoredCount, skippedById` or `false, error`; a host without files gets
the error and the window keeps working. Options: `Delay = 1` (0–60 seconds),
`Load = false` to start from the declared defaults, `Silent = false` to run
callbacks for restored values, and `OnError(message)`. A saved value that is no
longer valid, such as a player who left, is skipped and listed in `skippedById`
with its reason while everything else is restored. Restoring is silent by
default, so read the values and start your own work afterwards.
`window:StopAutoSave()` writes anything pending and stops.

`LoadConfig` and `ImportConfig` stay strict. Pass `{ SkipInvalid = true }` to get
the same tolerance there; they then return the skipped Ids as a third value.

### Undo and redo settings

`History = true` in `CreateWindow` keeps the last 50 changes to saved controls. Players undo
with Ctrl+Z and redo with Ctrl+Y or Ctrl+Shift+Z, which also shows the control that changed.
`window:Undo()` and `window:Redo()` return `true, ids` or `false, message`, and
`window:GetHistory()` returns how many steps each has.

A drag is one step, and so is an action that changes several controls at once. Callbacks
run as for any change, so the script follows along. Silent changes, loaded profiles and
controls without an Id or with `Persist = false` are not steps. A value that no longer
exists is passed over.

### Let players manage profiles

`section:ProfileManager(options?)` adds a profile picker with Load, Save as and
Delete to a section you declare. It asks for a name, asks before replacing or
deleting, and reports the result:

```lua
tab:Section({ Title = "Profiles" }):ProfileManager({
	OnLoad = function(name) applySettings() end,
})
```

Options: `Id = "profiles"` (its two controls are `profiles-selected` and
`profiles-actions`), `Text`, `Description`, `Silent = false` to run value callbacks
while loading, `DependsOn`, and `OnLoad(name)` after a profile was restored. A saved
value that no longer exists is left as it is and the player is told. The handle has
`Refresh()` and `Destroy()`. The profile that `AutoSave` keeps is not listed.

### Read and update a complete form

`GetValues(options?)` returns an Id-to-value map of application controls. Nil
values have no map entry. ColorPicker values use `{ Color = Color3, Alpha = n }`;
other controls use their usual value shape. Arrays and records are detached
copies. `InspectValues(options?)` returns records sorted by Id, including `Id`,
`Kind`, `Value`, `Default`, `Changed`, `Persist`, `Visible`, `Disabled`, `Valid`,
and optional validation `Message`. Its records preserve a nil-valued control's
identity. Both accept `{ Ids = { ... }, PersistOnly = true }` filters.

`SetValues(values, options?)` validates the entire patch before applying it and
returns `true, count` or `false, error`. Unknown controls and invalid values fail
without writes. Use `{ Clear = { "selection" } }` to supply nil; the target must
accept an empty value. A supplied value and Clear cannot name the same control.
Updates are silent by default. `{ Silent = false }` emits changes in Id order
after the complete patch, so callbacks see consistent state. Keybind releases
follow restoration; no programmatic update activates a key.

`ResetValues(options?)` uses the same selection/persistence filters and restores
original defaults as one silent transaction. If a default selection was removed
by `SetOptions`, reset fails without partial updates. `GetDefault()` returns a
control's detached original default, and `IsDefault()` compares its current
value to that default. Color defaults also use `{ Color, Alpha }` records.
Use `CommitInputs` before reading drafts for an Apply action.

### Control values versus application state

Configuration restores the values declared by the window. It does not call your
model's API, set UAI provider options, or validate game-level relationships.
Keep an explicit function that reads a complete form, validates it, and applies
it to your application. Call that function at your chosen boundary: an Apply
button, or a deliberate load-and-apply action.

For example, given existing `title`, `enabled`, and `batch` controls and a model
with `update(patch)`:

```lua
local function applyForm()
	local ok, why = model.update({
		title = title:Get(), enabled = enabled:Get(), batchSize = batch:Get(),
	})
	if not ok then
		window:Notify({ Title = "Settings kept", Content = tostring(why), Kind = "Warning" })
	end
	return ok
end
```

`DependsOn` rules follow silent imports and setters by themselves. Call any other
derived-view refresh function yourself after a silent import, because it does not
invoke the `OnChanged` subscriber that normally handles that work.

Use `Persist = false` for prompts, temporary status, and sensitive inputs. UI
configurations are ordinary JSON, not encrypted storage. An API-key field should
not be included in a shareable window profile.

### Evolve a saved configuration

Keep control Ids and types stable when only labels or tab layout change. A
renamed label keeps its saved value; a new Id creates a new setting. A removed
control's old entry is ignored. Reusing an Id for a different control type is
rejected on import, so give a replacement setting a new Id or implement a
deliberate migration before passing the JSON to `ImportConfig`.

Known values are validated before changes are applied. That protects the form
from partial invalid imports; it does not make subsequent application callbacks
a transaction or roll back their effects. Prefer silent import followed by one
validated domain operation for settings that must be applied together.

### Moving from 1.7

Nothing to change. Every 1.7 option, method, Id and saved profile still works, and
the additions since 1.8 are opt-in. Two things look different without an edit: an
`ItemList` in a wide page shows its search field beside its title, and a tab
that is shown after all tabs were hidden now opens.

### Moving from 1.6

Scripts that load the `main` URL get 1.7 the next time they run and need no edits.
Every 1.6 constructor, option, method, callback, control Id and saved profile
still works, and running a script with 1.7 replaces its open 1.6 window. What
players see differs:

- The bottom attribution, logo, player profile and Appearance tab are gone.
  `GameName` is accepted and ignored. `SetAppearance`, `GetAppearance` and saved
  appearance work as before.
- A small "Made with Project UAI" line ends each page. `Signature = false` removes it.
- Windows without a declared Width or Height are smaller and fit their content, and
  one-tab windows have no navigation. Declared sizes are unchanged.
- Seasonal themes are gone, so a window never changes color by date. Holiday palette
  names such as `Christmas` load as Neutral, and `SeasonalTheme` has no effect.
- Pages no longer repeat the tab title. `TabHeader = "Simple"` restores it.
- The search field and theme button appear only with `Search = true` and
  `ThemeToggle = true`.
- `window:Get("__uai_appearance_…")` returns nil, because those controls no longer
  exist. Use `SetAppearance` instead. Those Ids were always reserved for the library.

To keep the old look, pin the last 1.6 bundle:

`https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/e986d87bc3e477d3dcdf0844688832583eca6eaa/dist/uai-ui.lua`

## Application patterns

### Start with a model contract

A small application normally needs three operations:

| Host operation | Meaning |
| --- | --- |
| `model.read()` | Return a snapshot of current applied state |
| `model.update(patch)` | Validate and apply a domain change; return true/snapshot or false/reason |
| `model.subscribe(callback)` | Notify views of applied changes; return an unsubscribe function |

These names are an example contract, not built-in UI LIB methods. The complete
[workbench model](../examples/embedding/host_tools.lua) supplies one. A different
application can adapt an existing controller to this shape.

### Immediate settings and silent reflection

This factory expects that model contract with `enabled` and `batchSize` fields.
It declares controls, sends user changes into the model, and reflects model
changes without triggering another write:

```lua
return function(window, model)
	local tab = window:Tab({ Id = "settings", Title = "Settings" })
	local section = tab:Section({ Title = "Processing" })
	local initial = model.read()
	local controls = {}
	local function reflect(value)
		if not window.Alive then return end
		controls.enabled:Set(value.enabled, true)
		controls.batch:Set(value.batchSize, true)
		controls.batch:SetDisabled(not value.enabled)
	end
	local function apply(patch)
		local ok, why = model.update(patch)
		if not ok then
			reflect(model.read())
			window:Notify({ Title = "Change kept", Content = tostring(why), Kind = "Warning" })
		end
	end
	controls.enabled = section:Toggle({
		Id = "processing-enabled", Text = "Enable processing", Default = initial.enabled,
		Callback = function(value) apply({ enabled = value }) end,
	})
	controls.batch = section:Slider({
		Id = "processing-batch", Text = "Batch size", Min = 1, Max = 20, Step = 1,
		Default = initial.batchSize,
		OnCommit = function(value) apply({ batchSize = value }) end,
	})
	window:Give(model.subscribe(reflect))
	reflect(model.read())
	return controls
end
```

The slider's `OnCommit` applies at gesture end. Use `Callback` for a cheap
immediate preview and `OnCommit` for the corresponding final operation. A
programmatic `Set` uses value callbacks; do not assume it simulates a slider
gesture and invokes `OnCommit`.

### Editable forms and applied state

An Input has a draft while focused and a last valid value. With `Live = false`,
ordinary edits commit on focus loss. With `Live = true`, valid edits publish
while the field retains its caret and draft. Invalid numeric input remains
visible as an error; `Get()` still returns the last valid value.

For several settings that form one operation, initialize controls from a
snapshot and provide an Apply button. Let external model changes refresh an
**Applied state** summary. Provide a separate Refresh action to replace form
values. This prevents an agent or background event from erasing a user's
unfinished input.

The [assistant panel example](../examples/embedding/assistant_panel.lua) implements
this pattern. Its Workbench tab applies all three settings through one model
call. Your domain operation should report conflicts or stale target revisions
when overwriting a changed object would be inappropriate.

### Dependent controls

Declare the rule on the control or section that depends on another:

```lua
section:Toggle({ Id = "alerts", Text = "Alerts" })
section:Segmented({ Id = "channel", Text = "Send to", Options = { "Log", "Popup" }, Default = "Log", DependsOn = "alerts" })
section:Slider({ Id = "seconds", Text = "Show for", Min = 1, Max = 20, Default = 5,
	DependsOn = { Id = "channel", Value = "Popup" } })
tab:Section({ Title = "Advanced", DependsMode = "Disable",
	DependsOn = { "alerts", { Id = "channel", Not = "Log" } } })
```

| Rule | Met when |
| --- | --- |
| `"control-id"` | The value is on: not false, nil, empty, or zero |
| `{ Id, Value = v }` | The value equals `v`, or a multi-select contains it |
| `{ Id, Not = v }` | The opposite of `Value` |
| `{ Id, Check = function(value) ... end }` | The function returns true. Keep it pure and quick |
| A list of rules | Every rule is met |

An unmet rule hides the row; `DependsMode = "Disable"` greys it out instead.
Declare the source first. Rules follow clicks, silent setters, imports and resets,
and they chain: a control that does not apply cannot make another one apply. Your
own `SetVisible` and `SetDisabled` still count, so a row shows only when both
agree. Required inputs that do not apply do not block `CommitInputs` or an
export.

For a rule over application state, keep one refresh function that calls
`SetVisible` or `SetDisabled`.

A hidden or disabled control keeps its value and can still be updated through
`Set`. Those are presentation states, not authorization. Read and validate only
the fields applicable to the selected mode when executing an operation.

### Dynamic choices and stable values

Use stable IDs as option `Value` and human-readable names as `Label`. A player
can change their display name without changing `UserId`; use that identity for
selection. Do not use a list index as the durable value if options can reorder.
`SetOptions` retains still-valid choices and normalizes removed selections.
Handle nil or an empty array as a normal no-selection state.

Search is literal. Keep Dropdown collections within the 500-choice bound and
use a domain search/filtered collection for larger datasets. A disabled option
cannot be selected interactively; check domain eligibility again when running
the operation because a target can change after selection.

### Split a growing interface into modules

One entry point loads UI LIB and creates the window. Feature factories receive
that window (or a tab) and their model/controller. Each feature owns its
subscriptions through the supplied window. Return the controls or an explicit
refresh method when the entry point needs them.

```text
my-host/
  launcher.lua          loads UI once and composes the application
  model.lua             state, validation, and domain operations
  processing_tab.lua    declares processing controls against the model
  history_tab.lua       declares a bounded history view
```

In Studio, those modules can be ModuleScripts required by a LocalScript. In an
executor host, load your reviewed source modules at the entry point. A source
module can `return function(window, model) ... end`, as above. Do not duplicate
window creation, styles, fonts, padding, drag systems, or helper ScreenGuis in
each feature module.

### Communicate state with text

Use short action verbs: Run, Apply, Stop, Refresh, Export. Pair an action with a
clear field label and a description when the result needs explanation. Use a
Badge or Progress for status, a Paragraph for a bounded explanation, and a
notification for a transient outcome. Color should support readable status text.

The library owns typography, spacing, touch targets, and focus presentation.
Set Title/Subtitle, choose Dark/Light, adjust TextScale through the window API,
and offer reduced motion where useful. Do not add icon-only buttons, Unicode
symbols as replacement icons, or decorative marks to navigation. A subject's
avatar in a player choice is content, not an action icon.

## Runtime integration

UI LIB can be the presentation layer for a host model and a UAI session. The
complete [embedding guide](EMBEDDING.md) documents the runtime APIs; this section
provides the essential view contract for script authors reading `ui_library_docs`.

### Attach a companion panel

Given an existing live `uai` handle and loaded `UI` API:

```lua
local createPanel = loadstring(game:HttpGet(
	"https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/examples/embedding/assistant_panel.lua"
))()
local window, session = createPanel(uai, UI, {
	Id = "my-assistant-panel",
	Session = uai.sessions.current(),
})
```

The example returns a factory; the first call evaluates the source module and
the second constructs the view. It accepts `Id`, `Session`, optional `Parent`,
and an optional `Model` with the read/update/subscribe contract described above.
Use the [launcher](../examples/embedding/launcher.lua) for checked downloads and
installation of the example model/tools. Pin all modules to the same reviewed
revision in a distributed host script.

The panel stays attached to the supplied registered conversation. It does not
follow active-thread changes automatically. Use `uai.sessions.newThread(...)`
for a dedicated thread; `sessions.create(...)` is untracked and is not accepted
by this companion example.

### Send is an admission result

`session.send(text, onDone, files, images)` returns `true` or `false, reason`.
Clear a draft only after true, and only if the current draft still matches what
was submitted. The callback runs after the busy state is released and receives
reply text, which may describe a failure. Observe `error` and `turn:end.failed`
for failure state. Check `window.Alive` before a delayed callback updates controls.

`status = "Ready"` and `turn:end` can arrive before `session.busy` becomes false.
Subscribe to `uai.sessions.listChanged` or use `onDone` to refresh admission
controls after the worker releases busy. Also respect `session.preparing` and
`session.removed`. Stop calls `session.abort()`; it is cooperative, so keep a
stopping state until the session finishes.

### Signals and replay

```lua
window:Give(session.events:connect(function(event)
	if event.kind == "assistant:text" then
		reply:SetDescription(event.text or "")
	elseif event.kind == "error" then
		window:Notify({ Title = "Request failed", Content = event.message, Kind = "Warning" })
	end
end))
```

Here `reply` is an existing Paragraph. Its body setter is `SetDescription`,
not `SetContent`. This small example illustrates the binding; production panels
should bound the displayed text and coalesce frequent updates as the complete
companion panel does.

UAI signals use lowercase `:connect` and return an unsubscribe function, unlike
Roblox's `:Connect` returning an RBXScriptConnection. `window:Give` accepts both.
For initial state, read `session.transcript.snapshot()` after subscribing and
read `session.livePreview` for a running response. `assistant:preview` contains
the accumulated current preview; replace it instead of appending it as a delta.
Clear previews on completion, abort, error, and reset. Full transcript views
must reconcile retained IDs and omissions; a latest-response view can replace
one bounded Paragraph.

### Keep host and view lifetimes distinct

Register a client-lifetime cleanup that closes the dependent view:

```lua
local scope = assert(uai.sdk.createScope("my-assistant-view"))
scope.give(function() window:Destroy() end)
window:OnDestroy(function() scope.destroy() end)
```

Closing the panel then unregisters that runtime cleanup. It does not call
`uai.unload()`, abort the turn, or delete its conversation. Put those actions
behind explicit application commands if the host owns them.

Custom agent tools should call a stable host model, not a control or a captured
window. `scope.registerTool(definition)` refuses duplicate names and unregisters
owned tools when the scope closes. Both those tools
and manual UI actions can call the same validated domain operations.

Keep access to the standard app for provider setup and approvals:
`uai.show("providers")` opens setup; `uai.openSession(session.id)` opens the
conversation. A custom window does not grant new
capabilities or bypass existing permission rules.

## Recipes

Notifications:

```lua
window:Notify({
	Title = "Saved", Content = "Your preferences are ready.",
	Kind = "Success", Duration = 5,
	Action = { Text = "Open settings", Callback = function() settingsTab:Select() end },
})
```

`Kind` is Info/Success/Warning/Danger. Up to three notifications are retained;
the newest ones that fit are visible. Older notices reappear as space becomes
available or newer ones close. Long text is bounded and truncated.
`Duration = 0` keeps one visible until dismissed; otherwise 0–60 seconds.
The returned handle has `Close()` and `Update({ Title, Content, Kind, Progress, Duration })`,
which changes the notice in place and returns false once it is closed.

Report long work in one notice:

```lua
local notice = window:Notify({ Title = "Collecting", Progress = 0 })
for index, item in ipairs(items) do
	collect(item)
	notice:Update({ Progress = index / #items, Content = index .. " of " .. #items })
end
notice:Update({ Title = "Collected everything", Kind = "Success", Progress = false, Duration = 4 })
```

`Progress` is a number from 0 to 1, and `false` removes the bar. A notice that starts
with progress stays until you give it a `Duration` or close it.

Dialogs:

```lua
window:Confirm({
	Title = "Reset preferences?", Content = "This restores the defaults for this tool.",
	ConfirmText = "Reset", Danger = true,
	Callback = function() amount:Reset() end,
})
window:Dialog({
	Title = "About this tool", Content = "A focused workspace for your current session.",
	Buttons = { { Text = "Done", Style = "Primary" } },
})
```

`window:Ask(options)` takes the same wording as `Confirm` and waits for the answer,
so a longer action reads top to bottom. It returns true only for the confirming
button; closing the dialog or the window returns false. Call it from a callback
or task, and check your own state again afterwards:

```lua
if window:Ask({ Title = "Delete this list?", ConfirmText = "Delete", Danger = true }) then removeList() end
```

`window:Prompt(options)` asks for one value:

```lua
window:Prompt({
	Title = "Save as", Placeholder = "Profile name", ConfirmText = "Save",
	Required = true, Pattern = "^[%w_-]+$", MaxLength = 48,
	Callback = function(name) window:SaveConfig(name) end,
})
```

It accepts `Title`, `Content`, `Default`, `Placeholder`, `ConfirmText`, `CancelText`,
`MaxLength = 256`, `Required`, `Pattern`, `Validate` and their messages, or
`Numeric = true` with `Min` / `Max`, which passes a number. A rejected answer keeps
the dialog open and says why. `Callback(value)` runs for an accepted answer and
`OnCancel()` for any other way out.

`Dialog` accepts an `OnClose()` function and 1–4 buttons, each with `Text`, optional `Style` and `Callback`.
Choosing a button closes the dialog, then runs the callback in the window's scope.
`Dismissible = false` disables backdrop/Escape dismissal and the close button.
Dialogs return a `Close()` handle and restore previous gamepad selection.
Only one dialog or picker is open per window. Pickers clamp to the safe viewport,
move above their anchor when needed, and use a centered sheet on compact layouts.

To choose a player, use `PlayerDropdown`:

```lua
local target = actions:PlayerDropdown({ Id = "target", Text = "Target" })
-- Later: local player = target:GetPlayer()
```

Other dynamic choices replace the options of a Dropdown. This is the same idea
written out, for a list that needs its own records:

```lua
local target = actions:Dropdown({
	Id = "target", Text = "Target", Options = {}, Placeholder = "No players yet",
})
-- Each player is their headshot followed by their display name. The rbxthumb
-- scheme resolves inside the client, so no upload or HTTP request is needed.
local function playerChoice(player)
	return {
		Label = player.DisplayName,
		Value = player.UserId,
		Image = string.format("rbxthumb://type=AvatarHeadShot&id=%.0f&w=150&h=150", player.UserId),
	}
end
local function refreshPlayers()
	local choices = {}
	for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
		choices[#choices + 1] = playerChoice(player)
	end
	target:SetOptions(choices)
end
refreshPlayers()
window:Give(game:GetService("Players").PlayerAdded:Connect(refreshPlayers))
window:Give(game:GetService("Players").PlayerRemoving:Connect(function(leaving)
	local choices = {}
	for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
		if player ~= leaving then choices[#choices + 1] = playerChoice(player) end
	end
	target:SetOptions(choices)
end))
```

Full examples: [starter.lua](../ui-lib/examples/starter.lua),
[showcase.lua](../ui-lib/examples/showcase.lua) and
[dashboard.lua](../ui-lib/examples/dashboard.lua), which combines columns, tab
groups, a chart, a table, a log, dependent settings and automatic saving. They load the same public bundle
as production scripts and contain no GUI instance construction.

For a complete model, tool registration, and custom assistant panel, use
[examples/embedding](../examples/embedding/README.md).

## Performance

### Keep work proportional to what the view needs

| Work | Recommended pattern |
| --- | --- |
| A setting changes | Update the affected controls, using silent setters for reflection |
| Many state events arrive | Queue one bounded refresh that reads the newest state |
| A slider moves | Cheap preview through Callback; expensive operation on OnCommit |
| A player list changes | Replace a bounded options list by stable identity |
| A few cells of a table change | `SetCell` for each; `SetRows` only when rows come or go |
| A value is sampled over time | `Chart:Push` once or twice a second, not every frame |
| Events need a history | `Log:Write`; it keeps the newest `MaxLines` and builds rows in one pass |
| An assistant response grows | Replace a bounded latest-response preview; open UAI for full history |
| A window is rerun | Stable Id replacement and owned cleanup |
| A native operation completes late | Generation/lifetime checks before publishing the result |

Do not recreate the window for each settings change, poll every frame for state
that already has an event, or build one control for every log line. The window
already owns layout and reflow. Changing Frame positions or sizes in consumer
code competes with that system.

Dropdowns support at most 500 choices. Segmented controls are for 1–8 choices.
Paragraphs wrap plain text and are not Markdown renderers, code editors, or
virtualized transcripts. Bound your data first; add a shared paginated or
virtualized component under `ui-lib/src` when the product needs one.

### Hidden views still have state

Hide/Minimize stop the window's visible presentation and release active input
actions, while your subscriptions remain owned and active. Destroy is the
resource-release boundary. A host event can still arrive while minimized; it
must update state without assuming a visible measured rectangle.

The companion example keeps one bounded response and schedules at most one
pending paint. It does not implement a separate virtual transcript. For a
larger reusable view, retain state separately from mounted rows, preserve a
reading anchor, treat zero measurements during hiding as temporary, and refresh
from retained state on restore. Viewport chunking must never delete the model's
conversation or lose a user's draft.

`window:OnVisibilityChanged(function(visible) ... end)` reports when the
window stops or starts being visible, and `window:OnTabChanged(function(tab) ... end)`
when another tab opens. Both return an unsubscribe function, and
`window:GetState()` reads the state at any time. Use them to pause costly reads
that only feed the view, and refresh once when it returns:

```lua
window:OnVisibilityChanged(function(visible)
	if visible then refresh() end
end)
```

### Motion and responsiveness

Mobile layouts use smaller content insets, wrapped section headings, and dialog
action rows sized for touch. Dropdown search stays above the scrolling choices
when the keyboard leaves enough space for a complete option row; in shorter
views it joins the scroll body. Dialog actions likewise join the body when space
is too short to pin them. Open pickers reflow their fields and actions after
rotation or text-scale changes without replacing drafts.

On touch screens, horizontal sliders and color bars wait for a tap release or
horizontal movement before changing values. Vertical swipes remain scroll gestures
and do not invoke slider `OnCommit`. Active horizontal drags temporarily hold their
scrolling ancestors; release, cancellation, hide, rotation, replacement, and
destruction restore scrolling. Multiline fields reveal the editing line when a
keyboard makes the entire field too tall to display. Hiding a window, tab, or
control releases its text focus.

Use the library's owned transitions and `SetReducedMotion` API. Do not add
per-frame entrance tweens, custom drag motion, or artificial typewriter loops to
consumer scripts. `SetReducedMotion(true)` settles active transitions, and
window destruction/replacement releases their resources.

Choose preferred Width/Height, then let the library fit the safe viewport.
Long descriptions wrap, value rows stack, and tabs switch to a horizontal strip
when space is limited. Avoid treating a desktop pixel width as an invariant in
application code. Preserve useful text at larger TextScale values and provide
readable statuses alongside color.

## Troubleshooting

| Problem | Resolution |
| --- | --- |
| A callback does not run when the control is created | Constructors deliberately do not invoke callbacks; read initial values or call a domain initializer |
| Programmatic updates call the model repeatedly | Use `Set(value, true)` when reflecting model state |
| Import changes a value but not dependent controls | Declare `DependsOn`, or call your derived-view refresh after the silent import |
| A control never appears | Check its `DependsOn` rule with `InspectValues()`, including whether its source applies |
| Settings return to their defaults | Call `AutoSave` after declaring the controls, and check its second result |
| Two columns show as one | The page is too narrow for both; widen the window or lower the text size |
| Import rejects a formerly valid setting | Check window Id, control type, and current value bounds; migrate intentionally |
| Filesystem save fails | Use ExportConfig/ImportConfig or supply the host's storage flow; Studio has no executor files |
| Text body does not update | Paragraph body uses `SetDescription`, while `SetText` changes its title |
| Numeric input shows an error but Get returns an older value | Invalid drafts preserve the last valid value; do not treat that value as the raw draft |
| A slider callback is too expensive | Keep value-change previews cheap and commit expensive work at gesture end |
| Set does not trigger OnCommit | A setter is not a user gesture; invoke the domain operation explicitly when needed |
| Player selection changes after list refresh | Use stable UserId values, not list indices or mutable display names |
| A keybind does not fire while typing/in a dialog | Input capture protects editing and overlays; choose another interaction |
| A keybind conflicts with the window toggle | The window toggle key is reserved; disable/change it through CreateWindow options |
| Two scripts replace each other's windows | Give different applications different stable window Ids |
| Two controls collide across tabs | Control Ids are unique across the whole window |
| `GameName`, `Search` or the theme button no longer shows | See [Moving from 1.6](#moving-from-16) |
| An Icon option does nothing | Navigation and actions are text-only; legacy Icon options are ignored |
| A Frame Parent does not behave like docking | Parent is for the owned ScreenGui; arbitrary Frame embedding is unsupported |
| A closed view still handles model events | Register the returned unsubscribe/connection with window:Give |
| Work continues after Minimize | Minimize retains the application; use an explicit Stop command for domain work |
| A delayed task updates a replaced window | Guard with window.Alive and generation tokens; own/unregister scheduled tasks |
| Full UAI settings do not change after a window import | Window configuration and UAI client configuration are separate systems |
| A custom send button stays disabled | Refresh actual session.busy after sessions.listChanged/onDone |
| A large reply makes the panel slow | Bound the response view and coalesce updates; use a proper shared transcript component for history |

Read the implementation and add a reusable capability when a requirement falls
outside the public API. Do not solve an API gap by editing private Frames or
copying a second UI library into the script.

## Extending

This section is for repository contributors. Consumer scripts use the public
API; new reusable controls and lifecycle capabilities belong in `ui-lib/src`.

### Source map

| Module | Responsibility |
| --- | --- |
| `library.lua` | Public UI object, window lookup, configuration methods |
| `window.lua` | Window creation, input, safe layout, visibility, lifetime |
| `containers.lua` | Tabs, sections, control constructor exposure, search/layout |
| `controls.lua` | Base control contract and common control implementations |
| `choice.lua` | Choice-based controls and pickers |
| `color.lua` | Color picker behavior |
| `config.lua` | Typed state serialization, validation, import/export, save/load |
| `profiles.lua` | Namespaced profile listing and deletion |
| `autosave.lua` | One profile restored at start and kept current |
| `dependencies.lua` | `DependsOn` rules between controls and sections |
| `finder.lua` | Search across every tab, and commands |
| `rangeslider.lua`, `table.lua`, `chart.lua`, `log.lua` | The controls of those names |
| `players.lua` | Player choices that follow who is in the server |
| `profilemanager.lua` | Load, save and delete rows for named profiles |
| `pager.lua` | Previous/Next row shared by lists and tables |
| `values.lua` | Atomic form snapshots, updates, resets and draft commits |
| `validation.lua` | Required, pattern and custom input validation |
| `tasks.lua` | Owned delayed callbacks and latest-argument debouncing |
| `core.lua` | Resource scopes, instance helpers, layout/measurement, callbacks |
| `theme.lua` | Shared visual tokens and theme values |
| `motion.lua` | Owned reversible transitions and reduced-motion handling |
| `overlays.lua` | Dialogs, notifications, and overlay ownership |
| `hud.lua`, `keylist.lua` | Status readout and keybind list above the game |
| `stats.lua` | Headline number tiles |
| `sortlist.lua`, `vectorinput.lua`, `codeinput.lua`, `tree.lua` | The controls of those names |
| `history.lua` | Undo and redo steps for saved controls |

`ui-lib/loader.lua` creates the independent factory environment. Each source
module returns `function(env) ... end` and uses that environment's memoized
loader. These modules do not use the client `src/ui` module environment.

### Add a control as a shared capability

1. Define the consumer API: constructor, valid values, methods, callbacks,
   defaults, disabled/hidden states, and persistence behavior.
2. Implement the control using the shared base/ownership helpers. Keep stable
   values independent from visible labels and validate before changing state.
3. Wire it into control dispatch and the constructor exposure in
   `containers.lua`. There is no consumer `UI:RegisterControl` hook.
4. Define configuration serialization/validation if it is stateful. Invalid
   imports must not partially apply, and imports remain silent by default.
5. Handle pointer, touch, keyboard/gamepad selection, overlay dismissal, hide,
   replacement, and destruction. Use shared motion/theme primitives.
   Bind palette properties with `core.node(..., colors)` or `core.bind`; use
   token names or functions of the current theme for state-dependent colors.
   Do not capture a resolved palette in a callback. Reserve literal colors for
   content such as color-picker samples and spectrum gradients.
6. Document the API in Controls and add a focused usage example. Add meaningful
   behavioral coverage for its distinct state/input/lifecycle cases.
7. Finish and manually audit all source, documentation, example, and test edits
   before building or testing.

For a capability such as virtualization or docking, first define its lifetime,
measurement, accessibility, and data ownership contracts. A control that happens
to fit one script is not yet a stable shared interface. Keep text
navigation in the design and add no branding or built-in pages.

### Keep the agent reference discoverable

Every H2 section in this file becomes a lowercase underscore key in the generated
`runtime/ui_library_docs` module. `src/tools/gui.lua` advertises those keys in the
`ui_library_docs` schema. Add new keys there whenever adding a section here.
Do not edit `src/runtime/ui_library_docs.lua` directly.

`test/ui_library_agent.lua` checks that the tool's advertised sections match the
generated guide and that pagination reconstructs every section exactly. The
tool returns bounded UTF-8 pages; agents must follow `nextOffset` until it is
absent to read a long section completely.

## Development

Library source is separate from `src/ui`, which remains the existing client UI.
Modules in `ui-lib/src` are `return function(env) ... end` factories, using the
repository's Lua 5.1-compatible Luau dialect. Keep semantic resolution in
`theme.lua` and palette/contrast/density/shape/typography modules.
Add reusable controls here; consumer scripts should only declare controls and
implement application behavior.

Manually audit every change before automated tests, including the test code.
After reviewing build inputs, generate and inspect the outputs before running
the suites. Review each subsequent fix manually before retesting.

```bash
node tools/build_ui_lib.js
luajit tools/bundle.lua --native
node tools/build_site.js
# Manually inspect the generated bundles, manifests, guide, and catalog here.
luajit test/ui_library.lua
luajit test/ui_library_forms.lua
luajit test/ui_library_values.lua
luajit test/ui_library_profiles.lua
luajit test/ui_library_tasks.lua
luajit test/ui_library_navigation.lua
luajit test/ui_library_examples.lua
luajit test/ui_library_theme.lua
luajit test/ui_library_retired_seasons.lua
luajit test/ui_library_mobile.lua
luajit test/ui_library_appearance.lua
luajit test/ui_library_semantics.lua
luajit test/ui_library_numberinput.lua
luajit test/ui_library_readouts.lua
luajit test/ui_library_itemlist.lua
luajit test/ui_library_actions.lua
luajit test/ui_library_advanced.lua
luajit test/ui_library_data.lua
luajit test/ui_library_workflows.lua
luajit test/ui_library_shell.lua
luajit test/ui_library_compat.lua
luajit test/ui_library_agent.lua
luajit test/embedding_examples.lua
node tools/build_ui_lib.js --check
luajit tools/bundle.lua --native --check
node tools/build_site.js --check
```

These are the focused guide/library/example checks. For broader client/runtime
changes, follow the [native verification sequence](CODE_WORKSPACE_TESTING.md)
with `node tools/test_native.js`. Its `--skip-images` flag omits the dedicated
image-input suite when image verification is
out of scope; the verification report lists that omission. The bridge scenario
runner accepts the same flag and suppresses screenshots and image-specific suites.

The UI build emits `dist/uai-ui.lua`, a SHA-256 manifest, and
`src/runtime/ui_library_docs.lua` generated from this guide. The generated guide
backs the offline `ui_library_docs` tool, so agents can read the exact API without
network access. Never hand-edit generated artifacts. Rebuild the main client
after changing the guide or agent instructions.

The behavioral tests execute the actual distributed library with the repository's
Roblox mock, including mouse/touch ownership, value validation, config round-trips,
callback failures, replay, and cleanup. Native Roblox rendering, OS keyboard
behavior, and actual gamepad focus still require in-client validation.
