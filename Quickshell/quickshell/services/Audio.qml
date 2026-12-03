pragma Singleton
// State for the audio menu from scripts/audio.py (pactl + playerctl) and the visualizer
// (scripts/cava.py). The bar's volume uses PipeWire directly (bar/BarAudio.qml).
import QtQuick
import Quickshell
import qs

Singleton {
    id: root

    readonly property var state: listen.value ?? {
        "sink": { "volume": 0, "muted": true, "desc": "" },
        "source": { "volume": 0, "muted": true, "desc": "" },
        "sinks": [], "sources": [], "streams": [], "players": [], "playing_any": false
    }
    // Position and length of each player, every second while the audio menu is open
    readonly property var positions: pos.value ?? ({})
    // 32 bar heights (0-100) while the audio menu is open
    readonly property var bars: cava.value ?? Array(32).fill(2)

    function run(args) {
        Cmd.script("audio.py", args)
    }

    JsonListen {
        id: listen
        command: [Config.script("audio.py"), "listen"]
    }

    JsonListen {
        id: pos
        command: [Config.script("audio.py"), "positions"]
    }

    JsonListen {
        id: cava
        command: [Config.script("cava.py"), "listen"]
    }
}
