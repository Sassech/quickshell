import QtQuick
import "../Components"

Rectangle {
    id: root

    implicitWidth:  50
    implicitHeight: 24
    radius: Theme.radiusSmall
    color: mouseArea.containsMouse ? Theme.chipHover : "transparent"

    signal clicked()

    property int entryCount: 0
    property color accent: Theme.accent2

    Behavior on color { ColorAnimation { duration: 100 } }

    Row {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: 4
        spacing: 5

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "󱉫"
            font.pixelSize: 13
            color: root.accent
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.entryCount > 0 ? root.entryCount : ""
            font.pixelSize: 11
            font.weight: Font.Normal
            font.family: "monospace"
            color: Theme.text
            visible: root.entryCount > 0
        }
    }

    // Sin seed al arranque (cero procesos): el badge arranca oculto y se siembra
    // vía updateCount(n) desde el broadcast del modal al primer open.
    function updateCount(n) {
        if (!isNaN(n) && n >= 0) root.entryCount = n
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
