// qmllint disable uncreatable-type
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell.Io
import "../Components"

QmModalBase {
    id: root

    cardWidth: 580
    cardFixedHeight: 520
    cardHeightFactor: 0.65
    cardRadius: 14
    cardBorderColor: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
    cardClip: true

    // Data
    property var  allEntries:  []
    property int  entryCount:  0
    property bool isLoading:   false

    signal countChanged(int n)

    onVisibleChanged: {
        if (visible) {
            searchField.text = ""
            updateDisplay()
            loadEntries()
            searchField.forceActiveFocus()
        }
    }

    // Daemon JSON-lines (clipboard --daemon) Responde {"id","items"} con el MISMO id del request; _activeReqId descarta respuestas stale. El
    // daemon cachea el listado de cliphist y reutiliza los thumbnails en disco, evitando re-ejecutar cliphist en cada apertura del modal.
    property int    _reqSeq: 0
    property string _activeReqId: ""
    property bool   _daemonReady: false
    property bool   _destroying: false

    function _nextReqId() {
        root._reqSeq++
        return "req-" + root._reqSeq
    }

    function _handleDaemonLine(data) {
        var line = (data || "").trim()
        if (line === "") return
        var msg = null
        try { msg = JSON.parse(line) } catch (e) { return }
        if (msg === null || msg.id !== root._activeReqId) return
        listWatchdog.stop()
        root.isLoading = false
        root.allEntries = msg.error ? [] : (Array.isArray(msg.items) ? msg.items : [])
        root.entryCount = root.allEntries.length
        root.countChanged(root.entryCount)
        root.updateDisplay()
    }

    function loadEntries() {
        if (isLoading) return
        isLoading = true
        root._activeReqId = root._nextReqId()
        listWatchdog.restart()
        if (!listProc.running || !root._daemonReady) {
            listProc.running = true
            return
        }
        listProc.write(JSON.stringify({ id: root._activeReqId, cmd: "refresh" }) + "\n")
    }

    function updateDisplay() {
        var q = searchField.text.toLowerCase()
        displayModel.clear()
        var src = q ? allEntries.filter(function(e) {
            return e.preview.toLowerCase().indexOf(q) >= 0
        }) : allEntries
        for (var i = 0; i < src.length; i++) displayModel.append(src[i])
    }

    // Debounce búsqueda
    Timer {
        id: searchDebounce
        interval: 150
        onTriggered: root.updateDisplay()
    }

    // Lazy-start daemon: idle cost is 3x processes (one per screen).
    // loadEntries() starts it on first open.
    Process {
        id: listProc
        running: false
        command: [Paths.scripts + "/qs-helper/qs-helper", "clipboard", "--daemon"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => root._handleDaemonLine(data)
        }
        onStarted: {
            root._daemonReady = true
            // Dispatch pending refresh directly: loadEntries() is guarded by
            // isLoading and would no-op here on lazy first start.
            if (root.isLoading) listProc.write(JSON.stringify({ id: root._activeReqId, cmd: "refresh" }) + "\n")
        }
        // qmllint disable signal-handler-parameters
        onExited: function() {
            root._daemonReady = false
            root.isLoading = false
            listWatchdog.stop()
            // Restart only when needed (open or loading); idle respawn is waste.
            if (!root._destroying && (root.visible || root.isLoading)) listProc.running = true
        }
        // qmllint enable signal-handler-parameters
    }

    // Copia al portapapeles
    Process {
        id: copyProc

            property bool _isCopying: false

        function copyEntry(id) {
            if (_isCopying) return
            _isCopying = true
            copyWatchdog.restart()
            copyProc.command = [Paths.scripts + "/qs-helper/qs-helper", "clipboard-copy", id]
            copyProc.running = true
        }

        // qmllint disable signal-handler-parameters
        onExited: function(exitCode) {
            copyWatchdog.stop()
            _isCopying = false
            if (exitCode !== 0) {
                root.close()
                return
            }
            // No recargar inmediatamente - los IDs cambian al copiar porque cliphist store detecta el cambio
            // y crea nueva entrada El usuario puede recargar manualmente si necesita ver actualizaciones
            delayClose.start()
        }
        // qmllint enable signal-handler-parameters
    }

    // Borra una sola entrada de cliphist y la saca de la lista sin recargar todo
    Process {
        id: deleteProc
        property string _id: ""

        function deleteEntry(id) {
            if (deleteProc.running) return
            deleteProc._id = id
            deleteProc.command = [Paths.scripts + "/qs-helper/qs-helper", "clipboard-delete", id]
            deleteProc.running = true
        }

        // qmllint disable signal-handler-parameters
        onExited: function(exitCode) {
            if (exitCode !== 0) return
            root.allEntries = root.allEntries.filter(e => e.id !== deleteProc._id)
            root.entryCount = root.allEntries.length
            root.countChanged(root.entryCount)
            root.updateDisplay()
        }
        // qmllint enable signal-handler-parameters
    }

    // Timer para cerrar modal después de copiar
    Timer {
        id: delayClose
        interval: 100
        onTriggered: root.close()
    }

    // Watchdog: si el daemon cuelga sin responder, lo reinicia y desbloquea
    Timer {
        id: listWatchdog
        interval: 15000
        onTriggered: {
            listProc.running = false
            root.isLoading = false
            root._activeReqId = ""
            root.updateDisplay()
        }
    }

    // Watchdog: si qs-helper clipboard-copy cuelga, lo mata y desbloquea
    Timer {
        id: copyWatchdog
        interval: 15000
        onTriggered: {
            copyProc.running = false
            copyProc._isCopying = false
        }
    }

    // Limpia todo
    Process {
        id: wipeProc
        command: ["bash", "-c", "cliphist wipe 2>>/tmp/qs-clipboard.log"]
        // qmllint disable signal-handler-parameters
        onExited: {
            root.loadEntries()
        }
        // qmllint enable signal-handler-parameters
    }

    Component.onDestruction: {
        root._destroying = true
        listProc.running = false
        listWatchdog.stop()
        copyWatchdog.stop()
    }

    ListModel { id: displayModel }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        anchors.topMargin: 20
        spacing: 10

        RowLayout {
            spacing: 8
            Layout.fillWidth: true

            Text {
                text: "󱉫"
                font.pixelSize: 18
                color: Theme.accent2
            }
            Text {
                text: "Historial del portapapeles"
                font.pixelSize: 14
                font.weight: Font.DemiBold
                color: Theme.text
            }
            Text {
                text: "(" + displayModel.count + ")"
                font.pixelSize: 13
                color: Theme.muted3
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 8
                color: wipeMa.containsMouse ? Theme.error : Theme.warning
                opacity: wipeMa.containsMouse ? 1.0 : 0.7
                Behavior on color { ColorAnimation { duration: 120 } }
                Behavior on opacity { NumberAnimation { duration: 120 } }
                Text {
                    anchors.centerIn: parent
                    text: "󱃦"
                    font.pixelSize: 14
                    color: wipeMa.containsMouse ? Theme.cardBg3 : Theme.text
                }
                MouseArea {
                    id: wipeMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: wipeProc.running = true
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 40

            Rectangle {
                anchors.fill: parent
                radius: 10
                color: "transparent"
                border.color: searchField.activeFocus ? Theme.accent : "transparent"
                border.width: 2
                Behavior on border.color { ColorAnimation { duration: 150 } }
            }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "󰍉"
                font.pixelSize: 18
                color: searchField.text !== "" ? Theme.accent2 : Theme.muted3
                Behavior on color { ColorAnimation { duration: 150 } }
            }

            TextInput {
                id: searchField
                anchors.fill: parent
                leftPadding: 40
                rightPadding: 12
                font.pixelSize: 16
                color: Theme.text
                selectionColor: Theme.accent
                selectedTextColor: Theme.text
                clip: true
                verticalAlignment: TextInput.AlignVCenter

                onTextChanged: searchDebounce.restart()
                Keys.onEscapePressed: root.close()
                Keys.onReturnPressed: {
                    if (displayModel.count > 0)
                        copyProc.copyEntry(displayModel.get(0).id)
                }
                Keys.onDownPressed: {
                    listView.focus = true
                    listView.currentIndex = 0
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Column {
                anchors.centerIn: parent
                spacing: 8
                visible: displayModel.count === 0

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.isLoading ? "Cargando..." : "󰆏"
                    font.pixelSize: root.isLoading ? 13 : 32
                    color: Theme.muted3
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.isLoading ? "" : (searchField.text ? "Sin resultados" : "No hay entradas en el portapapeles")
                    font.pixelSize: 12
                    color: Theme.surface3
                }
            }

            ListView {
                id: listView
                anchors.fill: parent
                model: displayModel
                spacing: 2
                clip: true
                focus: false
                keyNavigationEnabled: true
                highlightFollowsCurrentItem: true
                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                    contentItem: Rectangle {
                        implicitWidth: 4
                        radius: 2
                        color: Theme.surface3
                    }
                }

                highlight: Rectangle {
                    radius: 8
                    color: Theme.hover
                    Behavior on y { NumberAnimation { duration: 100 } }
                }

                Keys.onReturnPressed: {
                    if (currentIndex >= 0 && currentIndex < displayModel.count)
                        copyProc.copyEntry(displayModel.get(currentIndex).id)
                }
                Keys.onEnterPressed: {
                    if (currentIndex >= 0 && currentIndex < displayModel.count)
                        copyProc.copyEntry(displayModel.get(currentIndex).id)
                }
                Keys.onEscapePressed: root.close()

                delegate: Rectangle {
                    id: row
                    width: ListView.view.width - 8
                    height: hasThumb ? 84 : 40
                    radius: 8
                    color: rowMa.containsMouse ? Theme.surface2 : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } }
                    clip: true

                    required property var model
                    required property int index

                    property bool hasThumb: row.model.thumb !== undefined && row.model.thumb !== ""

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        anchors.topMargin: row.hasThumb ? 6 : 0
                        anchors.bottomMargin: row.hasThumb ? 6 : 0
                        spacing: 8

                        Image {
                            visible: row.hasThumb
                            source: row.hasThumb ? ("file://" + row.model.thumb) : ""
                            sourceSize.width: 72; sourceSize.height: 72
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            Layout.preferredWidth: 72
                            Layout.preferredHeight: 72
                            Rectangle {
                                anchors.fill: parent
                                color: "transparent"
                                border.color: Theme.surface3
                                border.width: 1
                                radius: 4
                            }
                        }

                        Text {
                            visible: !row.hasThumb
                            text: row.model.isBinary ? "󰋼" : "󰆏"
                            font.pixelSize: 13
                            color: row.model.isBinary ? Theme.sky : Theme.muted3
                            Layout.preferredWidth: 16
                        }

                        Text {
                            Layout.fillWidth: true
                            text: row.model.preview
                            font.pixelSize: row.hasThumb ? 10 : 12
                            color: row.model.isBinary ? Theme.muted3 : Theme.text
                            elide: Text.ElideRight
                            font.italic: row.model.isBinary && !row.hasThumb
                        }
                    }

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            copyProc.copyEntry(row.model.id)
                        }
                    }

                    // Borrar solo esta entrada (encima del rowMa para recibir el click)
                    Rectangle {
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        width: 26; height: 26; radius: 7
                        visible: rowMa.containsMouse || delMa.containsMouse
                        color: delMa.containsMouse ? Theme.surface4 : Theme.surface3
                        Behavior on color { ColorAnimation { duration: 100 } }

                        Text {
                            anchors.centerIn: parent
                            text: "󰆴"
                            font.pixelSize: 12
                            color: delMa.containsMouse ? Theme.error : Theme.muted2
                        }

                        MouseArea {
                            id: delMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: deleteProc.deleteEntry(row.model.id)
                        }
                    }
                }
            }
        }
    }
}
