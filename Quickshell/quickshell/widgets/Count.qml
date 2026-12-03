// A number in a pill (how many items a dropdown has)
import QtQuick
import qs

Rectangle {
    id: root

    property string text

    implicitWidth: Math.max(label.implicitWidth + 14, 18)
    implicitHeight: 18
    radius: 9
    color: Theme.primary

    Txt {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: Theme.primaryFg
        font.pixelSize: 11
    }
}
