import QtQuick
import "../Components"

// Do Not Disturb toggle (NotifSettings.dnd)
Rectangle {
    id: root

    width: 24; height: 24; radius: Theme.radiusSmall
    color: NotifSettings.dnd
        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, ma.containsMouse ? 0.30 : 0.20)
        : (ma.containsMouse ? Theme.chipHover : "transparent")
    Behavior on color { ColorAnimation { duration: 100 } }

    Text {
        anchors.centerIn: parent
        text: NotifSettings.dnd ? "󰂛" : "󰂚"
        font.pixelSize: 14
        color: NotifSettings.dnd || ma.containsMouse ? Theme.accent : Theme.text
        Behavior on color { ColorAnimation { duration: 100 } }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: NotifSettings.setDnd(!NotifSettings.dnd)
    }
}
