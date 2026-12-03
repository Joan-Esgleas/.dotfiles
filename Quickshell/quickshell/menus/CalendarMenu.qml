// Calendar menu: clock, date, a month calendar with a dot per calendar on days with events,
// and the events of the selected day (scripts/agenda.py: the calendars synced by
// evolution-data-server, the accounts in GNOME Calendar / Online Accounts). Opens on today.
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

    contentWidth: 340 + 16 + 1 + 16 + 300

    function show(ymd) {
        if (ymd)
            Agenda.show(ymd)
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

            Section { text: root.cal.heading }
            Empty {
                visible: root.cal.error !== ""
                text: root.cal.error
            }
            Empty {
                visible: root.cal.error === "" && root.cal.events.length === 0
                text: "No events"
            }
            Repeater {
                model: root.cal.events

                Clickable {
                    required property var modelData

                    Layout.fillWidth: true
                    vpad: 6
                    interactive: false
                    spacing: 8

                    Txt {
                        text: "●"
                        font.pixelSize: 12
                        color: modelData.color
                    }
                    RowText {
                        text: modelData.title
                        sub: modelData.sub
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
