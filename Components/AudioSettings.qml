pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "audio-devices.js" as AudioDevices

// Persistent audio preferences (config/audio.json). Volume tops out at 100%
// unless boost is on, which allows up to 150%.
Singleton {
    id: root

    property bool boost: false
    readonly property real maxVolume: boost ? 1.5 : 1.0

    // Device name shown everywhere (volume OSD, output cycling, Control Center).
    function deviceName(node) {
        return AudioDevices.deviceLabel(node?.nickname, node?.description, node?.name)
    }

    function portsAvailable(dev) { return AudioDevices.portsAvailable(dev) }
    function nextOutput(outputs, current, usableNames) { return AudioDevices.nextOutput(outputs, current, usableNames) }

    // Per-app mixer (props = a stream PwNode's properties).
    function isPlaybackStream(props) { return AudioDevices.isPlaybackStream(props) }
    function appName(props, nodeName) { return AudioDevices.appName(props, nodeName) }
    function appDetail(props) { return AudioDevices.appDetail(props) }
    function appIconName(props) { return AudioDevices.appIconName(props) }

    function setBoost(on) {
        root.boost = on
        file.setText(JSON.stringify({ boost: on }))
    }

    FileView {
        id: file
        path: Paths.config + "/audio.json"
        printErrors: false
        onLoaded: {
            try {
                root.boost = JSON.parse(file.text()).boost === true
            } catch (e) {}
        }
    }
}
