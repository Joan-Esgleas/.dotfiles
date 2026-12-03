pragma Singleton
// The calendar menu's month and events (scripts/agenda.py, evolution-data-server). Kept here
// so the menu opens with what was last read. agenda.py runs all the time ("serve"): opening
// the calendars takes ~3 s (they wait for their accounts to be online), so it opens them once
// and then answers each day asked for in milliseconds. Today's month is read when the shell starts.
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
    id: root

    property var cal: ({
        "title": "", "weekdays": [], "weeks": [], "prev": "", "next": "", "today": "",
        "heading": "TODAY", "events": [], "more": "", "error": ""
    })
    // Days asked for and not answered yet
    property int pending: 0
    readonly property bool loading: pending > 0

    // ymd: "Y M D" (as agenda.py gives prev/next/today), "" for today
    function show(ymd) {
        if (!proc.running)
            return
        pending++
        proc.write((ymd ? String(ymd) : "") + "\n")
    }

    Process {
        id: proc

        command: [Config.script("agenda.py"), "serve"]
        stdinEnabled: true
        running: true

        stdout: SplitParser {
            onRead: data => {
                root.pending = Math.max(0, root.pending - 1)
                // Clicking faster than it answers: only the last answer matters
                if (root.pending > 0)
                    return
                try {
                    root.cal = JSON.parse(data)
                } catch (e) {
                    console.warn("Agenda: bad JSON from agenda.py", e)
                }
            }
        }

        onRunningChanged: {
            root.pending = 0
            if (running)
                root.show("")
            else
                restart.start()
        }
    }

    Timer {
        id: restart
        interval: 2000
        onTriggered: proc.running = true
    }
}
