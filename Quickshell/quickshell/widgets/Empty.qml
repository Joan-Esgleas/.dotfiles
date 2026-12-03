// A gray message where a list would be ("No devices", "Loading…")
import QtQuick
import QtQuick.Layouts
import qs

Txt {
    Layout.fillWidth: true
    topPadding: 8
    bottomPadding: 8
    leftPadding: 4
    rightPadding: 4
    color: Theme.outline
    font.bold: false
    wrapMode: Text.WordWrap
}
