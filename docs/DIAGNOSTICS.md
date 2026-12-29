# Finding a failed request

Open **Logs & traces > Requests**. Search for a provider hostname, HTTP status,
tool tag or transport. Several words can match different fields: `kilo 429`
narrows the list to quota responses from Kilo. Clear the search to restore all
retained requests. Filtering never deletes evidence.

Select a row for its duration, response size, transport, request identity and
bounded error details. Requests with no HTTP response may be network failures or
cancelled work; an HTTP status describes a response received from the endpoint.
Use **Log** for application events. Its search includes source, level, message
and detail, so a request ID or status in the detail can be found directly.

**Copy** exports retained diagnostics, including rows outside the current
filter. **Copy details** exports only the selected row. A clipboard operation
that returns failure is shown as **Retry**. Provider request bodies and raw
headers are excluded from the request export; recognized credentials are
redacted. Review any diagnostic text before sharing your own application data.

Application logs retain at most 400 entries and drop old entries in batches.
Each stored source, message and detail is bounded, with a visible omission
marker for long values. Redaction runs before trimming, including retained
tails. Bursts are coalesced for display while retaining the latest event.
These limits bound diagnostic storage; they do not truncate model context or
tool source files.

## Reporting a problem

**Report a problem** writes one report that answers the questions we would otherwise have
to ask. Open it from:

- **Report this problem** under a failed reply, or in the details of a failed request
- **Report a problem** in the profile menu, in **Logs** or in **Settings > Developer**
- `/report` in the message box, or **Find a command**

Say what you were doing, press **Copy report**, then paste it in
[our Discord](https://discord.gg/9xYyyYuKap). **Copy short** fits in one Discord message.
**Save file** writes a text file to attach, with a JSON file beside it that also holds your
settings. When replies fail twice within ten minutes, UAI offers to make a report, at most
twice a day. Turning off **Notify while minimized** turns that offer off too.

A picture at the top of the window shows the steps, and **Watch the video** plays them.
Both need an executor with file access and `getcustomasset`, and a screen tall enough for them. The picture is built in; the
video (1.4 MB) is downloaded from this repository only when asked for, and kept in
`UAI/media`.

The report contains:

- your description and the error on screen
- UAI version, build and channel; executor, its version and which functions it has or lacks
- device type, screen size, Roblox version, language, ping and the game's name and ID
- the provider, model, protocol and limits in use, and each provider's success and failure counts
- likely causes in plain words
- the last 30 requests with status, duration, transport and trace ID, and for failed ones what
  the provider answered
- the last 20 errors in the open conversation, including which tool failed and why
- the order and timing of recent steps, by tool name only
- agent settings, permissions, relay state, usage totals and the last 120 log lines

It never contains API keys, header or query values, your Roblox name or user ID, chat
messages, replies, tool arguments, scripts, memory or custom instructions. Known key formats
are masked, and every credential saved in UAI is removed by its exact value. Error text comes
from tools and providers and can quote something from your work, so read the preview before
you post. UAI does not upload the report.
