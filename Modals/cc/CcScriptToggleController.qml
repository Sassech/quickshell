// On/off controller backed by the state file the script writes
// (scripts/gamemode.sh, scripts/nightlight.sh). The script is still the only
// writer; the panel only reads, so a keybind that toggles it updates the CC
// without re-running `status`.
import QtQuick
import Quickshell.Io
import "../../Components"

QtObject {
    id: root

    required property string script    // file name inside scripts/
    required property string stateFile // file the script writes "on"/"off" to

    property bool   on:    false
    property string error: ""
    readonly property bool busy: _toggleProc.running

    // The CC calls refresh() on every open; the FileView keeps `on` in sync
    // while the panel stays open.
    function refresh() {
        reloadFromDisk()
    }

    function reloadFromDisk() {
        if (!_toggleProc.running && _stateFile.loaded) _stateFile.reload()
    }

    function toggle() {
        if (root.busy) return
        root.error = ""
        _toggleProc.running = true
    }

    property var _stateFile: FileView {
        id: _stateFile
        path: root.stateFile
        watchChanges: true
        onLoaded: root._readState()
        // text() is stale until the reload completes; read in onLoaded.
        onFileChanged: reload()
    }

    function _readState() {
        root.on = _stateFile.text().trim() === "on"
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
        }
        // qmllint enable signal-handler-parameters
    }
}
