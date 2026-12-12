// Night light controller: on/off from CcScriptToggleController plus the hyprsunset
// temperature (scripts/nightlight.sh temperature [K]).
import QtQuick
import Quickshell.Io
import "../../Components"

CcScriptToggleController {
    id: root
    script: "nightlight.sh"
    stateFile: Paths.config + "/nightlight"

    readonly property int minTemperature: 2500
    readonly property int maxTemperature: 6000
    property int temperature: 4000

    function refresh() {
        root.reloadFromDisk()
        if (_tempFile.loaded) _tempFile.reload()
    }

    // Slider drags call this on every move; the write waits until the value settles.
    function setTemperature(k) {
        root.temperature = Math.round(k / 100) * 100
        _tempDebounce.restart()
    }

    property var _tempDebounce: Timer {
        interval: 150
        onTriggered: {
            if (root._tempSetProc.running) { restart(); return }
            root.error = ""
            root._tempSetProc.command = ["bash", Paths.scripts + "/nightlight.sh", "temperature", String(root.temperature)]
            root._tempSetProc.running = true
        }
    }

    // Temperature is read from the file nightlight.sh writes (default 4000 K).
    property var _tempFile: FileView {
        id: _tempFile
        path: Paths.config + "/nightlight-temperature"
        watchChanges: true
        onLoaded: root._readTemperature()
        // text() is stale until the reload completes; read in onLoaded.
        onFileChanged: reload()
    }

    function _readTemperature() {
        const k = parseInt(_tempFile.text().trim())
        if (!isNaN(k) && !root._tempDebounce.running) root.temperature = k
    }

    property var _tempSetProc: Process {
        running: false
        property string _err: ""
        stderr: SplitParser { onRead: line => { root._tempSetProc._err = line } }
        // qmllint disable signal-handler-parameters
        onExited: code => {
            if (code !== 0) root.error = _err || ("nightlight.sh exited with " + code)
            _err = ""
        }
        // qmllint enable signal-handler-parameters
    }
}
