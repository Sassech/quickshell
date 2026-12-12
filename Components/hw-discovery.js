.pragma library

// Hardware discovery selection logic: picks devices by attribute, never by a fixed
// name or index, so it works across machines. Tested by scripts/tests/tst_hw_discovery.qml.

// "/proc/cpuinfo" model name line (or bare value) → short display name.
function cleanCpuModel(line) {
    let s = String(line ?? "")
    const sep = s.indexOf(":")
    if (sep !== -1) s = s.substring(sep + 1)
    return s.replace(/\(R\)|\(TM\)/g, "")
            .replace(/\b\d+(st|nd|rd|th) Gen\s+/, "")
            .replace(/\s+CPU\b/, "")
            .replace(/\s*@\s*[0-9.]+\s*GHz/, "")
            .replace(/\s+/g, " ")
            .trim()
}

// Battery discovery: lines "<dir>|<type>|<power_now>|<current_now>|<voltage_now>" (1 = present).
// Only type "Battery" counts (USB-C "ucsi" supplies also expose current_now/voltage_now).
// source: "power" (power_now), "vi" (current_now × voltage_now) or "" (no power reading).
function pickBattery(text) {
    for (const line of String(text ?? "").split("\n")) {
        const f = line.trim().split("|")
        if (f.length < 5 || f[1] !== "Battery") continue
        const source = f[2] === "1" ? "power" : (f[3] === "1" && f[4] === "1") ? "vi" : ""
        return { path: f[0], source: source }
    }
    return { path: "", source: "" }
}

// Fan discovery: lines "<hwmon name>|<dir>|<indices with fanN_input>|<indices with fanN_max>".
// One source per machine: the Dell exposes the same fans through dell_smm and alienware_wmi.
// GPU drivers report the graphics card fan, not the system fans. The UI shows up to 2 fans.
const _gpuHwmon = ["amdgpu", "radeon", "nouveau", "nvidia", "i915", "xe"]
const _fanPriority = ["dell_smm", "thinkpad", "asus", "alienware_wmi", "awcc"]

function pickFanSource(text) {
    let best = null
    for (const line of String(text ?? "").split("\n")) {
        const f = line.trim().split("|")
        if (f.length < 4 || _gpuHwmon.indexOf(f[0]) !== -1) continue
        const inputs = f[2].split(",").filter(s => s !== "").map(Number)
        if (inputs.length === 0) continue
        const maxes = f[3].split(",").filter(s => s !== "").map(Number)
        const rank = _fanPriority.indexOf(f[0])
        const cand = {
            rank: rank === -1 ? _fanPriority.length : rank,
            path: f[1],
            fans: inputs.slice(0, 2).map(i => ({ index: i, hasMax: maxes.indexOf(i) !== -1 }))
        }
        if (!best || cand.rank < best.rank) best = cand
    }
    return best ? { path: best.path, fans: best.fans } : { path: "", fans: [] }
}

// RPM → percent of fanN_max; -1 when there is no max (show RPM only, never an invented %).
function fanPercent(rpm, max) {
    return max > 0 ? Math.round(rpm * 100 / max) : -1
}

// GPU discovery: lines "<card dir>|<vendor>|<driver>|<boot_vga>|<gpu_busy_percent>" (1 = present).
// The proprietary nvidia driver is read through nvidia-smi ("smi"); otherwise only cards that
// expose gpu_busy_percent (amdgpu) have metrics ("sysfs"). nouveau and i915 expose none, so no
// card is chosen rather than showing invented values. The discrete card (boot_vga 0) wins.
function pickGpu(text) {
    let best = null
    for (const line of String(text ?? "").split("\n")) {
        const f = line.trim().split("|")
        if (f.length < 5) continue
        const backend = f[2] === "nvidia" ? "smi" : f[4] === "1" ? "sysfs" : ""
        if (!backend) continue
        const rank = (backend === "smi" ? 0 : 2) + (f[3] === "1" ? 1 : 0)
        if (!best || rank < best.rank) best = { rank: rank, path: f[0], backend: backend }
    }
    return best ? { path: best.path, backend: best.backend } : { path: "", backend: "" }
}

// GPU sysfs poll: raw contents of device/{vendor,gpu_busy_percent,mem_info_vram_used,
// mem_info_vram_total} of the chosen card; a missing file is "". VRAM is in bytes.
function parseGpuSysfs(vendor, busy, vramUsed, vramTotal) {
    const v = String(vendor ?? "").trim()
    let name = "GPU"
    if      (v.indexOf("10de") !== -1) name = "NVIDIA"
    else if (v.indexOf("8086") !== -1) name = "Intel"
    else if (v.indexOf("1002") !== -1) name = "AMD"

    const digits = String(busy ?? "").replace(/[^0-9]/g, "")
    const mb = raw => {
        const n = parseInt(String(raw ?? "").trim())
        return isNaN(n) ? 0 : Math.round(n / 1048576)
    }
    return {
        name: name,
        percent: digits ? parseInt(digits) : -1,
        vramUsedMb: mb(vramUsed),
        vramTotalMb: mb(vramTotal)
    }
}

// Discovery bundle (scripts/hw-discovery.sh): each section starts with a "@@<name>" line and
// its body runs until the next header. Returns { name: body } with bodies joined by "\n";
// text before the first header is ignored and missing sections stay undefined.
function splitSections(text) {
    const sections = {}
    let current = null
    let buffer = []
    for (const line of String(text ?? "").replace(/\n$/, "").split("\n")) {
        const m = /^@@([a-z]+)$/.exec(line)
        if (m) {
            if (current !== null) sections[current] = buffer.join("\n")
            current = m[1]
            buffer = []
        } else if (current !== null) {
            buffer.push(line)
        }
    }
    if (current !== null) sections[current] = buffer.join("\n")
    return sections
}

// Disk discovery: line "<block dev>|<model>|<firmware>|<temp1_input path>" for the device holding /.
// NVMe reads device/firmware_rev and its hwmon; SATA reads device/rev and drivetemp (when loaded).
function parseDisk(text) {
    const f = String(text ?? "").trim().split("|")
    if (f.length < 4 || !f[0]) return { model: "", firmware: "", tempPath: "" }
    const model = f[1].trim()
    const firmware = f[2].trim()
    return {
        model: model || (f[0].startsWith("nvme") ? "NVMe SSD" : "Disk"),
        firmware: firmware || "N/A",
        tempPath: f[3].trim()
    }
}
