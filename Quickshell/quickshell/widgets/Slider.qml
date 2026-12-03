// Horizontal slider (volume, brightness, seek). Shows `value`; while it's dragged it shows
// where the pointer is and sends moved(v) (whole numbers, at most every 50 ms, and the
// last one on release), so the backend isn't flooded and the knob doesn't jump back.
import QtQuick
import QtQuick.Layouts
import qs

Item {
    id: root

    property real from: 0
    property real to: 100
    property real value: 0
    property bool muted: false

    property real dragValue: 0
    property bool pending: false
    readonly property bool dragging: mouse.pressed
    readonly property real shown: dragging || hold.running ? dragValue : value
    readonly property real frac: to > from ? Math.max(0, Math.min(1, (shown - from) / (to - from))) : 0

    signal moved(real value)

    Layout.fillWidth: true
    implicitWidth: 120
    implicitHeight: 20

    function send() {
        pending = false
        root.moved(dragValue)
        throttle.restart()
    }

    function drag(x) {
        const f = Math.max(0, Math.min(1, (x - trough.x) / trough.width))
        const v = Math.round(from + f * (to - from))
        if (v === dragValue && !pending)
            return
        dragValue = v
        if (throttle.running)
            pending = true
        else
            send()
    }

    Timer {
        id: throttle
        interval: 50
        onTriggered: if (root.pending) root.send()
    }

    // After release, keep showing the dragged value until the backend has caught up
    Timer {
        id: hold
        interval: 700
    }

    Rectangle {
        id: trough
        x: 10
        width: root.width - 20
        height: 6
        radius: 3
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba(0, 0, 0, 0.45)

        Rectangle {
            width: trough.width * root.frac
            height: parent.height
            radius: 3
            visible: !root.muted
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.primary }
                GradientStop { position: 1; color: Theme.tertiary }
            }
        }
        Rectangle {
            width: trough.width * root.frac
            height: parent.height
            radius: 3
            visible: root.muted
            color: Theme.outline
        }
    }

    Rectangle {
        width: 14
        height: 14
        radius: 7
        x: trough.x + trough.width * root.frac - 7
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.surfaceFg
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        onPressed: m => {
            root.dragValue = root.value
            root.drag(m.x)
        }
        onPositionChanged: m => root.drag(m.x)
        onReleased: {
            if (root.pending) {
                throttle.stop()
                root.send()
            }
            hold.restart()
        }
    }
}
