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

// ── Per-app mixer ─────────────────────────────────────────────────────────────
// `props` is a stream PwNode's `properties` map (filled once the node is tracked).

// Apps playing audio; capture streams (cava, recorders) are Stream/Input/Audio.
function isPlaybackStream(props) {
    return props?.["media.class"] === "Stream/Output/Audio"
}

function appName(props, nodeName) {
    return props?.["application.name"] || props?.["application.process.binary"] || nodeName || "Unknown app"
}

// Placeholder media names some clients send instead of what is playing.
const GENERIC_MEDIA_NAMES = ["playback", "playback stream", "audio stream", "audiostream", "output"]

// What the app is playing: "Artist — Title", the title, or the media name (a file path
// becomes its file name). Empty when it would only repeat the app name or a placeholder.
function appDetail(props) {
    const title = props?.["media.title"] ?? ""
    const artist = props?.["media.artist"] ?? ""
    if (title) return artist ? artist + " — " + title : title
    let media = String(props?.["media.name"] ?? "")
    if (media.startsWith("/")) media = media.slice(media.lastIndexOf("/") + 1)
    if (!media || media === props?.["application.name"] || GENERIC_MEDIA_NAMES.includes(media.toLowerCase())) return ""
    return media
}

// Icon theme name; last resort is the app name as an icon id (Spotify sends nothing else).
function appIconName(props) {
    return props?.["application.icon-name"] || props?.["application.process.binary"]
        || String(props?.["application.name"] ?? "").trim().toLowerCase().replace(/\s+/g, "-")
}
