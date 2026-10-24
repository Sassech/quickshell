// qmllint disable uncreatable-type
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../Components"

// ThemePickerModal — elige el origen de la paleta: el fondo de pantalla (matugen) o un tema HyDE.
// Lista los temas instalados y los disponibles en hyde-themes (requiere red); aplicar uno lo descarga
// si falta y regenera Theme.qml vía theme-set.sh. La shell recarga sola al cambiar Theme.qml.
QmModalBase {
    id: root

    cardWidth: 380
    cardHeight: col.implicitHeight + 2 * Theme.spacingLarge
    cardRadius: Theme.radiusLarge
    cardBorderColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.2)
    focusCard: true
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    // `matugen` | `hyde:<Rama>` (config/theme-source)
    property string current: ""
    property var installed: []
    property var available: []
    property bool listing: false
    property string applying: ""     // nombre en curso ("matugen" o rama), "" si nada
    property string error: ""

    readonly property var themes: {
        const all = root.installed.concat(root.available.filter(n => root.installed.indexOf(n) < 0))
        return all.sort((a, b) => a.localeCompare(b))
    }

    function refresh() {
        root.error = ""
        currentProc.running = true
        installedProc.running = true
        if (root.available.length === 0) {
            root.listing = true
            remoteProc.running = true
        }
    }

    // name: "matugen" o una rama de hyde-themes
    function apply(name) {
        if (root.applying !== "") return
        root.error = ""
        root.applying = name
        applyProc.command = name === "matugen"
            ? ["bash", Paths.scripts + "/theme-set.sh", "matugen"]
            : ["bash", Paths.scripts + "/theme-set.sh", "hyde", name]
        applyProc.running = true
    }

    onVisibleChanged: if (visible) refresh()

    LineProcess {
        id: currentProc
        command: ["bash", Paths.scripts + "/theme-set.sh", "current"]
        onLines: arr => root.current = arr.length ? arr[0] : "matugen"
    }
    LineProcess {
        id: installedProc
        command: ["bash", Paths.scripts + "/hyde-theme.sh", "installed"]
        onLines: arr => root.installed = arr
    }
    LineProcess {
        id: remoteProc
        command: ["bash", Paths.scripts + "/hyde-theme.sh", "list"]
        onLines: arr => {
            root.available = arr
            root.listing = false
        }
    }
    Process {
        id: applyProc
        property string errText: ""
        stderr: SplitParser { onRead: d => { if (d.trim() !== "") applyProc.errText = d.trim() } }
        // qmllint disable signal-handler-parameters
        onExited: code => {
            if (code !== 0) root.error = applyProc.errText || ("No se pudo aplicar " + root.applying)
            applyProc.errText = ""
            root.applying = ""
            root.refresh()
        }
        // qmllint enable signal-handler-parameters
    }

    ColumnLayout {
        id: col
        anchors {
            top:    parent.top
            left:   parent.left
            right:  parent.right
            margins: Theme.spacingLarge
        }
        spacing: Theme.spacingSmall

        Text {
            text: "Tema"
            font.pixelSize: 16
            font.weight: Font.DemiBold
            color: Theme.text
        }
        Text {
            text: "Colores del fondo de pantalla o de un tema HyDE"
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.muted2
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Theme.spacing
            Layout.bottomMargin: 2
            implicitHeight: 1
            color: Theme.surface2
        }

        ThemeRow {
            name: "matugen"
            label: "Fondo de pantalla"
            detail: "Material You desde el wallpaper (matugen)"
            icon: "󰸉"   // nf-md-image
        }

        Flickable {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(themeCol.implicitHeight, 360)
            contentHeight: themeCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: themeCol
                width: parent.width
                spacing: 2

                Repeater {
                    model: root.themes
                    delegate: ThemeRow {
                        required property string modelData
                        name: modelData
                        label: modelData.replace(/-/g, " ")
                        detail: root.installed.indexOf(modelData) >= 0 ? "Instalado" : "Se descarga al aplicar"
                        icon: "󰏘"   // nf-md-palette
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            visible: root.listing || root.error !== ""
            text: root.error !== "" ? root.error : "Buscando temas en hyde-themes..."
            font.pixelSize: Theme.fontSizeSmall
            color: root.error !== "" ? Theme.error : Theme.muted2
            wrapMode: Text.Wrap
        }

        Text {
            Layout.fillWidth: true
            Layout.topMargin: 6
            text: "Se cierra con la misma tecla / ESC"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.muted3
            horizontalAlignment: Text.AlignHCenter
        }
    }

    // Fila seleccionable: activa si coincide con config/theme-source.
    component ThemeRow: Rectangle {
        id: row
        property string name
        property string label
        property string detail
        property string icon
        readonly property bool active: name === "matugen" ? root.current === "matugen"
                                                          : root.current === "hyde:" + name
        readonly property bool busy: root.applying === name

        Layout.fillWidth: true
        implicitHeight: 44
        radius: Theme.radius
        color: row.active ? Theme.accentSurface : (area.containsMouse ? Theme.hover : "transparent")
        Behavior on color { ColorAnimation { duration: 120 } }

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: root.applying === "" ? Qt.PointingHandCursor : Qt.BusyCursor
            onClicked: if (!row.active) root.apply(row.name)
        }

        RowLayout {
            anchors {
                fill: parent
                leftMargin: Theme.spacingLarge
                rightMargin: Theme.spacingLarge
            }
            spacing: 10

            Text {
                text: row.icon
                font.pixelSize: 18
                color: row.active ? Theme.accent : Theme.muted1
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: row.label
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.DemiBold
                    color: Theme.text
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: row.busy ? "Aplicando..." : row.detail
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.muted2
                    elide: Text.ElideRight
                }
            }
            Text {
                visible: row.active
                text: "󰄬"   // nf-md-check
                font.pixelSize: 16
                color: Theme.accent
            }
        }
    }
}
