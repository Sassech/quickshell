//@ pragma UseQApplication
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Notifications
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import "Components"
import "Modals"
import "Modals/overlays"

ShellRoot {
    id: root

    // Discovery independiente: stages sin dependencia corren en paralelo desde arranque.
    // Solo stage 2 depende de stage 1 (necesita SysData._hwmonCpu). Sin gate global:
    // cada poller de SysData arranca por dato propio (ver odd/tasks/discovery-independiente.md).

    // Stage 1 — hwmon names → SysData._hwmonAwcc/_hwmonCpu
    Process {
        id: hwmonDiscovery
        running: true
        command: ["sh", "-c", "for d in /sys/class/hwmon/hwmon*/; do [ -r \"${d}name\" ] && printf '%s:%s\\n' \"$(cat ${d}name)\" \"$d\"; done"]
        stdout: StdioCollector {
            onStreamFinished: SysData.parseHwmonDiscovery(text)
        }
        // qmllint disable signal-handler-parameters
        onExited: {
            if (SysData._hwmonCpu.length > 0 && !coreTempDiscovery.running) {
                coreTempDiscovery.running = true
            }
        }
        // qmllint enable signal-handler-parameters
    }

    // Stage 2 — per-core temp label→path map → SysData._coreTempPaths (skipped if no CPU hwmon)
    Process {
        id: coreTempDiscovery
        running: false
        command: ["sh", "-c", "for f in " + SysData._hwmonCpu + "temp*_label; do printf '%s:%s\\n' \"$(cat $f)\" \"${f%_label}_input\"; done"]
        stdout: StdioCollector {
            onStreamFinished: SysData.parseCoreTempDiscovery(text)
        }
    }

    // Stage 3 — root block device → SysData._rootDevice NOTE: sed en 2 pasos (no 1): evita double-strip
    // nvme0n1p6→nvme0n; pN y dígito sueltos son excluyentes (NVMe nvme0n1pX, SATA sdaX/vdaX, MMC mmcblkXpY).
    Process {
        id: rootDeviceDiscovery
        running: true
        command: ["sh", "-c", "df --output=source / | tail -1 | sed -E 's|^/dev/||' | sed -E 's/p[0-9]+$//; t; s/[0-9]+$//'"]
        stdout: StdioCollector {
            onStreamFinished: {
                SysData._rootDevice = text.trim()
                if (SysData._rootDevice) rootDiskDiscovery.running = true
            }
        }
    }

    // Stage 3b — model/firmware/temp sensor of the root disk → SysData.parseDiskDiscovery (Hw.parseDisk).
    // Line: "<dev>|<model>|<firmware_rev or rev>|<temp1_input under device/hwmon* or device/hwmon/hwmon*>".
    Process {
        id: rootDiskDiscovery
        command: ["sh", "-c", "d=/sys/block/$1/device; f=$(cat \"$d/firmware_rev\" 2>/dev/null || cat \"$d/rev\" 2>/dev/null); t=''; for h in \"$d\"/hwmon*/ \"$d\"/hwmon/hwmon*/; do [ -r \"${h}temp1_input\" ] && t=\"${h}temp1_input\" && break; done; printf '%s|%s|%s|%s\\n' \"$1\" \"$(cat \"$d/model\" 2>/dev/null)\" \"$f\" \"$t\"", "sh", SysData._rootDevice]
        stdout: StdioCollector {
            onStreamFinished: SysData.parseDiskDiscovery(text)
        }
    }

    // Stage 4 — CPU model + core count → SysData.cpuModel/cpuNcores
    Process {
        id: cpuInfoDiscovery
        running: true
        command: ["sh", "-c", "grep -m1 '^model name' /proc/cpuinfo; grep -c '^processor' /proc/cpuinfo"]
        stdout: StdioCollector {
            onStreamFinished: SysData.parseCpuInfo(text)
        }
    }

    // Stage 4b — battery by type (never BAT0 by name) → SysData._batPath/_batSource.
    // Line per supply: "<dir>|<type>|<power_now>|<current_now>|<voltage_now>" (1 = file exists).
    Process {
        id: batteryDiscovery
        running: true
        command: ["sh", "-c", "for d in /sys/class/power_supply/*/; do t=$(cat \"${d}type\" 2>/dev/null); e() { [ -r \"$d$1\" ] && echo 1 || echo 0; }; printf '%s|%s|%s|%s|%s\\n' \"$d\" \"$t\" $(e power_now) $(e current_now) $(e voltage_now); done"]
        stdout: StdioCollector {
            onStreamFinished: SysData.parseBatteryDiscovery(text)
        }
    }

    // Stage 4c — fan source (any hwmon with fanN_input, one per machine) → SysData._fanPath.
    // Line per hwmon: "<name>|<dir>|<indices with fanN_input>|<indices with fanN_max>".
    Process {
        id: fanDiscovery
        running: true
        command: ["sh", "-c", "for d in /sys/class/hwmon/hwmon*/; do [ -r \"${d}name\" ] || continue; i=''; m=''; for f in \"$d\"fan*_input; do [ -r \"$f\" ] || continue; n=${f##*/fan}; n=${n%_input}; i=\"$i${i:+,}$n\"; [ -r \"${d}fan${n}_max\" ] && m=\"$m${m:+,}$n\"; done; printf '%s|%s|%s|%s\\n' \"$(cat \"${d}name\")\" \"$d\" \"$i\" \"$m\"; done"]
        stdout: StdioCollector {
            onStreamFinished: SysData.parseFanDiscovery(text)
        }
    }

    // Stage 5 — GPU card by vendor + bound driver → SysData.parseGpuDiscovery (Hw.pickGpu).
    // Line per card: "<dir>|<vendor>|<driver>|<boot_vga>|<1 if gpu_busy_percent>".
    Process {
        id: gpuCardDiscovery
        running: true
        command: ["sh", "-c", "for d in /sys/class/drm/card*/; do case \"$d\" in *-*) continue;; esac; [ -r \"${d}device/vendor\" ] || continue; drv=''; [ -e \"${d}device/driver\" ] && drv=$(basename \"$(readlink -f \"${d}device/driver\")\"); b=0; [ -r \"${d}device/gpu_busy_percent\" ] && b=1; printf '%s|%s|%s|%s|%s\\n' \"$d\" \"$(cat \"${d}device/vendor\")\" \"$drv\" \"$(cat \"${d}device/boot_vga\" 2>/dev/null)\" \"$b\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                SysData.parseGpuDiscovery(text)
                if (SysData._gpuCardPath) gpuPowerDiscovery.running = true
            }
        }
    }

    // Stage 5b — hwmon power sensor of the chosen card → SysData._gpuPowerPath (prefer power1_average).
    // Empty on machines whose driver exposes no hwmon power sensor → gpuPowerW stays -1.
    Process {
        id: gpuPowerDiscovery
        command: ["sh", "-c", "for h in \"$1\"device/hwmon/hwmon*/; do if [ -r \"${h}power1_average\" ]; then printf '%s' \"${h}power1_average\"; break; fi; if [ -r \"${h}power1_input\" ]; then printf '%s' \"${h}power1_input\"; break; fi; done", "sh", SysData._gpuCardPath]
        stdout: StdioCollector {
            onStreamFinished: SysData._gpuPowerPath = text.trim()
        }
    }

    // Stage 5c — power-profiles D-Bus service (power-profiles-daemon or tuned-ppd, running or
    // activatable) → SysData.powerProfilesAvailable. Without it PowerProfiles reports a fake "Balanced".
    Process {
        id: powerProfilesDiscovery
        running: true
        command: ["sh", "-c", "busctl --system --no-legend list 2>/dev/null | grep -qE '^(net\\.hadess|org\\.freedesktop\\.UPower)\\.PowerProfiles ' && echo 1"]
        stdout: StdioCollector {
            onStreamFinished: SysData.powerProfilesAvailable = text.trim() === "1"
        }
    }

    // Stage 6 — RAPL: resolve the CPU package energy counter by NAME (package-*, not index),
    // skipping mmio variants (intel-rapl-mmio:0 also reports package-0) → SysData._raplEnergyPath.
    Process {
        id: raplPathDiscovery
        running: true
        command: ["sh", "-c", "for d in /sys/class/powercap/*/; do [ -r \"${d}name\" ] || continue; case \"$d\" in *mmio*) continue;; esac; n=$(cat \"${d}name\" 2>/dev/null); case \"$n\" in package*) printf '%s' \"${d}energy_uj\"; break;; esac; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                SysData._raplEnergyPath = text.trim()
                // Defer: the values process binds its command to _raplEnergyPath; start it
                // after the binding settles (Qt.callLater idiom, see CavaVisualizer.qml).
                if (SysData._raplEnergyPath.length > 0 && !raplValuesDiscovery.running)
                    Qt.callLater(function() { raplValuesDiscovery.running = true })
            }
        }
    }

    // Stage 6b — RAPL values from the resolved path → SysData.parseRaplDiscovery(text).
    // Emits exactly 3 lines: energy_uj, max_energy_range_uj, constraint_0_max_power_uw;
    // an empty line for any missing/unreadable file (energy_uj is mode 400 without the udev rule).
    Process {
        id: raplValuesDiscovery
        running: false
        command: ["sh", "-c", "P=\"" + SysData._raplEnergyPath + "\"; printf '%s\\n' \"$(cat $P 2>/dev/null)\"; printf '%s\\n' \"$(cat ${P%/*}/max_energy_range_uj 2>/dev/null)\"; printf '%s\\n' \"$(cat ${P%/*}/constraint_0_max_power_uw 2>/dev/null)\""]
        stdout: StdioCollector {
            onStreamFinished: SysData.parseRaplDiscovery(text)
        }
    }

    // Stage 6c — RAPL psys (full platform) energy counter by NAME (psys),
    // skipping mmio variants → SysData._psysEnergyPath.
    Process {
        id: psysPathDiscovery
        running: true
        command: ["sh", "-c", "for d in /sys/class/powercap/*/; do [ -r \"${d}name\" ] || continue; case \"$d\" in *mmio*) continue;; esac; n=$(cat \"${d}name\" 2>/dev/null); case \"$n\" in psys) printf '%s' \"${d}energy_uj\"; break;; esac; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                SysData._psysEnergyPath = text.trim()
                // Defer: the values process binds its command to _psysEnergyPath; start it
                // after the binding settles (Qt.callLater idiom).
                if (SysData._psysEnergyPath.length > 0 && !psysValuesDiscovery.running)
                    Qt.callLater(function() { psysValuesDiscovery.running = true })
            }
        }
    }

    // Stage 6d — psys values from the resolved path → SysData.parsePsysDiscovery(text).
    // Emits exactly 2 lines: energy_uj, max_energy_range_uj; an empty line for any
    // missing/unreadable file (energy_uj is mode 400 without the udev rule).
    Process {
        id: psysValuesDiscovery
        running: false
        command: ["sh", "-c", "P=\"" + SysData._psysEnergyPath + "\"; printf '%s\\n' \"$(cat $P 2>/dev/null)\"; printf '%s\\n' \"$(cat ${P%/*}/max_energy_range_uj 2>/dev/null)\""]
        stdout: StdioCollector {
            onStreamFinished: SysData.parsePsysDiscovery(text)
        }
    }

    // Default iface: FileView /proc/net/route, reload en Networking.devices change.
    FileView {
        id: netRouteFile
        path: "/proc/net/route"
        onLoaded: {
            const lines = text().trim().split('\n')
            for (let i = 1; i < lines.length; i++) {
                const fields = lines[i].trim().split(/\s+/)
                if (fields.length > 1 && fields[1] === "00000000") {
                    SysData._netIface = fields[0]
                    break
                }
            }
        }
    }

    Connections {
        target: Networking.devices
        function onValuesChanged() { netRouteFile.reload() }
    }

    // Notif policy
    property var _categoryModes: ({
        media: "silent",
        system: "popup",
        critical: "popup",
        volume: "osd",
        brightness: "osd",
        network: "popup",
        messages: "popup",
        battery: "popup"
    })
    property var _mediaApps: [
        "spotify", "rmpc", "mpd", "music player daemon", "mpv", "vlc",
        "lollypop", "rhythmbox", "clementine", "audacious", "cmus", "amberol"
    ]
    property var _mediaPhrases: [
        "now playing", "reproduciendo", "track changed", "song changed"
    ]
    property var _messageApps: [
        "telegram", "discord", "slack", "signal", "whatsapp", "thunderbird"
    ]
    property var _networkApps: [
        "networkmanager", "nm-applet", "nm-tray", "blueman"
    ]
    property var _networkPhrases: [
        "wifi", "network", "ethernet", "vpn", "bluetooth", "conectado", "desconectado"
    ]

    // Notif popup config
    property int    _notifDismissMs:    4000
    property int    _notifAnimInMs:     200
    property int    _notifAnimOutMs:    200
    property int    _notifMarginTop:    42   // debajo de la barra (34px)
    property int    _notifMarginRight:  25
    property int    _notifWidth:        400
    property string _notifPosition:     "top-right"

    // Battery config
    property int    _batCritical:       20
    property var    _batWarnThresholds: [40, 30]
    property int    _batReset:          45
    property int    _batDebounceMs:     1500

    function getScreenFromMonName(monName) {
        const name = monName.trim()
        for (var i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i].name === name) {
                return Quickshell.screens[i]
            }
        }
        return Quickshell.screens[0]
    }

    function fifoScreenReader(monName, broadcaster) {
        const name = (monName ?? "").trim()
        const targetScreen = name.length > 0
            ? root.getScreenFromMonName(name)
            : root._getFocusedScreen()
        if (typeof broadcaster === "function") {
            broadcaster(targetScreen)
        }
    }

    function _getFocusedScreen() {
        // Nativo: monitor con foco vía Hyprland (reactivo, sin hyprctl).
        try {
            const fm = Hyprland.focusedMonitor
            if (fm) {
                for (var i = 0; i < Quickshell.screens.length; i++) {
                    if (Quickshell.screens[i].name === fm.name)
                        return Quickshell.screens[i]
                }
            }
        } catch (e) {}
        // Fallback: screens sin orden → primero disponible.
        for (var j = 0; j < Quickshell.screens.length; j++) {
            if (Quickshell.screens[j] !== undefined)
                return Quickshell.screens[j]
        }
        return Quickshell.screens[0]
    }

    function _containsAny(text, needles) {
        const value = (text ?? "").toLowerCase()
        for (var i = 0; i < needles.length; i++) {
            const needle = needles[i]
            const idx = value.indexOf(needle)
            if (idx === -1) continue
            const beforeOk = idx === 0 || !(/[a-z0-9]/.test(value.charAt(idx - 1)))
            const afterOk  = idx + needle.length >= value.length || !(/[a-z0-9]/.test(value.charAt(idx + needle.length)))
            if (beforeOk && afterOk) return true
        }
        return false
    }

    function isMediaNotification(notification) {
        const appName = (notification.appName ?? "").toLowerCase()
        const summary = (notification.summary ?? "").toLowerCase()
        const body = (notification.body ?? "").toLowerCase()

        return _containsAny(appName, root._mediaApps)
            || _containsAny(summary, root._mediaPhrases)
            || _containsAny(body, root._mediaPhrases)
    }

    function classifyExternalNotification(notification, urgent) {
        if (urgent) return "critical"

        const appName = (notification.appName ?? "").toLowerCase()
        const summary = (notification.summary ?? "").toLowerCase()
        const body = (notification.body ?? "").toLowerCase()

        if (isMediaNotification(notification)) return "media"
        if (_containsAny(appName, root._messageApps)) return "messages"

        if (_containsAny(appName, root._networkApps)
                || _containsAny(summary, root._networkPhrases)
                || _containsAny(body, root._networkPhrases)) {
            return "network"
        }

        return "system"
    }

    function _sanitizePolicyMode(value, fallback) {
        const mode = (value ?? "").toLowerCase().trim()
        if (mode === "popup" || mode === "osd" || mode === "silent") return mode
        return fallback
    }

    function getCategoryMode(category, fallbackMode) {
        const fallback = _sanitizePolicyMode(fallbackMode, "popup")
        const configured = root._categoryModes[category]
        return _sanitizePolicyMode(configured, fallback)
    }

    function shouldEmitInternal(category, expectedMode, fallbackMode) {
        return getCategoryMode(category, fallbackMode) === expectedMode
    }

    function _normalizeStringArray(values) {
        if (!Array.isArray(values)) return []
        var out = []
        for (var i = 0; i < values.length; i++) {
            const raw = values[i]
            if (raw === null || raw === undefined) continue
            const value = String(raw).toLowerCase().trim()
            if (value.length > 0) out.push(value)
        }
        return out
    }

    function _mergeCategoryModes(modeMap) {
        const next = {
            media: root.getCategoryMode("media", "silent"),
            system: root.getCategoryMode("system", "popup"),
            critical: root.getCategoryMode("critical", "popup"),
            volume: root.getCategoryMode("volume", "osd"),
            brightness: root.getCategoryMode("brightness", "osd"),
            network: root.getCategoryMode("network", "popup"),
            messages: root.getCategoryMode("messages", "popup"),
            battery: root.getCategoryMode("battery", "popup")
        }

        if (!modeMap || typeof modeMap !== "object") {
            root._categoryModes = next
            return
        }

        const keys = ["media", "system", "critical", "volume", "brightness", "network", "messages", "battery"]
        for (var i = 0; i < keys.length; i++) {
            const key = keys[i]
            if (Object.prototype.hasOwnProperty.call(modeMap, key)) {
                next[key] = root._sanitizePolicyMode(modeMap[key], next[key])
            }
        }

        root._categoryModes = next
    }

    // notifications.json FileView reactivo
    FileView {
        id: notifConfigFile
        path: Paths.config + "/notifications.json"
        onLoaded: {
            const raw = text().trim()
            if (raw.length === 0) return
            try {
                const cfg = JSON.parse(raw)
                root._mergeCategoryModes(cfg.categoryModes)

                if (cfg.showMediaPopups === true
                        && (!cfg.categoryModes || cfg.categoryModes.media === undefined)) {
                    root._categoryModes = Object.assign({}, root._categoryModes, { media: "popup" })
                }

                const mediaApps = root._normalizeStringArray(cfg.mediaApps)
                if (mediaApps.length > 0) root._mediaApps = mediaApps

                const mediaPhrases = root._normalizeStringArray(cfg.mediaPhrases)
                if (mediaPhrases.length > 0) root._mediaPhrases = mediaPhrases

                const messageApps = root._normalizeStringArray(cfg.messageApps)
                if (messageApps.length > 0) root._messageApps = messageApps

                const networkApps = root._normalizeStringArray(cfg.networkApps)
                if (networkApps.length > 0) root._networkApps = networkApps

                const networkPhrases = root._normalizeStringArray(cfg.networkPhrases)
                if (networkPhrases.length > 0) root._networkPhrases = networkPhrases

                if (cfg.popup) {
                    const p = cfg.popup
                    if (typeof p.dismissMs   === "number") root._notifDismissMs   = p.dismissMs
                    if (typeof p.animInMs    === "number") root._notifAnimInMs    = p.animInMs
                    if (typeof p.animOutMs   === "number") root._notifAnimOutMs   = p.animOutMs
                    if (typeof p.marginTop   === "number") root._notifMarginTop   = p.marginTop
                    if (typeof p.marginRight === "number") root._notifMarginRight = p.marginRight
                    if (typeof p.width       === "number") root._notifWidth       = p.width
                    if (typeof p.position    === "string") root._notifPosition    = p.position
                }

                if (cfg.battery) {
                    const b = cfg.battery
                    if (typeof b.criticalThreshold === "number") root._batCritical    = b.criticalThreshold
                    if (Array.isArray(b.warnThresholds))          root._batWarnThresholds = b.warnThresholds
                    if (typeof b.resetThreshold    === "number") root._batReset       = b.resetThreshold
                    if (typeof b.debounceMs        === "number") {
                        root._batDebounceMs  = b.debounceMs
                        _batStateDebounce.interval = b.debounceMs
                    }
                }
            } catch (e) {
                console.log("[Notifications] Config inválida, usando defaults")
            }
        }
        onLoadFailed: {
            console.log("[Notifications] notifications.json no encontrado, usando defaults")
        }
    }

    function loadNotificationConfig() {
        notifConfigFile.reload()
    }

    signal broadcastNotify(string title, string body, string icon, bool active, bool isMedia, var actions, var screen)
    // Toast real: el stack necesita el Notification* para expire/dismiss/reply.
    signal broadcastNotification(var notification, var screen)
    signal broadcastCloseAll(var screen)
    signal broadcastWeather(var screen)
    signal broadcastClipboard(var screen)
    signal broadcastSpotlight(var screen)
    signal broadcastWallpaperPicker(var screen)
    signal broadcastOpenFolderBrowser(var screen, string initialPath)
    signal broadcastFolderResult(var screen, string path)
    signal broadcastOverview(var screen)
    signal broadcastLanguage(var screen)
    signal broadcastWifi(var screen)
    signal broadcastBluetooth(var screen)
    signal broadcastAudio(var screen)
    signal broadcastBrightness(int pct, var screen)
    signal broadcastVolume(var screen)
    signal broadcastClock(var screen)
    signal broadcastSysStats(var screen)
    signal broadcastControlCenter(var screen)
    signal broadcastLogoutConfirm(var screen)
    signal broadcastWindowSwitcher(var screen)
    signal broadcastOverlaysControl(var screen)
    signal broadcastScreenshot(var screen)
    signal broadcastThemePicker(var screen)
    signal broadcastKeybinds(var screen)
    signal broadcastClipboardCount(int n)

    // Modal helpers: guard screen + broadcastCloseAll
    function closeModalOnScreen(inst, screen) {
        if (inst.modelData !== screen) return
        inst.visible = false
    }
    function toggleModal(inst, screen) {
        if (inst.modelData !== screen) return
        var was = inst.visible
        root.broadcastCloseAll(screen)
        if (!was) {
            if (typeof inst.open === "function") inst.open()
            else inst.visible = true
        }
    }
    // Abre CC directo en panel (no toggle).
    function openControlPanel(inst, screen, panel) {
        if (inst.modelData !== screen) return
        root.broadcastCloseAll(screen)
        inst.visible = true
        inst._activePanel = panel
    }

    Variants {
        model: Quickshell.screens

        TopBar {
            id: topBarInst
            property var modelData
            screen: modelData
            onWeatherClicked:        screen => root.broadcastWeather(screen)
            onClipboardClicked:      screen => root.broadcastClipboard(screen)
            onClockClicked:          screen => root.broadcastClock(screen)
            onSysstatsClicked:       screen => root.broadcastSysStats(screen)
            onControlCenterClicked:  screen => root.broadcastControlCenter(screen)
            Connections {
                target: root
                // Badge Clipboard sin polling
                function onBroadcastClipboardCount(n) { topBarInst.updateClipboardCount(n) }
            }
        }
    }

    // Bottom Bar
    Variants {
        model: Quickshell.screens
        BottomBar {
            property var modelData
            screen: modelData
        }
    }


    // CLOCK MODAL — calendar + notifications (reloj movido a ClockOverlay)
    Variants {
        model: Quickshell.screens
        ClockModal {
            id: clockModalInst
            property var modelData
            targetScreen: modelData
            notifModel: notifHistory
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(clockModalInst, screen) }
                function onBroadcastClock(screen) { root.toggleModal(clockModalInst, screen) }
            }
        }
    }

    // Clock broadcast desconectado del overlay (se ve con mod+p);
    // el click del reloj abre el ClockModal con historial.
    Connections {
        target: root
        function onBroadcastClock(screen) {
        }
    }

    // SysStats broadcast toggles SystemStatsOverlay; TopBar Cpu/Ram/Gpu/Disk -> overlay glanceable
    Connections {
        target: root
        function onBroadcastSysStats(screen) {
            var e = OverlaysManager.get("sysstats")
            if (e) e.enabled = !e.enabled
        }
    }

    // Weather broadcast toggles ClimateOverlay (migrated from WeatherModal)
    Connections {
        target: root
        function onBroadcastWeather(screen) {
            var e = OverlaysManager.get("climate")
            if (e) e.enabled = !e.enabled
        }
    }

    // CLIPBOARD MODAL
    Variants {
        model: Quickshell.screens
        ClipboardModal {
            id: clipboardModalInst
            property var modelData
            screen: modelData
            // Propaga conteo a topbar
            onCountChanged: n => root.broadcastClipboardCount(n)
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(clipboardModalInst, screen) }
                function onBroadcastClipboard(screen) { root.toggleModal(clipboardModalInst, screen) }
            }
        }
    }

    // IPC `qs ipc call shell <fn> [mon]` (sin FIFOs)
    IpcHandler {
        target: "shell"
        // args tipados obligatorio
        function clipboard(mon: string): void { root.fifoScreenReader(mon, root.broadcastClipboard) }
        function wallpaper(mon: string): void { root.fifoScreenReader(mon, root.broadcastWallpaperPicker) }
        function overview(): void { root.broadcastOverview(root._getFocusedScreen()) }
        function spotlight(mon: string): void { root.fifoScreenReader(mon, root.broadcastSpotlight) }
        function overlays(mon: string): void { root.fifoScreenReader(mon, root.broadcastOverlaysControl) }
        function screenshot(mon: string): void { root.fifoScreenReader(mon, root.broadcastScreenshot) }
        // windowSwitcher: alt-tab; si ya está abierto avanza a la siguiente ventana
        function windowSwitcher(mon: string): void { root.fifoScreenReader(mon, root.broadcastWindowSwitcher) }
        // logout: abre el CC con la confirmación de cierre de sesión (SUPER+SHIFT+E)
        function logout(mon: string): void { root.fifoScreenReader(mon, root.broadcastLogoutConfirm) }
        // themes: abre el selector; theme: aplica `matugen` o una rama de hyde-themes sin UI
        function themes(mon: string): void { root.fifoScreenReader(mon, root.broadcastThemePicker) }
        function keybinds(mon: string): void { root.fifoScreenReader(mon, root.broadcastKeybinds) }
        function theme(name: string): void { root._themeCmd(name) }
        // volume nativo PipeWire / brightness: Process brightnessctl (OSD reactivo)
        function volume(cmd: string): void { root._volumeCmd(cmd) }
        // mic: "mute" alterna el micrófono por defecto; audioOutput: "next" cicla la salida
        function mic(cmd: string): void { root._micCmd(cmd) }
        function audioOutput(cmd: string): void { root._audioOutputCmd(cmd) }
        // dnd: on | off | toggle | status → devuelve el estado resultante
        function dnd(cmd: string): string {
            const c = (cmd ?? "").trim()
            if (c === "on" || c === "off") NotifSettings.setDnd(c === "on")
            else if (c === "toggle") NotifSettings.setDnd(!NotifSettings.dnd)
            else if (c !== "status" && c !== "") return "usage: dnd on|off|toggle|status"
            return NotifSettings.dnd ? "on" : "off"
        }
        function brightness(cmd: string): void { root._brightnessCmd(cmd) }
        // dismissAll: cierra todos los toasts de una pantalla (vacío = todas)
        function dismissAll(mon: string): void {
            const name = (mon ?? "").trim()
            const target = name.length > 0 ? root.getScreenFromMonName(name) : null
            for (var i = 0; i < root._notifStacks.length; i++) {
                const st = root._notifStacks[i]
                if (!target || st.targetScreen === target) st.dismissAll()
            }
        }
        // notify: toast de prueba en la pantalla indicada (vacío = enfocada)
        function notify(title: string, body: string, mon: string): void {
            const name = (mon ?? "").trim()
            const target = name.length > 0 ? root.getScreenFromMonName(name) : root._getFocusedScreen()
            root.broadcastNotify(title, body, "", false, false, [], target)
        }
    }

    Variants {
        model: Quickshell.screens
        WallpaperPickerModal {
            id: wallpaperPickerInst
            property var modelData
            screen: modelData
            onRequestFolderBrowser: path => root.broadcastOpenFolderBrowser(modelData, path)
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(wallpaperPickerInst, screen) }
                function onBroadcastWallpaperPicker(screen) { root.toggleModal(wallpaperPickerInst, screen) }
                function onBroadcastFolderResult(screen, path) {
                    if (wallpaperPickerInst.modelData !== screen) return
                    wallpaperPickerInst.receiveFolderResult(path)
                }
            }
        }
    }

    // FOLDER BROWSER
    Variants {
        model: Quickshell.screens
        FolderBrowserModal {
            id: folderBrowserInst
            property var modelData
            screen: modelData
            onFolderSelected: path => root.broadcastFolderResult(modelData, path)
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(folderBrowserInst, screen) }
                function onBroadcastOpenFolderBrowser(screen, initialPath) {
                    if (folderBrowserInst.modelData !== screen) return
                    folderBrowserInst.open(initialPath)
                }
            }
        }
    }

    // THEME PICKER
    Variants {
        model: Quickshell.screens
        ThemePickerModal {
            id: themePickerInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(themePickerInst, screen) }
                function onBroadcastThemePicker(screen) { root.toggleModal(themePickerInst, screen) }
            }
        }
    }

    // KEYBINDS CHEATSHEET
    Variants {
        model: Quickshell.screens
        KeybindsModal {
            id: keybindsInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(keybindsInst, screen) }
                function onBroadcastKeybinds(screen) { root.toggleModal(keybindsInst, screen) }
            }
        }
    }

    // SCREENSHOT MODAL

    Variants {
        model: Quickshell.screens
        SpotlightModal {
            id: spotlightInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastCloseAll(screen) {
                    if (spotlightInst.modelData === screen) spotlightInst.closeSpotlight()
                }
                function onBroadcastSpotlight(screen) {
                    if (spotlightInst.modelData !== screen) return
                    if (spotlightInst.visible) {
                        spotlightInst.closeSpotlight()
                    } else {
                        spotlightInst.openSpotlight()
                    }
                }
            }
        }
    }

    // HISTORIAL DE NOTIFICACIONES (capped: the oldest entries and their
    // notification objects are dropped so a long session does not grow without bound)
    readonly property int _notifHistoryMax: 50
    ListModel {
        id: notifHistory
    }

    // NOTIFICATION SERVER
    NotificationServer {
        id: notifServer
        keepOnReload: true
        imageSupported: true
        actionsSupported: true   // sin esto los clientes ni mandan las actions
        inlineReplySupported: true   // habilita hasInlineReply/sendInlineReply

        onNotification: notification => {
            notification.tracked = true   // MUST be first — prevents discard
            if (notification.lastGeneration) return  // skip re-emitted notifications on reload
            const icon     = notification.image !== "" ? notification.image : notification.appIcon
            // Instrumentación iconos (odd/tasks/notif-icon-log.md): formatos crudos para
            // futura simplificación. Cero efecto funcional.
            console.log("[notif-icon]", JSON.stringify({ app: notification.appName ?? "", icon: icon ?? "", appIcon: notification.appIcon ?? "", image: notification.image ?? "" }))
            const urgent   = notification.urgency === NotificationUrgency.Critical
            const category = root.classifyExternalNotification(notification, urgent)

            // Historial siempre; un duplicado de la entrada más reciente (misma app,
            // título y cuerpo) suma al contador en vez de agregar otra fila.
            const summary = notification.summary ?? ""
            const body    = notification.body    ?? ""
            const app     = notification.appName ?? ""
            const last    = notifHistory.count > 0 ? notifHistory.get(0) : null
            if (last && last.notifApp === app && last.notifSummary === summary && last.notifBody === body) {
                notifHistory.setProperty(0, "notifCount", (last.notifCount ?? 1) + 1)
            } else {
                notifHistory.insert(0, {
                    notifSummary: summary,
                    notifBody:    body,
                    notifApp:     app,
                    notifIcon:    icon ?? "",
                    notifUrgent:  urgent,
                    notifCount:   1
                })
            }
            while (notifHistory.count > root._notifHistoryMax)
                notifHistory.remove(notifHistory.count - 1)
            const tracked = notifServer.trackedNotifications.values
            for (let i = 0; i < tracked.length - root._notifHistoryMax; i++)
                tracked[i].expire()

            const mode = urgent ? "popup" : root.getCategoryMode(category, "popup")
            if (mode !== "popup") return
            // No molestar: solo las críticas siguen saliendo como popup.
            if (NotifSettings.dnd && !urgent) return
            root.broadcastNotification(notification, root._getFocusedScreen())
        }
    }

    // Instancias vivas del stack (dismissAll / debug)
    property var _notifStacks: []

    // NOTIFICATION STACK (pila de toasts, máx. 3 por pantalla)
    Variants {
        model: Quickshell.screens
        NotificationStack {
            id: notifStack
            property var modelData
            screen: modelData
            targetScreen: modelData
            position:     root._notifPosition
            dismissMs:    root._notifDismissMs
            marginTop:    root._notifMarginTop
            marginRight:  root._notifMarginRight
            cardWidth:    root._notifWidth
            Component.onCompleted: root._notifStacks.push(notifStack)
            Component.onDestruction: {
                const i = root._notifStacks.indexOf(notifStack)
                if (i !== -1) root._notifStacks.splice(i, 1)
            }
            Connections {
                target: root
                function onBroadcastNotification(notification, screen) {
                    if (notifStack.targetScreen !== screen) return
                    notifStack.present(notification)
                }
                function onBroadcastNotify(title, body, icon, active, isMedia, actions, screen) {
                    if (notifStack.targetScreen !== screen) return
                    notifStack.presentInternal(title, body, icon, active)
                }
            }
        }
    }



    // CONTROL CENTER
    Variants {
        model: Quickshell.screens
        ControlCenter {
            id: ccInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(ccInst, screen) }
                function onBroadcastControlCenter(screen) { root.toggleModal(ccInst, screen) }
                function onBroadcastLogoutConfirm(screen) {
                    if (ccInst.modelData !== screen) return
                    root.broadcastCloseAll(screen)
                    ccInst.visible = true
                    ccInst._confirmLabel = "Log out"
                    ccInst._confirmCmd   = ["uwsm", "stop"]
                    ccInst._showConfirm  = true
                }
                function onBroadcastWifi(screen) {
                    root.openControlPanel(ccInst, screen, "wifi")
                    ccInst._wifiStatusMsg = ""
                    ccInst._wifiSelectedIdx = -1
                    ccInst._wifiPasswordByIndex = ({})
                }
                function onBroadcastBluetooth(screen) {
                    root.openControlPanel(ccInst, screen, "bluetooth")
                    ccInst._btStatusMsg = ""
                    ccInst.btRefreshDeviceLists()
                    if (ccInst._btPwrd && ccInst._btAdapter) {
                        ccInst._btAdapter.discoverable = true
                        // pairable ya tiene default=true per la API — no se fuerza
                        ccInst.btAutoConnectTrusted()
                    }
                }
                function onBroadcastAudio(screen) {
                    root.openControlPanel(ccInst, screen, "audio")
                    ccInst.loadAudioDevices()
                }
                function onBroadcastLanguage(screen) {
                    root.openControlPanel(ccInst, screen, "language")
                    ccInst.langRefresh()
                }
            }
        }
    }

    // WATERMARK OVERLAY
    // Visibilidad gobernada por su OverlayEntry en OverlaysManager.
    Variants {
        model: Quickshell.screens
        Watermark {
            id: watermarkInst
            property var modelData
            screen: modelData
        }
    }

    // PREVIEW OVERLAY (GIF decorativo)
    // Visibilidad gobernada por su OverlayEntry en OverlaysManager.
    Variants {
        model: Quickshell.screens
        PreviewOverlay {
            id: previewInst
            property var modelData
            screen: modelData
        }
    }

    // MUSIC PLAYER OVERLAY (MPRIS)
    // Visibilidad gobernada por su OverlayEntry en OverlaysManager.
    Variants {
        model: Quickshell.screens
        MusicPlayerOverlay {
            id: musicPlayerInst
            property var modelData
            screen: modelData
        }
    }

    // ENERGY OVERLAY (potencia)
    // Visibilidad gobernada por su OverlayEntry en OverlaysManager.
    Variants {
        model: Quickshell.screens
        EnergyOverlay {
            id: energyInst
            property var modelData
            screen: modelData
        }
    }

    // CLIMATE OVERLAY (clima actual)
    // Visibilidad gobernada por su OverlayEntry en OverlaysManager.
    Variants {
        model: Quickshell.screens
        ClimateOverlay {
            id: climateInst
            property var modelData
            screen: modelData
        }
    }

    // CLOCK OVERLAY (reloj glanceable)
    // Visibilidad gobernada por su OverlayEntry en OverlaysManager.
    Variants {
        model: Quickshell.screens
        ClockOverlay {
            id: clockOverlayInst
            property var modelData
            screen: modelData
        }
    }

    // SYSTEM STATS OVERLAY (CPU/RAM/GPU/Disco/Ventiladores)
    // Visibilidad gobernada por su OverlayEntry en OverlaysManager.
    Variants {
        model: Quickshell.screens
        SystemStatsOverlay {
            id: sysStatsOverlayInst
            property var modelData
            screen: modelData
        }
    }

    // OVERLAYS CONTROL MODAL Toggle con SUPER+O; cierra con broadcastCloseAll como el resto. Estado de cada
    // overlay gestionado por OverlaysManager.
    Variants {
        model: Quickshell.screens
        OverlaysControl {
            id: overlaysControlInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(overlaysControlInst, screen) }
                function onBroadcastOverlaysControl(screen) { root.toggleModal(overlaysControlInst, screen) }
            }
        }
    }

    // SCREENSHOT MODAL
    Variants {
        model: Quickshell.screens
        ScreenshotModal {
            id: screenshotModalInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(screenshotModalInst, screen) }
                function onBroadcastScreenshot(screen) { root.toggleModal(screenshotModalInst, screen) }
            }
        }
    }

    // WINDOW SWITCHER (alt-tab)
    Variants {
        model: Quickshell.screens
        WindowSwitcher {
            id: windowSwitcherInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastCloseAll(screen) { root.closeModalOnScreen(windowSwitcherInst, screen) }
                function onBroadcastWindowSwitcher(screen) {
                    if (windowSwitcherInst.modelData !== screen) return
                    if (windowSwitcherInst.visible) { windowSwitcherInst.step(1); return }
                    root.broadcastCloseAll(screen)
                    windowSwitcherInst.open()
                }
            }
        }
    }

    // VOLUME OSD: IPC volume → setter nativo PipeWire (sin wpctl), broadcastVolume (reactivo)
    // Bind del sink/source — requerido para que .audio.volume/.muted sea válido al escribir.
    property var _volTracker: PwObjectTracker { objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource] }
    // Qué muestra el OSD en el próximo broadcastVolume: sink | source | output
    property string _volumeOsdKind: "sink"

    function _showVolumeOsd(kind) {
        if (!root.shouldEmitInternal("volume", "osd", "osd")) return
        root._volumeOsdKind = kind
        root.broadcastVolume(root._getFocusedScreen())
    }

    function _volumeCmd(cmd) {
        const parts = (cmd ?? "").trim().split(/\s+/)
        const op = parts[0]
        const audio = Pipewire.defaultAudioSink?.audio ?? null
        if (!audio) return
        if (op === "mute") {
            if (typeof audio.muted !== "boolean") return
            audio.muted = !audio.muted
        } else {
            const step = parseFloat(parts[1] ?? "5") / 100
            if (!isFinite(step)) return
            const cur = audio.volume
            if (typeof cur !== "number" || isNaN(cur)) return
            if (op === "increment") {
                // Tope 100% (150% con boost); si ya está por encima, no sube ni baja de golpe.
                if (cur < AudioSettings.maxVolume)
                    audio.volume = Math.min(AudioSettings.maxVolume, cur + step)
            } else if (op === "decrement") {
                audio.volume = Math.max(0, cur - step)
            } else {
                return
            }
        }
        root._showVolumeOsd("sink")
    }

    function _micCmd(cmd) {
        const audio = Pipewire.defaultAudioSource?.audio ?? null
        if (!audio || (cmd ?? "").trim() !== "mute" || typeof audio.muted !== "boolean") return
        audio.muted = !audio.muted
        root._showVolumeOsd("source")
    }

    // Salidas reales (sin streams ni nodos de video), en orden estable por nombre.
    function _audioOutputs() {
        const nodes = Pipewire.nodes?.values ?? []
        return nodes.filter(n => n && n.isSink && !n.isStream && n.audio)
                    .sort((a, b) => (a.name ?? "").localeCompare(b.name ?? ""))
    }

    // Quickshell's PwNode has no port availability, so ask pactl first: an HDMI/DP sink with no
    // monitor plugged in is refused by WirePlumber and the cycle would get stuck on it.
    JsonProcess {
        id: audioOutputsProc
        command: ["bash", "-c", "LANG=C pactl --format=json list sinks 2>/dev/null"]
        onParsed: data => root._cycleAudioOutput(data)
    }

    function _audioOutputCmd(cmd) {
        if ((cmd ?? "").trim() !== "next" || audioOutputsProc.running) return
        audioOutputsProc.running = true
    }

    function _cycleAudioOutput(sinks) {
        const usable = (Array.isArray(sinks) ? sinks : [])
            .filter(s => s?.name && AudioSettings.portsAvailable(s))
            .map(s => s.name)
        const next = AudioSettings.nextOutput(root._audioOutputs(), Pipewire.defaultAudioSink, usable)
        if (!next) return
        Pipewire.preferredDefaultAudioSink = next
        // Mover también los streams que ya suenan (mismo criterio que el panel de audio del CC).
        Quickshell.execDetached(["bash", "-c",
            "pactl list short sink-inputs | awk '{print $1}' | xargs -r -I{} pactl move-sink-input {} \"$1\"",
            "_", next.name])
        root._showVolumeOsd("output")
    }

    // Boost apagado → el volumen vuelve al tope de 100%.
    Connections {
        target: AudioSettings
        function onBoostChanged() {
            const audio = Pipewire.defaultAudioSink?.audio ?? null
            if (!AudioSettings.boost && audio && audio.volume > 1.0) audio.volume = 1.0
        }
    }

    Variants {
        model: Quickshell.screens
        VolumeOsd {
            id: volumeOsdInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastVolume(screen) {
                    if (volumeOsdInst.modelData !== screen) return
                    volumeOsdInst.show(root._volumeOsdKind)
                }
            }
        }
    }

    // THEME: IPC theme → theme-set.sh (args sin shell; theme-set.sh valida el nombre)
    function _themeCmd(name) {
        const n = (name ?? "").trim()
        if (n === "") return
        if (themeCmdProc.running) {
            console.warn("theme: '" + n + "' ignored, a theme change is still running")
            return
        }
        themeCmdProc.command = Paths.themeSetCommand(n)
        themeCmdProc.running = true
    }

    Process {
        id: themeCmdProc
        running: false
        stderr: SplitParser { onRead: line => console.warn("theme-set:", line) }
        // qmllint disable signal-handler-parameters
        onExited: code => { if (code !== 0) console.warn("theme: theme-set.sh exited with " + code) }
        // qmllint enable signal-handler-parameters
    }

    // BRIGHTNESS OSD: IPC brightness → scripts/brightness.sh, devuelve pct (no reactivo).
    // Presses that arrive while a step runs are queued, not dropped.
    property var _brightnessQueue: []
    function _brightnessCmd(cmd) {
        const parts = (cmd ?? "").trim().split(/\s+/)
        const op = parts[0]
        const n  = /^[0-9]+$/.test(parts[1] ?? "") ? parts[1] : "5"
        if (op !== "increment" && op !== "decrement") return
        root._brightnessQueue.push(["bash", Paths.scripts + "/brightness.sh", op === "increment" ? "up" : "down", n])
        root._runBrightnessQueue()
    }
    function _runBrightnessQueue() {
        if (brightnessCmdProc.running || root._brightnessQueue.length === 0) return
        brightnessCmdProc.command = root._brightnessQueue.shift()
        brightnessCmdProc.running = true
    }

    Process {
        id: brightnessCmdProc
        running: false
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                if (root.shouldEmitInternal("brightness", "osd", "osd")) {
                    root.broadcastBrightness(parseInt(line.trim()), root._getFocusedScreen())
                }
            }
        }
        // qmllint disable signal-handler-parameters
        onExited: root._runBrightnessQueue()
        // qmllint enable signal-handler-parameters
    }

    // BATTERY WARNINGS: every UPower status/percentage change → scripts/battery-notify.sh.
    // Changes that arrive while it runs are coalesced into one run with the latest values.
    readonly property string _batteryKey: SysData.batAvailable ? SysData.batStatus + " " + SysData.batPercent : ""
    property bool _batteryPending: false
    on_BatteryKeyChanged: root._runBatteryNotify()
    function _runBatteryNotify() {
        if (root._batteryKey === "") return
        if (batteryNotifyProc.running) { root._batteryPending = true; return }
        batteryNotifyProc.command = ["bash", Paths.scripts + "/battery-notify.sh",
                                     SysData.batStatus, String(SysData.batPercent)]
        batteryNotifyProc.running = true
    }

    // NIGHT LIGHT: bring back the saved choice once per start (a no-op if already running).
    Process {
        running: true
        command: ["bash", Paths.scripts + "/nightlight.sh", "restore"]
        stderr: SplitParser { onRead: line => console.warn("nightlight:", line) }
    }

    Process {
        id: batteryNotifyProc
        running: false
        stderr: SplitParser { onRead: line => console.warn("battery-notify:", line) }
        // qmllint disable signal-handler-parameters
        onExited: {
            if (!root._batteryPending) return
            root._batteryPending = false
            root._runBatteryNotify()
        }
        // qmllint enable signal-handler-parameters
    }

    Variants {
        model: Quickshell.screens
        BrightnessOsd {
            id: brightnessOsdInst
            property var modelData
            screen: modelData
            Connections {
                target: root
                function onBroadcastBrightness(pct, screen) {
                    if (brightnessOsdInst.modelData !== screen) return
                    brightnessOsdInst.show(pct)
                }
            }
        }
    }

    // Battery UPower
    property var _upBatDev:       UPower.displayDevice
    // Track last state (evita dup startup)
    property int _upBatLastState: -1
    // Track last low threshold
    property int _upBatLastLow:   0

    // Debounce burst HW
    Timer {
        id: _batStateDebounce
        interval: root._batDebounceMs
        onTriggered: root._handleBatStateChange()
    }

    function _handleBatStateChange() {
        if (!root.shouldEmitInternal("battery", "popup", "popup")) return
        const dev = root._upBatDev
        if (!dev || !dev.ready) return
        const s   = dev.state
        const pct = Math.round(dev.percentage * 100)

        // Skip mismo estado (no startup false)
        if (s === root._upBatLastState) return
        root._upBatLastState = s

        if (s === UPowerDeviceState.Charging || s === UPowerDeviceState.PendingCharge) {
            root._upBatLastLow = 0   // reset threshold tracking on plug-in
            root.broadcastNotify(
                "󰂄 Cargando",
                "Cargador conectado — " + pct + "%",
                "battery-good", false, false, [], root._getFocusedScreen()
            )
        } else if (s === UPowerDeviceState.Discharging || s === UPowerDeviceState.PendingDischarge) {
            root.broadcastNotify(
                "󰂃 Desconectado",
                "Cargador desconectado — " + pct + "%",
                "battery", false, false, [], root._getFocusedScreen()
            )
        } else if (s === UPowerDeviceState.FullyCharged) {
            root.broadcastNotify(
                "󰁹 Carga completa",
                "Batería al " + pct + "%",
                "battery-full", false, false, [], root._getFocusedScreen()
            )
        }
    }

    Connections {
        target: root._upBatDev ?? null

        function onReadyChanged() {
            // Captura inicial silente
            if (root._upBatDev && root._upBatDev.ready)
                root._upBatLastState = root._upBatDev.state
        }

        function onStateChanged() {
            // Debounce 1.5s
            _batStateDebounce.restart()
        }

        function onPercentageChanged() {
            if (!root.shouldEmitInternal("battery", "popup", "popup")) return
            const dev = root._upBatDev
            if (!dev) return
            const s = dev.state
            // Solo discharging
            if (s !== UPowerDeviceState.Discharging && s !== UPowerDeviceState.PendingDischarge) return
            const pct = Math.round(dev.percentage * 100)

            // 1 vez por threshold
            if (pct <= root._batCritical && root._upBatLastLow < root._batCritical) {
                root._upBatLastLow = root._batCritical
                root.broadcastNotify(
                    "󰂃 Batería crítica",
                    "Solo queda " + pct + "% — conectá el cargador",
                    "battery-caution", true, false, [], root._getFocusedScreen()
                )
            } else {
                // Warn thresholds desc
                const thresholds = root._batWarnThresholds
                for (let i = 0; i < thresholds.length; i++) {
                    const t = thresholds[i]
                    if (pct <= t && root._upBatLastLow < t) {
                        root._upBatLastLow = t
                        const icon = t <= 30 ? "battery-low" : "battery-caution"
                        root.broadcastNotify(
                            "󰁽 Batería baja",
                            "Queda " + pct + "% de batería",
                            icon, false, false, [], root._getFocusedScreen()
                        )
                        break
                    }
                }
            }
            if (pct > root._batReset && root._upBatLastLow > 0) {
                root._upBatLastLow = 0
            }
        }
    }

    Component.onCompleted: {
        console.log("Quickshell loaded")
        console.log("✅ SysData | Workspaces | Power Menu | Weather | Notifications | UPower")
    }
}
