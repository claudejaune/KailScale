import QtTest
import QtQuick.Window
import QtQuick.Layouts
import "../plasmoid/contents/ui" as UI

// Instantiates the real panel UI with the real service inside a visible
// window. Any QML runtime error (bad
// property, failing binding, broken delegate) shows up in the qmltestrunner
// output as a QWARN. These tests only READ your local tailscale status;
// they never toggle, switch or change anything, and never touch the
// clipboard.
TestCase {
    id: root
    name: "PanelSmokeTest"

    UI.TailscaleService {
        id: service
    }

    Window {
        id: testWindow
        visible: true
        width: 500
        height: 700

        UI.FullPanel {
            id: panel
            service: service
            anchors.fill: parent
        }
    }

    function waitForStatus() {
        service.refreshIntervalSeconds = 3600
        service.refresh()
        tryCompare(service, "statusReady", true, 10000)
        tryCompare(service, "installed", true, 10000)
        wait(500) // let repeaters build their delegates
    }

    function test_panelRendersWithLiveStatus() {
        waitForStatus()
        verify(panel.height > 0)
        // Plasmashell sizes the popup from these hints; without a height
        // the popup opens at zero height and left-click appears dead.
        verify(panel.Layout.preferredWidth > 0)
        verify(panel.Layout.preferredHeight > 0)
        wait(1000) // let auxiliary polls finish
    }
}
