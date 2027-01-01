import QtQuick.Controls as QQC2

// Shared copy menu used by every machine row, including This device.
// `node` has the same shape for all of them: { name, dnsName, ipv4[], ipv6[] }.
QQC2.Menu {
    id: root

    property var service
    property var node

    QQC2.MenuItem {
        text: "Copy IPv4"
        visible: root.node && root.node.ipv4.length > 0
        onTriggered: root.service.copyPeerIp(root.node)
    }

    QQC2.MenuItem {
        text: "Copy IPv6"
        visible: root.node && root.node.ipv6.length > 0
        onTriggered: root.service.copyPeerIpv6(root.node)
    }

    QQC2.MenuItem {
        text: "Copy DNS name"
        visible: root.node && root.node.dnsName !== ""
        onTriggered: root.service.copyPeerDns(root.node)
    }

    QQC2.MenuItem {
        text: "Copy name"
        visible: root.node !== null && root.node !== undefined
        onTriggered: root.service.copyPeerName(root.node)
    }
}
