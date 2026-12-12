// qmllint disable uncreatable-type
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "../Components"
import "../Components/window-address.js" as WindowAddress
import "../Components/window-list.js" as WindowList

// WindowSwitcher — alt-tab. Lists windows in most-recently-used order (Hyprland
// toplevels' focusHistoryID, app name and icon from DesktopEntries; see
// Components/window-list.js) and preselects the previous one. Each card shows a screencopy of the window
// (live for the selected one), falling back to the app icon. Each
// ALT+TAB while open advances the selection (shell.qml calls step()); releasing
// ALT, Enter or a click focuses the selection; Escape cancels.
QmModalBase {
    id: root

    // Grid of up to 5 columns × 2 rows; more windows scroll to keep the selection in view.
    readonly property int _columns: 5
    readonly property int _rows: 2
    readonly property int _gap: 8
    readonly property int _cellWidth: 216
    readonly property int _cellHeight: 204
    readonly property int _shownColumns: Math.max(1, Math.min(root._columns, list.count))
    readonly property int _shownRows: Math.max(1, Math.min(root._rows, Math.ceil(list.count / root._columns)))
    cardWidth: Math.max(360, root._shownColumns * (root._cellWidth + root._gap) - root._gap + 32)
    cardHeight: root._shownRows * (root._cellHeight + root._gap) - root._gap + 32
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
        // lastIpcObject (focusHistoryID, mapped) only updates on refresh; the request
        // goes over Hyprland's socket, so build the list right after it lands.
        Hyprland.refreshToplevels()
        buildTimer.restart()
        keyCatcher.forceActiveFocus()
    }

    function _toplevelFor(address) {
        const t = Hyprland.toplevels.values.find(t => WindowAddress.sameAddress(t.address, address))
        return t?.wayland ?? null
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

    Timer {
        id: buildTimer
        interval: 60
        onTriggered: root._buildWindows()
    }

    function _iconFor(names) {
        for (const n of names) {
            if (n.startsWith("/")) return "file://" + n
            const p = Quickshell.iconPath(n, true)
            if (p) return p
        }
        return ""
    }

    function _buildWindows() {
        if (!root.visible) return
        const clients = Hyprland.toplevels.values.map(t => t.lastIpcObject)
        const apps = DesktopEntries.applications.values.map(e => ({
            id: e.id, name: e.name, icon: e.icon, startupClass: e.startupClass
        }))
        const list = WindowList.entries(clients, apps, names => root._iconFor(names))
        root.windows = list
        if (list.length === 0) { root.close(); return }
        const n = list.length
        root.selected = ((root._pendingSteps % n) + n) % n
        root._pendingSteps = 0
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
            else if (event.key === Qt.Key_Down) { root.step(root._columns); event.accepted = true }
            else if (event.key === Qt.Key_Up) { root.step(-root._columns); event.accepted = true }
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

    GridView {
        id: list
        // Cells include the trailing gap, so the right/bottom margins give it back: the width
        // then fits exactly _columns cells.
        anchors {
            fill: parent
            leftMargin: 16; topMargin: 16
            rightMargin: 16 - root._gap; bottomMargin: 16 - root._gap
        }
        cellWidth: root._cellWidth + root._gap
        cellHeight: root._cellHeight + root._gap
        clip: true
        model: root.windows
        currentIndex: root.selected
        highlightMoveDuration: 120
        highlightFollowsCurrentItem: true
        interactive: false

        delegate: Rectangle {
            id: cell
            required property var modelData
            required property int index
            readonly property bool isSelected: index === root.selected

            width: root._cellWidth; height: root._cellHeight
            radius: 10
            color: isSelected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                 : (cellMa.containsMouse ? Theme.chipHover : "transparent")
            border.color: isSelected ? Theme.accent : "transparent"
            border.width: 1
            Behavior on color { ColorAnimation { duration: 100 } }

            ColumnLayout {
                anchors { fill: parent; margins: 8 }
                spacing: 6

                // Window preview (16:10 box); the app icon stands in until a frame arrives.
                Rectangle {
                    id: thumbBox
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(width * 10 / 16)
                    radius: 6
                    color: Theme.surface2
                    clip: true

                    ScreencopyView {
                        id: preview
                        readonly property real ratio: sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 16 / 10
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height * ratio)
                        height: width / ratio
                        captureSource: root.visible ? root._toplevelFor(cell.modelData.address) : null
                        constraintSize: Qt.size(thumbBox.width * 2, thumbBox.height * 2)
                        live: cell.isSelected
                        visible: hasContent
                    }

                    Image {
                        id: appIcon
                        anchors.centerIn: parent
                        width: 48; height: 48
                        source: cell.modelData.iconSource
                        sourceSize.width: 48; sourceSize.height: 48
                        visible: !preview.hasContent && status === Image.Ready
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !preview.hasContent && appIcon.status !== Image.Ready
                        text: "󰖯"
                        font.pixelSize: 32
                        color: Theme.muted2
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Image {
                        Layout.preferredWidth: 16; Layout.preferredHeight: 16
                        source: appIcon.source
                        sourceSize.width: 16; sourceSize.height: 16
                        visible: preview.hasContent && status === Image.Ready
                    }
                    Text {
                        Layout.fillWidth: true
                        text: cell.modelData.appName || cell.modelData.class || "Window"
                        color: Theme.text
                        font.pixelSize: 11; font.bold: true
                        elide: Text.ElideRight
                    }
                }
                Text {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    text: cell.modelData.title ?? ""
                    color: Theme.muted1
                    font.pixelSize: 10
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
