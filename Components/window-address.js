.pragma library

// Hyprland's IPC JSON (HyprlandToplevel.lastIpcObject) reports addresses as "0x…";
// HyprlandToplevel.address may report them without the prefix. Tested by scripts/tests/tst_window_address.qml.
function normalize(address) {
    return String(address ?? "").trim().toLowerCase().replace(/^0x/, "")
}

function sameAddress(a, b) {
    const na = normalize(a)
    return na !== "" && na === normalize(b)
}
