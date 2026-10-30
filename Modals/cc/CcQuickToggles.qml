pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.UPower
import "../../Components"

// Controles rápidos (grid 2×4 + Night light a ancho completo)
Column {
    id: root
    spacing: 0

    // Panel state
    required property string activePanel

    required property var    btAdapter
    required property bool   btPowered
    required property int    btConnectedCount
    required property string btFirstConnectedName

    required property bool   batAvailable
    required property real   batPct
    required property bool   batCharging
    required property bool   batFull
    required property real   batTimeFull
    required property real   batTimeEmpty

    required property var    defaultSink

    required property string langLayout
    required property string langLocale

    required property string animPresetName
    required property bool   gameModeOn
    required property bool   gameModeBusy
    required property string gameModeError
    required property bool   nightLightOn
    required property int    nightLightTemperature
    required property string nightLightError

    // Power helpers (functions passed as property var)
    required property var    powerLabelFn
    required property var    powerIconFn
    required property var    fmtTimeFn

    signal openWifi()
    signal openBluetooth()
    signal openPower()
    signal openAudio()
    signal openBattery()
    signal openLanguage()
    signal openAnimations()
    signal toggleGameMode()
    signal openNightLight()

    // Leading spacer + separator
    Item { width: parent.width; height: 10 }
    Rectangle { width: parent.width; height: 1; color: Theme.surface2 }
    Item { width: parent.width; height: 8 }

    // Grid 2×4
    Grid {
        width: parent.width
        columns: 2
        rowSpacing: 6
        columnSpacing: 6

        CcToggleCard {
            active: SysData.netConnected || root.activePanel === "wifi"
            icon: {
                if (SysData.netConnectionType === "ethernet") return "󰈀"
                if (!SysData.netRadioOn)      return "󰤮"
                if (!SysData.netConnected)    return "󰤭"
                if (SysData.netSignal >= 80)  return "󰤨"
                if (SysData.netSignal >= 60)  return "󰤥"
                if (SysData.netSignal >= 40)  return "󰤢"
                return "󰤟"
            }
            iconColor: SysData.netConnected ? Theme.accent : Theme.muted2
            title: "WiFi"
            subtitle: {
                if (SysData.netConnectionType === "ethernet") return "Ethernet"
                if (!SysData.netRadioOn)      return "Radio off"
                if (!SysData.netConnected)    return "Disconnected"
                return (SysData.netSsid || "Connected") + " · " + SysData.netSignal + "%"
            }
            subtitleColor: SysData.netConnected ? Theme.muted1 : Theme.muted2
            onClicked: () => root.openWifi()
        }

        CcToggleCard {
            active: (root.btConnectedCount > 0 && root.btPowered) || root.activePanel === "bluetooth"
            icon: root.btConnectedCount > 0 ? "󰂱"
                : (root.btPowered ? "󰂯" : "󰂲")
            iconColor: root.btConnectedCount > 0 ? Theme.accent
                 : (root.btPowered ? Theme.muted1 : Theme.muted2)
            title: "Bluetooth"
            subtitle: {
                if (!root.btAdapter)               return "Not available"
                if (!root.btPowered)               return "Disabled"
                if (root.btConnectedCount > 0)     return root.btFirstConnectedName
                return "No connections"
            }
            subtitleColor: root.btConnectedCount > 0 ? Theme.muted1 : Theme.muted2
            onClicked: () => root.openBluetooth()
        }

        CcToggleCard {
            active: root.activePanel === "power"
            icon: SysData.powerProfilesAvailable ? root.powerIconFn(PowerProfiles.profile) : "󰈐"
            iconColor: {
                if (!SysData.powerProfilesAvailable) return Theme.muted1
                if (PowerProfiles.profile === PowerProfile.Performance) return Theme.error
                if (PowerProfiles.profile === PowerProfile.PowerSaver)  return Theme.blue
                return Theme.accent
            }
            title: "Power & Fans"
            subtitle: {
                var parts = []
                if (SysData.powerProfilesAvailable) parts.push(root.powerLabelFn(PowerProfiles.profile))
                if (SysData.fanAvailable && SysData.fan1Rpm > 0) parts.push(SysData.fan1Rpm + " rpm")
                return parts.length > 0 ? parts.join(" · ") : "No power profiles"
            }
            onClicked: () => root.openPower()
        }

        CcToggleCard {
            active: root.activePanel === "audio"
            icon: "󰕾"
            title: "Audio"
            subtitle: {
                var sink = root.defaultSink
                if (!sink) return "No output"
                return AudioSettings.deviceName(sink)
            }
            onClicked: () => root.openAudio()
        }

        CcToggleCard {
            active: root.activePanel === "battery"
            icon: {
                if (!root.batAvailable) return "󰂑"
                if (root.batFull)        return "󰁹"
                if (root.batCharging)    return "󰂄"
                var p = root.batPct
                if (p > 80) return "󰁹"
                if (p > 60) return "󰂁"
                if (p > 40) return "󰁿"
                if (p > 20) return "󰁽"
                return "󰂃"
            }
            iconColor: {
                if (!root.batAvailable)                   return Theme.muted2
                if (root.batCharging || root.batFull)     return Theme.success
                if (root.batPct > 50)                     return Theme.accent
                if (root.batPct > 20)                     return Theme.yellow
                return Theme.error
            }
            title: "Battery"
            subtitle: {
                if (!root.batAvailable) return "Not available"
                var pct = Math.round(root.batPct) + "%"
                if (root.batFull)     return "Full"
                if (root.batCharging) {
                    var tf = root.fmtTimeFn(root.batTimeFull)
                    return pct + " · Charging" + (tf ? " · " + tf : "")
                }
                var te = root.fmtTimeFn(root.batTimeEmpty)
                return pct + (te ? " · " + te : "")
            }
            subtitleColor: root.batPct <= 20 && !root.batCharging ? Theme.error : Theme.muted1
            onClicked: () => root.openBattery()
        }

        CcToggleCard {
            active: root.activePanel === "language"
            icon: "󰌌"
            title: "Language"
            subtitle: root.langLayout !== "—" ? root.langLayout + " · " + root.langLocale : "Loading…"
            onClicked: () => root.openLanguage()
        }

        CcToggleCard {
            active: root.activePanel === "animations"
            icon: "󰝤"
            title: "Animations"
            subtitle: root.animPresetName
            onClicked: () => root.openAnimations()
        }

        // Direct toggle (no panel): game/battery mode, scripts/gamemode.sh.
        CcToggleCard {
            active: root.gameModeOn
            icon: "󰊴"
            iconColor: root.gameModeOn ? Theme.accent : Theme.muted2
            title: "Game mode"
            subtitle: {
                if (root.gameModeError) return root.gameModeError
                if (root.gameModeBusy)  return "Switching…"
                return root.gameModeOn ? "On · no effects" : "Off"
            }
            subtitleColor: root.gameModeError ? Theme.error : Theme.muted1
            onClicked: () => root.toggleGameMode()
        }
    }

    Item { width: parent.width; height: 6 }

    // Odd card out, outside the Grid: a full-width item there would widen its whole column.
    CcToggleCard {
        width: parent.width; height: 52
        active: root.nightLightOn || root.activePanel === "nightlight"
        icon: "󰖔"
        iconColor: root.nightLightOn ? Theme.accent : Theme.muted2
        title: "Night light"
        subtitle: {
            if (root.nightLightError) return root.nightLightError
            return (root.nightLightOn ? "On" : "Off") + " · " + root.nightLightTemperature + "K"
        }
        subtitleColor: root.nightLightError ? Theme.error : Theme.muted1
        onClicked: () => root.openNightLight()
    }
}
