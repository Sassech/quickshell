// Night light controller: on/off from CcScriptToggleController plus the hyprsunset
// temperature (scripts/nightlight.sh temperature [K]).
import QtQuick
import Quickshell.Io
import "../../Components"

CcScriptToggleController {
    id: root
    script: "nightlight.sh"

    readonly property int minTemperature: 2500
    readonly property int maxTemperature: 6000
    property int temperature: 4000

    function refresh() {
        if (!_statusProc.running && !_toggleProc.running) _statusProc.running = true
        if (!_tempGetProc.running) _tempGetProc.running = true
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

    property var _tempGetProc: Process {
        running: false
        command: ["bash", Paths.scripts + "/nightlight.sh", "temperature"]
        stdout: SplitParser {
            onRead: line => {
                const k = parseInt(line.trim())
                if (!isNaN(k) && !root._tempDebounce.running) root.temperature = k
            }
        }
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
