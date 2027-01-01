import QtQuick

// The Tailscale mark drawn natively: a 3x3 dot grid with the top row and the
// bottom corners faded. Crossed out when disconnected, "!" badge when the
// device needs login.
Item {
    id: root

    property real iconSize: 24
    property color color: "#ffffff"
    property color badgeColor: "#cc0000"
    property color badgeTextColor: "#ffffff"
    property bool crossed: false
    property bool warning: false

    width: iconSize
    height: iconSize
    implicitWidth: iconSize
    implicitHeight: iconSize

    readonly property real dotSize: Math.max(2, iconSize * 0.22)
    readonly property real step: (iconSize - dotSize) / 2

    Repeater {
        model: 9
        Rectangle {
            readonly property int column: index % 3
            readonly property int row: Math.floor(index / 3)
            x: column * root.step
            y: row * root.step
            width: root.dotSize
            height: root.dotSize
            radius: width / 2
            color: root.color
            opacity: (row === 1 || (row === 2 && column === 1)) ? 1.0 : 0.25
        }
    }

    Rectangle {
        visible: root.crossed
        anchors.centerIn: parent
        width: parent.width * 1.2
        height: Math.max(2, parent.height * 0.13)
        radius: height / 2
        color: root.color
        rotation: -45
    }

    Rectangle {
        visible: root.warning
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: Math.max(8, parent.width * 0.45)
        height: width
        radius: width / 2
        color: root.badgeColor
        border.width: 1
        border.color: root.badgeTextColor

        Text {
            anchors.centerIn: parent
            text: "!"
            color: root.badgeTextColor
            font.bold: true
            font.pixelSize: Math.max(6, parent.height * 0.7)
        }
    }
}
