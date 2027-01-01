#!/bin/sh
# Install KailScale for the current user. No root required.
# Works on any distro that has KDE Plasma 6 (kpackagetool6); the tailscale
# CLI must also be installed for the widget to read Tailscale status.
# Usage: scripts/install.sh [--with-taildrop-receive]
# Taildrop receiving is optional and off by default.
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

ok() {
    if [ -t 1 ]; then
        printf '\033[1;32m[ OK ]\033[0m %s\n' "$*"
    else
        printf '[ OK ] %s\n' "$*"
    fi
}

info() {
    if [ -t 1 ]; then
        printf '\033[34m[INFO]\033[0m %s\n' "$*"
    else
        printf '[INFO] %s\n' "$*"
    fi
}

if kpackagetool6 -t Plasma/Applet -l | grep -qx "io.kailscale.plasmoid"; then
    kpackagetool6 -t Plasma/Applet -u "$repo_dir/plasmoid"
else
    kpackagetool6 -t Plasma/Applet -i "$repo_dir/plasmoid"
fi

if [ "${1:-}" = "--with-taildrop-receive" ]; then
    info "Installing Taildrop receive service..."
    mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"
    install -m755 "$repo_dir/scripts/tailscale-receive" "$HOME/.local/bin/tailscale-receive"
    install -m644 "$repo_dir/systemd/plasma-tailscale-receive.service" "$HOME/.config/systemd/user/"
    systemctl --user daemon-reload
    systemctl --user enable --now plasma-tailscale-receive.service
fi

echo
ok "KailScale installed successfully"
ok "Run 'Add or Manage Widgets' in Plasma and add 'KailScale' to your panel or desktop."
