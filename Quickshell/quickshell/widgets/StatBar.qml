// Thin progress bar (system tiles). level: "" (gradient), "warn" or "hot"
import QtQuick
import QtQuick.Layouts
import qs

Rectangle {
    id: root

    property real value: 0      // 0-100
    property string level: ""

    Layout.fillWidth: true
    Layout.topMargin: 6
    implicitHeight: 5
    radius: 3
    color: Qt.rgba(0, 0, 0, 0.45)

    Rectangle {
        width: root.width * Math.max(0, Math.min(1, root.value / 100))
        height: parent.height
        radius: 3
        visible: root.level === ""
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.primary }
            GradientStop { position: 1; color: Theme.tertiary }
        }
    }
    Rectangle {
        width: root.width * Math.max(0, Math.min(1, root.value / 100))
        height: parent.height
        radius: 3
        visible: root.level !== ""
        color: root.level === "hot" ? Theme.error : Theme.tertiary
    }
}
