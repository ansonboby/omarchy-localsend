# LocalSend for Omarchy

Native Omarchy Shell integration for [LocalSend](https://localsend.org/): the device lives in your bar and the LocalSend app stays closed. Incoming requests are gated behind explicit **Accept / Decline**, transfers stream with live progress, and history survives restarts.

Based on `cryptobredda/omarchy-localsend` (MIT), reworked under this fork's identity with settings, alias continuity, and persistent history on top.

## Features

- Headless controller on the official LocalSend protocol core (v2.2) — no LocalSend GUI, TUI, or tray
- Auto-run device discovery with a manual refresh; share **files, folders, or the clipboard** (images, video, and file-manager copies ride the file pipeline, text stays a text message)
- Incoming transfers are **never** auto-accepted by default: an Accept/Decline card appears in the panel, and a top-right banner with **Accept / Decline buttons** pops for the offer itself (no trip through the notification daemon — Omarchy's toasts can't carry action buttons). Opting in per device with **Always accept from this device** (`~/.local/state/omarchy/localsend-trusted.json`) skips the card for that fingerprint
- **Right-click pause/resume**: right-click the bar icon to pause or resume the receiver directly (the icon dims when paused and the tooltip shows live status and nearby device count)
- **Send again**: after a successful send, a tile re-sends the current payload to the same device in one click
- **Panel settings**: toggles for the receiver, offer banner, trusted-device auto-accept, and history saving, human-readable names for trusted devices, editable device alias and download folder, and one-click removal of all trusted devices
- Offers follow **Do Not Disturb**: silencing notifications (bar moon or `SUPER+CTRL+comma`) hides the banner at once; a pending offer reappears when you unsilence
- Live transfer progress, cancel, and error surfacing for both directions
- **Persistent history** (last 24 finished transfers in `~/.local/state/omarchy/localsend-history.json`) shown as RECENT TRANSFERS (click a completed incoming entry to reveal it in the file manager), with one-click clear
- **Synced with the LocalSend app**: device name follows the app's own (`flutter.ls_alias`) unless overridden; when the app runs, the daemon steps aside and hands it port `53317`, resuming when the app closes
- TLS certificate pinning and a private, 0600 Unix management socket
- **Localized UI (`en` + `pt-BR`)**: follows Omarchy's language setting (`Setup > Region > Language`) live without a shell restart via `i18n/` catalogs
- Checksum-pinned controller binary: the launcher verifies sha256 **before every execution**

## Install

Quit any running LocalSend GUI first — both programs bind port `53317` — then:

```bash
omarchy plugin add https://github.com/ansonboby/omarchy-localsend --enable --yes
```

## Remove

```bash
omarchy plugin remove anson.localsend
```

To also remove saved state and the cached controller binary:

```bash
rm -rf ~/.local/state/omarchy/localsend-controller \
  ~/.local/state/omarchy/localsend-history.json \
  ~/.local/state/omarchy/localsend-trusted.json \
  ~/.local/state/omarchy/localsend-settings.json \
  ~/.cache/omarchy-localsend
```

## External Dependencies & License

- **License:** MIT (`LICENSE`), based on `cryptobredda/omarchy-localsend` (MIT).
- **Runtime:** `omarchy-shell` / Quickshell, `bash`, `curl`, `sha256sum`, `wl-paste` (clipboard send), `omarchy-file-select` (file/folder picker), and `nautilus` (optional; falls back to `xdg-open` when clicking a saved transfer banner).
- **Controller binary:** downloaded on first launch from this repo's attested GitHub Release (`controller-v2.0.11`) into `~/.cache/omarchy-localsend/`, verified against the size and SHA-256 pinned in `controller-release.env` before every launch.

## Settings

The panel's **SETTINGS** section toggles the receiver, incoming banner, trusted-device auto-accept, and history saving, and lets you edit the device alias and download folder directly; those choices persist in `~/.local/state/omarchy/localsend-settings.json` (toggles on by default; empty alias/destination falls back to `shell.json` / LocalSend app name / XDG Downloads).

Alias and destination live inline in the plugin's `shell.json` entry (integrated settings UI, `omarchy-plugin` tooling, or a plain edit all work):

```json
{ "id": "anson.localsend", "destination": "~/Downloads" }
```

| Key | Default | Meaning |
| --- | --- | --- |
| `alias` | *(empty)* | Name other devices see. Empty = the LocalSend app's own device name, then the hostname |
| `destination` | *(XDG Downloads)* | Where accepted files land (`~` allowed) |

Changes in `shell.json` are watched live and restart the receiver automatically when the effective alias or destination changes.

## IPC

```bash
quickshell ipc -p /usr/share/omarchy/shell call anson.localsend open | close | toggle | refresh | clearHistory
```

Keys inside the panel: `esc` close · `r` refresh · `f` share files · `d` share folder · `c` share clipboard · middle-click the bar icon to refresh devices · right-click the bar icon to pause or resume the receiver.

## Transfer decisions from a terminal

The controller binary speaks to the daemon's socket directly, which is handy for scripting the phone handoff flow (the same path the panel's Accept button uses):

```bash
~/.config/omarchy/plugins/anson.localsend/bin/localsend-controller snapshot | jq
# then someone sends from a phone on the same Wi-Fi, and the request id appears above
~/.config/omarchy/plugins/anson.localsend/bin/localsend-controller accept --request <request-id>
~/.config/omarchy/plugins/anson.localsend/bin/localsend-controller decline --request <request-id>
~/.config/omarchy/plugins/anson.localsend/bin/localsend-controller cancel --transfer <transfer-id>
```

Incoming files land in the chosen destination with collision-safe names; incoming clipboard text is copied instead of saved; our clipboard-media sends clean up their temp copy once the transfer ends.

## Port note — syncing with the LocalSend app

LocalSend traffic binds UDP+TCP `53317`. This plugin syncs with your installed LocalSend app instead of fighting it:

- **Name**: the daemon follows the app's own device name (its `flutter.ls_alias`) unless you set `alias` in settings.
- **Port**: a watcher polls every 2.5 s — when the LocalSend app launches, the receiver stops itself gracefully so the app owns the port; if the app still comes up offline, close and reopen it once. When the app closes, the daemon takes the port back and re-reads the app's current name.
- The panel shows `APP RUNNING` with a handoff note while the app owns the port; action tiles disable and history stays visible.

Closing/relaunching the shell re-runs only this headless receiver.

## Development

- Controller: Rust under `controller/` (pinned to the official LocalSend core, protocol v2.2), release-built via GitHub Actions and pinned with size + sha256 in `controller-release.env`; the runtime launcher re-verifies both before every launch.
- QML layer: `service/Receiver.qml` supervises one controller daemon per shell session over the private socket; `BarWidget.qml` is the bar icon and `Panel.qml` the panel; all follow the Omarchy plugin design language.

Build the controller locally (needs the Rust toolchain): `scripts/build-controller`. Run everything: `scripts/check`. Smoke-test the receive/decline path end-to-end (daemon running): `scripts/test-ipc`.
- Before trusting a new controller release, run one real **outgoing** send to a LAN device (loopback cannot exercise it — discovery needs multicast). Fallback if it misbehaves: re-point `controller-release.env` and the launcher URL to the upstream `controller-v2.0.3` pin.
