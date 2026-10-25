// On/off controller for a script with `status` (prints on/off) and `toggle` commands
// (scripts/gamemode.sh, scripts/nightlight.sh).
import QtQuick
import Quickshell.Io
import "../../Components"

QtObject {
    id: root

    required property string script    // file name inside scripts/

    property bool   on:    false
    property string error: ""
    readonly property bool busy: _toggleProc.running

    // Lazy: ControlCenter calls refresh() on every open (the script may run from a keybind too).
    function refresh() {
        if (!_statusProc.running && !_toggleProc.running) _statusProc.running = true
    }

    function toggle() {
        if (root.busy) return
        root.error = ""
        _toggleProc.running = true
    }

    property var _statusProc: Process {
        running: false
        command: ["bash", Paths.scripts + "/" + root.script, "status"]
        stdout: SplitParser { onRead: line => { root.on = line.trim() === "on" } }
    }

    property var _toggleProc: Process {
        running: false
        command: ["bash", Paths.scripts + "/" + root.script, "toggle"]
        property string _err: ""
        stderr: SplitParser { onRead: line => { root._toggleProc._err = line } }
        // qmllint disable signal-handler-parameters
        onExited: code => {
            if (code !== 0) root.error = _err || (root.script + " exited with " + code)
            _err = ""
            root._statusProc.running = true
        }
        // qmllint enable signal-handler-parameters
    }
}
