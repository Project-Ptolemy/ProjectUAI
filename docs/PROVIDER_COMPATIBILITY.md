# Provider compatibility and WebSockets

Applies to **4.1.1**, November 22, 2026.

UAI implements **Chat Completions**, **Anthropic Messages** and **Google Gemini**,
plus a dedicated **Responses** path for five verified direct OpenAI IDs and
supported OpenCode and AgentRouter models. Custom
providers can select their matching protocol. This is protocol compatibility, not a guarantee that
every model, server version, account or proprietary API works.

The compatibility checks use synthetic HTTP responses and socket events. They
need no running models, API keys or paid inference. Live server availability,
model quality, tool-call accuracy, executor networking and TLS are outside that
coverage.

## Provider setup and model discovery

Initial use requires password setup or the explicit **Continue without encryption**
choice before inference or discovery, including public no-key and free
routes. With a vault, every execution requires unlock, including `ui = false`
embedding. A saved unprotected-storage choice skips future password prompts and
stores keys with reversible byte encoding. The gate preserves existing credentials
for verified migration; see [API key security](API_KEY_SECURITY.md).

The [individual setup guides](providers/README.md) cover provider migration,
local/custom endpoints, key management and model discovery,
along with Vercel AI Gateway,
Perplexity Orchestrator, FriendliAI Model APIs, Venice, Nscale, Arcee AI and
AI/ML API. Each guide names the exact preset, account/key requirements, catalog
route and documented limits. Vercel's free-tier credits apply only to eligible
models; the public catalog also contains paid models. AI/ML API's documented
free tier is currently paused.

Catalog discovery is separate from inference authentication and funding. Several
providers expose public catalogs, so a successful fetch does not validate a key
or establish access to every returned model. The provider editor and model menus
support multiword search; refresh and manual entry stay available after an empty
search. Query credentials are omitted from connection summaries and loading text.

Generic model lists retain valid IDs without guessing capabilities from their
names. Manual entry, selection and discovery accept one UTF-8 ID of at most
160 bytes without control characters. Catalogs are bounded to 10,000 rows and
report invalid or truncated entries. A successful empty refresh clears stale
discovery without replacing manually saved choices. On four exact documented routes UAI reads an
explicit API kind: AI/ML API `type: openai/chat-completions`, Vercel
`type: language`, FriendliAI `mode: chat`, and Venice `type: text`. Explicit other
kinds are omitted and the discovery note reports how many were hidden. Untyped
entries and manually entered IDs remain available. These rules do not interpret
vendor fields on custom hosts, alternate ports or different API paths. Chat
compatibility still does not establish tools, vision or reasoning support.

Cloudflare Workers AI keeps Chat Completions under
`https://api.cloudflare.com/client/v4/accounts/<account-id>/ai/v1`, but that prefix
has no OpenAI `/models` endpoint. UAI fetches the account's
[`/ai/models/search` catalog](https://developers.cloudflare.com/api/resources/ai/subresources/models/methods/list/)
and uses each record's model `name`, omitting explicit tasks other than
Text Generation. Discovery owns page/per-page parameters, retains the token and
other configured queries, and reads at most ten pages or 10,000 rows. Custom
origins and paths keep normal `/models` discovery. The inference URL and manually
saved choices stay intact.

Chat and Responses requests keep at most 128 tool declarations by default.
When more tools are available, `uai_tool_catalog` exposes the remaining names,
their exact schema pages and a call action. The native dispatcher retains the
original tool permissions, scope and execution receipts. This replaces the
earlier cutoff that made later tools inaccessible. OpenCode compatibility
declarations are reserved only for OpenCode routes.

## Response speed and reasoning display

New configurations use Low effort on supported reasoning models. Older saved
choices remain effective; select **Settings → Agent → Effort → Low** to change
them. Higher effort can help difficult tasks but may delay the first response.
Provider default omits the field; it does not disable thinking. Raw provider
parameters can override the effort setting, and unsupported models may ignore it.
The model modal exposes the same global setting for documented models and for
any model with **Options → Reasoning support** enabled. Known scales remain
clamped; enabling an unknown model does not establish its accepted effort levels.

There is no 5,999-token thinking cap. Retained transcript fields are bounded to
24,000 bytes, which the old display divided by four to estimate tokens. Clipped
reasoning now says **Excerpt**. Other estimates say **tokens shown**: provider
summaries and visible text do not measure internal reasoning or billed usage.
The reply allowance, known context window and provider limits still apply.
Live answer and reasoning previews have separate limit flags, so a long answer
cannot label an otherwise complete reasoning trace as an excerpt.

Every step of a conversation resends the previous request unchanged and adds to its
end, so providers can bill the repeated part at their cache rate. Changing facts such
as todos, memory and the date travel with the newest message instead of the
instructions. UAI also sends the cache hint a host documents: OpenAI, Azure, xAI,
Mistral, Together, Fireworks and Moonshot get `prompt_cache_key`; OpenRouter gets
`session_id` and, for Claude, `cache_control`; Vercel, Requesty, NanoGPT and Morph get
their own fields. DeepSeek, Gemini and the others cache by themselves. Set a hint to
`false` in the provider's raw parameters to leave it out. Compaction, a different
model or a changed set of tools starts a new cache. Buffered executor HTTP delivers the response at completion;
UI changes cannot expose tokens before delivery. Native requests still have a
300-second maximum, regardless of a higher configured wait. Connected Cowork
inference has no overall client or bridge time limit; its individual status polls
stay short and Stop remains available. Direct/companion timeout settings do not
shorten Cowork requests, and the old bridge timeout setting is retired.

The bridge reads provider SSE incrementally and pushes received deltas to the
browser. Updated native clients also receive text/reasoning preview pages from
the bridge's existing status endpoint, at roughly one-second intervals while the
request runs. A cursor prevents repeated text after a lost poll. Missing retained
frames or a preview limit leaves a labelled excerpt until the full final arrives.
Tool arguments, Gemini signatures and usage are parsed from the authoritative
completed response. Old bridges and the companion retain their completed-body
protocol. Buffered responses never acquire artificial typing or preview replay.
Relay waiters have their own bounded admission count; only actual native HTTP
calls consume native connection slots. Local bridge calls can wait for an
available slot within their existing short call budget.

Stream failures preserve the provider's error code and message when supplied,
including plain-text `event: error` responses. Details are redacted and bounded.
An error after partial text still fails the request; it cannot cause a duplicate
socket/HTTP dispatch or execute a partially delivered tool call.

## Model prices and limits

The reviewed December 28, 2026 catalog contains 2,388 model entries across 30 providers,
including provider-specific text-token prices and context/reply limits.
Its source cutoff is **2026-12-28T20:03:50.114Z**. The committed snapshot retains
38 provenance records from five catalog feeds and 33 reviewed primary references.
[Models.dev](https://models.dev/api.json) supplies the main catalog, including
OpenCode's current free-model limits; [LiteLLM](https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json)
fills exact provider gaps. [OpenRouter](https://openrouter.ai/api/v1/models) and
[Kilo](https://api.kilo.ai/api/gateway/models) supply their own route prices.
[Cline's promotion feed](https://api.cline.bot/api/v1/ai/cline/recommended-models)
establishes a zero token rate for its exact free IDs. Metadata enriches discovered
or manually entered models, and the endpoint supplies its own model list.

OpenRouter retains 491 entries, including 481 with published text-token estimates.
Kilo's 482 catalog entries apply only to its supported HTTPS gateway routes.
Zero price placeholders without an explicit free flag remain unknown. Cline
prices apply only to its reserved desktop bridge route, and the bridge still
checks current free availability before every request. Promotions and account
allowances can change after this dated snapshot.

The current Cline promotion is `cline-free/nemotron-3.5-super-vl`.

Moonshot, Z.ai, MiniMax, Xiaomi, LongCat, StepFun, Inception, DashScope, Cohere,
Morph, DeepInfra, Nebius, Baseten, Novita and SiliconFlow have direct prices on their
international pay-as-you-go hosts. Their mainland hosts bill in yuan, and coding plans
are subscriptions, so neither gets an estimate.

Prices are estimates in USD per million text tokens. Documented cache rates and
long-context tiers apply to usage estimates. Special service tiers, request fees,
image/audio charges, taxes and account discounts are outside these estimates.
Unknown endpoint prices remain unknown, and a free route never sets the price of
its paid counterpart. A personal key does not establish a known price.

Reviewed primary corrections live in `tools/data/model_official.json` and win
only for their exact provider/model IDs. They do not infer snapshot names or
reuse direct-provider prices on resellers.

| Direct model | Input / output USD per million | Documented limits and rate conditions |
| --- | --- | --- |
| `gpt-6.2-astra` | 8 / 40 | 1,050,000-token window, 922,000 input, 128,000 output. Above 272,000 input tokens, 16 / 60 applies to the full request. |
| `gpt-6.2-sol` | 2 / 10 | Same limits as Astra. Above 272,000 input tokens, 4 / 15 applies to the full request. |
| `gpt-6.1-terra` | 1 / 5 | Same limits as Astra. Above 272,000 input tokens, 2 / 7.5 applies to the full request. |
| `gpt-5.6-sol`, `gpt-5.6` | 5 / 30 | Same limits as Astra. Above 272,000 input tokens, 10 / 45 applies to the full request. |
| `claude-fable-5-2`, `claude-mythos-5-2` | 8 / 40 | 1,000,000-token window and 128,000 output. Cache reads cost 0.2 and five-minute writes cost 10. Mythos requires eligible verified organizations. |
| `gemini-4-carbon`, `gemini-4-argon` | 4 / 20 | Native nonstreaming requests have a separate 32,768 output limit. Argon API calls route to Carbon at the same rates from December 15. |
| `gemini-4-neon` | 3 / 15 | 1,048,576-token window and 65,536 synchronous output. Implicit cache reads cost 0.15. |
| `gemini-4-hydrogen` | 1.5 / 7.5 paid tier | Published account free allowances do not establish that every keyed request is free. |
| `deepseek-flash`, `deepseek-v4-flash`, `deepseek-v4-flash-vision-exp`, `deepseek-v4-pro` | Flash 0.3 / 1.2, Pro 1.32 / 3.96 at peak; half that off-peak | 1,048,576-token window and 393,216 output. Cache reads cost 0.006 and 0.044 at peak. Peak is 01:00-04:00 and 06:00-10:00 UTC, Monday to Friday. Chinese public holidays are billed off-peak, but estimates do not know them and read high. |
| `gemini-3.8-flash`, `gemini-3.6-flash` | 0.75 / 3.75 until December 31, 2026, then 1.5 / 7.5 | Estimates change on that date. Models that Google redirects to these follow the same rates. |

Terra's documented cache-read/write rates are 0.05 / 1.25 at base and 0.1 / 2.5
above its input threshold, with 30-minute cache writes. Claude's one-hour cache
writes and other special billing categories are outside the five-minute estimate.
Direct GPT-5.6 Sol and Gemini 4 Carbon/Argon use the documented Standard rates
after their November promotions ended. Reseller estimates retain their own
published scope.

OpenRouter's `min_prompt_tokens` boundary is inclusive. Its 272,000-token Terra
tier therefore starts at 272,000, while the direct vendor's documented
"above 272,000" tier starts at 272,001. Missing tier cache categories inherit
the published base category. Duplicate or incomplete thresholds and unsupported
conditions become unknown. OpenRouter's `minimax/minimax-m3.1-flash` uses a UTC
schedule. Its catalog metadata includes model limits.

Maintainers first capture and manually review the catalog feeds, primary model
references and `tools/data/model_official.json`, including each receipt's HTTPS
URL, SHA-256 and retrieval timestamp. The primary review day must match those
captured UTC timestamps. Reuse reviewed captures without refetching them:

```powershell
node tools/sync_pricing.js --refresh --sources-dir refer/model-refresh-2026-12-28
```

That command verifies feed and primary-document bytes against their receipts and
authored primary provenance, then writes only `tools/data/model_metadata.json`.
For a new review, capture the new evidence and update the primary input first;
plain `--refresh` fetches current catalog feeds and requires a matching primary
review day. Review the resulting snapshot before generating Lua with
`node tools/sync_pricing.js`.
The refresh may include a sanitized CLI catalog using `--opencode-catalog <file>`
and `--opencode-version <version>`. Inspect `src/provider/model_data.lua` before
verification; `node tools/sync_pricing.js --check` checks freshness offline.
Rebuild the client after any catalog change.

The December 28 review used these primary model and request references.

- [GPT-6.2 Astra](https://developers.openai.com/api/docs/models/gpt-6.2-astra.md),
  [GPT-6.2 Sol](https://developers.openai.com/api/docs/models/gpt-6.2-sol.md),
  [GPT-5.6 Sol](https://developers.openai.com/api/docs/models/gpt-5.6-sol.md)
- [GPT-6.1 Terra model](https://developers.openai.com/api/docs/models/gpt-6.1-terra.md),
  [release announcement](https://openai.com/index/introducing-gpt-6-1-terra/),
  [OpenAI pricing](https://developers.openai.com/api/docs/pricing.md)
- [Claude Fable 5.2](https://platform.claude.com/docs/en/models/fable-5-2/overview.md),
  [Claude Mythos 5.2](https://platform.claude.com/docs/en/models/mythos-5-2/overview.md)
- [Gemini 4 Neon](https://aistudio.google.com/docs/models/gemini-4-neon),
  [Google pricing](https://ai.google.dev/gemini-api/docs/pricing),
  [DeepSeek pricing and scheduled rates](https://api-docs.deepseek.com/quick_start/pricing)

## Direct OpenAI Responses

On the exact HTTPS `api.openai.com/v1` route, UAI proactively uses `/responses`
for every GPT-6 or later text model, and for GPT-5.1 through GPT-5.6 including their
Pro, Codex, mini, nano, Terra, Luna and Cyber variants. Dated snapshots follow their
model. GPT-4, `chat-latest` and other chat aliases stay on Chat Completions. GPT-6.2
Cyber also needs OpenAI's approval and its `access_programs` value in raw parameters.

The system prompt is sent as a developer message at the start of `input`. GPT-6.2 and
later place `instructions` after the conversation and bill them uncached every time.
Cache writes are read from `cache_write_tokens` and priced at their own rate.

An organization that is not verified may be refused thinking summaries or streaming.
UAI then leaves out the refused option, sends the request again and remembers it for
that endpoint and model. `gpt-5.5-pro` and `gpt-6.2-cyber`
are always asked for a whole reply. The model picker hides speech, picture, embedding
and search entries of the official OpenAI list; an ID can still be entered by hand.

The saved API remains Chat Completions or its legacy default; standard port 443
and full official `/chat/completions` or `/responses` URLs are supported.
Endpoint replacement retains configured query parameters. Namespaced aliases,
alternate ports, custom paths/hosts and other API kinds do not inherit this routing.
Custom Chat routes keep their protocol.
Direct raw `model` overrides must match the selected model; a mismatch fails
before dispatch so returned opaque state cannot be saved under another model's scope.

OpenAI documents tool calling through Responses for GPT-6.2 Astra and Sol,
GPT-6 Astra, GPT-6.1 Sol and Terra. Sol 6 and Luna also need Responses for
reasoning with tools. Direct requests default to `store=false`, follow the
resolved streaming preference and request
`reasoning.encrypted_content` in `include`, even when Show reasoning is off.
Compatible raw include entries are retained. Human-readable reasoning summaries
use `auto` only when enabled. The legacy UAI gateway socket is unavailable for
these requests; they use HTTP or the selected bridge/companion transport.

Effort uses `reasoning.effort`. The GPT-6.2 models, GPT-6 Astra and GPT-6.1 Sol
accept low, medium, high, xhigh and max. Terra, Sol 6 and Luna also accept none.
With reasoning enabled, unsupported sampling and logprob fields are omitted,
including `message.output_text.logprobs` from include. An explicit manual sampling
override remains effective.
Tool definitions and named choices use the flat Responses shape. Function
schemas default to `strict=false` so optional arguments remain optional;
explicit strict settings survive. Documented and temporary output limits apply
after raw provider/request overrides and after declaration-limit repair.

The complete provider output array is copied and replayed in its original order,
including encrypted reasoning and matching function calls, through normal context
saves and reloads. Replay requires the same endpoint, query, protocol and model.
Its persisted scope is a domain-separated SHA-256 comparison token; URL query
credentials are never copied into that scope. A changed scope translates the
ordinary conversation without replaying foreign opaque items.

Each retained output array is limited to 256 items, 2 MiB encoded data, 16,384
structure nodes, depth 16 and 256 fields per table. Malformed, cyclic or oversized
saved state fails before dispatch. Invalid final output fails before returned
tools can reach the agent. Incomplete streams, provider errors and uncertain
transport outcomes retain the existing terminal no-replay behavior.

- [Current GPT request compatibility](https://developers.openai.com/api/docs/guides/latest-model.md)
- [Stateless encrypted reasoning and tool continuations](https://developers.openai.com/api/docs/guides/reasoning.md)

## Current Anthropic thinking controls

Direct `claude-fable-5-2` and `claude-mythos-5-2` Messages requests use adaptive
thinking, omit unsupported sampling and offer five effort levels with high as
the provider default. Provider default omits the effort override and keeps
thinking enabled. On the exact official Anthropic route, disabled/budget thinking,
`budget_tokens` and forced any/named tool choices are rejected during preparation
before HTTP dispatch. Auto and None remain supported. Raw `params` and `extra`
retain precedence and receive the same validation. Reseller IDs and custom routes
retain their own request behavior.

## Image input

PNG, JPEG and WebP attachments from the web bridge are delivered as actual image
content: Chat Completions receives `image_url` data URLs, Messages receives
base64 `image` blocks, Gemini receives native `inlineData`, and the supported
Responses path receives `input_image` blocks. Select a model and endpoint that support vision. Text-only
models remain usable for conversations without image attachments.

Reload the updated game client and restart the updated bridge to enable this
capability. Image-bearing requests use the bridge relay in both Game and Web
runtime, keeping image bytes outside Lua and the transcript. The bridge keeps
images in memory for 15 idle minutes; deletion, expiry or restart requires
reattaching a current image. An unavailable image in an earlier user turn is
replaced with an explicit text notice so subsequent text turns can proceed.

## Local servers

Leave **Gateway socket URL** empty for these ordinary HTTP connections.

| Server / preset | Default base URL | Authentication | Tool requirements |
| --- | --- | --- | --- |
| Ollama | `http://127.0.0.1:11434/v1` | None for local models | A model supporting tools. UAI omits default `tool_choice` and `parallel_tool_calls`; explicit overrides remain possible. |
| LM Studio | `http://127.0.0.1:1234/v1` | None by default; Bearer if server auth is enabled | A suitable model and chat template; support varies by model/runtime. |
| vLLM | `http://127.0.0.1:8000/v1` | None by default; Bearer if `--api-key` is configured | A chat template, an appropriate tool-call parser and automatic tool choice enabled on the server. |
| llama.cpp | `http://127.0.0.1:8080/v1` | None by default; Bearer if `--api-key` is configured | A compatible model/template, often with `--jinja`; parser support depends on the model. |
| SGLang | `http://127.0.0.1:30000/v1` | None by default; Bearer when server auth is configured | The model's chat template and tool-call parser. |
| Other compatible servers/proxies | Enter their documented base URL under Custom endpoint | Match the server configuration | Must implement a supported protocol, including tool-result replay for agent use. |

The local preset label does not decide reachability. UAI checks the actual URL:
loopback, private IPv4/IPv6, `.localhost`, `.local` and single-label hosts require
an executor HTTP function. A public URL entered in a local preset is treated as
public; a custom localhost URL is treated as local. `localhost` refers to the
machine making the request. A remote container, VM or LAN server needs its
reachable address and port. A server's bind address such as `0.0.0.0` is not the
normal client address; use loopback or its actual interface address.

Fetch models after the server is running, or enter its exact model/deployment id.
UAI does not invent model names. Generic discovery keeps embedding IDs; Google's
native catalog explicitly identifies generation methods, so embedding-only entries
are excluded there.
An ordinary text reply does not prove tool support. Agent use also needs a model
and context window large enough for the selected tools and conversation.

Ollama's native `/api/chat` and `/api/generate`, OpenAI
Realtime, unsupported Responses endpoints, legacy Completions, Bedrock's native API and other proprietary
formats are not adapters in this client. Use a compatible surface or an external
adapter. Known mismatched native paths produce an actionable diagnostic.

## Native Google Gemini

New **Google Gemini** connections use `https://generativelanguage.googleapis.com/v1beta`
with the **Google Gemini** protocol and `x-goog-api-key` authentication. Existing
connections to `/v1beta/openai` keep their saved Chat Completions protocol and Bearer
authentication. Native discovery follows up to ten pages (10,000 entries), removes
the `models/` resource prefix, and keeps models that declare generation support.

The adapter sends native system instructions, JSON Schema function declarations,
parallel function calls and ordered function responses. It accepts complete JSON
responses and SSE, separates reasoning summaries from answer text, and counts
thinking and cached input tokens. It rejects incomplete or failed streams before
any returned tool can run. Native HTTP still receives a buffered body; bridge
streaming can show incremental progress. These paths do not implement Google's
separate Live, Interactions, audio/video generation or image-generation interfaces.

Image input uses the existing session-owned bridge references. The bridge replaces
them with `inlineData` immediately before the provider request; session history
does not contain base64 picture data. Gemini's signed model parts persist with
their exact signed boundaries and endpoint/model scope so a restored tool exchange
can continue. Signatures from another model or endpoint are never reused.

Documented Gemini 3 and Gemini 4 effort controls map to native `thinkingLevel`.
Gemini 2.5 uses `thinkingBudget`. Gemini 3 and later always receive a
`thinkingLevel`, because Gemini 4 refuses a request without one; **Provider default**
sends the model's documented default level. They also refuse a tool call that returns
without its thought signature, so a call from another model, provider or older saved
conversation carries Google's documented placeholder instead. This applies to the
native and OpenAI-compatible routes, including custom endpoints that relay a Gemini
model or drop its signatures. Other models never receive the placeholder.
Gemini 3 and 4 native requests leave temperature at the provider default when
unset. Gemini 3.5 and newer Flash models, Gemini 4 and Helium omit unsupported
sampling parameters. The model list leaves out Google's speech, picture, embedding and
live models, which cannot hold a chat.
The model's Temperature handling control can explicitly select Auto, Send or Omit.
Provider `params` and request `extra` accept native fields such as
`generationConfig.thinkingConfig`; the final output ceiling still applies.

The December 28 primary references distinguish the Gemini 4 native request limits.

| Model | Shared token window | Streaming output | Native nonstreaming output | Effort / provider default |
| --- | --- | --- | --- | --- |
| `gemini-4-carbon` | 1,048,576 | 65,536 | 32,768 | low, medium, high / medium |
| `gemini-4-argon` | 1,048,576 | 65,536 | 32,768 | low, medium, high / medium |
| `gemini-4-neon` | 1,048,576 | 65,536 | 65,536 | low, medium, high, xhigh / high |
| `gemini-4-hydrogen` | 1,048,576 | 65,536 | 65,536 | low, medium, high, xhigh / high |

The Carbon/Argon nonstreaming clamp applies only to the exact native Google route.
The adapter resolves global, record, request and forced transport streaming
preferences before applying that limit. Both raw override layers remain bounded
by the relevant model limit and any lower temporary output ceiling.

Native protocol references were reviewed October 17, with the current Gemini 4
model, thinking and pricing references reviewed December 28.

- [GenerateContent REST API](https://ai.google.dev/api/generate-content)
- [Native API discovery schema](https://generativelanguage.googleapis.com/$discovery/rest?version=v1beta)
- [Gemini 3 thinking and temperature guidance](https://ai.google.dev/gemini-api/docs/gemini-3)
- [Gemini 3.8 thinking levels and parameter changes](https://ai.google.dev/gemini-api/docs/whats-new-gemini-3.8)
- [Thinking and signed response parts](https://ai.google.dev/gemini-api/docs/thinking)
- [Gemini 4 Carbon model and native limits](https://aistudio.google.com/docs/models/gemini-4-carbon)
- [Gemini 4 Argon model and native limits](https://aistudio.google.com/docs/models/gemini-4-argon)
- [Gemini 4 Neon model and native limits](https://aistudio.google.com/docs/models/gemini-4-neon)
- [Gemini 4 Hydrogen model and native limits](https://aistudio.google.com/docs/models/gemini-4-hydrogen)
- [Current Gemini thinking levels](https://aistudio.google.com/docs/thinking)

## Preset routing matrix

Every catalog preset has a row in the offline matrix in
`test/provider_compatibility.lua`: its base URL, protocol, auth header and both
request shapes are exercised without a live model. The table below lists only the
routes whose shape is not plain Chat Completions at the catalog base URL. Every
other preset uses Chat Completions, sends the configured model id in the request
body, and discovers models under the same base. `/models` is not required: when a
service does not expose it or the key cannot list models, manual ids remain usable.

| Preset | Base path / host | Protocol | Default auth |
| --- | --- | --- | --- |
| OpenAI | `api.openai.com/v1` | Responses for the five documented direct GPT-6 IDs; other models retain Chat | Bearer |
| AgentRouter | `agentrouter.org/v1` | GPT: Responses; others: selected protocol | x-api-key |
| Anthropic Messages | `api.anthropic.com/v1` | Messages | x-api-key |
| Google Gemini | `generativelanguage.googleapis.com/v1beta` | Native generateContent / streamGenerateContent | x-goog-api-key |
| Azure AI Foundry | `<resource>.openai.azure.com/openai/v1` | Chat Completions | api-key |
| Azure OpenAI (deployment path) | `<resource>.openai.azure.com/openai/deployments/<deployment>` | Chat Completions plus `api-version` | api-key |
| OpenCode Zen | `opencode.ai/zen/v1` | Chat Completions; Responses lane on protocol or tool/default-effort refusal when supported | Bearer |
| OpenCode Go | `opencode.ai/inference/go/v1` | Model-specific Chat, Responses, Messages or Gemini | Bearer |

The remaining presets cover OpenRouter, DeepSeek, Groq, Cerebras, Mistral,
Together, Fireworks, DeepInfra, Nebius Token Factory, Novita, SambaNova, Moonshot,
DashScope, SiliconFlow, Volcano Ark, Hunyuan, Qianfan, StepFun, Baichuan,
Spark, Upstage, Reka, AI21, Cohere's compatibility layer, the Hugging Face
router, Ollama Cloud, Baseten, Chutes, Featherless, NanoGPT, Requesty,
Scaleway, RunPod, Kilo, LLM7, OVHcloud, ModelScope, Z.ai, NVIDIA NIM, GitHub
Models, Cloudflare Workers AI, Aion Labs, MiniMax, Zhipu, Xiaomi MiMo, LongCat,
Tencent TokenHub, Meta, Inception, Poe, CoreWeave, DigitalOcean, Crusoe, Vultr, GMI
Cloud, Inference.net, io.net, Synthetic, Morph, Berget, Cortecs, ZenMux, AIHubMix,
Helicone, LLM Gateway and 302.AI, with separate presets for the mainland and
international hosts of MiniMax, Moonshot, DashScope, SiliconFlow and StepFun. MiniMax
uses Messages. Hyperbolic, Yi and Kluster have closed: saved connections still load,
but the gallery no longer offers them. GitHub Models is absent because the
service was retired on 30 July 2026; the local servers are listed separately above. Each of the others is Chat
Completions at the base URL the gallery shows. A vendor whose documented API this
client's base-URL normaliser would misroute is not offered as a preset; it remains
reachable through Custom endpoint with its exact path.

The gallery groups presets into free, paid and local tiers and describes each one
before a key exists. The tier is access, not capability: a free route and a paid
one use the same adapters, and a successful model list never proves that an
account, subscription or tool-calling model is available. A hybrid service — one
with both a free and a paid half — is recommended and labelled with the free half
rather than called paid: OpenCode Zen names its free Chat API models,
OpenRouter names its free model ids, and OpenCode Go separates its subscription
from the free CLI catalog.

## Connection and response behavior

### Retired community provider

Release 4.1.1 retired Project UAI Free and the legacy HCNSEC preset. The client contains
no shared credential, schedule gate or automatic free-routing probes. Migration
removes community-only records and references, strips recognized historical
community keys using one-way fingerprints, and converts legacy personal HCNSEC records
to custom endpoints with their configuration retained.

Load, save, replacement and import apply the same policy after credential decoding
or authenticated vault unlock. Migration performs no network requests and never
configures a replacement provider. If no enabled provider remains, Chat and Quick
Chat retain their drafts and direct the user to provider setup. See
[provider migration](providers/migration.md).

### OpenCode direct API, desktop and mobile

Choose **OpenCode Zen**, **Chat completions**, and an exact supported free Chat
model from discovery. The 4.1.1 client can authenticate those reviewed models
with OpenCode's published public token; no personal key or connected bridge is
required to prepare a direct request. Your own Zen key takes precedence and is
required for paid API access. Paused/pinned keys, credential-storage guards and
explicit custom authentication remain effective. Query, socket or mismatched
model overrides do not silently switch to public access.

The direct workaround preserves the historically verified desktop identity,
stable session aliases, wildcard Accept header, seven compatibility declarations
and truthful system `<env>` context containing `Working directory: Roblox runtime`.
These declarations authorize no host execution. The reusable
[`bridge/opencode-transport.js`](../bridge/opencode-transport.js) module supplies
the scoped cipher-suite offer for standalone HTTPS clients; it needs no bridge
server, CLI or Bun installation and retains certificate validation. The desktop
bridge uses the same profile for its direct API requests. A personal Zen key keeps
the request on that API route even when the optional CLI is available.

The [November 22 matrix](OPENCODE_4_1_1_VALIDATION.md) records each current free
model's text, tool and result-replay outcome with public and test-key authentication.
Ordinary HTTPS has different eligibility from the scoped profile. An executor
whose HTTP implementation cannot offer that profile may still receive HTTP 429
`FreeUsageLimitError`; a single working model does not establish other models or
device transports. Current free Chat IDs stay on Chat even if older learned
settings selected Responses. Historical Responses models retain their appropriate
protocol; unsupported decision models are not claimed as Chat assistants.

On any OpenAI-compatible Chat route, a model can answer HTTP 400 because function
tools conflict with its default `reasoning_effort` (for example `hy4-flash-free`),
which happens even when the client omitted `reasoning_effort`. Omitting the field
cannot lift a server-side default, so UAI never applies or remembers a
`reasoning_effort` field-drop repair for that refusal. When Responses is eligible
for the connection and model (personal key or catalog-advertised Responses
support, never public Chat-only authentication), UAI retries on the Responses
lane and remembers the lane only after a successful reply. Other OpenAI-style
gateways (not Cline or websocket sockets, and not models whose catalog declares
`responses` unsupported) get one bounded probe to `<baseUrl>/responses` on this
exact refusal only; ordinary Chat 400s never probe `/responses`, and the lane is
pinned for later turns only if that Responses call succeeds. If Responses is
ineligible or its fallback also fails, UAI returns one clear explanation instead
of repeating doomed Chat Completions requests. Free-usage refusals remain
terminal and never switch lanes.

A complete explicit free-usage refusal preserves its status and detail and ends
that attempt without same-route backoff, key rotation or a protocol retry.
Ordinary temporary 429 replies retain their normal retries. Older transport
evidence is in the [November 2 investigation](OPENCODE_API_KEY_INVESTIGATION.md)
and [October 15 validation](OPENCODE_3.2_VALIDATION.md).

The desktop bridge adds an optional installed OpenCode CLI server path for its
verified free-model catalog. Install OpenCode separately; Project UAI does not
package its binary. See [desktop setup](../desktop/README.md) and
[live model verification](OPENCODE_3.2_VALIDATION.md). The bridge owns authenticated
loopback access, temporary sessions and tool handoff to Roblox. Client model
discovery reads the official Zen API catalog even when an installed CLI is
available. The CLI retains its separate authenticated free-model catalog for
optional handoff. Missing CLI and models outside that catalog retain the existing
direct HTTP route.

For a mobile relayed request, install and start the **UAI Relay app from Discord**,
then connect it in UAI. Native executor and Android transport require separate
device verification. A mobile free-tier
refusal does not retry Responses or a proxy. Share errors and get updates in
[Discord](https://discord.gg/9xYyyYuKap).

The OpenCode proxy is retired. Saved or entered old proxy URLs migrate to the
official Zen URL. Historical successful direct requests are observations for their
host and date, not a guarantee that every executor or future upstream version works.

### OpenCode Go subscriptions

Choose **OpenCode Go** and use a key from the subscribed OpenCode workspace. Its
canonical base is `https://opencode.ai/inference/go/v1`; the legacy
`https://opencode.ai/zen/go/v1` alias retains Go routing. An old ambiguous proxy
record still migrates to Zen, so select Go explicitly. Go uses its own model list
and remains a keyed upstream request even when the desktop free CLI backend is ready.
The mobile free-model restriction does not apply to paid Go; native mobile Go
behavior has not been verified.

| Go model family | API route |
| --- | --- |
| DeepSeek | `/chat/completions` |
| GPT, Grok, Muse | `/responses` |
| Claude, Minimax, Qwen | `/messages` |
| Gemini | `/models/<model>:generateContent` or `:streamGenerateContent?alt=sse` |

The supported families route automatically without changing the saved API choice.
Requests retain the Go base, selected key, query parameters, identifiable
`ProjectUAI/<version>` User-Agent and stable `x-opencode-session`; custom headers
remain explicit overrides. The separate metadata catalog supplies known limits;
Go subscription cost is not inferred from Zen token prices.

A successful public `/models` fetch does not validate the key or subscription.
An **active Go subscription required** refusal means OpenCode rejected subscription
access for that request: check the key's workspace and its subscription, and contact
OpenCode support if already active. A **Global regions required** refusal identifies
the workspace Privacy setting required by that model; review that choice in OpenCode.
A retired-proxy **410** says nothing about Go subscription validity. Actual live
results and their limits are in [OpenCode validation](OPENCODE_3.2_VALIDATION.md).

### Automatic unauthorized-client recovery

When an official AgentRouter endpoint explicitly returns an
**unauthorized client** error, UAI switches its Base URL and retries through the
Project UAI proxy on its proper domain (no Workers.dev fallback):

| Provider | Recovery Base URL |
| --- | --- |
| AgentRouter | `https://puai-proxy.davidzk.tech/agentrouter/v1` |

The proxy receives the same provider key, request and model. The selected protocol,
custom headers and query parameters are retained, as are the required vendor
identity headers. A live provider's new Base URL is saved and remains editable in
Providers. A connection test or model fetch in an unsaved editor changes only that
draft until it is saved. The retry status identifies the switch.

This route shares the proxy operator's stated **90,000 requests per day** limit;
availability depends on the proxy and its upstream provider. The proxy does not
change account permissions, model access or provider billing. Invalid keys,
ordinary 401/403 responses, free-tier/account restrictions, HTML challenges and
transport failures do not trigger this recovery. Only explicit structured error
fields or a short plain-text client refusal qualify; successful content and stream
errors cannot redirect a request.

Automatic proxy switching is limited to AgentRouter's official `/v1` route,
including full inference URLs. Custom hosts,
custom paths and nonstandard ports remain unchanged. An operation switches at
most once, and proxy retries share the HTTP deadline and cancellation state.
In-flight edits, removed providers and stale model fetches cannot overwrite a new
connection. Known proxy routes use HTTP or the selected web relay; a configured
UAI socket gateway has its own upstream origin and cannot route this proxy switch.

### General connection rules

- A bare public hostname gains `https://` and, if no path exists, `/v1`. Bare local
  addresses gain `http://`. An explicit scheme and custom prefix are preserved.
  IPv6 addresses use brackets. Unsupported schemes and URL userinfo are rejected.
- Full `/chat/completions` or `/messages` URLs work, including query strings;
  switching protocol or discovering models replaces the endpoint suffix. URL
  fragments are omitted. Extra query fields override a same-named base query
  field without duplicating it, and other base query values are preserved.
- Auth styles are literal: Bearer, x-api-key, api-key, both, or none. Native
  Anthropic presets select x-api-key; an explicit Bearer choice is honored for
  Messages gateways. Key pools rotate ready credentials round-robin on each new
  conversation or discovery request. A conversation stays on its key, whose account
  holds its prompt cache, until that key is limited or paused. Rate-limited keys are skipped during cooldown;
  proxy recovery keeps the selected credential. Transport retries of one request
  keep that request's key. Cached model lists consume no pool slot.
  Later header maps override earlier names case-insensitively.
- Discovered ids are cached for ten minutes for that connection/auth configuration.
  Unsaved drafts are separate. Changing settings, invalidating or starting a newer
  fetch prevents an older response from overwriting the list. HTTP error documents
  are not successful empty model lists. Manually entered models remain first.
- The provider editor clears fetched choices when its URL, protocol, auth, key or
  preset changes, including changing away and back during a pending fetch. Manual
  ids remain available. Choosing a preset applies its identity defaults and clears
  the previous preset's gateway URL; local presets link to server setup docs.
- JSON and buffered SSE use one bounded Chat Completions assembler. Text,
  reasoning, usage and indexed tool-argument fragments survive; a whole argument
  object is serialized to JSON. Mixed object/fragment arguments fail visibly.
  Corrupt or incomplete streams cannot become successful replies.
  Missing-completion diagnostics name the expected final marker. Recognizable
  events from another protocol identify the mismatch and direct the user to
  check Protocol and Base URL. Partial text and complete tool JSON cannot prove
  completion; the HTTP layer never resends one. For a missing marker alone, the agent loop
  discards the reply and asks for a shorter one, at most twice per step.
- Clear 400/422 parameter refusals can teach bounded request repairs. FastAPI
  validation errors expose field locations/messages without echoing their `input`.
  Repairs and learned output limits follow the endpoint, protocol and model;
  old unscoped lessons adopt the current configuration on first use. Context
  refusals naming at least 512 tokens are recognized, including 2K/4K local models.
  Learned context windows retain the existing global, lowercased model-id map.
- HTTP is buffered by the Roblox/executor API. Selecting SSE does not make that
  transport incremental. Native HTTP/socket requests have a maximum 300-second
  wait and 8 MiB response budget; the host/server may impose shorter limits.
  The removed 8,192-token executor ceiling does not return on HTTP fallback.

## Exactly how the WebSocket option works

It is an optional **UAI gateway protocol**, not the provider's normal HTTP API.
No matching inference WebSocket gateway ships in `bridge/` or `tools/`. The
optional browser bridge uses its own relay protocol and is a separate transport.

```mermaid
sequenceDiagram
    participant U as UAI Chat Completions adapter
    participant W as Configured UAI WebSocket gateway
    participant P as Gateway's configured provider
    U->>W: Connect to wsUrl (one socket per completion)
    U->>W: JSON {path, headers, body}
    W->>P: POST provider origin + path, using headers and body
    P-->>W: Chat Completions chunks
    W-->>U: JSON chunks or SSE data events
    W-->>U: [DONE], or finish_reason followed by close
    U->>U: Assemble final reply; disconnect callbacks and close
```

1. The adapter uses the socket only for Chat Completions when the effective body
   has `stream: true`, `wsUrl` is set, an executor connector exists, and the web
   relay is not selected. Discovery remains HTTP. Messages ignores `wsUrl`.
2. UAI calls `connect(wsUrl)` with **no custom upgrade headers**. A gateway requiring
   custom HTTP authentication headers during the WebSocket handshake is not
   supported by this connector. The gateway receives provider credentials in the
   first application message instead.
3. UAI sends one JSON envelope, for example:

   ```json
   {
     "path": "/proxy/v1/chat/completions?api-version=example",
     "headers": {
       "Authorization": "Bearer <provider-key>",
       "Content-Type": "application/json",
       "Accept": "text/event-stream"
     },
     "body": {
       "model": "server-model-id",
       "messages": [{"role": "user", "content": "Hello"}],
       "stream": true
     }
   }
   ```

   `path` is the complete provider path and query, with no origin. The gateway
   needs its own configured upstream origin; UAI does not choose that upstream
   for it. Headers use the same auth, custom fields and required identity as HTTP.
   A gateway therefore sees the provider key, prompt and tools.
4. Replies may be individual Chat Completions JSON objects or SSE events. SSE
   comments/metadata, CRLF, multiline data and events split/combined across socket
   messages are accepted. A complete single `data: {...}` message without a blank
   separator remains supported. Each accepted chunk updates the live preview and
   is retained for final assembly.
5. `[DONE]` completes the exchange. A close following a valid `finish_reason`
   also succeeds. Closing mid-event or before completion, invalid JSON, provider
   error events, callback failures and exceeded budgets fail the request. A stream
   with no data is not a success.
6. Connect/setup failures, a connector unavailable before dispatch, or a connection
   deadline before `Send` permit HTTP fallback. After entering `Send`, delivery may
   have happened even if the call raises: timeout, cancellation, malformed data
   and premature close are terminal. They cannot silently retry by HTTP or another
   provider. Late connections are closed without sending; late callbacks are
   disconnected and cannot update the transcript.

Limits are four connection/send workers and four reserved active connections,
1–300 seconds per attempt (120 seconds when called directly without a timeout),
8 MiB of received data, 1 MiB per SSE/JSON event, 200,000 socket messages/events,
64 tool calls and 256,000 argument bytes per tool call. A completion creates and
closes its own socket; chats do not share a permanent connection.

OpenAI's documented Responses WebSocket mode instead connects to `/v1/responses`,
authenticates during connection and sends `response.create` events. Its event
schema and connection state are different. Realtime is another API again. Neither
can receive the UAI envelope above without an adapter.

## Offline verification

Manually audit source, snapshot, documentation and fixture inputs before building.
Generate model data, rebuild the client and inspect generated outputs before
running the tests. Implementation and regression fixtures are written before verification.
The focused suites cover every catalog preset's routes/auth, JSON and SSE,
tool-call/result replay, local compatibility failures, discovery races in both the
model service and provider editor, scoped repairs, socket framing, cleanup and
dispatch/fallback boundaries.

```powershell
luajit test/provider_compatibility.lua
luajit test/provider_proxy.lua
luajit test/provider_transport.lua
luajit test/provider_editor.lua
node test/model_pricing.js
luajit test/model_pricing.lua
luajit test/direct_responses.lua
luajit test/model_contracts.lua
luajit test/anthropic_current_models.lua
luajit test/gemini_provider.lua
node tools/sync_pricing.js --check
node tools/test_native.js --verify-only
```

After reviewing build inputs, use `node tools/test_native.js --build-only` for
the native build phase. Inspect the generated bundle, model data and guide
references before running `--verify-only`. That verification phase checks generated
artifacts, runs the main/focused suites and performance contracts, then compiles
with official Luau.
Results and any remaining limitations are recorded in
[the 4.0.0 external testing report](TESTING_4.0.0.md).

Published protocol references consulted September 25, 2026:

- [Ollama OpenAI compatibility](https://docs.ollama.com/api/openai-compatibility)
- [LM Studio compatibility](https://lmstudio.ai/docs/developer/openai-compat),
  [tools](https://lmstudio.ai/docs/developer/openai-compat/tools) and
  [authentication](https://lmstudio.ai/docs/developer/core/authentication)
- [vLLM online serving](https://docs.vllm.ai/en/latest/serving/online_serving/)
- [llama.cpp server documentation](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md)
- [SGLang OpenAI-compatible APIs](https://docs.sglang.io/docs/basic_usage/openai_api_completions.md)
- [OpenAI Responses WebSocket mode](https://developers.openai.com/api/docs/guides/websocket-mode)
