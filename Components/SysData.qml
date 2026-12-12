pragma Singleton
import QtQuick
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.UPower
import "hw-discovery.js" as Hw

// SysData — Centralized system data provider.
// CPU/RAM/GPU/Disk/Net/Fan via native QML pollers; Battery reactivo via UPower.
QtObject {
    id: data

    readonly property var _upDev: UPower.displayDevice

    property int cpuPercent: 0
    property int cpuTemp: 0
    property bool cpuAvailable: false

    property int ramPercent: 0
    property real ramUsedGb: 0.0
    property real ramTotalGb: 0.0
    property real ramAvailGb: 0.0
    property int  swapPercent:  0
    property real ramCacheGb:   0.0
    property real ramAppsGb:    0.0
    property real swapTotalGb:  0.0
    property real swapFreeGb:   0.0
    property bool ramAvailable: false

    property int gpuPercent: -1
    property int gpuTemp: 0
    property string gpuName: ""
    property bool gpuAvailable: false
    property int gpuVramUsedMb: 0
    property int gpuVramTotalMb: 0
    property int gpuFreqMhz: -1

    property int diskUsedGb: 0
    property int diskAvailGb: 0
    property int diskPercent: 0
    property bool diskAvailable: false

    // Radio / connection state — reactive via Quickshell.Networking
    readonly property var _wifiDev: {
        var devs = Networking.devices.values
        for (var i = 0; i < devs.length; i++)
            if (devs[i].type === DeviceType.Wifi) return devs[i]
        return null
    }
    readonly property var _wifiConnectedNet: {
        if (!_wifiDev) return null
        var nets = _wifiDev.networks.values
        for (var i = 0; i < nets.length; i++)
            if (nets[i].connected) return nets[i]
        return null
    }
    readonly property var _ethDev: {
        var devs = Networking.devices.values
        for (var i = 0; i < devs.length; i++)
            if (devs[i].type === DeviceType.Wired) return devs[i]
        return null
    }

    readonly property bool   netRadioOn:        Networking.wifiEnabled
    readonly property bool   netConnected:       (_ethDev && _ethDev.connected) || (_wifiDev && _wifiDev.connected) || false
    readonly property string netConnectionType:  {
        if (_ethDev && _ethDev.connected) return "ethernet"
        if (_wifiDev && _wifiDev.connected) return "wifi"
        return "none"
    }
    readonly property string netSsid:   _wifiConnectedNet ? _wifiConnectedNet.name : ""
    readonly property int    netSignal: _wifiConnectedNet ? Math.round(_wifiConnectedNet.signalStrength * 100) : 0
    // Speed — still from /proc/net/dev (Networking API has no byte counters)
    property real netDownSpeed: 0.0
    property real netUpSpeed: 0.0

    property int fan1Rpm: 0
    property int fan2Rpm: 0
    property int fan1Percent: -1   // -1 = no fanN_max (RPM only)
    property int fan2Percent: -1
    property int fanCpuTemp: 0
    property int fanGpuTemp: 0
    property string fanProfile: ""
    property bool fanAvailable: false

    // Battery — reactivo via UPower
    property int    batPercent:   _upDev ? Math.round(_upDev.percentage * 100) : 0
    property bool   batAvailable: _upDev ? _upDev.isPresent && _upDev.isLaptopBattery : false
    property bool   batCharging:  _upDev ? (_upDev.state === UPowerDeviceState.Charging ||
                                             _upDev.state === UPowerDeviceState.PendingCharge) : false
    property string batStatus: {
        if (!_upDev) return "Unknown"
        var s = _upDev.state
        if (s === UPowerDeviceState.Charging)         return "Charging"
        if (s === UPowerDeviceState.FullyCharged)     return "Full"
        if (s === UPowerDeviceState.Discharging)      return "Discharging"
        if (s === UPowerDeviceState.PendingCharge)    return "Charging"
        if (s === UPowerDeviceState.PendingDischarge) return "Discharging"
        if (s === UPowerDeviceState.Empty)            return "Empty"
        return "Unknown"
    }
    property bool   batFull:        _upDev ? _upDev.state === UPowerDeviceState.FullyCharged : false
    property real   batChangeRate:  _upDev ? _upDev.changeRate  : 0
    property real   batTimeEmpty:   _upDev ? _upDev.timeToEmpty : 0
    property real   batTimeFull:    _upDev ? _upDev.timeToFull  : 0

    // Battery power fallback, discovered by type == Battery (shell.qml → Hw.pickBattery).
    // _batSource: "power" (power_now), "vi" (voltage_now × current_now) or "" (none).
    property string _batPath:   ""
    property string _batSource: ""
    property real _batVoltageV: -1   // µV → V; -1 = unreadable
    property real _batCurrentA: -1   // µA → A
    property real _batPowerNowW: -1  // µW → W

    function parseBatteryDiscovery(text) {
        const b = Hw.pickBattery(text)
        data._batPath   = b.path
        data._batSource = b.source
    }

    // Discovery cache (set once at startup by shell.qml)
    property string _hwmonAwcc:     ""   // awcc/alienware_wmi path
    property string _hwmonCpu:      ""   // coretemp or k10temp path
    property string _diskTempPath:  ""   // temp1_input of the root disk (nvme hwmon or drivetemp)
    property string _gpuCardPath:   ""   // /sys/class/drm/cardX/ path of the card with metrics
    property string _gpuBackend:    ""   // "smi" (nvidia driver), "sysfs" (gpu_busy_percent) or ""
    property string _gpuPowerPath:  ""   // hwmon power1_average/power1_input path (µW)
    property string _rootDevice:    ""   // e.g. "nvme0n1"
    property string _netIface:      ""   // default network interface
    property list<string> _coreTempPaths: []   // list of temp*_input paths for per-core temps
    property var    _cpuFreqPaths:  []   // list of scaling_cur_freq paths (one per core)

    // CC visible gate: fan/GPU solo si CC abierto.
    property bool anyCcVisible: false

    // Energy overlay visible gate: power pollers solo si overlay visible.
    property bool anyEnergyVisible: false

    // System Stats overlay visible gate: fan/GPU/disk-IO pollers solo si overlay visible.
    property bool anySysStatsVisible: false

    // Bar GPU widget gate: one count per live GpuWidget (one per screen).
    property int barGpuWidgets: 0

    // Energy — instant power (watts; -1 = unknown → UI "—").
    property real gpuPowerW: -1

    // RAPL real CPU power (delta of the package energy counter). raplPowerW = -1 → no real cut.
    property string _raplEnergyPath: ""   // resolved by shell.qml discovery (package-*, not index)
    property real   _raplMaxUj: 0         // max_energy_range_uj (wraparound range, µJ)
    property bool   raplReadable: false   // energy_uj readable (false without the udev rule)
    property real   raplPowerW: -1        // measured package power (watts)
    property real   _prevRaplUj: -1       // previous energy sample (µJ); -1 = none yet
    property real   _prevRaplMs: 0        // timestamp of the previous sample (ms)

    // RAPL psys (full platform) power — same delta mechanics as the package counter.
    property string _psysEnergyPath: ""   // resolved by shell.qml discovery (name == psys)
    property real   _psysMaxUj: 0         // max_energy_range_uj (wraparound range, µJ)
    property bool   psysReadable: false   // energy_uj readable (false without the udev rule)
    property real   psysPowerW: -1        // measured platform power (watts)
    property real   _prevPsysUj: -1       // previous energy sample (µJ); -1 = none yet
    property real   _prevPsysMs: 0        // timestamp of the previous sample (ms)

    // Platform power precedence: the real psys reading always wins; otherwise fall
    // back to the battery only while discharging (never charge power as system draw).
    // -1 means "no honest source" → the UI shows "—".
    property real platformPowerW: {
        if (data.psysReadable && data.psysPowerW >= 0)
            return data.psysPowerW
        if (!data.batCharging && !data.batFull) {
            if (data.batChangeRate >= 0.5)
                return data.batChangeRate
            const w = data._batSource === "power" ? data._batPowerNowW
                    : (data._batVoltageV > 0 && data._batCurrentA >= 0) ? data._batVoltageV * data._batCurrentA
                    : -1
            if (w >= 0.5) return w
        }
        return -1
    }

    // Extended CPU detail
    property string cpuModel:       ""
    property int    cpuNcores:      0
    property var    cpuCorePcts:    []
    property real   cpuAvgFreqMhz:  0
    property int    cpuMaxFreqMhz:  0
    property string cpuGovernor:    ""
    property string cpuEpp:         ""
    property var    cpuCoreTemps:   []

    // Extended disk detail
    property bool   powerProfilesAvailable: false   // power-profiles D-Bus service present
    property string diskModel:      ""
    property string diskFirmware:   ""
    property int    diskTemp:       0
    property real   diskReadMbs:    0.0
    property real   diskWriteMbs:   0.0
    property int    homeUsedGb:     0
    property int    homeAvailGb:    0
    property int    homePercent:    0

    // Delta state (consumido por los pollers)
    property var    _prevCpuStat:   null
    property var    _prevCoreStat:  []
    property real   _prevRxBytes:   -1
    property real   _prevTxBytes:   -1
    property var    _prevDiskSectors: null   // previous diskstats sectors for I/O delta

    // Discovery parsers (shell.qml).
    function parseHwmonDiscovery(text) {
        const lines = text.trim().split('\n')
        for (const line of lines) {
            if (!line) continue
            const idx = line.indexOf(':')
            if (idx === -1) continue
            const name = line.substring(0, idx).trim()
            const path = line.substring(idx + 1).trim()
            switch (name) {
            case "awcc":
            case "alienware_wmi": data._hwmonAwcc = path; break
            case "coretemp":
            case "k10temp":       data._hwmonCpu  = path; break
            }
        }
    }

    function parseCoreTempDiscovery(text) {
        const lines = text.trim().split('\n')
        const paths = []
        for (const line of lines) {
            if (!line) continue
            const idx = line.indexOf(':')
            if (idx === -1) continue
            const label = line.substring(0, idx).trim()
            const path  = line.substring(idx + 1).trim()
            if (/^Core/.test(label) || /^Tccd/.test(label)) paths.push(path)
        }
        data._coreTempPaths = paths
        // Reset el array a la misma longitud — los FileView del Instantiator
        // llenan cada índice en su onLoaded (los 0 muestran "—" en el panel).
        data.cpuCoreTemps   = new Array(paths.length).fill(0)
    }

    function parseCpuInfo(text) {
        const lines = text.trim().split('\n')
        data.cpuModel  = Hw.cleanCpuModel(lines[0])
        data.cpuNcores = parseInt(lines[1]) || 0
    }

    // RAPL discovery text — exactly 3 lines: energy_uj, max_energy_range_uj,
    // constraint_0_max_power_uw. An empty line means the file was missing/unreadable
    // (energy_uj is mode 400 without the udev rule, so readability is decided here).
    function parseRaplDiscovery(text) {
        const lines = (text ?? "").split('\n')
        const energyRaw = (lines[0] ?? "").trim()
        const maxRaw    = (lines[1] ?? "").trim()

        const energy = parseFloat(energyRaw)
        data.raplReadable = energyRaw.length > 0 && !isNaN(energy) && energy > 0

        const maxUj = parseFloat(maxRaw)
        if (!isNaN(maxUj) && maxUj > 0) data._raplMaxUj = maxUj
    }

    // psys discovery text — exactly 2 lines: energy_uj, max_energy_range_uj.
    // An empty line means the file was missing/unreadable (energy_uj is mode 400
    // without the udev rule, so readability is decided here).
    function parsePsysDiscovery(text) {
        const lines = (text ?? "").split('\n')
        const energyRaw = (lines[0] ?? "").trim()
        const maxRaw    = (lines[1] ?? "").trim()

        const energy = parseFloat(energyRaw)
        data.psysReadable = energyRaw.length > 0 && !isNaN(energy) && energy > 0

        const maxUj = parseFloat(maxRaw)
        if (!isNaN(maxUj) && maxUj > 0) data._psysMaxUj = maxUj
    }

    // Bundle de descubrimiento (scripts/hw-discovery.sh): un solo proceso emite todas las
    // secciones, cada una delimitada por una línea "@@<name>". Se despachan a los parsers
    // existentes en orden de dependencia (hwmon -> coretemp, rootdev -> disk, gpu -> gpupower,
    // rapl -> raplvalues, psys -> psysvalues).
    function parseDiscoveryBundle(text) {
        const sections = Hw.splitSections(text)

        if (sections.hwmon !== undefined) data.parseHwmonDiscovery(sections.hwmon)
        if (sections.coretemp !== undefined) data.parseCoreTempDiscovery(sections.coretemp)
        if (sections.rootdev !== undefined) data._rootDevice = (sections.rootdev ?? "").trim()
        if (sections.disk !== undefined) data.parseDiskDiscovery(sections.disk)
        if (sections.cpuinfo !== undefined) data.parseCpuInfo(sections.cpuinfo)
        if (sections.battery !== undefined) data.parseBatteryDiscovery(sections.battery)
        if (sections.fan !== undefined) data.parseFanDiscovery(sections.fan)
        if (sections.gpu !== undefined) data.parseGpuDiscovery(sections.gpu)
        if (sections.gpupower !== undefined) data._gpuPowerPath = (sections.gpupower ?? "").trim()
        if (sections.ppd !== undefined) data.powerProfilesAvailable = (sections.ppd ?? "").trim() === "1"
        if (sections.rapl !== undefined) data._raplEnergyPath = (sections.rapl ?? "").trim()
        if (sections.raplvalues !== undefined) data.parseRaplDiscovery(sections.raplvalues)
        if (sections.psys !== undefined) data._psysEnergyPath = (sections.psys ?? "").trim()
        if (sections.psysvalues !== undefined) data.parsePsysDiscovery(sections.psysvalues)
        if (sections.cpufreq !== undefined)
            data._cpuFreqPaths = sections.cpufreq.split('\n').map(l => l.trim()).filter(l => l.length > 0)
    }

    // Helpers delta CPU
    function parseCpuStatLine(parts) {
        // parts: array of strings from splitting a /proc/stat cpu line
        // returns {total, work}
        const user    = parseInt(parts[1]) || 0
        const nice    = parseInt(parts[2]) || 0
        const system  = parseInt(parts[3]) || 0
        const idle    = parseInt(parts[4]) || 0
        const iowait  = parseInt(parts[5]) || 0
        const irq     = parseInt(parts[6]) || 0
        const softirq = parseInt(parts[7]) || 0
        const steal   = parseInt(parts[8]) || 0
        const total   = user + nice + system + idle + iowait + irq + softirq + steal
        const work    = total - idle - iowait
        return { total, work }
    }

    function cpuDelta(prev, curr) {
        // returns usage % [0-100]
        if (!prev) return 0
        const dt = curr.total - prev.total
        const dw = curr.work  - prev.work
        if (dt <= 0) return 0
        return Math.max(0, Math.min(100, Math.round(dw / dt * 100)))
    }

    function parseDiskstats(text, device) {
        // returns {read: sectors, write: sectors} or null
        const lines = text.split('\n')
        for (const line of lines) {
            const parts = line.trim().split(/\s+/)
            if (parts.length >= 10 && parts[2] === device) {
                return { read: parseInt(parts[5]) || 0, write: parseInt(parts[9]) || 0 }
            }
        }
        return null
    }

    // Children QtObject: alias explícito (sin default property).

    // cpuMaxFreq/governor/epp: sysfs estático cpu0.
    property FileView _cpuMaxFreqFile: FileView {
        id: cpuMaxFreqFile
        path: "/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq"
        onLoaded: data.cpuMaxFreqMhz = Math.round((parseInt(text().trim()) || 0) / 1000)
    }

    property FileView _cpuGovFile: FileView {
        id: cpuGovFile
        path: "/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"
        onLoaded: data.cpuGovernor = text().trim()
    }

    property FileView _cpuEppFile: FileView {
        id: cpuEppFile
        path: "/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference"
        onLoaded: data.cpuEpp = text().trim()
    }

    // Per-core temps: FileView por path; _cpuTimer 4s como backup (hwmon sysfs no emite inotify fiable).
    property Instantiator _coreTempInstantiator: Instantiator {
        id: coreTempInstantiator
        model: data._coreTempPaths
        delegate: FileView {
            required property string modelData
            required property int index
            path: modelData
            watchChanges: true
            onFileChanged: this.reload()
            onLoaded: {
                const v = parseInt(text().trim())
                if (isNaN(v)) return
                const arr = (data.cpuCoreTemps || []).slice()
                arr[index] = Math.round(v / 1000)
                data.cpuCoreTemps = arr
            }
        }
    }

    // Reload temps por core (llamado por _cpuTimer).
    function _reloadCoreTemps() {
        if (data._coreTempPaths.length === 0) return
        for (let i = 0; i < coreTempInstantiator.count; ++i) {
            const fv = coreTempInstantiator.objectAt(i)
            if (fv) fv.reload()
        }
    }

    // Model/firmware/temperature of the disk holding / (NVMe or SATA), from root disk discovery.
    function parseDiskDiscovery(text) {
        const d = Hw.parseDisk(text)
        data.diskModel = d.model
        data.diskFirmware = d.firmware
        data._diskTempPath = d.tempPath
    }

    property FileView _diskTempFile: FileView {
        id: diskTempFile
        // Gated on discovery: empty path until the root disk's sensor is resolved.
        path: data._diskTempPath
        onLoaded: data.diskTemp = Math.round((parseInt(text().trim()) || 0) / 1000)
    }

    // Arranque: one-shots de paths estáticos (los paths de freq llegan en el bundle
    // de descubrimiento de shell.qml → parseDiscoveryBundle).
    Component.onCompleted: {
        cpuMaxFreqFile.reload()
        cpuGovFile.reload()
        cpuEppFile.reload()
    }

    // Disk I/O: FileView /proc/diskstats monotonic, delta/2s → MB/s; mantiene last values (v0.3.0 skip si sin cambios).
    property FileView _diskStatsFile: FileView {
        id: diskStatsFile
        path: "/proc/diskstats"
        onLoaded: {
            if (!data._rootDevice) return
            const s = data.parseDiskstats(text(), data._rootDevice)
            if (!s) return
            if (data._prevDiskSectors) {
                const dr = (s.read  - data._prevDiskSectors.read)  * 512 / 1048576 / 2
                const dw = (s.write - data._prevDiskSectors.write) * 512 / 1048576 / 2
                data.diskReadMbs  = Math.max(0, parseFloat(dr.toFixed(1)))
                data.diskWriteMbs = Math.max(0, parseFloat(dw.toFixed(1)))
            }
            data._prevDiskSectors = s
        }
    }

    // I/O sampling continuo (solo CC visible u overlays Energy/SystemStats).
    property Timer _diskIoTimer: Timer {
        id: diskIoTimer
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: true && (data.anyCcVisible || data.anyEnergyVisible || data.anySysStatsVisible)
        onTriggered: diskStatsFile.reload()
    }

    // Energy: platformPowerW (declarative binding above) replaces the old imperative
    // battery-rate path — it recomputes reactively, so no manual update calls are needed.

    // RAPL package power = delta of energy_uj over time, with counter wraparound.
    // Gated on raplReadable/_raplEnergyPath; an unreadable counter (no udev rule) → raplPowerW = -1.
    function _updateRaplPower() {
        if (!data.raplReadable || data._raplEnergyPath.length === 0) {
            data.raplPowerW = -1
            data._prevRaplUj = -1
            data._prevRaplMs = 0
            return
        }
        const cur = parseFloat(raplEnergyFile.text())
        if (!isFinite(cur) || cur < 0) return   // no fresh sample yet
        const nowMs = Date.now()

        if (data._prevRaplUj < 0) {             // first sample — seed only, no value yet
            data._prevRaplUj = cur
            data._prevRaplMs = nowMs
            return
        }
        const dt = (nowMs - data._prevRaplMs) / 1000
        if (dt < 0.2 || dt > 60) {              // too fast / stale window — re-seed
            data._prevRaplUj = cur
            data._prevRaplMs = nowMs
            return
        }
        let de = cur - data._prevRaplUj
        if (de < 0) de += data._raplMaxUj       // counter wraparound
        const w = (de / 1e6) / dt
        data.raplPowerW = (w < 0.1 || w > 500) ? -1 : w
        data._prevRaplUj = cur
        data._prevRaplMs = nowMs
    }

    // RAPL psys (full platform) power — identical mechanics to _updateRaplPower above.
    function _updatePsysPower() {
        if (!data.psysReadable || data._psysEnergyPath.length === 0) {
            data.psysPowerW = -1
            data._prevPsysUj = -1
            data._prevPsysMs = 0
            return
        }
        const cur = parseFloat(psysEnergyFile.text())
        if (!isFinite(cur) || cur < 0) return   // no fresh sample yet
        const nowMs = Date.now()

        if (data._prevPsysUj < 0) {             // first sample — seed only, no value yet
            data._prevPsysUj = cur
            data._prevPsysMs = nowMs
            return
        }
        const dt = (nowMs - data._prevPsysMs) / 1000
        if (dt < 0.2 || dt > 60) {              // too fast / stale window — re-seed
            data._prevPsysUj = cur
            data._prevPsysMs = nowMs
            return
        }
        let de = cur - data._prevPsysUj
        if (de < 0) de += data._psysMaxUj       // counter wraparound
        const w = (de / 1e6) / dt
        data.psysPowerW = (w < 0.1 || w > 500) ? -1 : w
        data._prevPsysUj = cur
        data._prevPsysMs = nowMs
    }

    // Battery readers — bound to the discovered battery and its source. Empty path = no source.
    property FileView _batPowerFile: FileView {
        id: batPowerFile
        path: (data._batPath && data._batSource === "power") ? (data._batPath + "power_now") : ""
        onLoaded: {
            const uw = parseInt(text().trim())
            data._batPowerNowW = (!isNaN(uw) && uw >= 0) ? uw / 1000000 : -1
        }
        onLoadFailed: data._batPowerNowW = -1
    }

    property FileView _batVoltageFile: FileView {
        id: batVoltageFile
        path: (data._batPath && data._batSource === "vi") ? (data._batPath + "voltage_now") : ""
        onLoaded: {
            const v = parseInt(text().trim()) || 0
            data._batVoltageV = v > 0 ? v / 1000000 : -1
        }
        onLoadFailed: data._batVoltageV = -1
    }

    property FileView _batCurrentFile: FileView {
        id: batCurrentFile
        path: (data._batPath && data._batSource === "vi") ? (data._batPath + "current_now") : ""
        onLoaded: {
            const a = parseInt(text().trim())
            data._batCurrentA = (a !== undefined && a !== null && !isNaN(a) && a >= 0) ? a / 1000000 : -1
        }
        onLoadFailed: data._batCurrentA = -1
    }

    // RAPL readers — bound to the path resolved by shell.qml discovery. Empty path = no source.
    // onLoaded consumes each fresh sample immediately (no waiting for the next timer tick).
    // Keep preload at its default (true): FileView::updatePath() only starts the read that
    // emits loaded() when preload is true. With preload:false reload() just marks the view
    // dirty, so onLoaded never fires and every sample-driven handler below goes dead.
    property FileView _raplEnergyFile: FileView {
        id: raplEnergyFile
        path: data._raplEnergyPath
        onLoaded: data._updateRaplPower()
    }

    property FileView _raplMaxFile: FileView {
        id: raplMaxFile
        path: data._raplEnergyPath ? data._raplEnergyPath.replace(/energy_uj$/, "max_energy_range_uj") : ""
        onLoaded: {
            const m = parseFloat(text().trim())
            if (isFinite(m) && m > 0) data._raplMaxUj = m
        }
    }

    // psys (full platform) readers — bound to the path resolved by shell.qml discovery.
    property FileView _psysEnergyFile: FileView {
        id: psysEnergyFile
        path: data._psysEnergyPath
        onLoaded: data._updatePsysPower()
    }

    property FileView _psysMaxFile: FileView {
        id: psysMaxFile
        path: data._psysEnergyPath ? data._psysEnergyPath.replace(/energy_uj$/, "max_energy_range_uj") : ""
        onLoaded: {
            const m = parseFloat(text().trim())
            if (isFinite(m) && m > 0) data._psysMaxUj = m
        }
    }

    // Immediate sample of every energy source (reload; onLoaded consumes the fresh value).
    function _samplePower() {
        if (data._batSource === "power") {
            batPowerFile.reload()
        } else if (data._batSource === "vi") {
            batVoltageFile.reload()
            batCurrentFile.reload()
        }
        if (data._raplEnergyPath) {
            raplEnergyFile.reload()
            raplMaxFile.reload()
        }
        if (data._psysEnergyPath) {
            psysEnergyFile.reload()
            psysMaxFile.reload()
        }
        if (data._gpuPowerPath) gpuPowerFile.reload()
    }

    // Latency (PP-7): seed each energy baseline once after discovery, and burst on
    // overlay open — immediate sample + one 800 ms follow-up — so the first real delta
    // lands well under a second. The 4 s _powerTimer keeps the steady cadence afterwards.
    onRaplReadableChanged: if (data.raplReadable && data._raplEnergyPath) raplEnergyFile.reload()
    onPsysReadableChanged: if (data.psysReadable && data._psysEnergyPath) psysEnergyFile.reload()
    onAnyEnergyVisibleChanged: {
        if (!data.anyEnergyVisible) return
        data._samplePower()
        powerBurstTimer.restart()
    }

    property Timer _powerBurstTimer: Timer {
        id: powerBurstTimer
        interval: 800
        repeat: false
        onTriggered: data._samplePower()
    }

    // Power sampling 4s, solo con overlay Energy visible. Reload only: the FileView
    // onLoaded handlers drive _updateRaplPower()/_updatePsysPower() with fresh data.
    property Timer _powerTimer: Timer {
        id: powerTimer
        interval: 4000
        repeat: true
        running: data.anyEnergyVisible
        triggeredOnStart: true
        onTriggered: data._samplePower()
    }

    // Pollers (cada uno arranca por dato propio; visibilidad según overlay).

    // RAM poller /proc/meminfo 4s
    function parseMeminfo(text) {
        const lines = text.split('\n')
        let memTotal = 0, memFree = 0, memAvail = 0
        let buffers = 0, cached = 0, shmem = 0, sReclaimable = 0
        let swapTotal = 0, swapFree = 0
        for (const line of lines) {
            const parts = line.trim().split(/\s+/)
            if (parts.length < 2) continue
            const key = parts[0]
            const val = parseInt(parts[1]) || 0
            if      (key.startsWith("MemTotal:"))     memTotal     = val
            else if (key.startsWith("MemFree:"))      memFree      = val
            else if (key.startsWith("MemAvailable:")) memAvail     = val
            else if (key.startsWith("Buffers:"))      buffers      = val
            else if (key.startsWith("Cached:"))        cached       = val
            else if (key.startsWith("Shmem:"))         shmem        = val
            else if (key.startsWith("SReclaimable:"))  sReclaimable = val
            else if (key.startsWith("SwapTotal:"))     swapTotal    = val
            else if (key.startsWith("SwapFree:"))      swapFree     = val
        }
        if (memTotal <= 0 || memAvail <= 0) return

        const cacheKb = buffers + cached + sReclaimable - shmem
        let   appsKb  = memTotal - memFree - buffers - cached - sReclaimable + shmem
        appsKb = Math.max(0, appsKb)
        const used = memTotal - memAvail
        const GB = 1048576

        data.ramPercent  = Math.round(used * 100 / memTotal)
        data.ramUsedGb   = Math.round(used     / GB * 10) / 10
        data.ramTotalGb  = Math.round(memTotal / GB * 10) / 10
        data.ramAvailGb  = Math.round(memAvail / GB * 10) / 10
        data.ramCacheGb  = Math.round(cacheKb  / GB * 10) / 10
        data.ramAppsGb   = Math.round(appsKb   / GB * 10) / 10
        data.swapPercent = swapTotal > 0 ? Math.round((swapTotal - swapFree) * 100 / swapTotal) : 0
        data.swapTotalGb = Math.round(swapTotal / GB * 10) / 10
        data.swapFreeGb  = Math.round(swapFree  / GB * 10) / 10
        data.ramAvailable = true
    }

    property FileView _memInfoFile: FileView {
        id: memInfoFile
        path: "/proc/meminfo"
        // Carga inmediata /proc/meminfo (widget RAM desde arranque, sin gates).
        Component.onCompleted: this.reload()
        onLoaded: data.parseMeminfo(text())
    }

    property Timer _ramTimer: Timer {
        id: ramTimer
        interval: 4000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: memInfoFile.reload()
    }

    // CPU poller /proc/stat 4s
    function parseCpuStat(text) {
        const lines = text.split('\n').filter(l => l.startsWith('cpu'))
        if (lines.length === 0) return

        const pkgParts = lines[0].trim().split(/\s+/)
        const pkgCurr  = data.parseCpuStatLine(pkgParts)
        data.cpuPercent   = data.cpuDelta(data._prevCpuStat, pkgCurr)
        data._prevCpuStat = pkgCurr

        const coreLines    = lines.filter(l => /^cpu\d/.test(l))
        const newCorePcts  = []
        const newPrevCore  = []
        for (let i = 0; i < coreLines.length; i++) {
            const parts = coreLines[i].trim().split(/\s+/)
            const curr  = data.parseCpuStatLine(parts)
            const prev  = data._prevCoreStat[i] || null
            newCorePcts.push(data.cpuDelta(prev, curr))
            newPrevCore.push(curr)
        }
        data.cpuCorePcts   = newCorePcts
        data._prevCoreStat = newPrevCore
        data.cpuAvailable  = true
    }

    property FileView _cpuStatFile: FileView {
        id: cpuStatFile
        path: "/proc/stat"
        onLoaded: data.parseCpuStat(text())
    }

    // CPU temp package: hwmon temp1_input/1000.
    property FileView _cpuTempFile: FileView {
        id: cpuTempFile
        path: data._hwmonCpu ? (data._hwmonCpu + "temp1_input") : ""
        onLoaded: data.cpuTemp = Math.round((parseInt(text().trim()) || 0) / 1000)
    }

    // Avg scaling_cur_freq (REQ-02): los paths llegan en el bundle de descubrimiento
    // (parseDiscoveryBundle) → Instantiator FileView por core.

    // Acumulador freq: reset por ciclo antes de reload.
    property var _cpuFreqRawValues: []

    // FileView por core: reload sin fork.
    property Instantiator _cpuFreqInstantiator: Instantiator {
        id: cpuFreqInstantiator
        model: data._cpuFreqPaths
        delegate: FileView {
            required property string modelData
            path: modelData
            // Unqualified: inside a FileView, `data` resolves to FileView.data(), not the root id.
            onLoaded: _addCpuFreqSample(parseInt(text().trim()) || 0)
        }
    }

    // Last core loaded → average.
    function _addCpuFreqSample(khz) {
        const acc = data._cpuFreqRawValues
        if (khz > 0) acc.push(khz)
        if (acc.length === data._cpuFreqPaths.length) {
            const sum = acc.reduce((a, b) => a + b, 0)
            data.cpuAvgFreqMhz = Math.round((sum / acc.length) / 1000)
            acc.splice(0)   // vaciar sin reasignar
        }
    }

    // Reload todas freqs.
    function _reloadCpuFreqs() {
        if (data._cpuFreqPaths.length === 0) return
        data._cpuFreqRawValues.splice(0)   // vaciar sin reasignar
        for (let i = 0; i < cpuFreqInstantiator.count; ++i) {
            const fv = cpuFreqInstantiator.objectAt(i)
            if (fv) fv.reload()
        }
    }

    property Timer _cpuTimer: Timer {
        id: cpuTimer
        interval: 4000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: {
            cpuStatFile.reload()
            cpuTempFile.reload()
            data._reloadCpuFreqs()
            data._reloadCoreTemps()
        }
    }

    // Refresh inmediato detalles CPU (panel CC).
    function refreshCpuDetail() {
        cpuStatFile.reload()
        cpuTempFile.reload()
        data._reloadCpuFreqs()
        data._reloadCoreTemps()
        cpuGovFile.reload()
        cpuEppFile.reload()
        cpuMaxFreqFile.reload()
    }

    // Refresh inmediato para SystemStatsOverlay onVisibleChanged: una pasada
    // de sensores lentos para paint instantáneo; el steady state sigue el
    // cadence de cada timer (4–5s). Sin asignaciones — solo reloads.
    function refreshSysStatsDetail() {
        diskTempFile.reload()
        platformProfileFile.reload()
        data._reloadCoreTemps()
    }

    // Fan poller hwmon sysfs 5s
    // Fan source discovered by shell.qml → Hw.pickFanSource (one hwmon, up to 2 fans).
    // _fanMaxN = 0 → no fanN_max: fanNPercent stays -1 and the UI shows RPM only.
    property string _fanPath:  ""
    property int    fanCount:  0
    property bool   _fan1HasMax: false
    property bool   _fan2HasMax: false
    property int _fanMax1: 0
    property int _fanMax2: 0

    function parseFanDiscovery(text) {
        const src = Hw.pickFanSource(text)
        data._fan1HasMax = src.fans.length > 0 && src.fans[0].hasMax
        data._fan2HasMax = src.fans.length > 1 && src.fans[1].hasMax
        data._fanPath = src.path
        data.fanCount = src.fans.length
    }

    property Timer _fanTimer: Timer {
        id: fanTimer
        interval: 5000
        repeat: true
        running: true && (data.anyCcVisible || data.anySysStatsVisible)
        triggeredOnStart: true
        onTriggered: {
            if (data.fanCount > 0) {
                fanRpm1File.reload()
                if (data._fan1HasMax) fanMax1File.reload()
            }
            if (data.fanCount > 1) {
                fanRpm2File.reload()
                if (data._fan2HasMax) fanMax2File.reload()
            }
            if (data._hwmonAwcc) {
                awccTemp1File.reload()
                awccTemp2File.reload()
            }
            platformProfileFile.reload()
        }
    }

    property FileView _fanRpm1File: FileView {
        id: fanRpm1File
        path: data.fanCount >= 1 ? (data._fanPath + "fan1_input") : ""
        onLoaded: {
            const r = parseInt(text().trim()) || 0
            data.fan1Rpm = r
            data.fan1Percent = Hw.fanPercent(r, data._fanMax1)
            data.fanAvailable = (data.fan1Rpm > 0 || data.fan2Rpm > 0)
        }
    }

    property FileView _fanRpm2File: FileView {
        id: fanRpm2File
        path: data.fanCount >= 2 ? (data._fanPath + "fan2_input") : ""
        onLoaded: {
            const r = parseInt(text().trim()) || 0
            data.fan2Rpm = r
            data.fan2Percent = Hw.fanPercent(r, data._fanMax2)
            data.fanAvailable = (data.fan1Rpm > 0 || data.fan2Rpm > 0)
        }
    }

    property FileView _fanMax1File: FileView {
        id: fanMax1File
        path: (data.fanCount >= 1 && data._fan1HasMax) ? (data._fanPath + "fan1_max") : ""
        onLoaded: {
            const m = parseInt(text().trim()) || 0
            if (m > 0) data._fanMax1 = m
        }
    }

    property FileView _fanMax2File: FileView {
        id: fanMax2File
        path: (data.fanCount >= 2 && data._fan2HasMax) ? (data._fanPath + "fan2_max") : ""
        onLoaded: {
            const m = parseInt(text().trim()) || 0
            if (m > 0) data._fanMax2 = m
        }
    }

    property FileView _awccTemp1File: FileView {
        id: awccTemp1File
        path: data._hwmonAwcc ? (data._hwmonAwcc + "temp1_input") : ""
        onLoaded: data.fanCpuTemp = Math.round((parseInt(text().trim()) || 0) / 1000)
    }

    property FileView _awccTemp2File: FileView {
        id: awccTemp2File
        path: data._hwmonAwcc ? (data._hwmonAwcc + "temp2_input") : ""
        onLoaded: data.fanGpuTemp = Math.round((parseInt(text().trim()) || 0) / 1000)
    }

    property FileView _platformProfileFile: FileView {
        id: platformProfileFile
        path: "/sys/firmware/acpi/platform_profile"   // aggregate of every handler, not an index
        onLoaded: data.fanProfile = text().trim()
    }

    // Net poller /proc/net/dev 3s
    function parseNetDev(text) {
        if (!data._netIface) return
        const lines = text.split('\n')
        for (const line of lines) {
            if (line.trim().startsWith(data._netIface + ":")) {
                const parts = line.trim().split(/\s+/)
                // parts[0] = "iface:", parts[1] = rx_bytes, parts[9] = tx_bytes
                if (parts.length >= 10) {
                    const rx = parseFloat(parts[1]) || 0
                    const tx = parseFloat(parts[9]) || 0
                    if (data._prevRxBytes >= 0) {
                        data.netDownSpeed = Math.max(0, Math.round((rx - data._prevRxBytes) * 10) / 10)
                        data.netUpSpeed   = Math.max(0, Math.round((tx - data._prevTxBytes) * 10) / 10)
                    }
                    data._prevRxBytes = rx
                    data._prevTxBytes = tx
                }
                break
            }
        }
    }

    property FileView _netDevFile: FileView {
        id: netDevFile
        path: "/proc/net/dev"
        onLoaded: data.parseNetDev(text())
    }

    property Timer _netTimer: Timer {
        id: netTimer
        interval: 3000
        repeat: true
        running: true
        triggeredOnStart: false // first poll only seeds _prevRxBytes, no delta yet
        onTriggered: netDevFile.reload()
    }

    // GPU: backend chosen by driver at discovery — nvidia-smi loop 4s or sysfs poll 4s.
    function parseGpuDiscovery(text) {
        const gpu = Hw.pickGpu(text)
        data._gpuBackend = gpu.backend
        data._gpuCardPath = gpu.path
    }

    function parseNvidiaSmi(text) {
        const out = text.trim()
        if (!out || out.toLowerCase().indexOf("failed") !== -1) {
            data.fetchGpuSysfs()
            return
        }
        const parts = out.split(", ")
        if (parts.length < 2) {
            data.fetchGpuSysfs()
            return
        }
        const pctRaw = parseInt(parts[0].trim())
        const pct    = isNaN(pctRaw) ? -1 : pctRaw
        const tmp    = parseInt(parts[1].trim()) || 0
        let   name   = parts.length > 2 ? parts[2].trim() : "NVIDIA"
        name = name.replace("NVIDIA GeForce ", "").replace("GeForce ", "")
        const vramUsed  = parts.length > 3 ? (parseInt(parts[3].trim()) || 0) : 0
        const vramTotal = parts.length > 4 ? (parseInt(parts[4].trim()) || 0) : 0
        const wattsRaw  = parts.length > 5 ? parseFloat(parts[5].trim()) : NaN
        const freqRaw   = parts.length > 6 ? parseInt(parts[6].trim()) : NaN

        data.gpuPercent     = pct
        data.gpuTemp        = tmp
        data.gpuName        = name
        data.gpuVramUsedMb  = vramUsed
        data.gpuVramTotalMb = vramTotal
        // hwmon sensor (if any) is authoritative — never clobber it with nvidia-smi.
        if (!data._gpuPowerPath) data.gpuPowerW = isNaN(wattsRaw) ? -1 : Math.round(wattsRaw * 10) / 10
        data.gpuFreqMhz     = isNaN(freqRaw) ? -1 : freqRaw
        data.gpuAvailable   = pct >= 0
    }

    function fetchGpuSysfs() {
        if (!data._gpuPowerPath) data.gpuPowerW = -1   // sysfs no expone watts
        data.gpuFreqMhz = -1  // sysfs no expone freq (overlay muestra "—")
        if (!data._gpuCardPath) {
            data.gpuPercent = -1
            data.gpuFreqMhz = -1
            data.gpuAvailable = false
            return
        }
        if (!gpuSysfsProc.running) gpuSysfsProc.running = true
    }

    function parseGpuSysfs(text) {
        const lines = text.split('\n')
        const vendor        = (lines[0] || "").trim()
        const busy          = (lines[1] || "").trim()
        const vramUsedRaw   = (lines[2] || "").trim()
        const vramTotalRaw  = (lines[3] || "").trim()

        let name = "GPU"
        if      (vendor.indexOf("10de") !== -1) name = "NVIDIA"
        else if (vendor.indexOf("8086") !== -1) name = "Intel"
        else if (vendor.indexOf("1002") !== -1) name = "AMD"

        let pct = -1
        if (busy) {
            const digits = busy.replace(/[^0-9]/g, "")
            if (digits) pct = parseInt(digits)
        }

        const vramUsed  = vramUsedRaw  ? Math.round(parseInt(vramUsedRaw)  / 1048576) : 0
        const vramTotal = vramTotalRaw ? Math.round(parseInt(vramTotalRaw) / 1048576) : 0

        data.gpuPercent     = pct
        data.gpuTemp        = 0
        data.gpuName        = name
        data.gpuVramUsedMb  = vramUsed
        data.gpuVramTotalMb = vramTotal
        if (!data._gpuPowerPath) data.gpuPowerW = -1   // sysfs no expone watts
        data.gpuFreqMhz     = -1   // sysfs no expone freq
        data.gpuAvailable   = pct >= 0
    }

    property Process _nvidiaSmiProc: Process {
        id: nvidiaSmiProc
        running: data._gpuBackend === "smi" && (data.anyCcVisible || data.anyEnergyVisible || data.anySysStatsVisible || data.barGpuWidgets > 0)
        command: ["nvidia-smi", "--loop=4",
                  "--query-gpu=utilization.gpu,temperature.gpu,name,memory.used,memory.total,power.draw,clocks.current.graphics",
                  "--format=csv,noheader,nounits"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                const t = line.trim()
                if (t.length > 0) data.parseNvidiaSmi(t)
            }
        }
        // qmllint disable signal-handler-parameters
        onExited: function(exitCode) {
            // nvidia-smi --loop only exits if there is no GPU or an error occurs
            if (exitCode !== 0) data.fetchGpuSysfs()
        }
        // qmllint enable signal-handler-parameters
    }

    // sysfs backend (vendor/busy/VRAM): polled directly, never via nvidia-smi's onExited,
    // which is not emitted when the binary is missing.
    property Timer _gpuSysfsTimer: Timer {
        interval: 4000
        repeat: true
        triggeredOnStart: true
        running: data._gpuBackend === "sysfs" && (data.anyCcVisible || data.anyEnergyVisible || data.anySysStatsVisible || data.barGpuWidgets > 0)
        onTriggered: data.fetchGpuSysfs()
    }

    // Also the fallback when nvidia-smi exits with an error.
    property Process _gpuSysfsProc: Process {
        id: gpuSysfsProc
        command: {
            const c = data._gpuCardPath
            if (!c) return []
            return ["sh", "-c",
                "cat " + c + "device/vendor 2>/dev/null; echo; " +
                "cat " + c + "device/gpu_busy_percent 2>/dev/null; echo; " +
                "cat " + c + "device/mem_info_vram_used 2>/dev/null; echo; " +
                "cat " + c + "device/mem_info_vram_total 2>/dev/null; echo"]
        }
        stdout: StdioCollector {
            onStreamFinished: data.parseGpuSysfs(text)
        }
    }

    // GPU power sensor (hwmon, µW → W). When present it is authoritative over nvidia-smi.
    property FileView _gpuPowerFile: FileView {
        id: gpuPowerFile
        path: data._gpuPowerPath
        onLoaded: {
            const uw = parseFloat(text().trim())
            data.gpuPowerW = (isFinite(uw) && uw >= 0) ? uw / 1e6 : -1
        }
    }

    // Disk poller df 30s
    function parseDf(text) {
        const lines = text.trim().split('\n')
        if (lines.length < 2) return

        function parseRow(line) {
            const parts = line.trim().split(/\s+/)
            if (parts.length < 4) return null
            return {
                used:  parseInt(parts[1].replace('G', '')) || 0,
                avail: parseInt(parts[2].replace('G', '')) || 0,
                pct:   parseInt(parts[3].replace('%', '')) || 0,
            }
        }

        const rootRow = parseRow(lines[1])
        if (rootRow) {
            data.diskUsedGb  = rootRow.used
            data.diskAvailGb = rootRow.avail
            data.diskPercent = rootRow.pct
        }

        // If /home is not a separate mount, df repeats the "/" row here —
        // homePercent equals diskPercent in that case (acceptable, REQ-06).
        if (lines.length >= 3) {
            const homeRow = parseRow(lines[2])
            if (homeRow) {
                data.homeUsedGb  = homeRow.used
                data.homeAvailGb = homeRow.avail
                data.homePercent = homeRow.pct
            }
        }
        data.diskAvailable = true
    }

    property Process _dfProc: Process {
        id: dfProc
        command: ["df", "-BG", "--output=size,used,avail,pcent", "/", "/home"]
        stdout: StdioCollector {
            onStreamFinished: data.parseDf(text)
        }
    }

    property Timer _diskTimer: Timer {
        id: diskTimer
        interval: 30000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: {
            if (!dfProc.running) dfProc.running = true
        }
    }
}
