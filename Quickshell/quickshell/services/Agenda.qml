pragma Singleton
// The calendar menu's month and events (scripts/agenda.py, evolution-data-server). Kept here
// so the menu opens with what was last read while it reads again (that takes ~3 s: the
// calendars wait for their accounts to be online). Today's month is read when the shell starts.
import QtQuick
import Quickshell
import qs

Singleton {
    id: root

    readonly property var cal: poll.value ?? {
        "title": "", "weekdays": [], "weeks": [], "prev": "", "next": "", "today": "",
        "heading": "TODAY", "events": [], "more": "", "error": ""
    }
    readonly property bool loading: poll.running

    // ymd: "Y M D" (as agenda.py gives prev/next/today), "" for today
    function show(ymd) {
        poll.command = [Config.script("agenda.py"), "json"].concat(ymd ? String(ymd).split(" ") : [])
        poll.refresh()
    }

    JsonPoll {
        id: poll
        command: [Config.script("agenda.py"), "json"]
    }
}
