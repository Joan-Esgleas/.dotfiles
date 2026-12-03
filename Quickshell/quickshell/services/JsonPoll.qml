// Runs a command that prints JSON: when created, every `interval` ms (0: never again) and
// on refresh(). `value` holds the last answer that parsed.
import QtQuick
import Quickshell.Io

Process {
    id: root

    property var value
    property int interval: 0
    property bool again: false

    signal loaded

    function refresh() {
        if (running)
            again = true
        else
            running = true
    }

    stdout: StdioCollector {
        onStreamFinished: {
            const t = text.trim()
            if (t === "")
                return
            try {
                root.value = JSON.parse(t)
                root.loaded()
            } catch (e) {
                console.warn("JsonPoll: bad JSON from", root.command, e)
            }
        }
    }

    onRunningChanged: {
        if (!running && again) {
            again = false
            running = true
        }
    }

    Component.onCompleted: running = true

    property Timer timer: Timer {
        interval: Math.max(root.interval, 100)
        running: root.interval > 0
        repeat: true
        onTriggered: root.refresh()
    }
}
