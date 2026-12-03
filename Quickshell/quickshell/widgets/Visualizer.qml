// 32 bars (scripts/cava.py) that grow up out of the top edge of the card under them
import QtQuick
import QtQuick.Layouts
import qs
import qs.services

Item {
    Layout.fillWidth: true
    implicitHeight: 20

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        spacing: 6

        Repeater {
            model: 32

            Rectangle {
                required property int index
                anchors.bottom: parent.bottom
                width: 6
                height: Math.max(0, Math.min(100, Audio.bars[index] ?? 0)) / 100 * 20
                topLeftRadius: 3
                topRightRadius: 3
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.tertiary }
                    GradientStop { position: 1; color: Theme.primary }
                }
            }
        }
    }
}
