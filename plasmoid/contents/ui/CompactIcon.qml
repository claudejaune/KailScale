import QtQuick
import org.kde.kirigami as Kirigami

// Panel icon. Clicking opens the full representation (the panel popup);
// right-click offers the contextual actions from main.qml.
Item {
    id: root

    property var service

    implicitWidth: Kirigami.Units.iconSizes.small
    implicitHeight: Kirigami.Units.iconSizes.small
    width: implicitWidth
    height: implicitHeight

    TailscaleIcon {
        anchors.centerIn: parent
        iconSize: Kirigami.Units.iconSizes.small
        color: root.service && root.service.active ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
        badgeColor: Kirigami.Theme.negativeTextColor
        badgeTextColor: Kirigami.Theme.backgroundColor
        crossed: root.service && !root.service.active && !root.service.needsLogin
        warning: root.service && root.service.needsLogin
    }
}
