.pragma library

// State files written by the toggle scripts and read by the Control Center.
// Tested by scripts/tests/tst_toggle_state.qml.

// presenceMeansOn: the script creates the file on "on" and deletes it on "off"
// (gamemode.sh stores its restore snapshot there). Otherwise the file holds "on"/"off"
// (nightlight.sh). A file that failed to load is always off.
function isOn(loaded, text, presenceMeansOn) {
    if (!loaded) return false
    if (presenceMeansOn) return true
    return String(text ?? "").trim() === "on"
}

// Mirrors `nightlight.sh temperature`: a positive integer inside [min, max], else fallback.
function savedTemperature(text, min, max, fallback) {
    const t = String(text ?? "").trim()
    if (!/^[1-9][0-9]*$/.test(t)) return fallback
    const k = parseInt(t)
    return k >= min && k <= max ? k : fallback
}
