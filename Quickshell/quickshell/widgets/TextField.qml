// A text box (Wi-Fi password, weather place). accepted(text) on Enter
import QtQuick
import QtQuick.Layouts
import qs

Rectangle {
    id: root

    property alias text: input.text
    property alias input: input
    property bool password: false
    property string placeholder: ""

    signal accepted(string text)

    Layout.fillWidth: true
    implicitHeight: input.implicitHeight + 16
    radius: 8
    color: Qt.rgba(0, 0, 0, 0.35)
    border.width: 2
    border.color: input.activeFocus ? Theme.primary : Theme.primaryContainer

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        font.family: Theme.font
        font.pixelSize: 14
        color: Theme.text
        selectionColor: Theme.primaryContainer
        selectByMouse: true
        echoMode: root.password ? TextInput.Password : TextInput.Normal
        onAccepted: root.accepted(text)
    }

    Txt {
        anchors.fill: input
        visible: input.text === ""
        text: root.placeholder
        color: Theme.outline
        font.bold: false
    }
}
