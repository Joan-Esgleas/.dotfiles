// A fixed-height list that scrolls (launcher results, the music menu's lists)
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs

Flickable {
    id: root

    default property alias content: col.data
    property alias spacing: col.spacing

    Layout.fillWidth: true
    clip: true
    contentWidth: width
    contentHeight: col.implicitHeight
    boundsBehavior: Flickable.StopAtBounds

    // Scroll so that item is visible (keyboard selection)
    function show(item) {
        if (!item)
            return
        const p = item.mapToItem(col, 0, 0)
        if (p.y < contentY)
            contentY = p.y
        else if (p.y + item.height > contentY + height)
            contentY = p.y + item.height - height
    }

    ColumnLayout {
        id: col
        width: root.width - 10
        spacing: 0
    }

    ScrollBar.vertical: ScrollBar {
        policy: root.contentHeight > root.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
        width: 4
        contentItem: Rectangle {
            implicitWidth: 4
            radius: 2
            color: Theme.alpha(Theme.primary, 0.4)
        }
        background: Item {}
    }
}
