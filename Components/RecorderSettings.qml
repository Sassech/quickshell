pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "recorder-settings.js" as Logic

// Persistent screen recording settings (config/recorder.json). scripts/screenrecord.sh
// reads the same file, so the SUPER+ALT+R keybinds record with what was saved here.
Singleton {
    id: root

    property var settings: Logic.normalize(null)

    function normalize(raw) { return Logic.normalize(raw) }
    function hasAudio(s) { return Logic.hasAudio(s) }
    function toggleApp(apps, name) { return Logic.toggleApp(apps, name) }
    function appChoices(playing, saved) { return Logic.appChoices(playing, saved) }
    function monitorChoices(outputs) { return Logic.monitorChoices(outputs) }

    function save(s) {
        root.settings = Logic.normalize(s)
        file.setText(JSON.stringify(root.settings, null, 2) + "\n")
    }

    FileView {
        id: file
        path: Paths.config + "/recorder.json"
        printErrors: false
        onLoaded: root.settings = Logic.parse(file.text())
    }
}
