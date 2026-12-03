// Text in the shell's font: bold 14px, one line, cut with … when it doesn't fit
import QtQuick
import qs

Text {
    font.family: Theme.font
    font.pixelSize: 14
    font.bold: true
    color: Theme.text
    elide: Text.ElideRight
    textFormat: Text.PlainText
    verticalAlignment: Text.AlignVCenter
}
