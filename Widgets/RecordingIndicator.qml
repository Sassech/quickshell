import QtQuick
import Quickshell
import Quickshell.Io
import "../Components"

// Visible only while scripts/screenrecord.sh is recording; click stops it.
Rectangle {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-screenrecord"
    property bool recording: false
    property real _startMs: 0
    property string elapsed: "0:00"

    visible: recording
    width:   visible ? recRow.implicitWidth + 12 : 0
    height:  24
    radius:  Theme.radiusSmall
    color:   mouseArea.containsMouse ? Theme.chipHover : "transparent"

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

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            stateFile.reload()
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
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: stopProc.running = true
    }
}
