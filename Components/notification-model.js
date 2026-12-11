.pragma library

// Notification toast helpers — pure JS so qmltestrunner can cover them.
// The toast itself lives in Modals/NotificationCard.qml + NotificationStack.qml.

var DEFAULT_DISMISS_MS = 4000
var MIN_TIMEOUT_MS = 1000
// Techo para el timeout que pide la app. Chromium/WhatsApp Web piden 25000 ms
// (kExpireTimeout); sin este techo el toast dura 25 s.
var MAX_TIMEOUT_MS = 6000
// Tope duro de vida de una tarjeta, incluyendo hover y duplicados.
var HARD_MAX_MS = 15000

// Time to keep a toast on screen. `expireTimeout` is the raw freedesktop
// expire_timeout: Quickshell 0.3.x lo entrega en MILISEGUNDOS (aunque su doc
// diga "seconds"). 0/-1/ausente = "usar el default del shell". Critical usa el
// mismo timeout; solo cambia el acento visual.
function timeoutMs(expireTimeout, fallbackMs) {
    const fallback = _clamp(typeof fallbackMs === "number" ? fallbackMs : DEFAULT_DISMISS_MS)
    const ms = Number(expireTimeout)
    if (!isFinite(ms) || ms <= 0) return fallback
    return _clamp(ms)
}

function _clamp(ms) {
    if (!isFinite(ms) || ms <= 0) return DEFAULT_DISMISS_MS
    return Math.min(MAX_TIMEOUT_MS, Math.max(MIN_TIMEOUT_MS, Math.round(ms)))
}

// Deadline absoluto del primer display, nunca más allá del tope duro.
function firstDeadline(now, timeoutMs, hardMaxMs) {
    const limit = isFinite(hardMaxMs) && hardMaxMs > 0 ? hardMaxMs : HARD_MAX_MS
    return now + Math.min(Math.max(1, timeoutMs), limit)
}

// Duplicado: refresca el deadline, pero nunca más allá del tope duro.
function renewDeadline(now, timeoutMs, hardDeadline) {
    return Math.min(now + Math.max(1, timeoutMs), hardDeadline)
}

// Tarjeta pausada: conserva el tiempo restante. Al reanudar se corre el
// deadline por la duración de la pausa; el tope duro no se mueve.
function resumeDeadline(deadline, pausedForMs) {
    return deadline + Math.max(0, pausedForMs)
}

// ¿Debe autocerrarse? El tope duro gana incluso en pausa.
function expired(now, deadline, hardDeadline, paused) {
    if (now >= hardDeadline) return true
    return paused !== true && now >= deadline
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
