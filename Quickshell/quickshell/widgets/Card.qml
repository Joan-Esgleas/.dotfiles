// A lighter box around a column of children
import QtQuick
import QtQuick.Layouts
import qs

Rectangle {
    id: root

    default property alias content: col.data
    property alias spacing: col.spacing
    property real padding: 10

    Layout.fillWidth: true
    Layout.topMargin: 4
    implicitWidth: col.implicitWidth + 2 * padding
    implicitHeight: col.implicitHeight + 2 * padding
    radius: 8
    color: Theme.card

    ColumnLayout {
        id: col
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding
        spacing: 0
    }
}
