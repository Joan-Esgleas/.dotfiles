// Something to click: a rounded box around a row of children, lit when hovered.
// clicked(button): Qt.LeftButton, Qt.RightButton or Qt.MiddleButton
// gradientFill: painted with the border's gradient (the selected tab, profile or day)
import QtQuick
import QtQuick.Layouts
import qs

Rectangle {
    id: root

    default property alias content: row.data
    property alias spacing: row.spacing
    property real hpad: 10
    property real vpad: 8
    property bool active: false
    property bool interactive: true
    property bool gradientFill: false
    property color baseColor: "transparent"
    property color hoverColor: Theme.hover
    property color activeColor: Theme.alpha(Theme.primaryContainer, 0.55)
    readonly property bool hovered: mouse.containsMouse

    signal clicked(int button)

    implicitWidth: row.implicitWidth + 2 * hpad
    implicitHeight: row.implicitHeight + 2 * vpad
    radius: 8
    color: gradientFill ? "transparent" : active ? activeColor : (hovered && interactive) ? hoverColor : baseColor

    Behavior on color {
        ColorAnimation { duration: 100 }
    }

    GradientShape {
        anchors.fill: parent
        radius: root.radius
        visible: root.gradientFill
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: m => root.clicked(m.button)
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: root.hpad
        anchors.rightMargin: root.hpad
        anchors.topMargin: root.vpad
        anchors.bottomMargin: root.vpad
        spacing: 6
    }
}
