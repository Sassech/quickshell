pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets

// QuadTile — tarjeta "quad" del selector de HyDE (theme.select.sh): imagen a la izquierda, un corte
// diagonal con franja de acento y un panel con título/subtítulo a la derecha. Pensada como delegate de
// TileGrid: ocupa la celda y deja `inset` de aire alrededor.
Item {
    id: tile

    property string source: ""             // url de la imagen ("" → placeholderIcon)
    property string placeholderIcon: "󰋯"
    property string title: ""
    property string subtitle: ""
    property string badge: ""              // ícono sobre la imagen (p. ej. video)
    property bool active: false            // elemento en uso: borde, franja y subtítulo con acento
    property bool selected: false          // foco de teclado
    property bool busy: false
    property string busyText: ""
    property real cut: 0.5                 // donde el corte cruza la mitad vertical (0..1 del ancho)
    property int inset: 7
    property int titleLines: 2

    readonly property bool hovered: area.containsMouse

    signal clicked()

    width: GridView.view ? GridView.view.cellWidth : implicitWidth
    height: GridView.view ? GridView.view.cellHeight : implicitHeight
    implicitWidth: 300
    implicitHeight: 128

    ClippingRectangle {
        id: frame
        anchors.fill: parent
        anchors.margins: tile.inset
        radius: Theme.radius
        color: Theme.surface2
        border.width: tile.active || tile.selected ? 2 : 1
        border.color: tile.active ? Theme.accent
                    : tile.selected ? Theme.accent2
                    : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, tile.hovered ? 0.18 : 0.06)
        scale: tile.hovered || tile.selected ? 1.0 : 0.985
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 140 } }

        readonly property real imageWidth: width * tile.cut + 20

        // Under the image: what shows until it loads, or when there is none.
        Rectangle {
            width: frame.imageWidth
            height: parent.height
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.surface3 }
                GradientStop { position: 1; color: Theme.surface1 }
            }
            Text {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -10
                visible: preview.status !== Image.Ready
                text: tile.placeholderIcon
                font.pixelSize: 30
                color: Theme.muted3
            }
        }

        Image {
            id: preview
            width: frame.imageWidth
            height: parent.height
            source: tile.source
            sourceSize.height: tile.height * 2
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            smooth: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }

        Rectangle {
            visible: tile.badge !== ""
            x: 8
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            width: 22; height: 22; radius: 11
            color: Theme.cardBg3
            border.color: Theme.accent2
            border.width: 1
            Text {
                anchors.centerIn: parent
                text: tile.badge
                font.pixelSize: 11
                color: Theme.accent2
            }
        }

        // Oversized rotated strips: the frame clips them into a slanted edge.
        Rectangle {
            x: parent.width * tile.cut - 6
            y: -parent.height / 2
            width: parent.width
            height: parent.height * 2
            rotation: 11
            color: tile.active ? Theme.accent : Theme.surface4
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        Rectangle {
            x: parent.width * tile.cut
            y: -parent.height / 2
            width: parent.width
            height: parent.height * 2
            rotation: 11
            color: tile.active ? Theme.accentSurface : (tile.hovered ? Theme.surface3 : Theme.surface2)
            Behavior on color { ColorAnimation { duration: 140 } }
        }

        ColumnLayout {
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: parent.width * tile.cut + 22
                rightMargin: 12
            }
            spacing: 4

            Text {
                Layout.fillWidth: true
                text: tile.title
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.DemiBold
                color: Theme.text
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                maximumLineCount: tile.titleLines
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: tile.busy && tile.busyText !== "" ? tile.busyText : tile.subtitle
                font.pixelSize: Theme.fontSizeSmall
                font.weight: tile.active ? Font.DemiBold : Font.Normal
                color: tile.active ? Theme.accent : Theme.muted2
                elide: Text.ElideRight
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: tile.busy
            color: Theme.scrim
            Text {
                anchors.centerIn: parent
                text: "󰔟"
                font.pixelSize: 22
                color: Theme.accent2
                RotationAnimation on rotation {
                    running: tile.busy
                    from: 0; to: 360
                    duration: 1000
                    loops: Animation.Infinite
                }
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: tile.busy ? Qt.BusyCursor : Qt.PointingHandCursor
        onClicked: tile.clicked()
    }
}
