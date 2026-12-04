// Calendar menu: clock, date, a month calendar with a dot per calendar on days with events,
// and the events of the selected day (scripts/agenda.py: the accounts added with
// `agenda.py setup`, the 󰒓 button: Google, CalDAV, .ics, evolution-data-server). Opens on today.
// 󰐕 adds an event to the selected day, the trash of an event deletes it (after asking).
// Next to it, the weather (scripts/weather.py, Open-Meteo): now and the next days, for a
// place picked with the search button.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    readonly property var cal: Agenda.cal
    property var weather: ({
        "has_location": false, "place": "", "place_full": "", "icon": "", "temp": "", "desc": "",
        "feels": "", "details": "", "days": [], "updated": "", "error": ""
    })
    property bool weatherSearch: false
    property var weatherResults: []
    property string date: ""
    // New event form
    property bool creating: false
    property bool allDay: false
    property int calIndex: 0
    readonly property var newCal: cal.calendars.length > 0 ? cal.calendars[calIndex % cal.calendars.length] : null
    // The ref of the event whose deletion is being asked ("" none)
    property string confirmRef: ""

    contentWidth: 340 + 16 + 1 + 16 + 300

    function show(ymd) {
        if (ymd) {
            confirmRef = ""
            Agenda.show(ymd)
        }
    }

    function pad(n) {
        return (n < 10 ? "0" : "") + n
    }

    function openForm() {
        confirmRef = ""
        Agenda.actionError = ""
        newTitle.text = ""
        newLocation.text = ""
        allDay = false
        calIndex = 0   // agenda.py puts the last one used first
        // Today: the next full hour; other days: 9:00
        const now = new Date()
        let h = cal.day === cal.today ? Math.min(now.getHours() + 1, 23) : 9
        newStart.text = pad(h) + ":00"
        newEnd.text = pad(Math.min(h + 1, 23)) + ":" + (h + 1 > 23 ? "59" : "00")
        creating = true
        newTitle.input.forceActiveFocus()
    }

    function submit() {
        if (Agenda.busy || !newCal)
            return
        Agenda.create({
            "cal": newCal.key, "title": newTitle.text, "day": cal.day, "all_day": allDay,
            "start": newStart.text, "end": newEnd.text, "location": newLocation.text
        })
    }

    Connections {
        target: Agenda

        function onActionDone() {
            root.creating = false
            root.confirmRef = ""
        }
    }

    // weather.py prints its updates as JSON lines: {"weather": ..., "weather_results": ..., ...}
    function weatherRun(args, input) {
        Cmd.script("weather.py", args, out => {
            for (const line of out.split("\n")) {
                if (line.trim() === "")
                    continue
                try {
                    const o = JSON.parse(line)
                    if (o.weather !== undefined) root.weather = o.weather
                    if (o.weather_results !== undefined) root.weatherResults = o.weather_results
                    if (o.weather_search !== undefined) root.weatherSearch = o.weather_search
                } catch (e) {}
            }
        }, input)
    }

    Component.onCompleted: {
        Agenda.show("")   // opens on today
        Cmd.script("weather.py", ["json"], out => {
            try { root.weather = JSON.parse(out) } catch (e) {}
            // Then download the forecast if the cached one is old
            root.weatherRun(["refresh"])
        })
        Cmd.run(["date", "+%A, %-d %B %Y"], out => root.date = out.trim())
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
        onMinutesChanged: Cmd.run(["date", "+%A, %-d %B %Y"], out => root.date = out.trim())
    }

    component DayCell: Clickable {
        id: cell

        property var d
        readonly property bool selected: d.class.indexOf("selected") >= 0
        readonly property bool today: d.class.indexOf("today") >= 0
        readonly property bool other: d.class.indexOf("other") >= 0

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        hpad: 0
        vpad: 2
        radius: 6
        gradientFill: selected
        onClicked: root.show(d.ymd)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            Txt {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: cell.d.n
                font.bold: cell.selected || cell.today
                color: cell.selected ? Theme.primaryFg : cell.today ? Theme.primary
                     : cell.other ? Theme.alpha(Theme.outline, 0.5) : Theme.text
            }
            Row {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredHeight: 8
                spacing: 2

                Repeater {
                    model: cell.d.dots

                    Txt {
                        required property var modelData
                        text: "●"
                        font.pixelSize: 6
                        color: cell.selected ? Theme.primaryFg : modelData
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 16

        // ---------- Calendar
        ColumnLayout {
            Layout.preferredWidth: 340
            Layout.alignment: Qt.AlignTop
            spacing: 0

            Txt {
                Layout.alignment: Qt.AlignHCenter
                text: Qt.formatTime(clock.date, "HH:mm:ss")
                font.pixelSize: 44
                color: Theme.primary
            }
            Txt {
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: 8
                text: root.date
                color: Theme.dim
            }

            // Month grid: arrows or scrolling change month, clicking the title goes back to today
            Card {
                padding: 6

                WheelHandler {
                    onWheel: e => root.show(e.angleDelta.y > 0 ? root.cal.prev : root.cal.next)
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 4
                    spacing: 0

                    IconButton {
                        icon: "‹"
                        hpad: 10
                        vpad: 0
                        radius: 6
                        onClicked: root.show(root.cal.prev)
                    }
                    Clickable {
                        Layout.fillWidth: true
                        vpad: 0
                        radius: 6
                        onClicked: root.show(root.cal.today)

                        Txt {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: root.cal.title !== "" ? root.cal.title : "Loading…"
                            color: Theme.primary
                            opacity: Agenda.loading ? 0.6 : 1
                        }
                    }
                    IconButton {
                        icon: "›"
                        hpad: 10
                        vpad: 0
                        radius: 6
                        onClicked: root.show(root.cal.next)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    Repeater {
                        model: root.cal.weekdays

                        Txt {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            topPadding: 4
                            bottomPadding: 4
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData
                            color: Theme.tertiary
                        }
                    }
                }
                Repeater {
                    model: root.cal.weeks

                    RowLayout {
                        id: week

                        required property var modelData

                        Layout.fillWidth: true
                        spacing: 0

                        Repeater {
                            model: week.modelData

                            DayCell {
                                required property var modelData
                                d: modelData
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                spacing: 0

                Section {
                    Layout.topMargin: 0
                    Layout.bottomMargin: 0
                    text: root.cal.heading
                }
                IconButton {
                    visible: root.cal.calendars.length > 0
                    icon: root.creating ? "󰅖" : "󰐕"
                    size: 16
                    onClicked: {
                        if (root.creating)
                            root.creating = false
                        else
                            root.openForm()
                    }
                }
                IconButton {
                    icon: "󰒓"
                    size: 16
                    iconColor: Theme.dim
                    onClicked: {
                        Agenda.setup()
                        Menus.close()
                    }
                }
            }

            // ---------- New event on the selected day
            Card {
                visible: root.creating
                Layout.bottomMargin: 6
                spacing: 6

                TextField {
                    id: newTitle
                    placeholder: "Title"
                    onAccepted: root.submit()
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Toggle {
                        on: root.allDay
                        onClicked: root.allDay = !root.allDay
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: "All day"
                        color: root.allDay ? Theme.text : Theme.dim
                        font.bold: false
                    }
                    TextField {
                        id: newStart
                        visible: !root.allDay
                        Layout.fillWidth: false
                        Layout.preferredWidth: 68
                        placeholder: "9:00"
                        onAccepted: root.submit()
                    }
                    Txt {
                        visible: !root.allDay
                        text: "–"
                        color: Theme.dim
                    }
                    TextField {
                        id: newEnd
                        visible: !root.allDay
                        Layout.fillWidth: false
                        Layout.preferredWidth: 68
                        placeholder: "10:00"
                        onAccepted: root.submit()
                    }
                }
                TextField {
                    id: newLocation
                    placeholder: "Location (optional)"
                    onAccepted: root.submit()
                }
                // The calendar: click for the next one (right click: the previous one)
                Clickable {
                    Layout.fillWidth: true
                    vpad: 6
                    baseColor: Qt.rgba(0, 0, 0, 0.2)
                    onClicked: b => {
                        const n = root.cal.calendars.length
                        if (n > 0)
                            root.calIndex = (root.calIndex + (b === Qt.RightButton ? n - 1 : 1)) % n
                    }

                    Txt {
                        text: "●"
                        font.pixelSize: 12
                        color: root.newCal ? root.newCal.color : Theme.dim
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: root.newCal ? root.newCal.name : "No calendar to write to"
                        elide: Text.ElideRight
                        font.bold: false
                    }
                    Txt {
                        visible: root.cal.calendars.length > 1
                        text: "󰁔"
                        color: Theme.dim
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Txt {
                        Layout.fillWidth: true
                        text: Agenda.actionError
                        color: Theme.error
                        font.pixelSize: 11
                        font.bold: false
                        wrapMode: Text.WordWrap
                    }
                    Clickable {
                        vpad: 6
                        onClicked: root.creating = false

                        Txt {
                            text: "Cancel"
                            color: Theme.dim
                        }
                    }
                    Clickable {
                        vpad: 6
                        gradientFill: true
                        onClicked: root.submit()

                        Txt {
                            text: Agenda.busy ? "Saving…" : "Create"
                            color: Theme.primaryFg
                        }
                    }
                }
            }

            Empty {
                visible: root.cal.error !== ""
                text: root.cal.error
            }
            Empty {
                visible: root.cal.error === "" && root.cal.events.length === 0
                text: Agenda.loading ? "Loading…" : "No events"
            }
            Repeater {
                model: root.cal.events

                ColumnLayout {
                    id: evRow

                    required property var modelData
                    readonly property bool asking: root.confirmRef !== "" && root.confirmRef === modelData.ref

                    Layout.fillWidth: true
                    spacing: 0

                    Clickable {
                        Layout.fillWidth: true
                        vpad: 6
                        interactive: false
                        active: evRow.asking
                        spacing: 8

                        Txt {
                            text: "●"
                            font.pixelSize: 12
                            color: evRow.modelData.color
                        }
                        RowText {
                            text: evRow.modelData.title
                            sub: evRow.modelData.sub
                        }
                        ForgetButton {
                            visible: evRow.modelData.writable && !evRow.asking
                            onClicked: {
                                Agenda.actionError = ""
                                root.creating = false
                                root.confirmRef = evRow.modelData.ref
                            }
                        }
                    }
                    // Delete? (this one / the whole series / no)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 28
                        Layout.bottomMargin: 4
                        visible: evRow.asking
                        spacing: 4

                        Txt {
                            Layout.fillWidth: true
                            text: Agenda.actionError !== "" ? Agenda.actionError
                                : Agenda.busy ? "Deleting…"
                                : evRow.modelData.recurring ? "Delete this or every one?" : "Delete this event?"
                            color: Agenda.actionError !== "" ? Theme.error : Theme.dim
                            font.pixelSize: 11
                            font.bold: false
                            wrapMode: Text.WordWrap
                        }
                        Repeater {
                            model: evRow.modelData.recurring ? [["This one", false], ["All", true]] : [["Delete", false]]

                            Clickable {
                                required property var modelData

                                hpad: 8
                                vpad: 4
                                radius: 6
                                baseColor: Theme.alpha(Theme.error, 0.15)
                                hoverColor: Theme.alpha(Theme.error, 0.3)
                                onClicked: {
                                    if (!Agenda.busy)
                                        Agenda.remove(evRow.modelData.ref, modelData[1])
                                }

                                Txt {
                                    text: modelData[0]
                                    color: Theme.error
                                    font.pixelSize: 12
                                }
                            }
                        }
                        ForgetButton {
                            icon: "󰅖"
                            onClicked: root.confirmRef = ""
                        }
                    }
                }
            }
            Txt {
                Layout.fillWidth: true
                visible: root.cal.more !== ""
                text: root.cal.more
                color: Theme.dim
                font.pixelSize: 12
                font.bold: false
            }

            FooterButton {
                text: "󰃭  Open calendar app"
                onClicked: {
                    Cmd.detached([Quickshell.env("HOME") + "/.config/hypr/scripts/default-app.sh", "calendar"])
                    Menus.close()
                }
            }
        }

        Rectangle {
            Layout.fillHeight: true
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            implicitWidth: 1
            color: Theme.alpha(Theme.outline, 0.35)
        }

        // ---------- Weather
        ColumnLayout {
            Layout.preferredWidth: 300
            Layout.alignment: Qt.AlignTop
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: 4
                spacing: 0

                Txt {
                    Layout.fillWidth: true
                    text: root.weather.has_location ? `󰍎 ${root.weather.place}` : "󰍎 No place set"
                    color: Theme.primary
                }
                IconButton {
                    visible: root.weather.has_location
                    icon: "󰑐"
                    onClicked: root.weatherRun(["refresh", "force"])
                }
                IconButton {
                    icon: root.weatherSearch ? "󰅖" : "󰍉"
                    onClicked: {
                        root.weatherSearch = !root.weatherSearch
                        root.weatherResults = []
                        if (root.weatherSearch)
                            place.input.forceActiveFocus()
                    }
                }
            }

            // Search: type a city, Enter, pick one of the places found
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.weatherSearch || !root.weather.has_location
                spacing: 0

                TextField {
                    id: place
                    Layout.topMargin: 4
                    Layout.bottomMargin: 4
                    placeholder: "City"
                    onAccepted: t => {
                        root.weatherResults = [{ "i": -1, "name": "Searching…" }]
                        root.weatherRun(["search"], t)
                    }
                }
                Txt {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 6
                    Layout.leftMargin: 2
                    visible: root.weatherResults.length === 0
                    text: "Type a city and press Enter"
                    color: Theme.dim
                    font.pixelSize: 11
                    font.bold: false
                }
                Repeater {
                    model: root.weatherResults

                    Clickable {
                        required property var modelData

                        Layout.fillWidth: true
                        vpad: 6
                        interactive: modelData.i >= 0
                        onClicked: root.weatherRun(["set", String(modelData.i)])

                        Txt {
                            Layout.fillWidth: true
                            text: modelData.name
                            font.bold: false
                        }
                    }
                }
            }

            // Now
            RowLayout {
                Layout.topMargin: 8
                Layout.bottomMargin: 4
                visible: root.weather.temp !== ""
                spacing: 14

                Txt {
                    text: root.weather.icon
                    font.pixelSize: 64
                    color: Theme.tertiary
                    Layout.rightMargin: 12
                }
                ColumnLayout {
                    spacing: 0

                    Txt {
                        text: root.weather.temp
                        font.pixelSize: 44
                        color: Theme.primary
                    }
                    Txt {
                        text: root.weather.desc
                        color: Theme.dim
                    }
                }
            }
            Repeater {
                model: [root.weather.feels, root.weather.details]

                Txt {
                    required property var modelData
                    Layout.fillWidth: true
                    visible: modelData !== ""
                    text: modelData
                    color: Theme.dim
                    font.pixelSize: 11
                    font.bold: false
                }
            }

            // Next days
            Card {
                Layout.topMargin: 12
                padding: 0
                visible: root.weather.days.length > 0

                Repeater {
                    model: root.weather.days

                    RowLayout {
                        required property var modelData

                        Layout.fillWidth: true
                        Layout.leftMargin: 10
                        Layout.rightMargin: 10
                        Layout.topMargin: 5
                        Layout.bottomMargin: 5
                        spacing: 8

                        Txt {
                            Layout.preferredWidth: 44
                            text: modelData.name
                            color: Theme.tertiary
                        }
                        Txt {
                            Layout.preferredWidth: 26
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.icon
                            font.pixelSize: 18
                            color: Theme.primary
                        }
                        Txt {
                            Layout.fillWidth: true
                            text: modelData.rain
                            color: Theme.dim
                            font.pixelSize: 11
                            font.bold: false
                        }
                        Txt {
                            Layout.preferredWidth: 34
                            horizontalAlignment: Text.AlignRight
                            text: modelData.max
                        }
                        Txt {
                            Layout.preferredWidth: 34
                            horizontalAlignment: Text.AlignRight
                            text: modelData.min
                            color: Theme.dim
                            font.bold: false
                        }
                    }
                }
            }

            Empty {
                visible: root.weather.error !== ""
                text: root.weather.error
            }
            Txt {
                Layout.fillWidth: true
                Layout.topMargin: 8
                visible: root.weather.updated !== ""
                text: root.weather.updated
                color: Theme.dim
                font.pixelSize: 12
                font.bold: false
            }
        }
    }
}
