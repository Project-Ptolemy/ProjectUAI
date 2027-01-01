# Project UAI UI LIB

An independent, responsive Roblox UI library with neutral defaults, semantic
palettes, adjustable density/shape/type, and reusable application controls.

```lua
local UI = loadstring(game:HttpGet("https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai-ui.lua"))()
```

- [API and agent guide](../docs/UI_LIBRARY.md)
- [Embedding, state binding, and application patterns](../docs/UI_LIBRARY.md#embedding)
- [Full UAI embedding reference](../docs/EMBEDDING.md)
- [Custom assistant workbench](../examples/embedding/README.md)
- [Starter script](examples/starter.lua)
- [All-controls showcase](examples/showcase.lua)
- [Forms, profiles, debouncing and activity examples](examples/README.md)
- [Validated forms](../docs/UI_LIBRARY_FORMS.md), [profile storage](../docs/UI_LIBRARY_PROFILES.md), and [owned work](../docs/UI_LIBRARY_LIFECYCLE.md)
- [Appearance preferences](../docs/UI_LIBRARY_APPEARANCE.md), [structured readouts](../docs/UI_LIBRARY_READOUTS.md), and [lists/actions](../docs/UI_LIBRARY_COLLECTIONS.md)
- [Built library](../dist/uai-ui.lua) and [SHA-256 manifest](../dist/uai-ui.manifest.json)

Manually review changes, build with `node tools/build_ui_lib.js`, and inspect the
outputs before checking with `luajit test/ui_library.lua`. Follow the full
verification sequence in the guide after client or documentation changes.
The library owns layout, input, state and cleanup; scripts own application logic.
Navigation and action labels use text, and the library draws its own
window-control glyphs. A window contains only what the script declares: no
branding, player profile or settings page. Minimizing rolls the window up into its
title bar, and `window:Hud` shows a small status readout above the game.

`SetAppearance`, `GetAppearance` and `ResetAppearance` cover palettes, contrast,
density, shape, typeface, tab headings, text size and motion. Configuration
profiles retain the full appearance.

Mobile windows leave space for the game by default and resize with a 44px touch
grip. `SetSize`, `GetSize`, and `ResetSize` expose sizing preferences while the
library handles safe insets, rotation, and keyboard obstruction.

`GetTheme()` and `ToggleTheme()` complement `SetTheme()`; `ThemeToggle = true` adds
a header button and `Search = true` a filter field.

UI LIB 1.7.0 is a new design on the same v1 API. Existing scripts and saved
configuration work without edits; see
[Moving from 1.6](../docs/UI_LIBRARY.md#moving-from-16) for what looks different.
1.7.1 lets the Return key start new lines in `MultiLine` inputs on phones and tablets.

1.8.0 adds `Table`, `Chart`, `Log` and `RangeSlider`, two-column pages, tab groups and
badges, `DependsOn` rules, `AutoSave`, a finder across all tabs, and `Prompt` and `Ask`
dialogs. The [dashboard example](examples/dashboard.lua) shows them together. All of it
is opt-in.

1.9.0 adds `PlayerDropdown`, `ProfileManager`, row menus in `Table`, `Confirm` on buttons,
and notifications that update in place with progress.

1.10.0 adds `Stats` tiles, `window:KeybindList()` and one action in a section heading.

1.11.0 adds `SortList`, `VectorInput` and the `CodeInput` editor. The
[editor example](examples/editor.lua) is a small script pad built from them.

1.12.0 adds `Tree`, undo and redo with `History = true`, and finder commands with
`window:Command`. The [explorer example](examples/explorer.lua) uses all three.

Use the library independently for a script UI, or pass it into a view factory
alongside a live UAI client. `Parent` chooses the owned ScreenGui's parent; it
does not dock a window into a Frame. Keep model state outside controls, use
silent setters for reflection, and register view resources with `window:Give`.
The guide covers local ModuleScript loading, configuration, asynchronous work,
responsive layouts, and adding reusable capabilities under `src/`.

UI LIB 1.5.0 adds required/pattern/custom input validation, explicit draft commits,
atomic form snapshots and updates, named profile listing/deletion, and owned
Delay/Debounce helpers. `Reveal` opens the destination field for error recovery.
Tabs, sections, action wording and badge tones update through public methods.
The v1 configuration format remains compatible; loading preferences is silent
unless the caller explicitly requests callbacks.

Appearance options include Neutral, Graphite, Ocean, Forest and Rose palettes, High contrast,
Compact/Comfortable/Spacious spacing, named corner shapes and built-in font
families. `NumberInput`, `TextView`, `ItemList`, `ActionGroup`, `Callout` and
`KeyValue` cover numeric drafts, selectable output, paged collections and
structured readouts. The [workspace example](examples/workspace.lua) combines them.
