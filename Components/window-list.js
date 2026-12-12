.pragma library

// Alt-tab window list (Modals/WindowSwitcher.qml): Hyprland clients in most-recently-used
// order with the name and icon of their desktop app. Apps are plain objects
// { id, name, icon, startupClass } taken from Quickshell's DesktopEntries.
// Tested by scripts/tests/tst_window_list.qml.

// "org.qbittorrent.qBittorrent" -> "qBittorrent".
function lastSegment(s) {
    const str = String(s ?? "")
    const i = str.lastIndexOf(".")
    return i >= 0 ? str.substring(i + 1) : str
}

function _eq(a, b) {
    return String(a ?? "").toLowerCase() === String(b ?? "").toLowerCase()
}

// StartupWMClass first, then the desktop id, then the class's last segment against the
// id's last segment, an AppImage id suffix ("appimagekit_…-qBittorrent") or the name.
function resolveApp(cls, apps) {
    if (!cls || !Array.isArray(apps)) return null
    const seg = lastSegment(cls)
    const rules = [
        a => !!a.startupClass && _eq(a.startupClass, cls),
        a => _eq(a.id, cls),
        a => _eq(lastSegment(a.id), seg)
             || String(a.id ?? "").toLowerCase().endsWith("-" + seg.toLowerCase())
             || _eq(a.name, seg)
    ]
    for (const rule of rules) {
        const hit = apps.find(rule)
        if (hit) return hit
    }
    return null
}

// Icon names to try in order: the app's icon, then the class as-is, lowercased, and its
// lowercased last segment. Duplicates and empty names are dropped.
function iconNames(cls, app) {
    const out = []
    for (const n of [app?.icon, cls, String(cls ?? "").toLowerCase(), lastSegment(cls).toLowerCase()]) {
        if (n && out.indexOf(n) === -1) out.push(n)
    }
    return out
}

// clients: [{ address, class, title, focusHistoryID, mapped }] (Hyprland lastIpcObject).
// iconFor(names) returns an image source for the first name that resolves, or "".
function entries(clients, apps, iconFor) {
    const mapped = (Array.isArray(clients) ? clients : [])
        .filter(c => c && c.mapped && c.address)
        .map((c, i) => ({ c: c, i: i }))
    // Stable sort: equal focusHistoryID keeps Hyprland's order.
    mapped.sort((x, y) => (x.c.focusHistoryID - y.c.focusHistoryID) || (x.i - y.i))
    return mapped.map(({ c }) => {
        const app = resolveApp(c.class, apps)
        return {
            address: c.address,
            class: c.class ?? "",
            title: c.title ?? "",
            appName: app ? app.name : (c.class ?? ""),
            iconSource: iconFor(iconNames(c.class, app)) || ""
        }
    })
}
