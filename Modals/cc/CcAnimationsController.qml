// Animation presets controller — scripts/animations.sh (list / current / set).
import QtQuick
import Quickshell.Io
import "../../Components"

QtObject {
    id: root

    property var    presets: []        // [{id, name, description}]
    property string current: "default"
    property bool   busy:    false
    property string error:   ""

    readonly property string currentName: {
        for (var i = 0; i < root.presets.length; i++)
            if (root.presets[i].id === root.current) return root.presets[i].name
        return root.current
    }

    // Lazy: ControlCenter calls refresh() on every open, so the list follows new presets.
    function refresh() {
        if (!_listProc.running) _listProc.running = true
    }

    function setPreset(id) {
        if (root.busy || id === root.current) return
        root.busy  = true
        root.error = ""
        _setProc.command = ["bash", Paths.scripts + "/animations.sh", "set", id]
        _setProc.target  = id
        _setProc.running = true
    }

    property var _listProc: Process {
        running: false
        command: ["bash", Paths.scripts + "/animations.sh", "list"]
        property var _rows: []
        stdout: SplitParser {
            onRead: line => {
                const parts = line.split("\t")
                if (parts.length >= 3 && parts[0])
                    root._listProc._rows.push({ id: parts[0], name: parts[1] || parts[0], description: parts[2] })
            }
        }
        // qmllint disable signal-handler-parameters
        onExited: {
            root.presets = _rows
            _rows = []
            root._currentProc.running = true
        }
        // qmllint enable signal-handler-parameters
    }

    property var _currentProc: Process {
        running: false
        command: ["bash", Paths.scripts + "/animations.sh", "current"]
        stdout: SplitParser { onRead: line => { if (line.trim()) root.current = line.trim() } }
    }

    property var _setProc: Process {
        running: false
        property string target: ""
        property string _err: ""
        stderr: SplitParser { onRead: line => { root._setProc._err = line } }
        // qmllint disable signal-handler-parameters
        onExited: code => {
            root.busy = false
            if (code === 0) root.current = target
            else root.error = _err || ("animations.sh exited with " + code)
            _err = ""
        }
        // qmllint enable signal-handler-parameters
    }
}
