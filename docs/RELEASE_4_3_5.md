# Project UAI 4.3.5

December 27, 2026. The Roblox client, Cowork bridge, Windows desktop app and Android
companion are all **4.3.5** (Android version code 10) and ship on one `v4.3.5` release.

## The 599 connection errors

UAI Relay could answer every request with "The provider connection ended before a
complete response arrived (599)". Two causes are fixed:

- **A failed Kilo tunnel stayed in use.** After an anonymous Kilo limit, requests move
  to a private tunnel for up to an hour. If that tunnel stopped working, each request
  failed with it. The relay now drops the failed tunnel and connects directly. The
  bridge has the same fix.
- **Finished replies were thrown away.** When a provider sent its whole reply and then
  closed the connection untidily, the relay reported a failure. It now keeps the reply.

A request that was already sent is still never repeated automatically, because the
provider may have run it. Errors now say whether anything was sent.

A provider's own limits still apply. "Rate limited (429)" comes from the provider.

## Continue after a failure

The newest failed or stopped reply has a **Continue** button in the Roblox client and
the bridge. It sends straight away and leaves anything you were writing alone. In the
Roblox client you can also choose **Change model** or **Get help** there.

## One design

The client, bridge, desktop app and relay share the same surfaces, text colours, coral
accent and mark.

- **Bridge web interface:** larger text, clearer navigation, starter cards, the
  conversation title in the top bar, coloured code and better lists, in light and dark.
- **Desktop app:** new title bar, icon navigation, status card and controls.
- **UAI Relay:** live status, clearer cards, whole-row expanders and a new icon.
- **Roblox client:** a new look with a centred message box on Home, a two-row message
  box, a shorter sidebar, and settings in cards.
- **Roblox client on phones:** a window nearly twice as large when held sideways, larger text and touch targets, more of the screen used,
  and a window that opens clear of Roblox's own top buttons.

## Finding your way

In the Roblox client, the window opens larger and its header can be double-clicked to
maximise. The sidebar is shorter, with waiting work shown at the end of each
conversation. Find a command, Browse conversations, the outline, settings search and
every menu can be used with Up, Down and Enter.

## UAI Relay: reinstall once

This version is signed with a new key, so Android cannot install it over an older relay
app, and older relay apps do not announce it. On your phone:

1. Uninstall the old UAI Relay.
2. Download and install `UAI-Relay-4.3.5.apk` from this release.
3. Start the relay and pair it with the script again.

Uninstalling clears the relay's settings. Your Roblox chats and providers are kept by the
script and are not affected.

## Updating

| App | How it updates |
| --- | --- |
| Roblox client | Run the published script again |
| Cowork bridge | Automatically, while idle; refresh an open browser page |
| Windows desktop app | Downloads in the background, applies at the next restart |
| UAI Relay | **Reinstall once** (below); later versions update themselves |

## Release assets

`bridge-release.json`, `uai-bridge-package.json`, `UAI-Bridge-4.3.5-win-x64.exe` with
its desktop release metadata, `UAI-Relay-4.3.5.apk` and `relay-update.json`, all on
the `v4.3.5` tag. Do not add an asset named `relay-release.json`: older
relay apps would repeatedly download an update they cannot install.
