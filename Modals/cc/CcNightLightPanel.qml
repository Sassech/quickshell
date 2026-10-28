pragma ComponentBehavior: Bound
import QtQuick
import "../../Components"

// CcNightLightPanel
// Night light on/off plus the hyprsunset color temperature (slider and presets).
Rectangle {
    id: root
    implicitWidth: 320
    implicitHeight: nlCol.implicitHeight + 32
    radius: 14
    color: Theme.cardBg3

    Rectangle {
        anchors.fill: parent; radius: parent.radius; color: "transparent"
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.2); border.width: 1
    }

    required property bool   on
    required property bool   busy
    required property string error
    required property int    temperature
    required property int    minTemperature
    required property int    maxTemperature

    signal closeRequested()
    signal toggle()
    signal setTemperature(int k)

    readonly property var presets: [
        { name: "Warm",   k: 3000 },
        { name: "Medium", k: 4000 },
        { name: "Soft",   k: 5000 }
    ]

    Column {
        id: nlCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 10

        Item {
            width: parent.width; height: 28
            Text {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: "Night light"
                font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
            }
            Rectangle {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 26; height: 26; radius: 7
                color: nlCloseMA.containsMouse ? Theme.surface3 : Theme.surface2
                Behavior on color { ColorAnimation { duration: 100 } }
                Text { anchors.centerIn: parent; text: "󰅖"; font.pixelSize: 11; color: Theme.muted2 }
                MouseArea {
                    id: nlCloseMA; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }

        // On/off row
        Rectangle {
            width: parent.width; height: 44; radius: 8
            color: toggleMA.containsMouse ? Theme.surface3
                 : (root.on ? Theme.accentSurface : Theme.surface2)
            Behavior on color { ColorAnimation { duration: 80 } }

            Column {
                anchors { left: parent.left; right: sw.left; leftMargin: 10; rightMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text {
                    text: root.on ? "On" : "Off"
                    font.pixelSize: 11; font.weight: Font.DemiBold
                    color: root.on ? Theme.accent : Theme.text
                }
                Text {
                    width: parent.width
                    text: root.busy ? "Switching…" : "Warmer colors to ease eye strain"
                    font.pixelSize: 9; color: Theme.muted2
                    elide: Text.ElideRight
                }
            }
            Rectangle {
                id: sw
                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                width: 32; height: 18; radius: 9
                color: root.on ? Theme.accent : Theme.surface3
                Behavior on color { ColorAnimation { duration: 100 } }
                Rectangle {
                    width: 14; height: 14; radius: 7
                    anchors.verticalCenter: parent.verticalCenter
                    x: root.on ? parent.width - width - 2 : 2
                    color: Theme.text
                    Behavior on x { NumberAnimation { duration: 100 } }
                }
            }
            MouseArea {
                id: toggleMA; anchors.fill: parent; hoverEnabled: true
                enabled: !root.busy
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggle()
            }
        }

        Text {
            text: "Temperature"
            font.pixelSize: 10; color: Theme.muted1
        }

        // Reversed so the fill grows with warmth (right = warmest). Changes made while off apply on the next start.
        CcSlider {
            value:     root.maxTemperature + root.minTemperature - root.temperature
            minValue:  root.minTemperature
            maxValue:  root.maxTemperature
            icon:      "󰖔"
            iconColor: root.on ? Theme.accent : Theme.muted2
            muted:     !root.on
            label:     root.temperature + "K"
            onSetValue: v => root.setTemperature(root.maxTemperature + root.minTemperature - v)
        }

        Row {
            width: parent.width
            spacing: 6
            Repeater {
                model: root.presets
                Rectangle {
                    id: presetBtn
                    required property var modelData
                    readonly property bool selected: root.temperature === modelData.k
                    width: (parent.width - 12) / 3; height: 36; radius: 8
                    color: presetMA.containsMouse ? Theme.surface3
                         : (selected ? Theme.accentSurface : Theme.surface2)
                    Behavior on color { ColorAnimation { duration: 80 } }
                    Column {
                        anchors.centerIn: parent
                        spacing: 1
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: presetBtn.modelData.name
                            font.pixelSize: 10; font.weight: Font.DemiBold
                            color: presetBtn.selected ? Theme.accent : Theme.text
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: presetBtn.modelData.k + "K"
                            font.pixelSize: 8; color: Theme.muted2
                        }
                    }
                    MouseArea {
                        id: presetMA; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.setTemperature(presetBtn.modelData.k)
                    }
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
