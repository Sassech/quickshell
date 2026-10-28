.pragma library

// qs-helper window-list reports Hyprland addresses as "0x…"; Quickshell's Hyprland IPC
// toplevels may report them without the prefix. Tested by scripts/tests/tst_window_address.qml.
function normalize(address) {
    return String(address ?? "").trim().toLowerCase().replace(/^0x/, "")
}

function sameAddress(a, b) {
    const na = normalize(a)
    return na !== "" && na === normalize(b)
}
