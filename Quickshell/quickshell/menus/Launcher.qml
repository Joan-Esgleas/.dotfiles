// App launcher (SUPER+SPACE): type to search, Enter opens the selected result (the first one
// unless you move), Up/Down/Tab move through the list, Escape or a click outside closes it.
// Apps are the .desktop files Quickshell finds (DesktopEntries); each launch is counted in
// ~/.cache/quickshell/launcher-usage.json to put often used apps first (the eww launcher's
// counts are read once from ~/.cache/eww). Apps are started by the compositor (Hyprland or
// Sway) with gtk-launch, so they get its environment and window rules, and Terminal=true
// apps work. Its background is see-through only in Hyprland, which blurs behind it.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.I3
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    property string query: ""
    property int selected: 0
    property var usage: ({})
    property bool usageLoaded: false
    readonly property int maxResults: 30

    readonly property string usageFile: Quickshell.env("HOME") + "/.cache/quickshell/launcher-usage.json"
    readonly property string oldUsageFile: Quickshell.env("HOME") + "/.cache/eww/launcher-usage.json"

    readonly property var apps: {
        const seen = new Set()
        const out = []
        const all = DesktopEntries.applications.values
        for (let i = 0; i < all.length; i++) {
            const e = all[i]
            if (e.noDisplay || !e.name || seen.has(e.id))
                continue
            seen.add(e.id)
            out.push(e)
        }
        return out
    }
    readonly property var results: rank(query, apps, usage)

    translucent: !Config.sway   // Sway doesn't blur
    contentWidth: 560

    // A list (or a string) as one string
    function joined(v) {
        return Array.isArray(v) ? v.join(" ") : String(v ?? "")
    }

    function subsequence(q, s) {
        let i = 0
        for (let j = 0; j < s.length && i < q.length; j++)
            if (s[j] === q[i])
                i++
        return i === q.length
    }

    // Same order as the eww launcher: name match first, then the other fields, then letters
    // in order; often used apps a bit higher
    function score(e, q, uses) {
        const name = e.name.toLowerCase()
        let s = 0
        if (name === q)
            s = 100
        else if (name.startsWith(q))
            s = 80
        else if (name.split(/[\s\-_.]+/).some(w => w.startsWith(q)))
            s = 60
        else if (name.includes(q))
            s = 40
        else if ([e.genericName, e.comment, joined(e.keywords),
                  String(e.execString ?? "").split(" ")[0].split("/").pop()]
                 .join(" ").toLowerCase().includes(q))
            s = 20
        else if (q.length > 1 && subsequence(q, name))
            s = 10
        else
            return 0
        return s + Math.min(uses, 15)
    }

    function rank(query, apps, usage) {
        const q = query.trim().toLowerCase()
        const byName = (a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase())
        if (q === "")
            return apps.slice().sort((a, b) => (usage[b.id] ?? 0) - (usage[a.id] ?? 0) || byName(a, b))
                       .slice(0, maxResults)
        return apps.map(e => ({ "e": e, "s": score(e, q, usage[e.id] ?? 0) }))
                   .filter(x => x.s > 0)
                   .sort((a, b) => b.s - a.s || byName(a.e, b.e))
                   .slice(0, maxResults)
                   .map(x => x.e)
    }

    function icon(e) {
        const i = e.icon || ""
        if (i.startsWith("/"))
            return "file://" + i
        return Quickshell.iconPath(i, "application-x-executable")
    }

    function launch(e) {
        if (!e)
            return
        const u = Object.assign({}, usage)
        u[e.id] = (u[e.id] ?? 0) + 1
        usage = u
        usageView.setText(JSON.stringify(u))
        Menus.close()
        if (!/^[A-Za-z0-9._@+-]+$/.test(e.id))
            Cmd.detached(["gtk-launch", e.id])
        else if (Config.sway)
            I3.dispatch(`exec gtk-launch ${e.id}`)
        else
            Hyprland.dispatch(Hyprland.usingLua ? `hl.dsp.exec_cmd("gtk-launch ${e.id}")` : `exec gtk-launch ${e.id}`)
    }

    function move(delta) {
        if (results.length === 0)
            return
        selected = (selected + delta + results.length) % results.length
        list.show(rows.itemAt(selected))
    }

    onQueryChanged: {
        selected = 0
        list.contentY = 0
    }

    Component.onCompleted: Cmd.run(["mkdir", "-p", Quickshell.env("HOME") + "/.cache/quickshell"])

    FileView {
        id: usageView
        path: root.usageFile
        printErrors: false
        onLoaded: {
            try {
                root.usage = JSON.parse(usageView.text())
                root.usageLoaded = true
            } catch (e) {}
        }
    }

    // The eww launcher's counts, until this one has its own
    FileView {
        id: oldUsage
        path: root.oldUsageFile
        printErrors: false
        onLoaded: {
            if (root.usageLoaded)
                return
            try { root.usage = JSON.parse(oldUsage.text()) } catch (e) {}
        }
    }

    SearchBox {
        id: search
        Layout.bottomMargin: 10
        placeholder: "Search apps"
        focus: true
        onEdited: t => root.query = t
        onAccepted: root.launch(root.results[root.selected])

        Component.onCompleted: search.input.forceActiveFocus()

        Keys.onDownPressed: root.move(1)
        Keys.onUpPressed: root.move(-1)
        Keys.onTabPressed: root.move(1)
        Keys.onBacktabPressed: root.move(-1)
    }

    Empty {
        visible: root.results.length === 0
        text: "No apps found"
    }

    ScrollList {
        id: list
        visible: root.results.length > 0
        implicitHeight: 440

        Repeater {
            id: rows
            model: root.results

            Clickable {
                id: row

                required property var modelData
                required property int index

                Layout.fillWidth: true
                spacing: 12
                active: index === root.selected
                activeColor: Theme.alpha(Theme.primaryContainer, 0.55)
                onClicked: root.launch(modelData)

                IconImage {
                    implicitSize: 32
                    source: root.icon(row.modelData)
                }
                RowText {
                    text: row.modelData.name
                    sub: row.modelData.genericName || row.modelData.comment || ""
                }
            }
        }
    }
}
