.pragma library

// Pure audio-device helpers (no Quickshell types), shared through AudioSettings and tested
// by scripts/tests/tst_audio_devices.qml.

// PipeWire's node.nick holds the monitor's EDID name for HDMI/DisplayPort ("LG ULTRAGEAR")
// and the product name for USB/Bluetooth, so new devices get a real name without a table.
function deviceLabel(nick, desc, name) {
    const usable = s => typeof s === "string" && s !== "" && s !== "(null)"
    if (usable(nick)) return nick
    if (usable(desc)) return desc
    var n = (name || "")
        .replace(/^alsa_(output|input)\./, "")
        .replace(/^bluez_(output|input)\.[0-9A-Fa-f:_]+$/, "Bluetooth")
        .replace(/^bluez_(output|input)\./, "Bluetooth: ")
        .replace(/pci-[0-9a-f]{4}_[0-9a-f]{2}_[0-9a-f]{2}\.\d+\./, "")
        .replace(/usb-[^.]+\./, "USB: ")
        .replace(/[-_.]+/g, " ").trim()
    return n.replace(/\b\w/g, c => c.toUpperCase())
}

// A sink/source from `pactl --format=json list` is usable unless all its ports need a
// cable (HDMI/DisplayPort) and none is plugged in.
function portsAvailable(dev) {
    const ports = dev?.ports ?? []
    if (ports.length === 0) return true
    return ports.some(port => {
        const av = String(port.availability ?? "").toLowerCase()
        const type = String(port.type ?? "").toLowerCase()
        return (type !== "hdmi" && type !== "displayport") || av !== "not available"
    })
}

// Output after `current` among `outputs` whose name is in `usableNames`; null when there is
// nothing to switch to. An unusable `current` starts the cycle at the first usable output.
function nextOutput(outputs, current, usableNames) {
    const usable = (outputs ?? []).filter(n => (usableNames ?? []).includes(n?.name))
    if (usable.length < 2) return null
    const cur = usable.indexOf(current)
    return usable[(cur + 1) % usable.length]
}

