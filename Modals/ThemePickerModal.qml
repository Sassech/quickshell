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
// Tarjetas "quad" como el selector de HyDE (theme.select.sh): wallpaper del tema a la izquierda,
// nombre a la derecha, separados por un corte diagonal.
QmModalBase {
    id: root

    cardWidth: 980
    cardFixedHeight: 640
    cardHeightFactor: 0.8
    cardRadius: Theme.radiusLarge
    cardBorderColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.2)
    focusCard: true
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    // `matugen` | `hyde:<Rama>` (config/theme-source)
    property string current: ""
    property var installed: []
    property var available: []
    property var previews: ({})      // rama -> primera imagen de su wallpapers/
    property string wallpaper: ""    // fondo actual de esta pantalla (tarjeta de matugen)
    property bool listing: false
    property string applying: ""     // nombre en curso ("matugen" o rama), "" si nada
    property string error: ""

    // "matugen" first, then every theme (installed or remote) by name.
    readonly property var entries: {
        const all = root.installed.concat(root.available.filter(n => root.installed.indexOf(n) < 0))
        return ["matugen"].concat(all.sort((a, b) => a.localeCompare(b)))
    }

    function refresh() {
        root.error = ""
        currentProc.running = true
        installedProc.running = true
        previewProc.running = true
        monitorsFile.reload()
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
        applyProc.command = Paths.themeSetCommand(name)
        applyProc.running = true
    }

    function applyAt(index) {
        const name = root.entries[index]
        if (name !== undefined && !root.isActive(name)) root.apply(name)
    }

    function isActive(name) {
        return name === "matugen" ? root.current === "matugen" : root.current === "hyde:" + name
    }

    // Keyboard selection starts on the active theme.
    function focusActive() {
        const idx = root.entries.findIndex(n => root.isActive(n))
        if (idx >= 0) grid.currentIndex = idx
        grid.positionViewAtIndex(Math.max(idx, 0), GridView.Contain)
    }

    // The active theme may arrive before the list that contains it.
    onEntriesChanged: if (visible) focusActive()

    onVisibleChanged: if (visible) {
        refresh()
        Qt.callLater(() => grid.forceActiveFocus())
    }

    LineProcess {
        id: currentProc
        command: ["bash", Paths.scripts + "/theme-set.sh", "current"]
        onLines: arr => {
            root.current = arr.length ? arr[0] : "matugen"
            root.focusActive()
        }
    }
    LineProcess {
        id: installedProc
        command: ["bash", Paths.scripts + "/hyde-theme.sh", "installed"]
        onLines: arr => root.installed = arr
    }
    LineProcess {
        id: previewProc
        command: ["bash", Paths.scripts + "/hyde-theme.sh", "previews"]
        onLines: arr => {
            const map = {}
            for (const line of arr) {
                const tab = line.indexOf("\t")
                if (tab > 0) map[line.slice(0, tab)] = line.slice(tab + 1)
            }
            root.previews = map
        }
    }
    LineProcess {
        id: remoteProc
        command: ["bash", Paths.scripts + "/hyde-theme.sh", "list"]
        onLines: arr => {
            root.available = arr
            root.listing = false
        }
    }
    FileView {
        id: monitorsFile
        path: Paths.config + "/wallpaper-monitors.json"
        onLoaded: {
            try {
                const perMonitor = JSON.parse(text())
                const out = root.screen ? root.screen.name : ""
                const path = (out && perMonitor[out]) ? perMonitor[out] : ""
                // Image cannot decode a video: use the frame wallpaper-set.sh (extract_frame) left for it.
                root.wallpaper = /\.(mp4|webm|mkv|mov)$/i.test(path)
                    ? "/tmp/qs-wallpaper-thumbs/" + path.replace(/\//g, "_").replace(/ /g, "_") + ".jpg"
                    : path
            } catch (e) {
                root.wallpaper = ""
            }
        }
    }
    Process {
        id: applyProc
        property string errText: ""
        stderr: SplitParser { onRead: d => { if (d.trim() !== "") applyProc.errText = d.trim() } }
        // qmllint disable signal-handler-parameters
        onExited: code => {
            const failure = code !== 0 ? (applyProc.errText || ("No se pudo aplicar " + root.applying)) : ""
            applyProc.errText = ""
            root.applying = ""
            root.refresh()          // clears error, so the failure is set after it
            root.error = failure
        }
        // qmllint enable signal-handler-parameters
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: Theme.spacingLarge

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacing

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: "Temas"
                    font.pixelSize: Theme.fontSizeXl
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
                Text {
                    text: "Colores del fondo de pantalla o de un tema HyDE"
                    font.pixelSize: Theme.fontSizeMedium
                    color: Theme.muted2
                }
            }
            Text {
                Layout.alignment: Qt.AlignBottom
                text: root.listing ? "Buscando en hyde-themes..."
                                   : (root.entries.length - 1) + " temas · " + root.installed.length + " instalados"
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.muted3
            }
        }

        TileGrid {
            id: grid
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: root.entries
            delegate: QuadTile {
                id: tile
                required property string modelData
                required property int index

                readonly property bool isMatugen: modelData === "matugen"
                readonly property bool installed: isMatugen || root.installed.indexOf(modelData) >= 0
                readonly property string image: isMatugen ? root.wallpaper : (root.previews[modelData] || "")

                source: image !== "" ? "file://" + image : ""
                placeholderIcon: isMatugen ? "󰸉" : (installed ? "󰏘" : "󰇚")
                title: isMatugen ? "Fondo de pantalla" : modelData.replace(/-/g, " ")
                active: root.isActive(modelData)
                selected: GridView.isCurrentItem && grid.activeFocus
                busy: root.applying === modelData
                busyText: installed ? "Aplicando..." : "Descargando..."
                subtitle: active ? "󰄬  Activo"
                        : isMatugen ? "Material You"
                        : installed ? "Instalado"
                        : "Sin descargar"
                onClicked: {
                    grid.currentIndex = tile.index
                    root.applyAt(tile.index)
                }
            }

            Keys.onReturnPressed: root.applyAt(grid.currentIndex)
            Keys.onEnterPressed: root.applyAt(grid.currentIndex)
        }

        Text {
            Layout.fillWidth: true
            visible: root.error !== ""
            text: root.error
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.error
            wrapMode: Text.Wrap
        }

        Text {
            Layout.fillWidth: true
            text: "Flechas para moverte · Enter aplica · Esc o la misma tecla cierra"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.muted3
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
