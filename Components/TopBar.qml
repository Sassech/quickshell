// qmllint disable uncreatable-type
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../Widgets"

PanelWindow {
    id: root
    
    signal weatherClicked(var screen)
    signal clipboardClicked(var screen)
    signal clockClicked(var screen)
    signal sysstatsClicked(var screen)
    signal controlCenterClicked(var screen)

    function updateClipboardCount(n) { clipboardWidget.updateCount(n) }
    
    // Aliases al WeatherProvider (instance lives in Weather widget) Weather widget already has its own
    // WeatherProvider; no duplicate here. TopBar only needs to relay clicks to the modal.
    
    anchors {
        top: true
        left: true
        right: true
    }
    // Barra transparente con islas (BarIsland) al estilo HyDE.
    implicitHeight: 34
    color: "transparent"
    
    Item {
        anchors.fill: parent
        anchors.leftMargin: Theme.spacingSmall
        anchors.rightMargin: Theme.spacingSmall
        
        Row {
            id: leftSection
            anchors {
                left: parent.left
                verticalCenter: parent.verticalCenter
            }
            spacing: Theme.spacingSmall
            
            BarIsland {
                Repeater {
                    model: Hyprland.workspaces.values
                    
                    WorkspaceButton {
                        required property var modelData
                        workspace: modelData
                    }
                }
            }
            BarIsland {
                padding: Theme.spacing
                MediaPlayer {}
            }
        }
        
        BarIsland {
            id: centerSection
            anchors.centerIn: parent
            padding: Theme.spacing

            SystemTrayWidget {
                iconSize: 18
                spacing: 4
                panelWindow: root
            }
            
            ClipboardWidget {
                id: clipboardWidget
                onClicked: root.clipboardClicked(root.screen)
            }
            IdleInhibitor { barWindow: root }
            RecordingIndicator {}

            Weather {
                id: weatherWidget
                onClicked: root.weatherClicked(root.screen)
            }

            Clock {
                id: clockWidget
                onClicked: root.clockClicked(root.screen)
            }
        }
        
        Row {
            id: rightSection
            anchors {
                right: parent.right
                verticalCenter: parent.verticalCenter
            }
            spacing: Theme.spacingSmall

            BarIsland {
                CpuWidget {
                    onClicked: root.sysstatsClicked(root.screen)
                }
                RamWidget {
                    onClicked: root.sysstatsClicked(root.screen)
                }
                GpuWidget {
                    onClicked: root.sysstatsClicked(root.screen)
                }
                DiskWidget {
                    onClicked: root.sysstatsClicked(root.screen)
                }
            }
            BarIsland {
                BatteryWidget {}
                DndButton {}
                ControlCenterButton {
                    onClicked: root.controlCenterClicked(root.screen)
                }
            }
        }
    }
}
