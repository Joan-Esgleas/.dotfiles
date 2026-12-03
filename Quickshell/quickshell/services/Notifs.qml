pragma Singleton
// The bar's bell: dunst's history through scripts/notifications.py.
//   󰂞 N unread, 󰂚 nothing new, 󰂛 do not disturb (popups hidden)
import QtQuick
import Quickshell
import qs

Singleton {
    id: root

    readonly property var bell: poll.value ?? { "text": "󰂚", "class": "off" }

    function refresh() {
        poll.refresh()
    }

    // Run a notifications.py command, then update the bell (and done(), if given)
    function run(args, done) {
        Cmd.script("notifications.py", args, () => {
            refresh()
            if (done)
                done()
        })
    }

    JsonPoll {
        id: poll
        command: [Config.script("notifications.py"), "bar"]
        interval: 2000
    }
}
