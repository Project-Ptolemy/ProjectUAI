# Project UAI 4.3.7

December 31, 2026. The Roblox client, Cowork bridge, Windows desktop app and Android
companion are all **4.3.7** (Android version code 12) and ship on one `v4.3.7` release.

This version removes limits that would have needed another update later.

## Roblox client

- **15 languages.** The first start asks which one you want. Settings changes it.
- **A message box that grows** one line at a time and keeps Send in view.
- **A window that comes back.** A failed interface rebuild is tried again, and the
  launcher can reopen the window without rejoining.

## Kilo free models

- Free models are recognised from Kilo's own prices, whatever their name. New ones are
  labelled Free without an update.
- With UAI Bridge or UAI Relay, all of them can use the tunnel when the free limit runs out.
- The connection test no longer shows an empty result, and errors say what the model's
  host reported.

## Both apps

- **Updates finish on slow connections.** A download ends only when nothing arrives.
- **Updates keep working** as the list of releases grows, and one broken release no
  longer blocks them.
- **UAI Bridge** starts its worker again after a crash and keeps the connection.
- **UAI Relay** delivers finished replies on time, shows a provider's own error, and
  survives a reply that does not fit in memory. It checks for updates every three hours
  to save mobile data.

A request that was already sent is still never repeated by itself.

## Updating

| App | How it updates |
| --- | --- |
| Roblox client | Run the published script again |
| Cowork bridge | Automatically, while idle; refresh an open browser page |
| Windows desktop app | Downloads in the background, applies at the next restart |
| UAI Relay 4.3.5 or 4.3.6 | Downloads by itself; tap **Install** when it asks |
| UAI Relay 3.7.2 or older | Uninstall it once, install `UAI-Relay-4.3.7.apk`, pair again |

Versions before 4.3.7 still stop a download after a few minutes. On a very slow
connection, download 4.3.7 once from the release page; later updates do not have that
limit.

## Release assets

`uai.lua`, `bridge-release.json`, `uai-bridge-package.json`,
`UAI-Bridge-4.3.7-win-x64.exe` with `desktop-release.json`, `UAI-Relay-4.3.7.apk` with
`relay-update.json`, and `SHA256SUMS.txt`, all on the `v4.3.7` tag. Do not add an asset
named `relay-release.json`: relay apps older than 4.3.5 would repeatedly download an
update they cannot install.
