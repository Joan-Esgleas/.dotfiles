pragma Singleton
// The calendar menu's month and events (scripts/agenda.py: the accounts of
// ~/.config/agenda/accounts.json, added with `agenda.py setup`). Kept here so the menu opens
// with what was last read. agenda.py runs all the time ("serve"): it answers each day at once
// from its cache and again when the accounts have been read, and creates and deletes events.
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
    id: root

    property var cal: ({
        "id": 0, "loading": true, "title": "", "weekdays": [], "weeks": [], "day": "", "prev": "",
        "next": "", "today": "", "heading": "TODAY", "events": [], "more": "", "error": "",
        "calendars": [], "action": null
    })
    property int lastId: 0
    // The id of the last day asked for: answers for earlier ones are left out
    property int dayId: 0
    // An answer to the last day asked for hasn't come, or it's still being read
    readonly property bool loading: cal.id < dayId || cal.loading
    // Creating or deleting: the id of the action, 0 when none is running
    property int busy: 0
    // Error of the last action ("" if it went well)
    property string actionError: ""

    // Emitted when an action ends well (the menu closes its form)
    signal actionDone(int id)

    function send(msg) {
        if (!proc.running)
            return 0
        msg.id = ++lastId
        proc.write(JSON.stringify(msg) + "\n")
        return msg.id
    }

    // ymd: "Y M D" (as agenda.py gives prev/next/today), "" for today
    function show(ymd) {
        const id = send({ "day": ymd ? String(ymd) : "" })
        if (id)
            dayId = id
    }

    // ev: {cal, title, day, all_day, start, end, location}
    function create(ev) {
        actionError = ""
        busy = send({ "create": ev })
    }

    function remove(ref, series) {
        actionError = ""
        busy = send({ "delete": { "ref": ref, "series": series === true } })
    }

    // The window to add or remove accounts
    function setup() {
        Cmd.detached(["xdg-terminal-exec", Config.script("agenda.py"), "setup"])
    }

    Process {
        id: proc

        command: [Config.script("agenda.py"), "serve"]
        stdinEnabled: true
        running: true

        stdout: SplitParser {
            onRead: data => {
                let msg
                try {
                    msg = JSON.parse(data)
                } catch (e) {
                    console.warn("Agenda: bad JSON from agenda.py", e)
                    return
                }
                const a = msg.action
                if (a && a.id === root.busy) {
                    root.busy = 0
                    root.actionError = a.error
                    if (a.ok)
                        root.actionDone(a.id)
                }
                // Clicking faster than it answers: only the last day asked for matters
                if (msg.id >= root.dayId)
                    root.cal = msg
            }
        }

        onRunningChanged: {
            root.busy = 0
            if (running) {
                root.lastId = 0
                root.dayId = 0
                root.cal = Object.assign({}, root.cal, { "id": 0 })
                root.show("")
            } else {
                restart.start()
            }
        }
    }

    Timer {
        id: restart
        interval: 2000
        onTriggered: proc.running = true
    }
}
