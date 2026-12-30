# UAI Bridge desktop launcher

A Windows 10/11 x64 app that starts the local bridge and opens the Cowork browser
workspace. The Roblox client discovers the running desktop bridge automatically.
The desktop project uses the existing server in `--desktop` mode on
**127.0.0.1:28791**.

Download [UAI Bridge 4.3.6 for Windows x64](https://github.com/Project-Ptolemy/ProjectUAI/releases/download/v4.3.6/UAI-Bridge-4.3.6-win-x64.exe).
Checksums and release notes are on the [4.3.6 release page](https://github.com/Project-Ptolemy/ProjectUAI/releases/tag/v4.3.6).
Open the executable and choose **Start**. If Node.js 18+ is not on your computer,
the button says **Set up and start** and does both: it installs Node.js for your
account, starts the bridge and opens Cowork in your browser.

The app has four pages. In a narrow window the sidebar becomes a row above the
page, and every page scrolls.

| Page | What you can do |
| --- | --- |
| Home | Start and stop the bridge, open Cowork and Roblox, copy the script, and see the whole way from the browser through the bridge to the game. While a game is connected it shows the open conversation, the model, helpers and tokens. |
| Connections | Turn coding agents (MCP), Kilo, OpenCode and Cline on or off, see whether each is ready, and get the ones that are missing. |
| Activity | What happened since you opened the app: connections, replies, questions and updates. **Copy report** copies states and versions for a help channel. |
| Settings | Updates, opening and closing, light or dark colors, Node.js and help. |

The mark at the top of Home is the status light: gray when off, breathing while
it waits for Roblox, solid when connected, and turning while UAI works. When UAI
waits for your answer it turns yellow and the taskbar button blinks.

The activity list stays in memory and is cleared when the app closes. The report
leaves out chat, game, player, conversation and program names, addresses and keys.

Connections looks for OpenCode and Cline on this computer as soon as the app
opens. **Check again** looks once more after you install or remove one. It reads
local files with the same detectors the bridge uses; it does not start either
program or read its account settings.

Chat remains in the Cowork browser page; the desktop window does not embed it.
A second launch brings the existing window forward, including requests made
during startup. The first launch also recovers an unowned mutex left by a
previous instance.

Use **Ctrl+1** through **Ctrl+4** to switch pages. Each page starts at its
heading; live updates keep your reading position. See [keyboard controls](KEYBOARD.md).

Status comes from the current bridge reply. Missing, unsupported or malformed
capabilities clear a previous Ready status, and a temporary disconnect cannot
retain an old OpenCode version or ready state.

The app downloads the current Windows x64 LTS executable from nodejs.org, checks
its official SHA-256, and installs it for your account without administrator
access.

The single executable includes .NET, the bridge, browser assets, the matching
client and license notices. It verifies and prepares its embedded files in a
private user cache automatically. There is no ZIP to extract or supporting
folder to keep beside the executable. Node.js is installed separately through
the app or detected on your computer. Roblox and the UAI script must remain running.

Obsidian vault support is part of the embedded bridge and Cowork assets. Configure
an explicit local vault in Cowork; note access uses that vault's configured root.
See [Obsidian setup](../docs/OBSIDIAN.md) for read-only access and reviewed edits.

## Optional OpenCode native workaround

Install [OpenCode Desktop or OpenCode Rune](https://opencode.ai) separately, then restart the bridge.
The OpenCode row on **Connections** reports when its free models are ready. The
bridge detects the installed native CLI, including OpenCode Rune and the legacy
`ai.opencode.desktop` layout, starts its authenticated loopback server privately, and
routes models in its public catalog through the native connection. OpenCode is
**not bundled, downloaded or copied into the desktop distribution**. The app uses
its existing Windows Job Object to own the bridge and its CLI descendant; Stop
and closing the window shut them down. The bridge also supports an absolute
`UAI_OPENCODE_BINARY` override; see the [bridge guide](../bridge/README.md).

For the verified free API-key route, use the current UAI client and desktop bridge.
The bridge sends compatible direct HTTPS requests without requiring the OpenCode
CLI or Bun; the **OpenCode** switch controls only the optional CLI path.
See the [API-key investigation](../docs/OPENCODE_API_KEY_INVESTIGATION.md).
Direct executor and Android TLS behavior require separate device verification.
Mobile relayed requests use the UAI Relay app from Discord. The
[4.1.1 matrix](../docs/OPENCODE_4_1_1_VALIDATION.md) verifies standalone direct HTTPS
per current free Chat model. Personal Zen keys retain direct API routing even
when the optional CLI is available.
UAI tools are returned to Roblox for execution. The bundled bridge includes the private
execution guard and matching permission handling before returning
blocked-action feedback. The CLI never receives permission to run local
desktop tools. Provider keys and existing OpenCode credentials are not
copied into its isolated session. OpenCode's retired HTTPS proxy is not used.

OpenCode Go subscriptions use `https://opencode.ai/inference/go/v1` and your Go API
key directly. They do not use this native free-model route.

Choose an available provider from the Roblox client's Providers library. A fresh
client starts without a provider; release 4.1.1 removes retired community access
and retains personal connections through [migration](../docs/providers/migration.md). See the
[provider guides](../docs/providers/README.md).

The window reports the bridge and the Roblox connection separately. Minimize
keeps the app in the taskbar. Closing the window stops the owned bridge and its
OpenCode process, then exits, unless **Keep running when closed** is on. Occupied
ports produce an error; the app never chooses an undiscoverable random port or
kills another application.

## Cline free models

Install the official [Cline CLI](https://docs.cline.bot/cline-cli/overview), then
open **Connections**. Cline is enabled by default. Run the following
command in PowerShell, or use **Copy command** in the desktop app:

```powershell
cline auth cline
```

Restart the bridge after signing in. The row shows **Sign in needed** until the
profile is authenticated, and **Ready** only after the bridge validates the
current official free-model catalog. Each request must retain that exact model
in the native CLI. Cline is installed separately and is not bundled or
automatically downloaded. Its provider allowances still apply. Native Cline
owns authentication; UAI does not copy its tokens into provider settings.
The bridge prefers a dedicated UAI profile if one already exists; otherwise it
uses your standard Cline sign-in. See the [Cline guide](../docs/CLINE_TUNNEL.md)
for that optional profile setup.

## Desktop preferences

The app saves these settings for this installation and keeps them across verified
app updates:

| Setting | Page | Default | What it does |
| --- | --- | --- | --- |
| Agents on this computer | Connections | On | Lets external coding agents connect to UAI's MCP endpoint. Off rejects MCP sessions. |
| Kilo | Connections | On | Starts quota recovery after an explicit anonymous Kilo free-model refusal. |
| OpenCode | Connections | On | Uses the installed program for native free models. |
| Cline | Connections | On | Uses the installed CLI and your Cline sign-in for current free models; prefers the dedicated UAI profile when present. |
| Update the app automatically | Settings | On | Checks for and downloads new versions. **Check for updates** works either way. |
| Start the bridge when the app opens | Settings | Off | Starts the bridge after Node.js is found. |
| Open Cowork in the browser | Settings | On | Opens the page after a start. **Open Cowork** always opens it. |
| Open with Windows | Settings | Off | Opens the app minimized when you sign in, with the bridge on and without a browser page. |
| Keep running when closed | Settings | Off | Closing the window moves the app next to the clock. Right-click its icon to stop the bridge or quit. |
| Colors | Settings | Windows | Follows the Windows light or dark setting, or keeps the one you choose. |

**Open with Windows** adds one entry named `UAI Bridge` to the current user's own
sign-in list (`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`) and removes
it when you turn it off. Nothing is written there before that.

Connections can change while the bridge runs. They apply after **Restart bridge**,
which appears as soon as a restart is needed and waits for a reply in progress.
An open Cowork page is opened again with the new pairing, and Roblox reconnects by
itself. Preferences contain no credentials, and malformed files recover to defaults.
Turning automatic updates off lets a download already in progress finish.

A downloaded update installs when you choose **Restart and update** in Settings,
or the next time you open the app. The bridge is on again afterwards if it was on
before. The button waits while a reply is in progress.
Bridge worker updates continue automatically when work is idle. **Check now**
in Settings asks a running bridge to look immediately; the bridge and the Cowork
page ship as one package.

## Automatic connection

External AI harnesses can use the same desktop bridge as an MCP server. Click
**Set up in Cowork** on **Connections** in the running desktop app to open its browser
setup panel, or open
**Settings → MCP** in Cowork to copy the configuration for your harness. The
single executable accepts `--mcp-stdio`, runs its verified embedded adapter with
the detected Node runtime, and discovers the already-running desktop bridge.
This command does not open a window or start another bridge. The HTTP endpoint
is `http://127.0.0.1:28791/mcp`. UAI retains control of tool permissions and uses
an isolated ephemeral conversation per MCP connection. See [MCP setup](../bridge/MCP.md).

`bridge.autoDiscover` defaults to true. Desktop clients probe the dedicated port
every four seconds, with a two-second request deadline. Touch-only mobile clients
skip this Windows discovery route. Disable **Find desktop app automatically** to
opt out. **Disconnect** suspends discovery without changing that preference;
**Reconnect** resumes it and probes again. `bridge.stop()` and `bridge.sync()`
provide the same lifecycle behavior. Unloading releases the discovery worker
and ignores pending results. Older saved manual token, port and enable values
are discarded during configuration load and import.

Authenticated bridge contact selects Web runtime automatically;
disconnecting restores Game for subsequent requests. Stopping or restarting the
launcher does not resend an inference request.

## Automatic updates

Bridge releases download automatically, are verified, and activate only when
active work and retained receipts/pictures are idle. An automatic worker restart
keeps the same pairing token. The browser reconnects to the updated bridge.
Refresh an open browser page to load changed web assets. **Copy script** on Home
copies the short line that loads the current script. **Copy full script** copies
the client embedded in the executable, for executors that cannot download it.
Desktop 4.3.6 includes the reviewed client and bridge, including native Master Vault,
micro-goals and local Obsidian support. Master Vault notes live in the executor
workspace; connected Obsidian folders remain on the bridge computer. The Android
companion ships in the same release with the same version.

The **Kilo** switch on **Connections** enables anonymous Kilo quota recovery by default.
After an explicit quota refusal, the bridge starts a private Tor helper and
makes a bounded retry through another connection. The first use downloads a
verified 22 MB archive. Each exit still has an allowance; shared exits may
already be limited. See
[Kilo setup and evidence](../docs/KILO_TUNNEL.md).

When automatic app updates are enabled, the desktop app separately checks stable
releases in `Project-Ptolemy/ProjectUAI` on startup and every 15 minutes. It
downloads and verifies a compatible desktop executable in the background.
Settings shows the check, the download progress and the result. Updates never
stop an active conversation by themselves.
Malformed or unrelated entries in the GitHub release list are skipped without
preventing discovery of a valid desktop release.

Desktop versions are staged in a private per-install cache under LocalAppData.
Extracted payloads, staged versions and quarantine folders that are older than
an hour and no longer referenced are pruned automatically, so the caches stay
bounded across updates.
The original executable is retained. The launcher remembers a verified
new version only after the replacement app reports successful startup. For an
immediate restart, the current app waits for the update helper to acknowledge
ownership of the handoff before exiting. The helper then checks the replacement's
startup receipt and falls back to the retained executable if startup fails.
The original shortcut continues to work, and bridge cache identity stays stable
across desktop updates. A candidate that failed to start is not retried by
automatic checks; choose **Check for updates** manually to retry that candidate.
Failed network or integrity checks leave the current app usable.

Desktop 1.0 has no updater, so its users need one manual download of a current
desktop executable first.
For each future release, publish `desktop-release.json`,
`UAI-Bridge-<version>-win-x64.exe`, and its adjacent `.sha256` on the same official
`v<version>` or `desktop-v<version>` GitHub release. The manifest includes the
exact version, platform, executable name, byte size and SHA-256. Bridge updates independently need `bridge-release.json`
and `uai-bridge-package.json`; see the [bridge guide](../bridge/README.md).

Desktop credentials live only in memory and rotate at each app start. The app
and native executor discover through a desktop-only POST endpoint requiring the
exact loopback Host, a custom header and JSON. Browser Origin and Fetch Metadata
headers are rejected, with no CORS support. Native programs on this computer are
inside this trust boundary; this is not authentication against local malware.
All ordinary bridge routes still require the bearer token.

Discovery returns a fixed product marker, schema, port, instance and token. The
client validates these before attaching and uses one shared effective connection
for commands, web inference and pictures. Desktop credentials never enter saved
settings. A changed connection terminates an outstanding relay request rather
than resending it to a new process.

## Build and verification

Install the .NET 10 SDK for Windows and Node.js 18+ for verification. The package
build does not download Node, OpenCode or Cline. There are no NuGet library dependencies.
`desktop/make-icon.ps1` draws the executable's native connection glyph, the
sidebar brand mark is typeset text, and the window draws its own title bar —
drag to move, with custom minimize, maximize and close buttons — while resizing,
snapping and taskbar behavior stay native. Manually audit all
changed source, documentation and tests first, then build:

```powershell
powershell -ExecutionPolicy Bypass -File desktop/build.ps1
# Optional local SDK: -Dotnet C:/path/to/dotnet.exe
```

The desktop build embeds the existing `dist/uai.lua` alongside the bridge and
browser assets. A desktop-only change does not require rebuilding the client.
Inspect the generated payload, executable, release manifest and SHA-256, then verify:

```powershell
powershell -ExecutionPolicy Bypass -File desktop/verify.ps1
```

Optional bridge compatibility checks use the existing offline Node harness:

```powershell
node --test bridge/tests/desktop.test.js bridge/tests/opencode-native.test.js bridge/tests/updater.test.js
```

The desktop verification checks the release executable and embedded file hashes,
single-file startup, and the absence of bundled Node/OpenCode runtimes. It exercises
detected Node, repeated startup, discovery, simulated game status, graceful stop
and restart with a new token. It checks persisted preferences, launch switches,
native minimize/restore, window-close shutdown, responsive page layout, and updater
validation and handoff fixtures. It also renders the pages in fixed states, in dark
and light colors and in three window sizes, to `launcher*.png` files in
`desktop/.build/verification/`. Inspect each preview.
The previews capture WPF content; native title-bar behavior is checked separately.
These offline checks do not claim a live executor/Roblox connection.
Manually review each fix before rebuilding or retesting.

Build outputs, dependency caches and intermediate files are ignored by Git.
Publish the executable, release manifest and adjacent SHA-256 as release assets.
This local build is unsigned; signing and public release publication are separate
distribution steps.
