pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.extras as PlasmaExtras
import "TailscaleModel.js" as Model

// The popup panel: this device, accounts, exit nodes, machines and the admin
// console. All state and actions live in TailscaleService.
PlasmaExtras.Representation {
    id: root

    property var service
    property string mullvadFilter: ""

    Layout.minimumWidth: Kirigami.Units.gridUnit * 18
    Layout.minimumHeight: Kirigami.Units.gridUnit * 12
    Layout.preferredWidth: Kirigami.Units.gridUnit * 22
    Layout.preferredHeight: Kirigami.Units.gridUnit * 20
    collapseMarginsHint: true

    readonly property bool showConnections: service && (service.accounts.length > 1 || service.accountsAccessDenied)
    readonly property bool showExitNodes: service && service.active && (service.exitNodeEntries.length > 0 || service.mullvadRegions.length > 0)

    readonly property string selfSubtitle: {
        if (!service) return "";
        var parts = [];
        if (service.selfIp !== "") parts.push(service.selfIp);
        if (service.selfDnsName !== "") parts.push(service.selfDnsName);
        return parts.join(" · ");
    }

    readonly property var filteredRegions: filterRegions()

    function filterRegions() {
        if (!service) return [];
        var query = mullvadFilter.trim().toLowerCase();
        if (query === "") return [];
        var result = [];
        for (var i = 0; i < service.mullvadRegions.length; i++) {
            var region = service.mullvadRegions[i];
            var haystack = (region.name + " " + region.country + " " + region.city).toLowerCase();
            if (haystack.indexOf(query) !== -1) result.push(region);
        }
        return result;
    }

    function peerSubtitle(peer) {
        var parts = [];
        if (peer.ipv4.length > 0) parts.push(peer.ipv4[0]);
        if (peer.dnsName !== "") parts.push(peer.dnsName);
        if (!peer.online) parts.push("offline");
        return parts.join(" · ");
    }

    component SectionLabel: QQC2.Label {
        font.bold: true
        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        color: Kirigami.Theme.textColor
        opacity: 0.8
        Layout.fillWidth: true
        topPadding: Kirigami.Units.smallSpacing
    }

    component AccountDelegate: QQC2.ItemDelegate {
        required property var modelData
        Layout.fillWidth: true
        text: Model.accountLabel(modelData)
        highlighted: modelData.selected
        onClicked: root.service.switchAccount(modelData.id)
    }

    component ExitNodeDelegate: QQC2.ItemDelegate {
        required property var modelData
        Layout.fillWidth: true
        text: modelData.name + (root.service.settingExitNodeId === modelData.id ? " …" : "")
        highlighted: modelData.active
        onClicked: root.service.setExitNode(modelData)
    }

    component PeerDelegate: RowLayout {
        required property var modelData
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            source: Model.osIconName(modelData.os)
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            opacity: modelData.online ? 1.0 : 0.4
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            QQC2.Label {
                Layout.fillWidth: true
                text: modelData.name
                elide: Text.ElideRight
                color: modelData.online ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
            }

            QQC2.Label {
                Layout.fillWidth: true
                text: root.peerSubtitle(modelData)
                visible: text !== ""
                elide: Text.ElideRight
                color: Kirigami.Theme.disabledTextColor
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            }
        }

        QQC2.ToolButton {
            icon.name: "mail-send"
            display: QQC2.AbstractButton.IconOnly
            visible: root.service.canSendFiles(modelData)
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: "Send file"
            onClicked: root.service.sendFile(modelData)
        }

        QQC2.ToolButton {
            id: copyButton
            icon.name: "edit-copy"
            display: QQC2.AbstractButton.IconOnly
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: "Copy name or IP…"
            onClicked: copyMenu.popup(copyButton)
        }

        CopyMenu {
            id: copyMenu
            service: root.service
            node: modelData
        }
    }

    Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.y + column.implicitHeight + Kirigami.Units.largeSpacing
        clip: true
        flickableDirection: Flickable.VerticalFlick

        QQC2.ScrollBar.vertical: QQC2.ScrollBar {
            id: verticalScrollBar
            policy: QQC2.ScrollBar.AsNeeded
        }

        ColumnLayout {
            id: column
            x: Kirigami.Units.largeSpacing
            y: Kirigami.Units.largeSpacing
            width: parent.width - 2 * Kirigami.Units.largeSpacing - (panelFlick.contentHeight > panelFlick.height ? verticalScrollBar.width : 0)
            spacing: Kirigami.Units.smallSpacing

            // Header: identity, status and the on/off switch.
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                TailscaleIcon {
                    iconSize: Kirigami.Units.iconSizes.large
                    color: root.service.active ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
                    badgeColor: Kirigami.Theme.negativeTextColor
                    badgeTextColor: Kirigami.Theme.backgroundColor
                    crossed: !root.service.active && !root.service.needsLogin
                    warning: root.service.needsLogin
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    QQC2.Label {
                        Layout.fillWidth: true
                        text: root.service.installed && root.service.selfName !== "" ? root.service.selfName : "Tailscale"
                        font.bold: true
                        elide: Text.ElideRight
                    }

                    QQC2.Label {
                        Layout.fillWidth: true
                        text: root.service.statusText
                        color: Kirigami.Theme.disabledTextColor
                        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                        elide: Text.ElideRight
                    }
                }

                QQC2.Switch {
                    checked: root.service.active
                    enabled: root.service.installed
                    onToggled: {
                        if (checked !== root.service.active) root.service.toggle();
                    }
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                visible: root.service.lastError !== "" || root.service.actionStatus !== ""
                text: root.service.lastError !== "" ? root.service.lastError : root.service.actionStatus
                color: root.service.lastError !== "" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                wrapMode: Text.WordWrap
            }

            QQC2.Label {
                Layout.fillWidth: true
                visible: root.service.cliMissing
                text: "Tailscale CLI was not found on PATH. Install tailscale to use this widget."
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
            }

            // This device
            SectionLabel {
                text: "This device"
                visible: root.service.selfName !== ""
            }

            RowLayout {
                Layout.fillWidth: true
                visible: root.service.selfName !== ""
                spacing: Kirigami.Units.smallSpacing

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    QQC2.Label {
                        Layout.fillWidth: true
                        text: root.service.selfName
                        elide: Text.ElideRight
                    }

                    QQC2.Label {
                        Layout.fillWidth: true
                        text: root.selfSubtitle
                        visible: text !== ""
                        elide: Text.ElideRight
                        color: Kirigami.Theme.disabledTextColor
                        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                    }
                }

                QQC2.ToolButton {
                    id: selfCopyButton
                    icon.name: "edit-copy"
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Copy name or IP…"
                    onClicked: selfCopyMenu.popup(selfCopyButton)
                }

                CopyMenu {
                    id: selfCopyMenu
                    service: root.service
                    node: root.service.selfPeer
                }
            }

            // Accounts / connections
            SectionLabel {
                text: "Connections"
                visible: root.showConnections
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: root.showConnections
                spacing: 0

                QQC2.ItemDelegate {
                    Layout.fillWidth: true
                    visible: root.service.accountsAccessDenied
                    text: "Authorize Tailscale operator"
                    onClicked: root.service.authorizeOperator()
                }

                Repeater {
                    model: root.service.accountsAccessDenied ? [] : root.service.accounts
                    AccountDelegate {}
                }
            }

            // Exit nodes
            SectionLabel {
                text: "Exit nodes"
                visible: root.showExitNodes
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: root.showExitNodes
                spacing: 0

                Repeater {
                    model: root.service.exitNodeEntries
                    ExitNodeDelegate {}
                }

                QQC2.TextField {
                    Layout.fillWidth: true
                    visible: root.service.mullvadRegions.length > 0
                    placeholderText: "Filter Mullvad regions…"
                    text: root.mullvadFilter
                    onTextChanged: root.mullvadFilter = text
                }

                Repeater {
                    model: root.filteredRegions
                    ExitNodeDelegate {}
                }
            }

            // Machines
            SectionLabel {
                text: "Machines"
                visible: root.service.active
            }

            QQC2.Label {
                Layout.fillWidth: true
                visible: root.service.active && root.service.peers.length === 0
                text: "No machines found on this tailnet."
                color: Kirigami.Theme.disabledTextColor
                horizontalAlignment: Text.AlignHCenter
            }

            Repeater {
                model: root.service.active ? root.service.peers : []
                PeerDelegate {}
            }

            // Account
            SectionLabel {
                text: "Account"
            }

            QQC2.ItemDelegate {
                Layout.fillWidth: true
                text: "Open admin console"
                onClicked: root.service.openAdminConsole()
            }

            QQC2.Label {
                Layout.fillWidth: true
                visible: root.service.selectedAccountLabel !== ""
                text: root.service.selectedAccountLabel
                color: Kirigami.Theme.disabledTextColor
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                elide: Text.ElideRight
            }
        }

    }
}
