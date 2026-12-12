// Controlador WiFi — estado, funciones, procesos, Connections, Instantiator
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import Quickshell.Networking
import "../../Components"
import "../../Components/net-info.js" as NetInfo

QtObject {
    id: root

    // Estado del dispositivo WiFi
    property var    _nmWifiDev: null

    function _findWifiDev() {
        var devs = Networking.devices.values
        for (var i = 0; i < devs.length; i++) {
            if (devs[i].type === DeviceType.Wifi) return devs[i]
        }
        return null
    }

    property var    _nmEthDev: null

    // Prefer the wired device with an active connection (the previous shell
    // pipeline matched ":ethernet:connected"); fall back to the first one.
    function _findWiredDev() {
        var devs = Networking.devices.values
        var first = null
        for (var i = 0; i < devs.length; i++) {
            if (devs[i].type !== DeviceType.Wired) continue
            if (devs[i].connected) return devs[i]
            if (first === null) first = devs[i]
        }
        return first
    }

    Component.onCompleted: {
        root._nmWifiDev = root._findWifiDev()
        root._nmEthDev  = root._findWiredDev()
    }

    property var _nmDevConnections: Connections {
        target: Networking.devices
        function onValuesChanged() {
            root._nmWifiDev = root._findWifiDev()
            root._nmEthDev  = root._findWiredDev()
        }
    }

    property bool   _wifiRadioOn:    Networking.wifiEnabled
    property bool   _wifiScanning:   _nmWifiDev ? _nmWifiDev.scannerEnabled : false
    property bool   _wifiWorking:    false
    property string _wifiStatusMsg:  ""
    property int    _wifiSelectedIdx: -1
    property var    _wifiPasswordByIndex: ({})
    property var    _wifiTargetNet:  null

    // Red conectada (reactiva)
    property var    _wifiConnectedNet: {
        var dev = root._nmWifiDev
        if (!dev) return null
        var nets = dev.networks.values
        for (var i = 0; i < nets.length; i++) {
            if (nets[i].connected) return nets[i]
        }
        return null
    }
    property string _wifiConnectedSsid: _wifiConnectedNet ? _wifiConnectedNet.name : ""

    // IP/Gateway/DNS (vía nmcli)
    property string _wifiIp:      ""
    property string _wifiGateway: ""
    property string _wifiDns:     ""

    // Estado Ethernet: enlace por API nativa, IP vía nmcli
    property bool   _ethConnected: _nmEthDev !== null && _nmEthDev.connected
    property string _ethIp:        ""
    property string _ethSpeed:     _ethConnected && _nmEthDev.linkSpeed > 0
                                   ? NetInfo.formatLinkSpeed(_nmEthDev.linkSpeed) : ""

    // Password fetch shared state
    property string _wifiPwFetchResult:    ""
    property int    wifiPwFetchResultIdx: -2
    property int    _wifiPwFetchIdx:       -1

    // Señal para notificar password fetched al panel overlay
    signal wifiPasswordFetched(int idx, string pw)

    // Funciones WiFi
    function _wifiIsNormalDisconnectReason(reason) {
        // qmllint disable unqualified
        return reason === NMConnectionStateReason.None
            || reason === NMConnectionStateReason.UserDisconnected
            || reason === NMConnectionStateReason.DeviceDisconnected
        // qmllint enable unqualified
    }

    function wifiSignalIcon(strength) {
        if (strength >= 0.80) return "󰤨"
        if (strength >= 0.60) return "󰤥"
        if (strength >= 0.40) return "󰤢"
        return "󰤟"
    }

    function wifiSecurityLabel(sec) {
        if (sec === WifiSecurityType.Open || sec === WifiSecurityType.Owe) return "Open"
        if (sec === WifiSecurityType.Wpa3SuiteB192 || sec === WifiSecurityType.Sae) return "WPA3"
        if (sec === WifiSecurityType.Wpa2Psk || sec === WifiSecurityType.Wpa2Eap) return "WPA2"
        if (sec === WifiSecurityType.WpaPsk || sec === WifiSecurityType.WpaEap) return "WPA"
        if (sec === WifiSecurityType.StaticWep || sec === WifiSecurityType.DynamicWep) return "WEP"
        return ""
    }

    function wifiIsOpen(sec) {
        return sec === WifiSecurityType.Open || sec === WifiSecurityType.Owe
    }

    // connectWithPsk only accepts these (see Quickshell docs); WEP, WPA-EAP and
    // SuiteB192 keep the wifi.sh fallback.
    function wifiUsesPsk(sec) {
        return sec === WifiSecurityType.WpaPsk
            || sec === WifiSecurityType.Wpa2Psk
            || sec === WifiSecurityType.Sae
    }

    function wifiFailMessage(reason) {
        // qmllint disable unqualified
        if (reason === ConnectionFailReason.NoSecrets) return "Contraseña incorrecta"
        if (reason === ConnectionFailReason.WifiAuthTimeout) return "Tiempo de espera agotado"
        if (reason === ConnectionFailReason.WifiNetworkLost) return "Red no encontrada"
        if (reason === ConnectionFailReason.WifiClientFailed) return "Fallo del cliente WiFi"
        // qmllint enable unqualified
        return "Error al conectar"
    }

    function _findWifiNetwork(ssid) {
        var dev = root._nmWifiDev
        if (!dev) return null
        var nets = dev.networks.values
        for (var i = 0; i < nets.length; i++) {
            if (nets[i].name === ssid) return nets[i]
        }
        return null
    }

    function wifiToggleRadio() {
        Networking.wifiEnabled = !Networking.wifiEnabled
    }

    function wifiRescan() {
        var dev = root._nmWifiDev
        if (!dev) return
        dev.scannerEnabled = true
        wScanStopTimer.restart()
    }

    function wifiConnectKnown(net) {
        root._wifiWorking   = true
        root._wifiTargetNet = net
        root._wifiStatusMsg = ""
        net.connect()
        wConnectGuard.restart()
    }

    function wifiConnectNew(ssid, password) {
        root._wifiStatusMsg = ""
        var net = root._findWifiNetwork(ssid)
        // Open/OWE and WPA-PSK/SAE have native APIs. Hidden networks (not in the
        // scan list), WEP and enterprise keep wifi.sh, which picks the key-mgmt.
        if (net && root.wifiIsOpen(net.security)) {
            root.wifiConnectKnown(net)
            return
        }
        if (net && root.wifiUsesPsk(net.security)) {
            root._wifiWorking   = true
            root._wifiTargetNet = net
            // The PSK never travels through a process or argv.
            net.connectWithPsk(password)
            wConnectGuard.restart()
            return
        }
        // Fallback: the password goes through stdin, never argv.
        root._wifiWorking = true
        wConnectProc._pendingPassword = password
        wConnectProc.command = ["bash", Paths.scripts + "/wifi.sh", "connect", ssid]
        wConnectProc.stdinEnabled = true
        wConnectProc.running = true
    }

    function wifiDisconnect(net) {
        if (!net) return
        root._wifiWorking   = true
        root._wifiTargetNet = null
        root._wifiStatusMsg = ""
        net.disconnect()
    }

    function wifiForget(net) {
        if (!net) return
        net.forget()
        root._wifiStatusMsg = "✓ Red olvidada"
    }

    function wifiFetchPasswordFor(ssid, idx) {
        root._wifiPwFetchIdx       = idx
        root._wifiPwFetchResult    = ""
        root.wifiPwFetchResultIdx = -2
        wSharedPwFetchProc._buf    = ""
        wSharedPwFetchProc.command = ["bash", Paths.scripts + "/wifi.sh", "psk", ssid]
        wSharedPwFetchProc.running = true
    }

    function wifiCopyPassword(ssid) {
        wMenuCopyProc.command = ["bash", Paths.scripts + "/wifi.sh", "copy", ssid]
        wMenuCopyProc.running = true
    }

    function openPanel() {
        root._wifiStatusMsg       = ""
        root._wifiSelectedIdx     = -1
        root._wifiPasswordByIndex = ({})
        root._refreshEthInfo()
        root._refreshWifiInfo()
        if (root._nmWifiDev && root._wifiRadioOn)
            root._nmWifiDev.scannerEnabled = true
    }

    function _refreshWifiInfo() {
        var dev = root._nmWifiDev
        root._wifiIp      = ""
        root._wifiGateway = ""
        root._wifiDns     = ""
        if (!dev || !root._wifiConnectedNet || wWifiInfoProc.running) return
        wWifiInfoProc.command = ["nmcli", "-t", "-e", "no",
            "-f", "IP4.ADDRESS,IP4.GATEWAY,IP4.DNS", "dev", "show", dev.name]
        wWifiInfoProc.running = true
    }

    function _refreshWifiDns() {
        var dev = root._nmWifiDev
        if (!dev || wResolveProc.running) return
        wResolveProc._iface = dev.name
        wResolveProc.command = ["resolvectl", "dns", dev.name]
        wResolveProc.running = true
    }

    function _refreshEthInfo() {
        var dev = root._nmEthDev
        root._ethIp = ""
        if (!dev || !dev.connected || wEthInfoProc.running) return
        wEthInfoProc.command = ["nmcli", "-t", "-e", "no",
            "-f", "IP4.ADDRESS", "dev", "show", dev.name]
        wEthInfoProc.running = true
    }

    // Connections: cambios en Networking
    property var _networkingConn: Connections {
        target: Networking
        function onWifiEnabledChanged() {
            root._wifiWorking = false
            if (Networking.wifiEnabled && root._nmWifiDev)
                root._nmWifiDev.scannerEnabled = true
        }
    }

    // Instantiator: observar cambios en cada red WiFi
    property var _wifiNetworkInstantiator: Instantiator {
        model: root._nmWifiDev ? root._nmWifiDev.networks : null
        delegate: Connections {
            required property var modelData
            target: modelData
            function onConnectedChanged() {
                if (modelData.connected) {
                    wConnectGuard.stop()
                    root._wifiWorking         = false
                    root._wifiTargetNet       = null
                    root._wifiStatusMsg       = "✓ Conectado"
                    root._wifiSelectedIdx     = -1
                    root._wifiPasswordByIndex = ({})
                    root._refreshWifiInfo()
                } else if (root._wifiWorking && root._wifiTargetNet === null) {
                    root._wifiWorking   = false
                    root._wifiStatusMsg = "✓ Desconectado"
                }
            }
            function onStateChanged() {
                if (!modelData.connected
                        && !modelData.stateChanging
                        && modelData === root._wifiTargetNet
                        && !root._wifiIsNormalDisconnectReason(modelData.nmReason)
                        && root._wifiWorking) {
                    wConnectGuard.stop()
                    root._wifiWorking = false
                    if (root._wifiStatusMsg === "")
                        root._wifiStatusMsg = "✗ Error al conectar"
                    // Keep _wifiTargetNet so a late connectionFailed(reason) can
                    // replace this generic text with the specific cause.
                }
            }
            function onConnectionFailed(reason) {
                if (modelData !== root._wifiTargetNet) return
                wConnectGuard.stop()
                root._wifiWorking   = false
                root._wifiTargetNet = null
                root._wifiStatusMsg = "✗ " + root.wifiFailMessage(reason)
            }
        }
    }

    // Timer: auto-stop scanner después de 15 s
    property var _wScanStopTimer: Timer {
        id: wScanStopTimer
        interval: 15000
        onTriggered: {
            if (root._nmWifiDev) root._nmWifiDev.scannerEnabled = false
        }
    }

    // Timer: a native connect has no process exit; release a stuck busy state
    // if the backend never reports connected or a failure.
    property var _wConnectGuard: Timer {
        id: wConnectGuard
        interval: 30000
        onTriggered: {
            if (!root._wifiWorking) return
            root._wifiWorking   = false
            root._wifiTargetNet = null
            root._wifiStatusMsg = "✗ Tiempo de espera agotado"
        }
    }

    // Proceso: IP Ethernet (nmcli). Link state and speed come from WiredDevice.
    property var _wEthInfoProc: Process {
        id: wEthInfoProc
        command: ["nmcli", "-t", "-e", "no", "-f", "IP4.ADDRESS", "dev", "show", ""]
        stdout: StdioCollector {
            id: wEthInfoOut
            onStreamFinished: root._ethIp = NetInfo.parseDevShow(wEthInfoOut.text).ip
        }
    }

    // Proceso: conectar red nueva con password (nmcli)
    property var _wConnectProc: Process {
        id: wConnectProc
        property string _buf: ""
        property string _pendingPassword: ""
        command: ["bash", "-c", ""]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => wConnectProc._buf += d + "\n" }
        onStarted: {
            wConnectProc.write(wConnectProc._pendingPassword + "\n")
            wConnectProc._pendingPassword = ""
            wConnectProc.stdinEnabled = false
        }
        // qmllint disable signal-handler-parameters
        onExited: function(exitCode) {
            var output = wConnectProc._buf.trim()
            wConnectProc._buf = ""
            root._wifiWorking = false
            if (exitCode === 0) {
                root._wifiStatusMsg       = "✓ Conectado"
                root._wifiSelectedIdx     = -1
                root._wifiPasswordByIndex = ({})
                root._refreshWifiInfo()
            } else {
                var errLines = output.split("\n")
                var errMsg   = errLines.filter(l => l && !l.startsWith("DEBUG:"))[0] || "Error de conexión"
                root._wifiStatusMsg = "✗ " + errMsg.substring(0, 40)
            }
        }
        // qmllint enable signal-handler-parameters
    }

    // Proceso: IP/Gateway/DNS para WiFi conectado (una sola llamada nmcli).
    // Con systemd-resolved IP4.DNS viene vacío; cae a resolvectl.
    property var _wWifiInfoProc: Process {
        id: wWifiInfoProc
        command: ["nmcli", "-t", "-e", "no",
            "-f", "IP4.ADDRESS,IP4.GATEWAY,IP4.DNS", "dev", "show", ""]
        stdout: StdioCollector {
            id: wWifiInfoOut
            onStreamFinished: {
                var info = NetInfo.parseDevShow(wWifiInfoOut.text)
                root._wifiIp      = info.ip
                root._wifiGateway = info.gateway
                if (info.dns.length > 0)
                    root._wifiDns = info.dns.join(", ")
                else
                    root._refreshWifiDns()
            }
        }
    }

    // Proceso: servidores DNS por enlace (systemd-resolved), fallback de nmcli.
    property var _wResolveProc: Process {
        id: wResolveProc
        property string _iface: ""
        command: ["resolvectl", "dns", ""]
        stdout: StdioCollector {
            id: wResolveOut
            onStreamFinished: {
                root._wifiDns = NetInfo.parseResolvectlDns(
                    wResolveOut.text, wResolveProc._iface).join(", ")
            }
        }
    }

    // Proceso: revelar PSK guardada (nmcli -s)
    property var _wSharedPwFetchProc: Process {
        id: wSharedPwFetchProc
        property string _buf: ""
        command: ["bash", "-c", ""]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => wSharedPwFetchProc._buf += d }
        // qmllint disable signal-handler-parameters
        onExited: {
            var pw = wSharedPwFetchProc._buf.trim()
            wSharedPwFetchProc._buf = ""
            root.wifiPasswordFetched(root._wifiPwFetchIdx, pw)
        }
        // qmllint enable signal-handler-parameters
    }

    // Proceso: copiar password al portapapeles (wifi.sh lo pasa a wl-copy por pipe)
    property var _wMenuCopyProc: Process {
        id: wMenuCopyProc
        property string _buf: ""
        command: ["bash", "-c", ""]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => wMenuCopyProc._buf += d }
        // qmllint disable signal-handler-parameters
        onExited: (ec) => {
            var msg = wMenuCopyProc._buf.trim()
            wMenuCopyProc._buf = ""
            root._wifiStatusMsg = ec === 0 ? "✓ Contraseña copiada" : "✗ " + (msg || "No se encontró la contraseña")
        }
        // qmllint enable signal-handler-parameters
    }
}
