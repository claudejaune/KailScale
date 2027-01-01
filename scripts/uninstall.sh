#!/bin/sh
# Uninstall KailScale for the current user. No root required.
set -u

ok() {
    if [ -t 1 ]; then
        printf '\033[1;32m[ OK ]\033[0m %s\n' "$*"
    else
        printf '[ OK ] %s\n' "$*"
    fi
}

kpackagetool6 -t Plasma/Applet -r io.kailscale.plasmoid

# Disable and remove the optional Taildrop receive service if it was installed.
systemctl --user disable --now plasma-tailscale-receive.service 2>/dev/null || true
rm -f "$HOME/.local/bin/tailscale-receive" \
      "$HOME/.config/systemd/user/plasma-tailscale-receive.service" \
      "$HOME/.config/systemd/user/default.target.wants/plasma-tailscale-receive.service"
systemctl --user daemon-reload

echo
ok "KailScale uninstalled."
