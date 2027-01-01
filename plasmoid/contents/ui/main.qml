pragma ComponentBehavior: Bound

import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root

    TailscaleService {
        id: tailscale
        refreshIntervalSeconds: Plasmoid.configuration.refreshIntervalSeconds
    }

    Plasmoid.icon: "network-vpn"

    // The panel popup is unreliable in some Plasmashell sessions, so the
    // main actions - including copying a machine's IP - are also exposed
    // through the right-click context menu, which does work. That list is
    // built dynamically because it contains one action per tailnet machine.
    Component {
        id: actionComponent
        PlasmaCore.Action {}
    }

    property var contextActions: []
    property string contextSignature: ""

    function addContextAction(actions, text, iconName, enabled, tooltip, callback) {
        var action = actionComponent.createObject(root);
        action.text = text;
        if (iconName !== "") action.icon.name = iconName;
        action.enabled = enabled;
        if (tooltip !== "") action.toolTip = tooltip;
        if (callback) action.triggered.connect(callback);
        actions.push(action);
    }

    function rebuildContextActions() {
        // Only rebuild when something visible actually changed: status polls
        // assign a fresh peers array every time, but the menu should not be
        // rebuilt every 30 seconds.
        var signature = JSON.stringify({
            active: tailscale.active,
            installed: tailscale.installed,
            peers: tailscale.peers.map(function(p) { return [p.id, p.name, p.ipv4]; })
        });
        if (signature === contextSignature) return;
        contextSignature = signature;

        try {
            var actions = [];
            addContextAction(actions,
                tailscale.active ? "Turn Tailscale off" : "Turn Tailscale on",
                "network-vpn", tailscale.installed, "",
                function() { tailscale.toggle(); });
            addContextAction(actions, "Refresh", "view-refresh", true, "",
                function() { tailscale.refresh(); });
            addContextAction(actions, "Open admin console", "web-browser", true, "",
                function() { tailscale.openAdminConsole(); });

            if (tailscale.active && tailscale.peers.length > 0) {
                var separator = actionComponent.createObject(root);
                separator.isSeparator = true;
                actions.push(separator);
                tailscale.peers.forEach(function(peer) {
                    if (peer.ipv4.length === 0) return;
                    addContextAction(actions, peer.name, "edit-copy", true, "Copy IP address",
                        function() { tailscale.copyPeerIp(peer); });
                });
            }
            contextActions = actions;
        } catch (error) {
            console.error("Tailscale: could not build context actions: " + error);
        }
    }

    Plasmoid.contextualActions: root.contextActions

    Connections {
        target: tailscale
        function onPeersChanged() { root.rebuildContextActions() }
        function onActiveChanged() { root.rebuildContextActions() }
        function onInstalledChanged() { root.rebuildContextActions() }
    }

    Component.onCompleted: root.rebuildContextActions()

    compactRepresentation: CompactIcon {
        service: tailscale
    }

    fullRepresentation: FullPanel {
        service: tailscale
    }
}
