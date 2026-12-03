// YouTube Music's position and seek bar (music menu and its card in the audio menu)
import QtQuick
import qs.widgets
import qs.services

Seek {
    visible: Ytm.player.dur > 0
    pos: Ytm.player.pos
    length: Ytm.player.dur
    posText: Ytm.player.pos_str
    lengthText: Ytm.player.dur_str
    onSeek: s => Ytm.run(["seek", String(s)])
}
