// Runs a command that prints a JSON line per change and keeps `value` up to date
// (like an eww deflisten). If the command dies it starts again.
import QtQuick
import Quickshell.Io

Process {
    id: root

    property var value

    running: true

    stdout: SplitParser {
        onRead: data => {
            try {
                root.value = JSON.parse(data)
            } catch (e) {
                console.warn("JsonListen: bad JSON from", root.command, e)
            }
        }
    }

    onRunningChanged: if (!running) restart.start()

    property Timer restart: Timer {
        id: restart
        interval: 2000
        onTriggered: root.running = true
    }
}
