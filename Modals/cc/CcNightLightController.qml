// Night light controller: on/off from CcScriptToggleController plus the hyprsunset
// temperature (scripts/nightlight.sh temperature [K]).
import QtQuick
import Quickshell.Io
import "../../Components"
import "../../Components/toggle-state.js" as ToggleState

CcScriptToggleController {
    id: root
    script: "nightlight.sh"
    stateFile: Paths.config + "/nightlight"

    readonly property int minTemperature: 2500
    readonly property int maxTemperature: 6000
    property int temperature: 4000

    // Range nightlight.sh accepts (MIN/MAX/DEFAULT_TEMPERATURE); the slider clamps further.
    readonly property int _scriptMinTemperature: 1000
    readonly property int _scriptMaxTemperature: 6500
    readonly property int _defaultTemperature:   4000

    function refresh() {
        root.reloadFromDisk()
        _tempFile.reload()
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
        printErrors: false
        onLoaded: root._readTemperature()
        onLoadFailed: if (!root._tempDebounce.running) root.temperature = root._defaultTemperature
        // text() is stale until the reload completes; read in onLoaded.
        onFileChanged: reload()
    }

    function _readTemperature() {
        if (root._tempDebounce.running) return
        root.temperature = ToggleState.savedTemperature(_tempFile.text(),
            root._scriptMinTemperature, root._scriptMaxTemperature, root._defaultTemperature)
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
