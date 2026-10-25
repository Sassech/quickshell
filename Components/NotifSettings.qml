pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Persistent notification preferences (config/dnd-state.json). Do Not Disturb
// hides popups for everything but critical notifications; history keeps them all.
Singleton {
    id: root

    property bool dnd: false

    function setDnd(on) {
        root.dnd = on
        file.setText(JSON.stringify({ dnd: on }))
    }

    FileView {
        id: file
        path: Paths.config + "/dnd-state.json"
        printErrors: false
        onLoaded: {
            try {
                root.dnd = JSON.parse(file.text()).dnd === true
            } catch (e) {}
        }
    }
}
