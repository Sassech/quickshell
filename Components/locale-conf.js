.pragma library

// /etc/locale.conf (systemd-localed, KEY=value lines, optional quotes).
// Tested by scripts/tests/tst_locale_conf.qml.

// The LANG value without quotes, or "" when the file has none.
function parseLang(text) {
    let lang = ""
    for (const raw of String(text ?? "").split("\n")) {
        const line = raw.trim()
        if (!line.startsWith("LANG=")) continue
        lang = line.substring("LANG=".length).trim().replace(/^(["'])(.*)\1$/, "$2")
    }
    return lang
}
