// Screen recording settings (config/recorder.json), shared by RecorderSettings.qml and
// the capture modal. Defaults and fallbacks mirror scripts/screenrecord.sh.

const FPS_CHOICES = [30, 60, 120]

function normalize(raw) {
    const s = (raw && typeof raw === "object") ? raw : {}
    const audio = (s.audio && typeof s.audio === "object") ? s.audio : {}
    const apps = Array.isArray(audio.apps) ? audio.apps : []
    return {
        monitor: (typeof s.monitor === "string" && s.monitor !== "") ? s.monitor : "focused",
        codec: s.codec === "h264" ? "h264" : "hevc",
        fps: FPS_CHOICES.indexOf(s.fps) >= 0 ? s.fps : 60,
        cfr: s.cfr !== false,
        container: s.container === "mp4" ? "mp4" : "mkv",
        audio: {
            system: audio.system === true,
            mic: audio.mic === true,
            apps: apps.filter((a, i) => typeof a === "string" && a !== "" && apps.indexOf(a) === i)
        }
    }
}

function parse(text) {
    try {
        return normalize(JSON.parse(text))
    } catch (e) {
        return normalize(null)
    }
}

function hasAudio(s) {
    return s.audio.system || s.audio.mic || s.audio.apps.length > 0
}

function toggleApp(apps, name) {
    return apps.indexOf(name) >= 0 ? apps.filter(a => a !== name) : apps.concat([name])
}

// Apps playing right now, then saved apps that are not playing (so they can be unticked).
function appChoices(playing, saved) {
    const out = []
    for (const name of playing.concat(saved))
        if (out.indexOf(name) < 0) out.push(name)
    return out
}

function monitorChoices(outputs) {
    return ["focused"].concat(outputs)
}
