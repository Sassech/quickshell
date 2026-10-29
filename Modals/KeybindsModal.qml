// qmllint disable uncreatable-type
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../Components"

// KeybindsModal — cheatsheet de atajos como dropdown desde arriba: mitad del ancho de pantalla (un cuarto
// libre a cada lado), grupos en una grilla de 2 columnas balanceada por cantidad de binds y scroll vertical
// si no entran. Datos de `keybinds-cheatsheet.sh --json` (hyprctl binds -j); se relee en cada apertura.
// Teclas estilo less: j/k/flechas, PgUp/PgDn/espacio, g/G, Home/End; q o Escape cierra.
QmModalBase {
    id: root

    readonly property int restTopMargin: 36
    readonly property int pad: Theme.spacingLarge + 4
    readonly property real columnWidth: (flick.width - root.pad) / 2

    cardWidth: Math.round(root.width / 2)
    cardHeight: Math.min(header.height + grid.implicitHeight + 3 * root.pad, root.height * 0.85)
    cardRadius: Theme.radiusLarge
    cardBorderColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.2)
    cardAnchor: "topCenter"
    cardTopMargin: root.restTopMargin
    cardClip: true
    focusCard: true
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    // [{group, binds: [{keys, action}]}]
    property var groups: []
    property string error: ""

    // Reparte los grupos en 2 columnas: cada grupo va a la columna con menos filas acumuladas.
    readonly property var columns: {
        const cols = [[], []]
        const rows = [0, 0]
        for (const g of root.groups) {
            const i = rows[0] <= rows[1] ? 0 : 1
            cols[i].push(g)
            rows[i] += g.binds.length + 2
        }
        return cols
    }

    function scrollBy(dy) {
        const max = Math.max(0, flick.contentHeight - flick.height)
        flick.contentY = Math.max(0, Math.min(max, flick.contentY + dy))
    }

    onVisibleChanged: {
        if (!visible) return
        flick.contentY = 0
        root.error = ""
        bindsProc.running = true
        dropAnim.restart()
        keys.forceActiveFocus()
    }

    NumberAnimation {
        id: dropAnim
        target: root
        property: "cardTopMargin"
        from: -root.cardHeight
        to: root.restTopMargin
        duration: 220
        easing.type: Easing.OutCubic
    }

    Process {
        id: bindsProc
        command: ["bash", Paths.scripts + "/keybinds-cheatsheet.sh", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.groups = JSON.parse(text)
                } catch (e) {
                    root.groups = []
                    root.error = "No se pudieron leer los atajos"
                }
            }
        }
    }

    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const line = 40
            const page = flick.height - line
            switch (event.key) {
            case Qt.Key_J: case Qt.Key_Down:                     root.scrollBy(line); break
            case Qt.Key_K: case Qt.Key_Up:                       root.scrollBy(-line); break
            case Qt.Key_Space: case Qt.Key_PageDown:             root.scrollBy(page); break
            case Qt.Key_PageUp:                                  root.scrollBy(-page); break
            case Qt.Key_Home:                                    flick.contentY = 0; break
            case Qt.Key_End:                                     root.scrollBy(flick.contentHeight); break
            case Qt.Key_G:
                if (event.modifiers & Qt.ShiftModifier) root.scrollBy(flick.contentHeight)
                else flick.contentY = 0
                break
            case Qt.Key_Q: case Qt.Key_Escape:                   root.close(); break
            default: return
            }
            event.accepted = true
        }
    }

    RowLayout {
        id: header
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: root.pad }
        spacing: Theme.spacing

        Text {
            text: "Atajos de teclado"
            font.pixelSize: 16
            font.weight: Font.DemiBold
            color: Theme.text
        }
        Item { Layout.fillWidth: true }
        Text {
            text: root.error !== "" ? root.error : "j/k · PgUp/PgDn · q para cerrar"
            font.pixelSize: Theme.fontSizeMedium
            color: root.error !== "" ? Theme.error : Theme.muted2
        }
    }

    Flickable {
        id: flick
        anchors {
            top: header.bottom; bottom: parent.bottom; left: parent.left; right: parent.right
            topMargin: root.pad; bottomMargin: root.pad; leftMargin: root.pad; rightMargin: root.pad
        }
        contentHeight: grid.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        RowLayout {
            id: grid
            width: flick.width
            spacing: root.pad

            Repeater {
                model: root.columns
                ColumnLayout {
                    id: column
                    required property var modelData
                    Layout.alignment: Qt.AlignTop
                    Layout.preferredWidth: root.columnWidth
                    spacing: root.pad

                    Repeater {
                        model: column.modelData
                        ColumnLayout {
                            id: group
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.spacingSmall

                            Text {
                                text: group.modelData.group
                                font.pixelSize: Theme.fontSizeLarge
                                font.weight: Font.DemiBold
                                color: Theme.accent
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.bottomMargin: Theme.spacingXs
                                implicitHeight: 1
                                color: Theme.surface2
                            }
                            Repeater {
                                model: group.modelData.binds
                                RowLayout {
                                    id: bind
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: Theme.spacing

                                    Text {
                                        Layout.preferredWidth: root.columnWidth * 0.45
                                        text: bind.modelData.keys
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeMedium
                                        color: Theme.muted1
                                        wrapMode: Text.Wrap
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: bind.modelData.action
                                        font.pixelSize: Theme.fontSizeMedium
                                        color: Theme.text
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
