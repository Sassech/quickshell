pragma Singleton
import QtQuick
import Quickshell.Io

// Session-wide seed: one `hyprctl devices -j` and one `timedatectl show`
// for the whole shell, no matter how many bars or clocks are on screen.
// Live layout changes stay in each consumer's `Hyprland.rawEvent` handler.
QtObject {
    id: root

    // Raw values; consumers format them (LanguageWidget uppercases 3 letters,
    // the picker shows the configured list as-is).
    property string activeLayout:     ""
    property string configuredLayout: ""
    property string timezone:         "Unknown"
    property bool   ntpSynced:        true

    // Emitted after every `devices -j` parse, even when the values did not change:
    // the CC picker uses it to drop the long keymap name a rawEvent left behind.
    signal devicesSeeded()

    // Re-run the single devices query (CC open, after a layout is applied).
    function refreshDevices() {
        if (!devicesProc.running) devicesProc.running = true
    }

    // Re-run the single time query (the clock overlay refreshes it on open).
    function refreshTime() {
        if (!timeProc.running) timeProc.running = true
    }

    property var _devicesProc: Process {
        id: devicesProc
        command: ["hyprctl", "devices", "-j"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                try {
                    const obj = JSON.parse(data)
                    const keyboards = obj.keyboards ?? []
                    const main = keyboards.find(k => k.main) ?? keyboards[0]
                    if (!main) return
                    if (main.active_keymap)
                        root.activeLayout = String(main.active_keymap).trim()
                    if (main.layout)
                        root.configuredLayout = String(main.layout).trim()
                    root.devicesSeeded()
                } catch (e) {}
            }
        }
    }

    property var _timeProc: Process {
        id: timeProc
        command: ["timedatectl", "show", "-p", "Timezone", "-p", "NTPSynchronized"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                const t = line.trim()
                if (t.startsWith("Timezone="))
                    root.timezone = t.substring("Timezone=".length) || "Unknown"
                else if (t.startsWith("NTPSynchronized="))
                    root.ntpSynced = t.endsWith("yes")
            }
        }
    }

    Component.onCompleted: {
        devicesProc.running = true
        timeProc.running    = true
    }
}
