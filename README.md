# KailScale

A KDE Plasma 6 panel applet for Tailscale. Includes both a desktop and a panel widget.

Unlike the official Tailscale Linux tray app, it gives you a list of your machines and lets you copy their IP address, DNS name and/or machine name.

![](assets/kailscale-screenshot.png)

## Features

- Turn Tailscale on/off
- Copy machine info: IPv4, IPv6, DNS name, machine name
- Send files
- Refresh machine list
- Open Admin console

## Quick start

- Clone this repo: `git clone https://github.com/claudejaune/KailScale`
- Go to the cloned repo: `cd KailScale`
- Make sure you meet the [Requirements](#requirements)
- Run `scripts/install.sh`
- Right-click your desktop > **Enter Edit Mode** > **Add or Manage Widgets**.
- Drag and drop the widget to your desktop or panel.

To uninstall, run `scripts/uninstall.sh` (though why would you?)

### Optional: receiving Taildrop files

The applet can send files. To enable receiving, use the `--with-taildrop-receive` flag while installing:

```bash
scripts/install.sh --with-taildrop-receive
```

The service runs `tailscale file get --wait` and drops received files into `~/Downloads`.

## Requirements

- KDE Plasma 6 (developed and tested on Plasma 6.8)
- `tailscale` CLI on `PATH`
- `wl-copy` (`wl-clipboard`) for copy actions
- `notify-send` (libnotify) for copy notifications
- `kdialog` for the Taildrop file picker
- `xdg-open` for the admin console and login page
- `pkexec` + a polkit agent for operator authorization

## Credits

The projects below were used as reference for behavior and architecture. This
is original code; no third-party code is copied or bundled.

- [igor-alexandrov/omarchy-tailscale](https://github.com/igor-alexandrov/omarchy-tailscale) (MIT) and the first-party `omarchy.tailscale` widget in [Omarchy](https://github.com/omacom/omarchy) (MIT): the feature set, CLI parsing behaviour and service design this port follows.
- [Arzaroth/TailGauge](https://github.com/Arzaroth/TailGauge): the Plasma `executable` data-source approach used by `TailscaleService.qml`.

## Technical details

Shit only nerds care about. No need to read any of this unless you want to develop this app.

> Unlike the rest of the README, I have not written or vetted this section. All of this comes directly from the coding agent

### Data source

The widget reads your **local Tailscale daemon** through the `tailscale` CLI
(`status --json`, `switch --list --json`, `exit-node list`, and the action
commands).

### Architecture

| File | Role |
|------|------|
| `plasmoid/contents/ui/main.qml` | Applet entry: service instance, contextual actions, compact/full representations |
| `plasmoid/contents/ui/TailscaleService.qml` | All state and every CLI call |
| `plasmoid/contents/ui/TailscaleModel.js` | Pure parsing of the CLI outputs (also unit-tested under node) |
| `plasmoid/contents/ui/FullPanel.qml` | Popup panel UI |
| `plasmoid/contents/ui/CopyMenu.qml` | Context menu with copy actions |
| `plasmoid/contents/ui/TailscaleIcon.qml`, `CompactIcon.qml` | Panel icon |

Plasma QML has no process API, so commands run through the `executable` data
engine (`Plasma5Support.DataSource`). Command lines are built with every
argument shell-quoted and wrapped in `sh -c`; the widget only ever invokes
`tailscale`, `xdg-open`, `wl-copy`, `kdialog` and `pkexec`.

### Development

```bash
# Parser unit tests (synthetic fixtures, no tailnet data)
node tests/model.test.js

# Service test: reads your LOCAL tailscale status, changes nothing
/usr/lib/qt6/bin/qmltestrunner -input tests/tst_service.qml

# UI smoke test: instantiates the real panel against live status
/usr/lib/qt6/bin/qmltestrunner -input tests/tst_panel.qml

# QML lint
/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml plasmoid/contents/ui/*.qml
```

Manual package install/uninstall (maintainers):

```bash
kpackagetool6 -t Plasma/Applet -i plasmoid
kpackagetool6 -t Plasma/Applet -r io.kailscale.plasmoid
```

After editing QML in this repo, reinstall with `-u plasmoid` (or `-i`) and
restart Plasma Shell — on Wayland the easiest way is logging out and back in.
