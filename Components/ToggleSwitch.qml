import QtQuick

// Pill on/off switch, hand-rolled (no QtQuick.Controls dependency); emits
// toggled(newValue) and leaves `checked` to the owner.
Item {
    id: sw

    signal toggled(bool value)

    property bool checked: false

    width:  40
    height: 22
    opacity: sw.enabled ? 1.0 : 0.4

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: sw.checked ? Theme.accent : Theme.surface3
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Rectangle {
        id: knob
        width:  18
        height: 18
        radius: 9
        color:  Theme.text
        anchors.verticalCenter: parent.verticalCenter
        x: sw.checked ? parent.width - width - 2 : 2
        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: sw.toggled(!sw.checked)
    }
}
