// On/off controller backed by the state file the script writes
// (scripts/gamemode.sh, scripts/nightlight.sh). The script is still the only
// writer; the panel only reads, so a keybind that toggles it updates the CC
// without re-running `status`.
import QtQuick
import Quickshell.Io
import "../../Components"
import "../../Components/toggle-state.js" as ToggleState

QtObject {
    id: root

    required property string script    // file name inside scripts/
    required property string stateFile // file the script writes
    // true: the file existing means "on" whatever it holds (gamemode.sh keeps its
    // restore snapshot there and deletes it on "off"); false: it holds "on"/"off".
    property bool presenceMeansOn: false

    property bool   on:    false
    property string error: ""
    readonly property bool busy: _toggleProc.running

    // The CC calls refresh() on every open; the FileView keeps `on` in sync
    // while the panel stays open.
    function refresh() {
        reloadFromDisk()
    }

    // Not gated on `loaded`: a file that was missing at startup must be re-read too.
    function reloadFromDisk() {
        if (!_toggleProc.running) _stateFile.reload()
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
        printErrors: false
        onLoaded: root.on = ToggleState.isOn(true, text(), root.presenceMeansOn)
        // Missing file (never created, or deleted on "off").
        onLoadFailed: root.on = false
        // text() is stale until the reload completes; read in onLoaded.
        onFileChanged: reload()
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
            // The watcher may miss a file deleted and re-created; read the result once.
            root.reloadFromDisk()
        }
        // qmllint enable signal-handler-parameters
    }
}
