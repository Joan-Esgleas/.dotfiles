// The search field of the launcher and the music menu. edited(text) on every change,
// accepted(text) on Enter
import QtQuick
import QtQuick.Layouts
import qs

Rectangle {
    id: root

    property alias text: input.text
    property alias input: input
    property string placeholder: "Search"

    signal edited(string text)
    signal accepted(string text)

    Layout.fillWidth: true
    implicitHeight: 46
    radius: 10
    color: Qt.rgba(0, 0, 0, 0.3)
    border.width: 2
    border.color: Theme.primaryContainer

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        spacing: 10

        Txt {
            text: "󰍉"
            color: Theme.primary
            font.pixelSize: 18
        }

        TextInput {
            id: input
            Layout.fillWidth: true
            clip: true
            font.family: Theme.font
            font.pixelSize: 16
            color: Theme.text
            selectionColor: Theme.primaryContainer
            selectByMouse: true
            onTextEdited: root.edited(text)
            onAccepted: root.accepted(text)

            Txt {
                anchors.fill: parent
                visible: input.text === ""
                text: root.placeholder
                color: Theme.outline
                font.pixelSize: 16
                font.bold: false
            }
        }
    }
}
