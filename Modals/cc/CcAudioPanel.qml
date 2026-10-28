pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../Components"

Rectangle {
    id: root

    implicitWidth: 320
    implicitHeight: audioDevCol.implicitHeight + 32
    radius: 14
    color: Theme.cardBg3

    Rectangle {
        anchors.fill: parent; radius: parent.radius
        color: "transparent"
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.2)
        border.width: 1
    }

    required property var audioSinks
    required property var audioSources
    required property var appStreams       // PwNodes de streams de reproducción (CcAudioController)

    signal closeRequested()
    signal setDefaultSink(var entry)
    signal setDefaultSource(var entry)
    signal setAppVolume(var node, real v)
    signal toggleAppMute(var node)

    Column {
        id: audioDevCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 8

        Item {
            width: parent.width; height: 28
            Text {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: "Audio Devices"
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

        Item {
            width: parent.width; height: 30
            Column {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 1
                Text {
                    text: "Volume boost"
                    font.pixelSize: 11; color: Theme.text
                }
                Text {
                    text: AudioSettings.boost ? "Up to 150%" : "Capped at 100%"
                    font.pixelSize: 9; color: Theme.muted2
                }
            }
            ToggleSwitch {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                checked: AudioSettings.boost
                onToggled: value => AudioSettings.setBoost(value)
            }
        }

        Text {
            text: "Salidas de audio"
            font.pixelSize: 10; font.weight: Font.DemiBold; color: Theme.muted1
        }

        Column {
            width: parent.width; spacing: 4

            Repeater {
                model: root.audioSinks

                Rectangle {
                    id: sinkRow
                    required property var modelData
                    property bool hov: false
                    width: parent.width; height: 38; radius: 8
                    color: modelData.active
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                        : (hov ? Theme.surface2 : Theme.surface3)
                    border.color: sinkRow.modelData.active ? Theme.accent : "transparent"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 100 } }

                    Rectangle {
                        visible: sinkRow.modelData.active
                        width: 3; height: 18; radius: 2
                        anchors { left: parent.left; leftMargin: 5; verticalCenter: parent.verticalCenter }
                        color: Theme.accent
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
                        spacing: 8
                        Text {
                            text: sinkRow.modelData.icon; font.pixelSize: 14
                            color: sinkRow.modelData.active ? Theme.accent : Theme.muted2
                        }
                        Text {
                            Layout.fillWidth: true
                            text: sinkRow.modelData.label
                            font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                        }
                        Text {
                            visible: sinkRow.modelData.active
                            text: "󰄬"; font.pixelSize: 12; color: Theme.accent
                        }
                    }

                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onEntered: sinkRow.hov = true
                        onExited:  sinkRow.hov = false
                        onClicked: { if (!sinkRow.modelData.active) root.setDefaultSink(sinkRow.modelData) }
                    }
                }
            }

            Text {
                visible: root.audioSinks.length === 0
                text: "No hay salidas disponibles"
                font.pixelSize: 10; color: Theme.muted2
            }
        }

        Text {
            text: "Entradas de audio"
            font.pixelSize: 10; font.weight: Font.DemiBold; color: Theme.muted1
        }

        Column {
            width: parent.width; spacing: 4

            Repeater {
                model: root.audioSources

                Rectangle {
                    id: sourceRow
                    required property var modelData
                    property bool hov: false
                    width: parent.width; height: 38; radius: 8
                    color: modelData.active
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                        : (hov ? Theme.surface2 : Theme.surface3)
                    border.color: sourceRow.modelData.active ? Theme.accent : "transparent"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 100 } }

                    Rectangle {
                        visible: sourceRow.modelData.active
                        width: 3; height: 18; radius: 2
                        anchors { left: parent.left; leftMargin: 5; verticalCenter: parent.verticalCenter }
                        color: Theme.accent
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
                        spacing: 8
                        Text {
                            text: sourceRow.modelData.icon; font.pixelSize: 14
                            color: sourceRow.modelData.active ? Theme.accent : Theme.muted2
                        }
                        Text {
                            Layout.fillWidth: true
                            text: sourceRow.modelData.label
                            font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                        }
                        Text {
                            visible: sourceRow.modelData.active
                            text: "󰄬"; font.pixelSize: 12; color: Theme.accent
                        }
                    }

                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onEntered: sourceRow.hov = true
                        onExited:  sourceRow.hov = false
                        onClicked: { if (!sourceRow.modelData.active) root.setDefaultSource(sourceRow.modelData) }
                    }
                }
            }

            Text {
                visible: root.audioSources.length === 0
                text: "No hay entradas disponibles"
                font.pixelSize: 10; color: Theme.muted2
            }
        }

        Text {
            text: "Aplicaciones"
            font.pixelSize: 10; font.weight: Font.DemiBold; color: Theme.muted1
        }

        // Mezclador por app: hasta 4 filas a la vista, el resto con scroll.
        ListView {
            id: appList
            readonly property int rowHeight: 62
            width: parent.width
            height: Math.min(count, 4) * (rowHeight + spacing) - (count > 0 ? spacing : 0)
            visible: count > 0
            spacing: 4
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.appStreams

            delegate: Rectangle {
                id: appRow
                required property var modelData
                readonly property var props: modelData.properties ?? ({})
                readonly property real volume: modelData.audio?.volume ?? 0
                readonly property bool muted: modelData.audio?.muted ?? false
                readonly property string iconSource: {
                    const name = AudioSettings.appIconName(appRow.props)
                    return name ? Quickshell.iconPath(name, true) : ""
                }
                width: appList.width; height: appList.rowHeight; radius: 8
                color: Theme.surface3

                RowLayout {
                    id: appHeader
                    anchors { left: parent.left; right: parent.right; top: parent.top
                              leftMargin: 10; rightMargin: 10; topMargin: 7 }
                    spacing: 6
                    Item {
                        Layout.preferredWidth: 16; Layout.preferredHeight: 16
                        Image {
                            id: appIcon
                            anchors.fill: parent
                            source: appRow.iconSource
                            sourceSize.width: 16; sourceSize.height: 16
                            visible: status === Image.Ready
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: appIcon.status !== Image.Ready
                            text: "󰎆"; font.pixelSize: 12; color: Theme.muted2
                        }
                    }
                    Text {
                        text: AudioSettings.appName(appRow.props, appRow.modelData.name)
                        font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.text
                        elide: Text.ElideRight
                        Layout.maximumWidth: appHeader.width * 0.5
                    }
                    Text {
                        Layout.fillWidth: true
                        text: AudioSettings.appDetail(appRow.props)
                        font.pixelSize: 9; color: Theme.muted2
                        elide: Text.ElideRight
                    }
                }

                CcSlider {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                              leftMargin: 6; rightMargin: 10; bottomMargin: 0 }
                    value:      appRow.volume
                    maxValue:   AudioSettings.maxVolume
                    icon:       IconHelpers.volIcon(appRow.volume, appRow.muted)
                    iconColor:  appRow.muted ? Theme.muted2 : Theme.accent
                    iconButton: true
                    muted:      appRow.muted
                    label:      appRow.muted ? "Muted" : Math.round(appRow.volume * 100) + "%"
                    onSetValue:    v => root.setAppVolume(appRow.modelData, v)
                    onIconClicked: root.toggleAppMute(appRow.modelData)
                }
            }
        }

        Text {
            visible: root.appStreams.length === 0
            text: "Ninguna app está reproduciendo audio"
            font.pixelSize: 10; color: Theme.muted2
        }
    }
}
