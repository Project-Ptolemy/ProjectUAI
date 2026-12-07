# Project UAI UI LIB archive

Project UAI 4.2.2 paused UI LIB authoring support in the agent. Existing
scripts can keep loading UI LIB 1.6.0 at the published `dist/uai-ui.lua` URL.

- [Standalone bundle](../../dist/uai-ui.lua) and [SHA-256 manifest](../../dist/uai-ui.manifest.json)
- [Library guide](../../docs/UI_LIBRARY.md), [source](../../ui-lib/), and [examples](../../ui-lib/examples/)
- [Former agent scripting guidance](SCRIPT_UI_GUIDANCE.md), [generated offline reference](ui_library_docs.lua), and [former Vault starter](../../vault/ui-library-lifecycle.md)

To restore the integration, review the commented prompt and tool in
`src/agent/prompt.lua` and `src/tools/gui.lua`, and return the generated reference
output to `src/runtime/ui_library_docs.lua`. Review the archived interface
scaffold in `src/runtime/project_scaffold.lua`, its Code and tool options,
and the archived entry in `vault/catalog.json` before exposing them again.
Review authoring guidance in `AGENTS.md`, the scripting guide, and the website
alongside the restored capabilities. Rebuild the library reference, client and site.
