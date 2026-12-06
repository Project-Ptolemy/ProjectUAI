# Project UAI 4.2.0

December 6, 2026. This release covers the Roblox client and Cowork bridge.
The Windows launcher is 4.1.1, Android relay 3.7.2, UI LIB 1.6.0 and
embedding SDK 1.1.0.

## Chat that keeps the answer in view

In Roblox and Cowork, **Worked for** opens a turn's progress updates,
reasoning and tool calls in order. Each call opens to its input and result.
The answer sits below the work summary. Completed answers remain visible when
a follow-up is queued, and selecting a progress update in conversation search
opens its work row.

## When a reply stops early

Chat Completions, Messages, Responses and Gemini report when a provider
finishes without an answer or tool call. When an output limit stops generation,
UAI shows the partial answer and a separate notice. Explicit reasoning blocks
stay in the reasoning section. Responses can retain reasoning delivered only
in streamed deltas.

When a provider sends a final stream event and leaves the HTTP connection
open, Cowork allows up to five seconds for trailing usage and errors before
settling it. Generation before that event retains the existing waiting policy.

## Other changes since 4.1.1

- UAI reserves one instance per Roblox client through startup, replacement and
  unload, including in isolated globals. A clean teardown releases ownership.
  See [embedding](EMBEDDING.md).
- If Cowork or Android relay reports a missing result, the client checks the
  relay instance and rechecks the original job once. The lookup keeps the same
  preview cursor and reports a confirmed restart without a second inference
  submission. See [relay behavior](MOBILE_COMPANION.md).
- The project README includes the ScriptBlox review badge.

## Getting the update

Reload the Roblox client from the published script to use 4.2.0. The 4.1.1
Windows launcher already supports installing the matching Cowork bridge
update. Refresh an open Cowork browser tab after the bridge updates. The
launcher's **Copy client script** supplies the client bundled in that
executable, so use the published script to get the current client.
[Getting started](GETTING_STARTED.md) · [Bridge updates](../bridge/README.md#automatic-updates)

The `v4.2.0` release includes `uai.lua`, `uai.manifest.json`,
`bridge-release.json` and `uai-bridge-package.json`. New Windows installs use
the 4.1.1 executable and receive the bridge update automatically.
[Download for Windows x64](https://github.com/Project-Ptolemy/ProjectUAI/releases/download/v4.1.1/UAI-Bridge-4.1.1-win-x64.exe)
