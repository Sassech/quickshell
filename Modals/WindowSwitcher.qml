// qmllint disable uncreatable-type
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Wayland
import "../Components"

// WindowSwitcher — alt-tab. Lists windows in most-recently-used order
// (`qs-helper window-list`, which also resolves each app's name and icon) and
// preselects the previous one. Each
// ALT+TAB while open advances the selection (shell.qml calls step()); releasing
// ALT, Enter or a click focuses the selection; Escape cancels.
QmModalBase {
    id: root

    cardWidth: Math.min(720, Math.max(360, list.count * 120 + 40))
    cardHeight: 176
    focusCard: false
    WlrLayershell.keyboardFocus: root.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property var windows: []
    property int selected: 0
    // Steps requested before the client list arrived (e.g. a fast second ALT+TAB).
    property int _pendingSteps: 0

    function open() {
        root.windows = []
        root.selected = 0
        root._pendingSteps = 1
        root.visible = true
        clientsProc.running = true
        keyCatcher.forceActiveFocus()
    }

    function step(delta) {
        if (root.windows.length === 0) {
            root._pendingSteps += delta
            return
        }
        const n = root.windows.length
        root.selected = ((root.selected + delta) % n + n) % n
    }

    function activate() {
        const w = root.windows[root.selected]
        root.close()
        if (!w || !/^0x[0-9a-f]+$/.test(w.address)) return
        focusProc.command = ["hyprctl", "eval", "hl.dispatch(hl.dsp.focus({ window = 'address:" + w.address + "' }))"]
        focusProc.running = true
    }

    JsonProcess {
        id: clientsProc
        command: [Paths.scripts + "/qs-helper/qs-helper", "window-list"]
        onParsed: data => {
            const list = Array.isArray(data) ? data : []
            root.windows = list
            if (list.length === 0) { root.close(); return }
            const n = list.length
            root.selected = ((root._pendingSteps % n) + n) % n
            root._pendingSteps = 0
        }
    }

    Process { id: focusProc }

    // Invisible key target: the card itself only handles Escape.
    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Tab) { root.step(1); event.accepted = true }
            else if (event.key === Qt.Key_Backtab) { root.step(-1); event.accepted = true }
            else if (event.key === Qt.Key_Right) { root.step(1); event.accepted = true }
            else if (event.key === Qt.Key_Left) { root.step(-1); event.accepted = true }
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.activate(); event.accepted = true }
            else if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true }
        }
        Keys.onReleased: event => {
            if (event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr) { root.activate(); event.accepted = true }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: root.windows.length === 0
        text: "Loading windows…"
        color: Theme.muted2
        font.pixelSize: 12
    }

    ListView {
        id: list
        anchors { fill: parent; margins: 16 }
        orientation: ListView.Horizontal
        spacing: 8
        clip: true
        model: root.windows
        currentIndex: root.selected
        highlightMoveDuration: 120
        interactive: false

        delegate: Rectangle {
            id: cell
            required property var modelData
            required property int index
            readonly property bool isSelected: index === root.selected

            width: 112; height: list.height
            radius: 10
            color: isSelected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                 : (cellMa.containsMouse ? Theme.chipHover : "transparent")
            border.color: isSelected ? Theme.accent : "transparent"
            border.width: 1
            Behavior on color { ColorAnimation { duration: 100 } }

            ColumnLayout {
                anchors { fill: parent; margins: 8 }
                spacing: 6

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 48; Layout.preferredHeight: 48

                    Image {
                        id: appIcon
                        anchors.fill: parent
                        source: cell.modelData.iconPath ? "file://" + cell.modelData.iconPath : ""
                        sourceSize.width: 48; sourceSize.height: 48
                        visible: status === Image.Ready
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: appIcon.status !== Image.Ready
                        text: "󰖯"
                        font.pixelSize: 32
                        color: Theme.muted2
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: cell.modelData.appName || cell.modelData.class || "Window"
                    color: Theme.text
                    font.pixelSize: 11; font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    text: cell.modelData.title ?? ""
                    color: Theme.muted1
                    font.pixelSize: 10
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                id: cellMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { root.selected = cell.index; root.activate() }
            }
        }
    }
}
