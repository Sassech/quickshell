import QtQuick
import Quickshell.Io
import Quickshell.Hyprland
import "../Components"

Rectangle {
    id: root

    implicitWidth:  labelRow.implicitWidth + 20
    implicitHeight: 24
    radius: Theme.radiusSmall
    color: "transparent"

    // Seed: one `hyprctl devices -j` per session (Components/SessionInfo.qml).
    // The rawEvent handler below takes over after the first layout switch.
    property string layout: SessionInfo.activeLayout !== ""
                            ? SessionInfo.activeLayout.substring(0, 3).toUpperCase()
                            : "—"
    property string locale:  "—"

    Behavior on color { ColorAnimation { duration: 100 } }

    // Hyprland rawEvent — actualiza layout en tiempo real sin polling El evento "activelayout" se emite cada
    // vez que cambia el layout activo. Formato de data: "<device-name>,<layout-name>"
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activelayout") {
                // Corte en la PRIMERA coma (igual que CcLanguageController):
                // el device puede contener comas, el layout nunca se interpreta al revés.
                const i = event.data.indexOf(",")
                if (i >= 0) {
                    const name = event.data.substring(i + 1).trim()
                    if (name) root.layout = name.substring(0, 3).toUpperCase()
                }
            }
        }
    }

    // Lee /etc/locale.conf directamente — sin procesos externos ni polling
    FileView {
        id: localeFile
        path: "/etc/locale.conf"
        Component.onCompleted: this.reload()
        onLoaded: {
            const m = text().match(/^LANG=(.+)$/m)
            if (m) root.locale = m[1].trim().split("_")[0].toUpperCase()
        }
    }

    Row {
        id: labelRow
        anchors.centerIn: parent
        spacing: 5

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "󰌌"
            font.pixelSize: 13
            color: Theme.accent
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.layout
            font.pixelSize: 11
            font.weight: Font.Normal
            color: Theme.text
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 1; height: 12
            color: Theme.muted3
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.locale
            font.pixelSize: 11
            color: Theme.muted1
        }
    }


}
