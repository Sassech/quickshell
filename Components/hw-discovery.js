.pragma library

// Hardware discovery selection logic: picks devices by attribute, never by a fixed
// name or index (PORTABILITY.md §1). Tested by scripts/tests/tst_hw_discovery.qml.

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
