import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_refreshIntervalSeconds: refreshInterval.value

    Kirigami.FormLayout {
        SpinBox {
            id: refreshInterval
            Kirigami.FormData.label: i18n("Refresh interval (seconds):")
            from: 5
            to: 3600
            stepSize: 5
        }
    }
}
