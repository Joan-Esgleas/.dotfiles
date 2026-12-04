// The menu of a tray app (right click on its icon), drawn like the other menus instead of
// Qt's own: its entries (DBusMenu, through QsMenuOpener) with their icons, check boxes and
// radio buttons, separators, and submenus, which open in place with a back button.
// Clicking an entry runs it and closes the menu.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    readonly property var tray: Menus.trayItem
    // Submenus opened, innermost last
    property var stack: []
    readonly property var current: stack.length > 0 ? stack[stack.length - 1] : tray?.menu ?? null

    contentWidth: 260
    padding: 8

    // "&Open" -> "Open" (DBusMenu marks the keyboard shortcut letter with &)
    function label(text) {
        return (text || "").replace(/&&/g, "\u0000").replace(/&/g, "").replace(/\u0000/g, "&")
    }

    QsMenuOpener {
        id: opener
        menu: root.current
    }

    // The app, or the submenu with a way back
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.bottomMargin: 6
        spacing: 8

        IconButton {
            visible: root.stack.length > 0
            icon: "󰁍"
            size: 16
            hpad: 6
            onClicked: root.stack = root.stack.slice(0, -1)
        }
        IconImage {
            visible: root.stack.length === 0 && source !== ""
            implicitSize: 20
            source: root.tray?.icon ?? ""
        }
        Txt {
            Layout.fillWidth: true
            text: root.stack.length > 0 ? root.label(root.current?.text)
                : root.tray?.tooltipTitle || root.tray?.title || root.tray?.id || ""
            color: Theme.primary
            elide: Text.ElideRight
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        implicitHeight: 1
        color: Theme.alpha(Theme.outline, 0.35)
    }

    Empty {
        visible: opener.children.values.length === 0
        text: "Empty menu"
    }

    Repeater {
        model: opener.children

        Loader {
            id: entry

            required property var modelData

            Layout.fillWidth: true
            sourceComponent: modelData.isSeparator ? separator : row

            Component {
                id: separator

                Rectangle {
                    implicitHeight: 9
                    color: "transparent"

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: 1
                        color: Theme.alpha(Theme.outline, 0.25)
                    }
                }
            }

            Component {
                id: row

                Clickable {
                    readonly property var e: entry.modelData
                    readonly property bool checkable: e.buttonType !== QsMenuButtonType.None
                    readonly property bool checked: e.checkState === Qt.Checked

                    vpad: 6
                    hpad: 8
                    spacing: 8
                    interactive: e.enabled
                    opacity: e.enabled ? 1 : 0.45
                    onClicked: {
                        if (e.hasChildren) {
                            root.stack = root.stack.concat([e])
                        } else {
                            e.triggered()
                            Menus.close()
                        }
                    }

                    // A check box, a radio button, the entry's icon, or room for one
                    Item {
                        implicitWidth: 20
                        implicitHeight: 20

                        Txt {
                            anchors.centerIn: parent
                            visible: checkable
                            text: e.buttonType === QsMenuButtonType.RadioButton
                                ? (checked ? "󰐾" : "󰄰")
                                : (checked ? "󰄲" : "󰄱")
                            color: checked ? Theme.primary : Theme.outline
                            font.pixelSize: 16
                        }
                        IconImage {
                            anchors.centerIn: parent
                            visible: !checkable && source !== ""
                            implicitSize: 18
                            source: e.icon
                        }
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: root.label(e.text)
                        elide: Text.ElideRight
                        font.bold: false
                    }
                    Txt {
                        visible: e.hasChildren
                        text: "󰅂"
                        color: Theme.dim
                    }
                }
            }
        }
    }
}
