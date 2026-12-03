// Square picture with rounded corners (cover art, thumbnails); a glyph while there's none
import QtQuick
import Quickshell.Widgets
import qs

Item {
    id: root

    property string source: ""     // a path or a URL
    property int size: 40
    property string glyph: ""
    property int glyphSize: 18
    property real radius: 8

    readonly property string url: source === "" ? "" : source.startsWith("/") ? "file://" + source : source

    implicitWidth: size
    implicitHeight: size

    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: image.status === Image.Ready ? "transparent" : Theme.alpha(Theme.primaryContainer, 0.5)

        Image {
            id: image
            anchors.fill: parent
            source: root.url
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: root.size * 2
            sourceSize.height: root.size * 2
        }
    }

    Txt {
        anchors.centerIn: parent
        visible: image.status !== Image.Ready
        text: root.glyph
        color: Theme.primary
        font.pixelSize: root.glyphSize
    }
}
