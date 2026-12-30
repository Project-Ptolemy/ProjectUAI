# Project UAI 4.3.6

December 30, 2026. The Roblox client, Cowork bridge, Windows desktop app and Android
companion are all **4.3.6** (Android version code 11) and ship on one `v4.3.6` release.

## New lines on every keyboard

On phones and tablets, Return only closed the keyboard, so a message could not have more
than one line. Now:

- **Phones and tablets:** Return starts a new line where you were typing, and the
  keyboard stays open. Tap **Send** to send. There is also a **New line** button.
- **Keyboards:** Enter sends, **Shift+Enter** starts a new line, and **Ctrl+Enter** sends
  a message with several lines.

This works in the message box, Quick chat, Code, other tall text fields, Cowork in the
browser, and script windows made with UI LIB 1.7.1.

## UAI Relay for Android

- **Live replies.** Text and thinking appear in Roblox while the model writes them.
- **New design.** Home shows the reply in progress and its way from Roblox to the
  provider. Activity lists your last 30 replies. Settings holds the rest.
- **Easier to run.** A Quick Settings tile, an **Open Roblox** button, and a notification
  with the status and a timer.
- **Easier to fix.** It says what Android still blocks, offers another port when one is
  taken, and shares a report without keys or messages.

## UAI Bridge for Windows

- **One button.** It installs Node.js if it is missing, starts the bridge and opens Cowork.
- **New design.** Home shows whether the browser, the bridge and your game are connected.
  The app follows the Windows light or dark setting.
- **Change connections any time.** Switch Kilo, OpenCode, Cline and MCP while the bridge
  runs, then restart it once.
- **Stays out of the way.** It can open with Windows, keep running next to the clock, and
  blink in the taskbar when UAI needs an answer.

## Cowork in the browser

Tools are listed by group with one switch each, permission requests show plainly what
would run, and Tunnels is now called Free models.

## Updating

| App | How it updates |
| --- | --- |
| Roblox client | Run the published script again |
| Cowork bridge | Automatically, while idle; refresh an open browser page |
| Windows desktop app | Downloads in the background, applies at the next restart |
| UAI Relay 4.3.5 | Downloads by itself; tap **Install** when it asks |
| UAI Relay 3.7.2 or older | Uninstall it once, install `UAI-Relay-4.3.6.apk`, pair again |

## Release assets

`bridge-release.json`, `uai-bridge-package.json`, `UAI-Bridge-4.3.6-win-x64.exe` with
its desktop release metadata, `UAI-Relay-4.3.6.apk` and `relay-update.json`, all on
the `v4.3.6` tag. Do not add an asset named `relay-release.json`: relay apps older than
4.3.5 would repeatedly download an update they cannot install.
