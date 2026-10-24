pragma ComponentBehavior: Bound
import QtQuick
import "../../Components"

// CcAnimationsPanel
// Lista de presets de animación de Hyprland (hypr/animations/*.lua).
Rectangle {
    id: root
    implicitWidth: 320
    implicitHeight: animCol.implicitHeight + 32
    radius: 14
    color: Theme.cardBg3

    Rectangle {
        anchors.fill: parent; radius: parent.radius; color: "transparent"
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.2); border.width: 1
    }

    required property var    presets
    required property string current
    required property bool   busy
    required property string error

    signal closeRequested()
    signal setPreset(string id)

    Column {
        id: animCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 8

        Item {
            width: parent.width; height: 28
            Text {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: "Animations"
                font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
            }
            Rectangle {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 26; height: 26; radius: 7
                color: aCloseMA.containsMouse ? Theme.surface3 : Theme.surface2
                Behavior on color { ColorAnimation { duration: 100 } }
                Text { anchors.centerIn: parent; text: "󰅖"; font.pixelSize: 11; color: Theme.muted2 }
                MouseArea {
                    id: aCloseMA; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }

        Repeater {
            model: root.presets
            Rectangle {
                id: presetRow
                required property var modelData
                readonly property bool selected: modelData.id === root.current
                width: animCol.width; height: 44; radius: 8
                color: presetMA.containsMouse ? Theme.surface3
                     : (selected ? Theme.accentSurface : Theme.surface2)
                Behavior on color { ColorAnimation { duration: 80 } }

                Column {
                    anchors { left: parent.left; right: checkMark.left; leftMargin: 10; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    Text {
                        text: presetRow.modelData.name
                        font.pixelSize: 11; font.weight: Font.DemiBold
                        color: presetRow.selected ? Theme.accent : Theme.text
                    }
                    Text {
                        width: parent.width
                        text: presetRow.modelData.description
                        font.pixelSize: 9; color: Theme.muted2
                        elide: Text.ElideRight
                    }
                }
                Text {
                    id: checkMark
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    text: presetRow.selected ? "󰄬" : ""
                    font.pixelSize: 12; color: Theme.accent
                }
                MouseArea {
                    id: presetMA; anchors.fill: parent; hoverEnabled: true
                    enabled: !root.busy
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setPreset(presetRow.modelData.id)
                }
            }
        }

        Text {
            visible: root.error !== ""
            width: parent.width
            text: root.error
            wrapMode: Text.Wrap
            font.pixelSize: 9; color: Theme.error
        }
    }
}
