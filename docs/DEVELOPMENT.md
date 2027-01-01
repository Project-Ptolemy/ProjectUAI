# Development workflow

Read [AGENTS.md](../AGENTS.md) and [SPEC.md](../SPEC.md) before changing the client.
Source modules use a LuaJIT-compatible Luau dialect and one factory per module:
`return function(env) ... end`. Runtime modules do not depend on UI or transport.
The established client UI uses `src/ui`; new script interfaces use
[Project UAI UI LIB](UI_LIBRARY.md).

## Repository map

| Path | Responsibility |
| --- | --- |
| `init.lua` | Bootstrap and client lifetime |
| `src/runtime/` | State, storage and reusable runtime policies |
| `src/net/` | HTTP, relay, bridge and transport adapters |
| `src/provider/` | Provider catalog, credentials, models and protocol behavior |
| `src/agent/` | Conversations, prompts, permissions, tool dispatch and accounting |
| `src/tools/` | Model-facing tools |
| `src/ui/` | Existing Roblox application |
| `ui-lib/` | Standalone script UI library and examples |
| `vault/` | Reviewed Markdown starters for the native Master Vault |
| `mods/` | Portable visual and full-access script mod examples |
| `bridge/`, `desktop/` | Browser/local bridge and Windows launcher |
| `test/` | Offline behavior and native syntax harnesses |
| `tools/` | Deterministic generators and verification commands |

## Review, build, inspect, verify

Manually review every changed source, test, guide, example and build input first.
Then build affected artifacts, inspect their outputs, and run checks that exercise
the change. Review each fix before rebuilding and rerunning affected checks.
Generated bundles, manifests and embedded references are never hand-edited.

For UI library or its guide changes, after input review:

```text
node tools/build_ui_lib.js
```

Inspect the generated bundle, manifest and embedded guide; then run:

```text
luajit test/ui_library.lua
node tools/build_ui_lib.js --check
```

For client changes, build after review:

```text
luajit tools/bundle.lua --native
```

For model metadata changes, first review the captured feeds and official corrections,
refresh and review `tools/data/model_metadata.json`, then run
`node tools/sync_pricing.js`. Inspect `src/provider/model_data.lua` before bundling.
The client build does not refresh model catalogs or generate their Lua snapshot.

The bundle build also invokes `tools/build_master_vault.lua` to generate the
read-only starter module from `vault/`. Review every changed starter and metadata
input first. User notes live under the executor's `UAI/vault/notes/` and are never
build inputs or update targets.

Inspect `dist/uai.lua`, its manifest and any generated guide reference. Then run:

```text
luajit test/check.lua --native
luajit tools/bundle.lua --native --check
luajit test/run.lua --native
```

Add the relevant focused suites from `test/`. Use the official `luau-compile --null`
for actual Luau syntax where available. `LUAJIT`, `LUAU_COMPILE` and `PYTHON` override
tool paths in the native runner. Its independent crypto interoperability stage needs
Python's `cryptography` package with AESSIV support and supplies the JSON oracle's
fixture input; the CPU benchmark is reported as a separate stage.
The full `node tools/test_native.js --verify-only` workflow is available for deliberate
whole-client verification after output review; it need not run after every small fix.

To compare vault setup and unlock times, run `lune run test/credential_engine_benchmark.luau`.
It creates and opens the same synthetic vault with bundled Luau and a local
SHA-256 stand-in for Roblox's EncodingService. It also checks key equality and wrong-password
rejection. Timings include Lune's digest conversion and exclude frame waits.
Measure in Roblox to establish actual device latency.

The root website sources are `index.html`, `style.css` and `script.js`.
After client/catalog and website input review, `node tools/build_site.js` generates
catalog regions and exact `docs/` publishing mirrors. Inspect them, then use
`node tools/build_site.js --check`, `python test/site_static.py`, and the browser
suite where Playwright is available.

See [bridge development](../bridge/README.md) for its package and test commands.
Keep Playwright/Chromium and downloaded tools outside tracked source. Preview
screenshots approximate layout; use [host scenarios](CODE_WORKSPACE_TESTING.md)
for native rendering, input, performance and executor behavior.
