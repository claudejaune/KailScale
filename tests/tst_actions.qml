import QtTest
import QtQuick
import org.kde.plasma.core as PlasmaCore

// Validates the mechanics main.qml relies on for its dynamic context menu:
// creating PlasmaCore.Action objects from a Component, setting text and
// icon.name from JavaScript, and connecting to the triggered signal.
TestCase {
    id: root
    name: "ContextActionTest"

    property bool fired: false

    Component {
        id: actionComponent
        PlasmaCore.Action {}
    }

    function test_actionCreationAndSignal() {
        var action = actionComponent.createObject(root);
        verify(action !== null);

        action.text = "Copy IP: alpha (100.64.0.2)";
        action.icon.name = "edit-copy";
        action.toolTip = "Copy IP address";
        compare(action.text, "Copy IP: alpha (100.64.0.2)");
        compare(action.icon.name, "edit-copy");
        compare(action.toolTip, "Copy IP address");

        action.enabled = false;
        verify(!action.enabled);
        action.enabled = true;
        verify(action.enabled);

        action.triggered.connect(function() { root.fired = true; });
        action.triggered(); // emit the signal to prove the connection works
        verify(root.fired);

        action.destroy();
    }
}
