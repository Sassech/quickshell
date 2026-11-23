.pragma library

// Notification toast helpers — pure JS so qmltestrunner can cover them.
// The toast itself lives in Modals/NotificationCard.qml + NotificationStack.qml.

var DEFAULT_DISMISS_MS = 4000
var MIN_TIMEOUT_MS = 1000
var MAX_TIMEOUT_MS = 30000

// Time to keep a toast on screen. Critical notifications get the same auto-close
// as the rest (only the visual accent differs); a toast that never closes is worse
// than a short one. expireTimeout comes from the app in seconds; 0/absent means
// "use the shell default".
function timeoutMs(expireTimeout, fallbackMs) {
    const fallback = _clamp(typeof fallbackMs === "number" ? fallbackMs : DEFAULT_DISMISS_MS)
    const seconds = Number(expireTimeout)
    if (!isFinite(seconds) || seconds <= 0) return fallback
    return _clamp(seconds * 1000)
}

function _clamp(ms) {
    if (!isFinite(ms) || ms <= 0) return DEFAULT_DISMISS_MS
    return Math.min(MAX_TIMEOUT_MS, Math.max(MIN_TIMEOUT_MS, Math.round(ms)))
}

// Resolve a raw notification icon into something IconImage can load.
// Plain names become theme icons; emoji/glyphs (the old "☕" fallback) must NOT be
// handed to IconImage — it tries to open them as files and logs a warning.
function iconSource(raw) {
    const s = String(raw ?? "").trim()
    if (s === "") return ""
    if (/^(file|https?):\/\//.test(s)) return s
    if (s.startsWith("/")) return "file://" + s

    // Custom icon path hint: "image://icon/name?path=/usr/share/app/icons".
    if (s.indexOf("?path=") !== -1) {
        const parts = s.split("?path=")
        const name = parts[0].replace(/^image:\/\/icon\//, "").replace(/^image:\/\/theme\//, "")
        const base = parts[1]
        if (name === "" || !base.startsWith("/")) return ""
        return "file://" + base + "/" + name + ".png"
    }

    var name = s
    if (name.startsWith("image://theme/")) name = name.substring("image://theme/".length)
    else if (name.startsWith("image://icon/")) name = name.substring("image://icon/".length)
    else if (name.startsWith("image://")) {
        const slash = name.indexOf("/", "image://".length)
        name = slash === -1 ? "" : name.substring(slash + 1)
    }

    if (name.startsWith("file://")) return name
    if (name.startsWith("/")) return "file://" + name
    if (name.indexOf("/") !== -1) return "file://" + name
    // Icon names are ASCII identifiers ("spotify", "org.telegram.desktop").
    if (!/^[A-Za-z0-9._+@-]+$/.test(name)) return ""
    return "image://icon/" + name
}

// Normaliza el cuerpo antes de mostrarlo: las apps (WhatsApp Web, mail) mandan
// líneas vacías que empujan el texto real fuera de las 2 líneas visibles y
// encienden "ver más" sin motivo. Se recortan líneas y se descartan las vacías.
function normalizeBody(raw) {
    const s = String(raw ?? "").replace(/\r\n?/g, "\n")
    var out = []
    const lines = s.split("\n")
    for (var i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line !== "") out.push(line)
    }
    return out.join("\n")
}

// Duplicate toasts (same app + summary + body) collapse into a counter.
function isDuplicate(a, b) {
    if (!a || !b) return false
    return (a.app ?? "") === (b.app ?? "")
        && (a.title ?? "") === (b.title ?? "")
        && (a.body ?? "") === (b.body ?? "")
}
