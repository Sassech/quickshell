// qmllint disable uncreatable-type
import QtQuick
import Quickshell
import QtQuick.Layouts
import "../Widgets"

PanelWindow {
    id: root

    anchors {
        bottom: true
        left:   true
        right:  true
    }

    // Barra transparente con islas (BarIsland), igual que TopBar.
    implicitHeight: 34
    color:          "transparent"

    // No explicit WlrLayershell.layer: inherits default Layer.Top, consistent with TopBar so the bottom bar
    // renders above windows instead of competing with overlays in the Bottom layer.

    RowLayout {
        anchors.fill:    parent
        anchors.leftMargin:  Theme.spacingSmall
        anchors.rightMargin: Theme.spacingSmall
        spacing:         Theme.spacing

        Row {
            Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
            spacing: 4

        }

        Item { Layout.fillWidth: true }

        BarIsland {
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter

            AudioWidget {}
            NetworkWidget {}
            BluetoothWidget {}
            LanguageWidget {}
        }
    }

    // Outside the RowLayout so it stays centered regardless of side island widths.
    BarIsland {
        anchors.centerIn: parent
        padding: Theme.spacing
        MediaPlayer {}
    }
}

