pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Widgets
import "../../Components"

// Panel Bluetooth — popup del Control Center
Rectangle {
    id: root

    implicitWidth: 340
    implicitHeight: btDetailCol.implicitHeight + 32
    radius: 14
    color: Theme.cardBg3

    Rectangle {
        anchors.fill: parent; radius: parent.radius
        color: "transparent"
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.2)
        border.width: 1
    }

    // Tragar clicks dentro del panel para que no caigan al backdrop del
    // overlay (que cierra con click fuera). Los hijos van encima.
    // onClicked vacío = consumir (mismo patrón que QmModalBase).
    MouseArea { anchors.fill: parent; onClicked: {} }

    // Cierre con ESC igual que los demás modales (QmModalBase / ScreenshotModal).
    // Los eventos de hijos enfocados burbujean hasta acá si no los manejan.
    focus: true
    Keys.onEscapePressed: root.closeRequested()
    Component.onCompleted: root.forceActiveFocus()

    required property var    btAdapter
    required property bool   btAvailable
    required property bool   btPwrd
    required property bool   btScanning
    required property bool   btWorking
    required property string btStatusMsg
    required property var    btPairedList
    required property var    btNearbyList
    required property int    btPairedCount
    required property int    btNearbyCount
    required property var    btCodecData

    signal closeRequested()
    signal togglePower()
    signal toggleScan()
    signal connectDevice(var device)
    signal disconnectDevice(var device)
    signal pairDevice(var device)
    signal cancelPairDevice(var device)
    signal forgetDevice(var device)
    signal setCodec(string mac, string profile)

    function _deviceName(device) {
        return device.name || device.deviceName || device.address
    }

    property var    _pendingForget:    ({})   // { "AA:BB:CC" : true }
    property string _forgetPendingMac: ""

    Timer {
        id: btForgetCancelTimer
        interval: 3000
        onTriggered: {
            if (root._forgetPendingMac !== "") {
                delete root._pendingForget[root._forgetPendingMac]
                root._pendingForgetChanged()
                root._forgetPendingMac = ""
            }
        }
    }

    Column {
        id: btDetailCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 8

        Item {
            width: parent.width; height: 32

            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 8
                Text {
                    text: "󰂯"; font.pixelSize: 16
                    color: root.btPwrd ? Theme.accent : Theme.muted2
                    anchors.verticalCenter: parent.verticalCenter
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text { text: "Bluetooth"; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.text }
                    Text {
                        text: !root.btAvailable ? "Sin adaptador"
                            : !root.btPwrd      ? "Apagado"
                            : root.btScanning   ? "Buscando..."
                            : "Encendido"
                        font.pixelSize: 9; color: Theme.muted1
                    }
                }
            }

            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 8

                Rectangle {
                    visible: root.btAvailable && root.btPwrd
                    width: 26; height: 26; radius: 7
                    color: btScanBtnMA.containsMouse
                        ? Theme.surface3
                        : (root.btScanning ? Theme.accentSurface : Theme.surface2)
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Text {
                        anchors.centerIn: parent; text: "󰑓"; font.pixelSize: 13
                        color: root.btScanning ? Theme.accent : Theme.muted1
                        RotationAnimation on rotation {
                            running: root.btScanning; loops: Animation.Infinite
                            from: 0; to: 360; duration: 1200
                        }
                    }
                    MouseArea {
                        id: btScanBtnMA; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleScan()
                    }
                }

                Rectangle {
                    visible: root.btAvailable
                    width: 40; height: 22; radius: 11
                    color: root.btPwrd ? Theme.accent : Theme.surface3
                    Behavior on color { ColorAnimation { duration: 200 } }
                    Rectangle {
                        width: 16; height: 16; radius: 8; color: Theme.text
                        anchors.verticalCenter: parent.verticalCenter
                        x: root.btPwrd ? parent.width - width - 3 : 3
                        Behavior on x { NumberAnimation { duration: 200 } }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePower()
                    }
                }

                Rectangle {
                    width: 26; height: 26; radius: 7
                    color: btCloseMA.containsMouse ? Theme.surface3 : Theme.surface2
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Text { anchors.centerIn: parent; text: "󰅖"; font.pixelSize: 11; color: Theme.muted2 }
                    MouseArea {
                        id: btCloseMA; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeRequested()
                    }
                }
            }
        }

        Text {
            visible: root.btWorking || root.btStatusMsg !== ""
            text: root.btWorking ? "Trabajando…" : root.btStatusMsg
            font.pixelSize: 10
            color: root.btWorking ? Theme.muted1
                 : root.btStatusMsg.startsWith("✓") ? Theme.success : Theme.error
        }

        Item {
            visible: !root.btAvailable
            width: parent.width; height: 40
            Text {
                anchors.centerIn: parent
                text: "No se encontró adaptador Bluetooth"
                font.pixelSize: 11; color: Theme.muted1
            }
        }

        Item {
            visible: root.btAvailable && !root.btPwrd
            width: parent.width; height: 36
            Text {
                anchors.centerIn: parent
                text: "Enciende el Bluetooth para ver dispositivos"
                font.pixelSize: 10; color: Theme.muted1
            }
        }

        // Lista de dispositivos con scroll acotado, igual que el panel WiFi
        Flickable {
            visible: root.btAvailable && root.btPwrd
            width: parent.width
            height: Math.min(contentHeight, 300)
            contentWidth: width
            contentHeight: btDevicesCol.implicitHeight
            clip: true
            boundsMovement: Flickable.StopAtBounds

            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle { implicitWidth: 4; radius: 2; color: Theme.surface3 }
            }

            Column {
                id: btDevicesCol
                width: parent.width; spacing: 4

            Text {
                visible: root.btPairedCount > 0
                text: "Dispositivos emparejados"
                font.pixelSize: 10; font.weight: Font.DemiBold; color: Theme.muted1
            }

            ListView {
                width: parent.width
                height: contentHeight
                clip: false
                spacing: 4
                model: root.btPairedList
                interactive: false   // el scroll lo maneja el Flickable padre

                delegate: Column {
                    id: btPairedEntry
                    required property var modelData
                    required property int index
                    width: ListView.view.width; spacing: 4

                    property string devMac:   modelData.address.toUpperCase()
                    property var    cInfo:    root.btCodecData[devMac] ?? null
                    property bool   hasCodec: modelData.connected
                                              && cInfo !== null
                                              && (cInfo.profiles?.length ?? 0) > 0
                    property bool   pendingForget: root._pendingForget[devMac] === true

                    Rectangle {
                        width: parent.width; height: 38; radius: 8
                        color: btPairedEntry.modelData.connected
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.15)
                            : Theme.surface3

                        Rectangle {
                            visible: btPairedEntry.modelData.connected
                            width: 3; height: 18; radius: 2
                            anchors { left: parent.left; leftMargin: 5; verticalCenter: parent.verticalCenter }
                            color: Theme.accent
                        }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
                            spacing: 6

                            IconImage {
                                Layout.preferredWidth: 16; Layout.preferredHeight: 16
                                source: Quickshell.iconPath(btPairedEntry.modelData.icon)
                                implicitSize: 16
                                opacity: btPairedEntry.modelData.connected ? 1.0 : 0.45
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                            }

                            Column {
                                Layout.fillWidth: true; spacing: 1
                                Text {
                                    text: root._deviceName(btPairedEntry.modelData)
                                    font.pixelSize: 11; color: Theme.text
                                    elide: Text.ElideRight; width: parent.width
                                }
                                Row {
                                    spacing: 6
                                    Text {
                                        text: btPairedEntry.modelData.address
                                        font.pixelSize: 8; color: Theme.muted2
                                    }
                                    // Batería nativa via BluetoothDevice.batteryAvailable / .battery
                                    Row {
                                        visible: btPairedEntry.modelData.batteryAvailable
                                        spacing: 2
                                        Text {
                                            text: "󰁹"
                                            font.pixelSize: 8
                                            color: btPairedEntry.modelData.battery < 0.2
                                                ? Theme.error
                                                : Theme.muted1
                                        }
                                        Text {
                                            text: Math.round(btPairedEntry.modelData.battery * 100) + "%"
                                            font.pixelSize: 8
                                            color: btPairedEntry.modelData.battery < 0.2
                                                ? Theme.error
                                                : Theme.muted2
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                id: btConnBtn
                                Layout.preferredHeight: 24; radius: 6
                                Layout.preferredWidth: btConnBtnText.implicitWidth + 16

                                // Estado exacto via BluetoothDeviceState
                                property int  _devState:       btPairedEntry.modelData.state
                                property bool _isConnecting:   _devState === BluetoothDeviceState.Connecting
                                property bool _isDisconnecting: _devState === BluetoothDeviceState.Disconnecting
                                property bool _isTransitioning: _isConnecting || _isDisconnecting

                                color: btPairedEntry.modelData.connected
                                    ? Theme.error
                                    : (_isTransitioning ? Theme.surface3 : Theme.accent)
                                Behavior on color { ColorAnimation { duration: 150 } }

                                Text {
                                    id: btConnBtnText; anchors.centerIn: parent
                                    text: btConnBtn._isConnecting    ? "Conectando…"
                                        : btConnBtn._isDisconnecting ? "Desconectando…"
                                        : btPairedEntry.modelData.connected ? "Desconectar"
                                        : "Conectar"
                                    font.pixelSize: 9; color: Theme.text
                                    Behavior on opacity { NumberAnimation { duration: 100 } }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !root.btWorking && !btConnBtn._isTransitioning
                                    cursorShape: (root.btWorking || btConnBtn._isTransitioning)
                                        ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: {
                                        if (btPairedEntry.modelData.connected)
                                            root.disconnectDevice(btPairedEntry.modelData)
                                        else
                                            root.connectDevice(btPairedEntry.modelData)
                                    }
                                }
                            }

                            // Forget button (2-step confirm)
                            Rectangle {
                                id: btForgetBtn
                                Layout.preferredHeight: 24; radius: 6
                                Layout.preferredWidth: btPairedEntry.pendingForget
                                    ? btForgetConfirmText.implicitWidth + 14
                                    : 24
                                Behavior on Layout.preferredWidth { NumberAnimation { duration: 120 } }
                                color: btPairedEntry.pendingForget
                                    ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.18)
                                    : (btForgetMA.containsMouse
                                        ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.14)
                                        : "transparent")
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    anchors.centerIn: parent
                                    visible: !btPairedEntry.pendingForget
                                    text: "󰩹"; font.pixelSize: 13
                                    color: btForgetMA.containsMouse ? Theme.error : Theme.muted2
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                }
                                Text {
                                    id: btForgetConfirmText; anchors.centerIn: parent
                                    visible: btPairedEntry.pendingForget
                                    text: "¿Borrar?"; font.pixelSize: 9; color: Theme.error
                                }
                                MouseArea {
                                    id: btForgetMA; anchors.fill: parent; hoverEnabled: true
                                    enabled: !root.btWorking
                                    cursorShape: root.btWorking ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: {
                                        if (!btPairedEntry.pendingForget) {
                                            root._pendingForget[btPairedEntry.devMac] = true
                                            root._pendingForgetChanged()
                                            root._forgetPendingMac = btPairedEntry.devMac
                                            btForgetCancelTimer.restart()
                                        } else {
                                            btForgetCancelTimer.stop()
                                            delete root._pendingForget[btPairedEntry.devMac]
                                            root._pendingForgetChanged()
                                            root._forgetPendingMac = ""
                                            root.forgetDevice(btPairedEntry.modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: btPairedEntry.hasCodec
                        width: parent.width; height: 34; radius: 7
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.07)

                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                            spacing: 6

                            Column {
                                spacing: 1
                                Text {
                                    text: "Codec: " + (btPairedEntry.cInfo?.codec ?? "")
                                    font.pixelSize: 9; font.weight: Font.DemiBold; color: Theme.accent
                                }
                                Text {
                                    text: btPairedEntry.cInfo?.bitrate ?? ""
                                    font.pixelSize: 8; color: Theme.muted1
                                    visible: (btPairedEntry.cInfo?.bitrate ?? "") !== ""
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Repeater {
                                model: btPairedEntry.cInfo?.profiles ?? []
                                delegate: Rectangle {
                                    id: btProfileBtn
                                    required property var modelData
                                    property bool isActive: (btPairedEntry.cInfo?.active ?? "") === modelData.id
                                    height: 20; radius: 5
                                    width: btProfileLabel.implicitWidth + 10
                                    color: isActive ? Theme.accent
                                         : (btProfileMA.containsMouse ? Theme.surface3 : Theme.surface2)
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    Text {
                                        id: btProfileLabel; anchors.centerIn: parent
                                        text: btProfileBtn.modelData.label
                                        font.pixelSize: 8
                                        color: btProfileBtn.isActive ? Theme.cardBg3 : Theme.muted1
                                    }
                                    MouseArea {
                                        id: btProfileMA; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.setCodec(
                                            btPairedEntry.modelData.address,
                                            btProfileBtn.modelData.id
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }   // fin ListView

            Text {
                visible: root.btPairedCount === 0 && !root.btWorking
                text: "No hay dispositivos emparejados"
                font.pixelSize: 10; color: Theme.muted1
            }

            Item { visible: root.btNearbyCount > 0; width: parent.width; height: 8 }

            Text {
                visible: root.btNearbyCount > 0
                text: "Dispositivos cercanos"
                font.pixelSize: 10; font.weight: Font.DemiBold; color: Theme.muted1
            }

            Repeater {
                model: root.btNearbyList

                Rectangle {
                    id: btNearbyRow
                    required property var modelData
                    width: parent.width; height: 38; radius: 8; color: Theme.surface3

                    RowLayout {
                        anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
                        spacing: 6

                        IconImage {
                            Layout.preferredWidth: 16; Layout.preferredHeight: 16
                            source: Quickshell.iconPath(btNearbyRow.modelData.icon)
                            implicitSize: 16
                            opacity: 0.55
                        }

                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text {
                                text: root._deviceName(btNearbyRow.modelData)
                                font.pixelSize: 11; color: Theme.text
                                elide: Text.ElideRight; width: parent.width
                            }
                            Text { text: btNearbyRow.modelData.address; font.pixelSize: 8; color: Theme.muted2 }
                        }

                        Rectangle {
                            Layout.preferredHeight: 24; radius: 6
                            Layout.preferredWidth: btPairBtnLabel.implicitWidth + 16
                            color: btNearbyRow.modelData.pairing ? Theme.surface3 : Theme.surface2
                            Behavior on color { ColorAnimation { duration: 100 } }
                            Text {
                                id: btPairBtnLabel; anchors.centerIn: parent
                                text: btNearbyRow.modelData.pairing ? "Cancelar" : "Emparejar"
                                font.pixelSize: 9
                                color: btNearbyRow.modelData.pairing ? Theme.error : Theme.text
                                Behavior on color { ColorAnimation { duration: 100 } }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (btNearbyRow.modelData.pairing)
                                        root.cancelPairDevice(btNearbyRow.modelData)
                                    else
                                        root.pairDevice(btNearbyRow.modelData)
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
