# Project UAI 4.2.5

December 26, 2026. Roblox client and Cowork bridge: **4.2.5**. Windows desktop
launcher stays at **4.2.2** and Android companion stays at **3.7.2** (version code 9).

- **Chat Completions tool calls** that fail with HTTP 400 because function tools
  conflict with the model's default `reasoning_effort` now retry on `/v1/responses`
  instead of failing outright. This covers Responses-capable routes and bounded
  fallback on other OpenAI-compatible gateways; `reasoning_effort` is never
  stripped or permanently disabled for this refusal.
- **UAI Relay companion 599 failures** (`Could not confirm relay submission;
  stopped without resubmitting inference.`): the companion refuses new jobs with
  `503 "at capacity; retry shortly"` once four jobs are active. Instead of giving
  up after about two seconds and hiding that reason, the client now retries
  capacity refusals with backoff for up to 25 seconds and recovers gracefully.
  The fix lives in the client over relay protocol `2`, so it works immediately
  with an already-installed **3.7.2** companion app.
- **Relay receipt recovery and diagnostics** check whether the relay already
  accepted an unacknowledged POST by job ID before re-POSTing the same ID, handle
  local mobile/executor HTTP slot contention more patiently, and report specific
  causes (companion active job limit, companion update pause, stopped companion
  service, or local transport) with clear retry guidance.
- **Clearer relay refusals and bridge limits** surface nested relay error messages,
  and the bridge reports oversized request bodies as HTTP 413 with a
  machine-readable capacity code (`inference_capacity`) on 503 refusals. The
  bridge updates independently to **4.2.5** on existing compatible launchers.
- **WebSocket saturation fallback** returns immediately to HTTP when all four
  native socket workers are busy instead of blocking a fifth socket request in
  rate admission.
- **Code workspace** layout recovers cleanly if a view update fails, switching
  panels never shows Chat and Code together, and the file tree removes per-row
  delete buttons while keeping confirmed deletion in the toolbar, context menu
  and menu with untruncated toolbar hints. **Show failures** in tool runs is now
  a bordered control with a failure count and open/hide state.
- **Models and prompts** ship the refreshed December 25 model lists and pricing
  (including GPT-6.3 Astra, Claude Opus/Sonnet 5.6 and Gemini Helium traits) and
  script header / Luau naming prompt rules in their first client release since
  4.2.2.

Why native app versions did not bump: neither the WPF desktop shell nor the
Kotlin companion runtime changed in 4.2.5, so 4.2.5 does not publish
version-number-only desktop or Android installers. Existing **4.2.2** desktop
launchers update the bridge to **4.2.5** and load the updated client script.
Embedding SDK stays **1.1.0**, UI LIB stays **1.6.0** (archived for new agent work
as of 4.2.2), and relay protocol stays `2`. The 4.3.0 plan is postponed and not
part of this release.

Reload from the published script to update. [Roblox client](https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai.lua)

If you do not have the desktop launcher yet, download the existing Windows launcher (bridge auto-updates to 4.2.5): [UAI Bridge 4.2.2](https://github.com/Project-Ptolemy/ProjectUAI/releases/download/v4.2.2/UAI-Bridge-4.2.2-win-x64.exe).
