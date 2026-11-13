import QtQuick
import Quickshell
import Quickshell.Io
import "../Components"

// Visible only while scripts/screenrecord.sh is recording; click stops it. When the
// microphone is one of the recorded sources, a mic button mutes it in the recording only.
Rectangle {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-screenrecord"
    property bool recording: false
    property real _startMs: 0
    property string elapsed: "0:00"
    // "" (mic not recorded) | "live" | "muted"
    property string micState: ""

    visible: recording
    // BarIsland lays widgets out with a RowLayout, which reads implicit sizes, not width.
    implicitWidth:  visible ? recRow.implicitWidth + 12 : 0
    implicitHeight: 24
    radius:  Theme.radiusSmall
    color:   stopArea.containsMouse ? Theme.chipHover : "transparent"

    Behavior on color { ColorAnimation { duration: 120 } }

    // The script writes the state file on start and removes it on stop; a file
    // watcher misses creation of a missing file, so it is re-read every second.
    FileView {
        id: stateFile
        path: root.statePath
        printErrors: false
        onLoaded: root._setRecording(stateFile.text().trim() !== "")
        onLoadFailed: root._setRecording(false)
    }

    FileView {
        id: micFile
        path: root.statePath + ".mic"
        printErrors: false
        onLoaded: root.micState = micFile.text().trim()
        onLoadFailed: root.micState = ""
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            stateFile.reload()
            micFile.reload()
            if (root.recording) root.elapsed = root._format(Math.floor((Date.now() - root._startMs) / 1000))
        }
    }

    function _setRecording(on) {
        if (on && !root.recording) {
            root._startMs = Date.now()
            root.elapsed = "0:00"
        }
        root.recording = on
    }

    function _format(seconds) {
        const m = Math.floor(seconds / 60)
        const s = seconds % 60
        return `${m}:${s < 10 ? "0" : ""}${s}`
    }

    Process {
        id: stopProc
        command: ["bash", Paths.scripts + "/screenrecord.sh", "stop"]
        // qmllint disable signal-handler-parameters
        onExited: stateFile.reload()
        // qmllint enable signal-handler-parameters
    }

    Process {
        id: micProc
        command: ["bash", Paths.scripts + "/screenrecord.sh", "mic", "toggle"]
        // qmllint disable signal-handler-parameters
        onExited: micFile.reload()
        // qmllint enable signal-handler-parameters
    }

    MouseArea {
        id: stopArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: stopProc.running = true
    }

    Row {
        id: recRow
        anchors.centerIn: parent
        spacing: 4

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 8; height: 8; radius: 4
            color: Theme.error

            SequentialAnimation on opacity {
                running: root.recording
                loops: Animation.Infinite
                NumberAnimation { from: 1; to: 0.3; duration: 700 }
                NumberAnimation { from: 0.3; to: 1; duration: 700 }
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.elapsed
            color: Theme.text
            font.pixelSize: 11
        }

        // Mic mute for the recording only (the system mic is untouched)
        Rectangle {
            visible: root.micState !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: 20; height: 20
            radius: 10
            color: micArea.containsMouse ? Theme.hover : "transparent"

            Text {
                anchors.centerIn: parent
                text: root.micState === "muted" ? "󰍭" : "󰍬"
                color: root.micState === "muted" ? Theme.error : Theme.text
                font.pixelSize: 13
            }

            MouseArea {
                id: micArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: micProc.running = true
            }
        }
    }
}
