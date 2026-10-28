pragma ComponentBehavior: Bound
// qmllint disable uncreatable-type
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../Components"

// ScreenshotModal — selector de captura Posición: top-center   Atajo: SUPER+SHIFT+S
// Tres entradas: Screenshot › y Recording › abren un flyout lateral al pasar el
// cursor; Copy text lanza el OCR. Elegir un modo de grabación (o el engranaje)
// abre el panel de ajustes con lo guardado en config/recorder.json.
PanelWindow {
    id: root

    visible: false
    color:   "transparent"

    WlrLayershell.layer:         WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    anchors.top:    true
    anchors.bottom: true
    anchors.left:   true
    anchors.right:  true

    implicitHeight: screen.height

    property bool _running: false

    // "" | "screenshot" | "recording": flyout mostrado junto al card
    property string flyout: ""
    property real flyoutY: 0
    // "" | "fullscreen" | "active" | "region" (Start) | "settings" (Save)
    property string recordMode: ""
    // Copia editable de los ajustes mientras el panel está abierto
    property var draft: RecorderSettings.normalize(null)

    // Abrir / cerrar
    function open() {
        // Limpia cualquier estado previo: si veníamos de un fade-out a medias,
        // matamos animación y timer de seguridad para no pelear por opacity
        fadeOut.stop()
        fadeIn.stop()
        closeSafetyTimer.stop()
        root.flyout = ""
        root.recordMode = ""
        root.visible = true
        root._running = false
        fadeIn.start()
        slideIn.start()
        card.forceActiveFocus()
    }

    function close() {
        fadeIn.stop()
        fadeOut.start()
        closeSafetyTimer.restart()
    }

    function _showFlyout(name, row) {
        if (root.recordMode !== "") return   // el panel de ajustes queda fijo
        root.flyout = name
        root.flyoutY = name === "" ? 0 : row.mapToItem(card, 0, 0).y
    }

    function _openSettings(mode) {
        root.draft = RecorderSettings.normalize(RecorderSettings.settings)
        root.recordMode = mode
    }

    function _edit(changes) {
        const next = JSON.parse(JSON.stringify(root.draft))
        for (const key in changes) next[key] = changes[key]
        root.draft = next
    }

    function _editAudio(changes) {
        const audio = Object.assign({}, root.draft.audio, changes)
        root._edit({ audio: audio })
    }

    function _confirmSettings() {
        RecorderSettings.save(root.draft)
        if (root.recordMode === "settings") {
            root.recordMode = ""
            return
        }
        root._run(["bash", Paths.scripts + "/screenrecord.sh", "start", root.recordMode])
    }

    // Safety net: garantiza que la ventana SIEMPRE se desmapea aunque el
    // fadeOut se interrumpa o no complete (p. ej. si open() llega a la mitad)
    Timer {
        id: closeSafetyTimer
        interval: 250
        onTriggered: {
            fadeOut.stop()
            root.visible = false
        }
    }

    Process {
        id: captureProc
        running: false
        // qmllint disable signal-handler-parameters
        onExited: function(exitCode, exitStatus) {
            root._running = false
            safetyTimer.stop()
        }
        // qmllint enable signal-handler-parameters
    }

    // Safety net: si grimblast cuelga o falla sin emitir onExited, desbloquea el modal
    Timer {
        id: safetyTimer
        interval: 8000
        onTriggered: root._running = false
    }

    function _capture(mode) {
        root._run(["bash", Paths.scripts + "/screenshot.sh", mode])
    }

    function _run(command) {
        // Si el proceso anterior colgó, lo matamos antes de continuar
        if (root._running) {
            captureProc.running = false
            root._running = false
        }
        root._running = true
        root.close()
        delayTimer.command = command
        delayTimer.start()
    }

    Timer {
        id: delayTimer
        // Delay generoso: fadeOut dura 100ms + margen para que Wayland desmonte el layer
        interval: 250
        property var command: []
        onTriggered: {
            safetyTimer.restart()
            captureProc.command = command
            captureProc.running = true
        }
    }

    // Apps con un stream de reproducción abierto (solo mientras el panel está abierto)
    readonly property var _streams: root.recordMode !== "" && Pipewire.nodes
        ? Pipewire.nodes.values.filter(n => n && n.isStream) : []
    PwObjectTracker { objects: root._streams }
    readonly property var _playingApps: root._streams
        .filter(n => n.ready && AudioSettings.isPlaybackStream(n.properties))
        .map(n => AudioSettings.appName(n.properties, n.name))

    NumberAnimation {
        id: fadeIn
        target: card
        property: "opacity"
        from: 0; to: 1
        duration: 120
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: fadeOut
        target: card
        property: "opacity"
        from: 1; to: 0
        duration: 100
        easing.type: Easing.InCubic
        onFinished: {
            root.visible = false
        }
    }

    NumberAnimation {
        id: slideIn
        target: card
        property: "y"
        from: 20; to: 60
        duration: 140
        easing.type: Easing.OutCubic
    }

    // Backdrop — cierra al hacer clic fuera
    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    // Card principal centrado
    Rectangle {
        id: card

        anchors.horizontalCenter: parent.horizontalCenter
        y: 36

        width:  300
        height: column.implicitHeight + 20
        radius: 14

        color:   Theme.surface2
        opacity: 0
        layer.enabled: true

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.color: Theme.borderSubtle
            border.width: 1
        }

        // Intercepta clicks para que no caigan al backdrop
        MouseArea {
            anchors.fill: parent
        }

        Keys.onEscapePressed: {
            if (root.recordMode !== "") root.recordMode = ""
            else root.close()
        }

        ColumnLayout {
            id: column
            anchors {
                top:   parent.top
                left:  parent.left
                right: parent.right
                margins: 10
            }
            spacing: 6

            // Encabezado
            Item {
                Layout.fillWidth: true
                implicitHeight: 36

                Text {
                    anchors.centerIn: parent
                    text: "󰹑  Capture"
                    color: Theme.muted1
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    font.letterSpacing: 0.5
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Theme.surface2
                Layout.bottomMargin: 2
            }

            CaptureOption {
                id: screenshotRow
                Layout.fillWidth: true
                icon:  "󰹑"
                label: "Screenshot"
                hint:  "Capture an image"
                active: root.flyout === "screenshot"
                onHovered: root._showFlyout("screenshot", screenshotRow)
                onActivated: root._showFlyout("screenshot", screenshotRow)
            }

            CaptureOption {
                id: recordingRow
                Layout.fillWidth: true
                icon:  "󰻃"
                label: "Recording"
                hint:  "Record a video"
                active: root.flyout === "recording"
                onHovered: root._showFlyout("recording", recordingRow)
                onActivated: root._showFlyout("recording", recordingRow)
            }

            CaptureOption {
                id: ocrRow
                Layout.fillWidth: true
                icon:  "󰊄"
                label: "Copy text"
                hint:  "Copy text from an area (OCR)"
                arrow: false
                onHovered: root._showFlyout("", ocrRow)
                onActivated: root._capture("ocr")
            }

            Item { implicitHeight: 2 }
        }

        Component.onCompleted: {
            opacity = 0
        }
    }

    // Flyout lateral: sub-opciones o panel de ajustes de grabación
    Rectangle {
        id: flyoutCard

        visible: root.flyout !== "" || root.recordMode !== ""
        x: card.x + card.width + 8
        y: root.recordMode !== "" ? card.y : card.y + root.flyoutY - 10
        width:  root.recordMode !== "" ? 340 : 300
        height: (root.recordMode !== "" ? settingsPanel.implicitHeight : flyoutColumn.implicitHeight) + 20
        radius: 14
        color: Theme.surface2
        opacity: card.opacity

        Behavior on y { enabled: root.recordMode === ""; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.color: Theme.borderSubtle
            border.width: 1
        }

        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: flyoutColumn
            visible: root.recordMode === ""
            anchors {
                top:   parent.top
                left:  parent.left
                right: parent.right
                margins: 10
            }
            spacing: 6

            // Screenshot
            CaptureOption {
                visible: root.flyout === "screenshot"
                Layout.fillWidth: true
                icon: "󰍹"; label: "Full screen"; hint: "Capture entire display"
                onActivated: root._capture("fullscreen")
            }
            CaptureOption {
                visible: root.flyout === "screenshot"
                Layout.fillWidth: true
                icon: "󱂬"; label: "Active window"; hint: "Click a window to capture it"
                onActivated: root._capture("active")
            }
            CaptureOption {
                visible: root.flyout === "screenshot"
                Layout.fillWidth: true
                icon: "󰩬"; label: "Region"; hint: "Draw a selection area"
                onActivated: root._capture("region")
            }
            CaptureOption {
                visible: root.flyout === "screenshot"
                Layout.fillWidth: true
                icon: "󰏫"; label: "Annotate"; hint: "Select an area and draw on it"
                onActivated: root._capture("annotate")
            }

            // Recording
            CaptureOption {
                visible: root.flyout === "recording"
                Layout.fillWidth: true
                icon: "󰍹"; label: "Full screen"; hint: "Record a whole monitor"
                onActivated: root._openSettings("fullscreen")
            }
            CaptureOption {
                visible: root.flyout === "recording"
                Layout.fillWidth: true
                icon: "󱂬"; label: "Active window"; hint: "Record the focused window's area"
                onActivated: root._openSettings("active")
            }
            CaptureOption {
                visible: root.flyout === "recording"
                Layout.fillWidth: true
                icon: "󰩬"; label: "Region"; hint: "Draw the area to record"
                onActivated: root._openSettings("region")
            }
            CaptureOption {
                visible: root.flyout === "recording"
                Layout.fillWidth: true
                icon: "󰒓"; label: "Settings"; hint: "Codec, framerate, container, audio"
                onActivated: root._openSettings("settings")
            }
        }

        // Panel de ajustes de grabación
        ColumnLayout {
            id: settingsPanel
            visible: root.recordMode !== ""
            anchors {
                top:   parent.top
                left:  parent.left
                right: parent.right
                margins: 14
            }
            spacing: 10

            Text {
                Layout.fillWidth: true
                text: ({ fullscreen: "Record full screen", active: "Record active window",
                         region: "Record region", settings: "Recording settings" })[root.recordMode] ?? ""
                color: Theme.muted1
                font.pixelSize: 13
                font.weight: Font.Medium
            }

            SettingRow {
                visible: root.recordMode === "fullscreen" || root.recordMode === "settings"
                label: "Monitor"
                Repeater {
                    model: RecorderSettings.monitorChoices(Quickshell.screens.map(s => s.name))
                    Chip {
                        required property string modelData
                        text: modelData === "focused" ? "Focused" : modelData
                        selected: root.draft.monitor === modelData
                        onClicked: root._edit({ monitor: modelData })
                    }
                }
            }

            SettingRow {
                label: "Codec"
                Chip { text: "HEVC"; selected: root.draft.codec === "hevc"; onClicked: root._edit({ codec: "hevc" }) }
                Chip { text: "H.264"; selected: root.draft.codec === "h264"; onClicked: root._edit({ codec: "h264" }) }
            }

            SettingRow {
                label: "Framerate"
                Repeater {
                    model: [30, 60, 120]
                    Chip {
                        required property int modelData
                        text: modelData + " fps"
                        selected: root.draft.fps === modelData
                        enabled: root.draft.cfr
                        onClicked: root._edit({ fps: modelData })
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: "Constant framerate (CFR)"
                    color: Theme.text
                    font.pixelSize: 12
                }
                ToggleSwitch {
                    checked: root.draft.cfr
                    onToggled: value => root._edit({ cfr: value })
                }
            }

            SettingRow {
                label: "Container"
                Chip { text: "MKV"; selected: root.draft.container === "mkv"; onClicked: root._edit({ container: "mkv" }) }
                Chip { text: "MP4"; selected: root.draft.container === "mp4"; onClicked: root._edit({ container: "mp4" }) }
            }

            SettingRow {
                label: "Audio"
                Chip {
                    text: "󰕾  System"
                    selected: root.draft.audio.system
                    onClicked: root._editAudio({ system: !root.draft.audio.system })
                }
                Chip {
                    text: "󰍬  Microphone"
                    selected: root.draft.audio.mic
                    onClicked: root._editAudio({ mic: !root.draft.audio.mic })
                }
                Repeater {
                    model: RecorderSettings.appChoices(root._playingApps, root.draft.audio.apps)
                    Chip {
                        required property string modelData
                        text: modelData
                        selected: root.draft.audio.apps.indexOf(modelData) >= 0
                        onClicked: root._editAudio({ apps: RecorderSettings.toggleApp(root.draft.audio.apps, modelData) })
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: root.draft.container === "mp4"
                text: "Records to MKV and converts to MP4 when you stop (no re-encode)."
                color: Theme.muted2
                font.pixelSize: 11
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 8
                Item { Layout.fillWidth: true }
                PanelButton {
                    text: "Cancel"
                    onClicked: root.recordMode = ""
                }
                PanelButton {
                    text: root.recordMode === "settings" ? "Save" : "󰻃  Start"
                    primary: true
                    onClicked: root._confirmSettings()
                }
            }
        }
    }

    // Componente interno: botón de opción
    component CaptureOption: Rectangle {
        id: optRoot

        signal activated()
        signal hovered()

        required property string icon
        required property string label
        required property string hint
        property bool arrow: true
        property bool active: false

        readonly property bool _lit: optArea.containsMouse || active

        implicitHeight: 52
        radius: 10
        color: optRoot._lit ? Theme.hover : "transparent"

        Behavior on color { ColorAnimation { duration: 120 } }

        // Borde accent al hover
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.color: optRoot._lit
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                : "transparent"
            border.width: 1
            Behavior on border.color { ColorAnimation { duration: 120 } }
        }

        RowLayout {
            anchors {
                fill: parent
                leftMargin:  12
                rightMargin: 12
            }
            spacing: 12

            Rectangle {
                implicitWidth: 36; implicitHeight: 36
                radius: 9
                color: optRoot._lit
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                    : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)

                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    anchors.centerIn: parent
                    text: optRoot.icon
                    font.pixelSize: 18
                    color: optRoot._lit ? Theme.accent : Theme.muted2
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }

            // Etiquetas
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: optRoot.label
                    color: Theme.text
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }
                Text {
                    Layout.fillWidth: true
                    text: optRoot.hint
                    color: Theme.muted2
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            // Flecha
            Text {
                visible: optRoot.arrow
                text: "›"
                color: optRoot._lit ? Theme.accent : Theme.muted3
                font.pixelSize: 18
                Behavior on color { ColorAnimation { duration: 120 } }
            }
        }

        MouseArea {
            id: optArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: if (containsMouse) optRoot.hovered()
            onClicked: optRoot.activated()
        }
    }

    // Componente interno: fila etiqueta + chips
    component SettingRow: ColumnLayout {
        id: rowRoot
        required property string label
        default property alias chips: chipFlow.data

        Layout.fillWidth: true
        spacing: 6

        Text {
            text: rowRoot.label
            color: Theme.muted2
            font.pixelSize: 11
            font.weight: Font.Medium
        }
        Flow {
            id: chipFlow
            Layout.fillWidth: true
            spacing: 6
        }
    }

    // Componente interno: chip seleccionable
    component Chip: Rectangle {
        id: chipRoot
        signal clicked()
        property string text: ""
        property bool selected: false

        implicitWidth: chipLabel.implicitWidth + 20
        implicitHeight: 26
        radius: 13
        opacity: enabled ? 1.0 : 0.4
        color: chipRoot.selected
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
            : chipArea.containsMouse ? Theme.hover : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
        border.width: 1
        border.color: chipRoot.selected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : "transparent"

        Behavior on color { ColorAnimation { duration: 120 } }

        Text {
            id: chipLabel
            anchors.centerIn: parent
            text: chipRoot.text
            color: chipRoot.selected ? Theme.accent : Theme.text
            font.pixelSize: 12
        }

        MouseArea {
            id: chipArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chipRoot.clicked()
        }
    }

    // Componente interno: botón del panel
    component PanelButton: Rectangle {
        id: btnRoot
        signal clicked()
        property string text: ""
        property bool primary: false

        implicitWidth: btnLabel.implicitWidth + 28
        implicitHeight: 30
        radius: 9
        color: btnRoot.primary
            ? (btnArea.containsMouse ? Qt.lighter(Theme.accent, 1.1) : Theme.accent)
            : (btnArea.containsMouse ? Theme.hover : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06))

        Behavior on color { ColorAnimation { duration: 120 } }

        Text {
            id: btnLabel
            anchors.centerIn: parent
            text: btnRoot.text
            color: btnRoot.primary ? Theme.surface1 : Theme.text
            font.pixelSize: 12
            font.weight: Font.Medium
        }

        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btnRoot.clicked()
        }
    }
}
