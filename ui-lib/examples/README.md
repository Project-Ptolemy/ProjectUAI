# UI library examples

Run these scripts in a client that supports `loadstring` and HTTP, or replace the
single entry loader with your reviewed ModuleScript. Each example loads the
published `main` bundle; pin a reviewed commit for reproducible deployments.

| Example | Workflow |
| --- | --- |
| [starter.lua](starter.lua) | A small tool with a button and keyboard shortcut |
| [showcase.lua](showcase.lua) | Controls, a status HUD, player choices and profiles |
| [forms.lua](forms.lua) | Required fields and an atomic Apply action |
| [profiles.lua](profiles.lua) | List, save, restore and explicitly delete named preferences |
| [debounce.lua](debounce.lua) | Search a live player list with owned, delayed updates |
| [activity.lua](activity.lua) | Coalesce heartbeat updates and clean up subscriptions |
| [workspace.lua](workspace.lua) | A searchable checklist with numeric review counts, selectable output, grouped actions and structured status |
| [dashboard.lua](dashboard.lua) | Two columns, tab groups, a live chart, a sortable table, a log, dependent settings, a finder and automatic saving |
| [editor.lua](editor.lua) | A code editor that runs its script, output in a log, a drag-to-sort list and vector fields |
| [explorer.lua](explorer.lua) | A tree of live instances that loads as it opens, finder commands and undo |

Rerunning an example replaces only its own window. Closing a window releases its
callbacks, subscriptions, and scheduled updates. The library supplies appearance,
layout and input; the scripts contain domain logic.

Use the [API guide](../../docs/UI_LIBRARY.md) for exact return values and the
[embedding workbench](../../examples/embedding/README.md) to connect an AI client.
