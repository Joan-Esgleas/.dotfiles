pragma Singleton
// YouTube Music: state from the scripts/ytm.py daemon (ytmusicapi + mpv). Every button runs a
// ytm.py command (see ytm.py --help).
import QtQuick
import Quickshell
import qs

Singleton {
    id: root

    readonly property var player: playerListen.value ?? {
        "status": "stopped", "title": "", "artist": "", "art": "", "videoId": "", "pos": 0,
        "dur": 0, "pos_str": "0:00", "dur_str": "0:00", "autoplay": true, "has_prev": false,
        "has_next": false, "online": false, "error": ""
    }
    readonly property var lists: listsListen.value ?? {
        "tab": "queue", "auth": false, "queue": [], "has_results": false,
        "view": { "title": "", "loading": false, "error": "", "items": [], "id": "" }
    }

    readonly property bool playing: player.status === "playing" || player.status === "loading"
    readonly property bool hasSong: player.title !== ""

    function run(args, input) {
        Cmd.script("ytm.py", args, null, input)
    }

    JsonListen {
        id: playerListen
        command: [Config.script("ytm.py"), "watch", "player"]
    }

    JsonListen {
        id: listsListen
        command: [Config.script("ytm.py"), "watch", "lists"]
    }
}
