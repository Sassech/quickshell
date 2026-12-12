import QtQuick
import QtTest
import "../../Components/window-list.js" as WindowList

// Alt-tab window list (Modals/WindowSwitcher.qml): MRU order and app matching
// against DesktopEntries. Cases ported from the former qs-helper windows_test.go.
// Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "WindowList"

    readonly property var apps: [
        { id: "com.microsoft.VSCode", name: "Visual Studio Code", icon: "vscode", startupClass: "" },
        { id: "appimagekit_1a2d-qBittorrent", name: "qBittorrent", icon: "qbt", startupClass: "" },
        { id: "firefox", name: "Firefox", icon: "firefox", startupClass: "Navigator" },
        { id: "kitty", name: "kitty", icon: "kitty", startupClass: "" }
    ]

    function nameOf(cls) { const a = WindowList.resolveApp(cls, apps); return a ? a.name : "" }
    function iconOf(cls) { const a = WindowList.resolveApp(cls, apps); return a ? a.icon : "" }

    function test_resolve_by_desktop_id() {
        compare(nameOf("com.microsoft.VSCode"), "Visual Studio Code")
        compare(iconOf("com.microsoft.VSCode"), "vscode")
    }

    function test_resolve_by_startup_class() {
        compare(nameOf("Navigator"), "Firefox")
    }

    function test_resolve_case_insensitive_id() {
        compare(nameOf("KITTY"), "kitty")
    }

    function test_resolve_last_segment_against_appimage_suffix() {
        compare(nameOf("org.qbittorrent.qBittorrent"), "qBittorrent")
        compare(iconOf("org.qbittorrent.qBittorrent"), "qbt")
    }

    function test_resolve_unknown_and_empty() {
        compare(WindowList.resolveApp("unknown.App", apps), null)
        compare(WindowList.resolveApp("", apps), null)
        compare(WindowList.resolveApp("kitty", undefined), null)
    }

    function test_icon_names_prefer_app_icon_then_class_variants() {
        compare(WindowList.iconNames("org.Foo.Bar", { icon: "bar-icon" }),
                ["bar-icon", "org.Foo.Bar", "org.foo.bar", "bar"])
        compare(WindowList.iconNames("kitty", null), ["kitty"])
        compare(WindowList.iconNames("", null), [])
    }

    function test_entries_sort_by_recent_use_and_skip_unmapped() {
        const clients = [
            { address: "0xb", class: "kitty", title: "older",   focusHistoryID: 2, mapped: true },
            { address: "0xa", class: "kitty", title: "current", focusHistoryID: 0, mapped: true },
            { address: "0xc", class: "kitty", title: "hidden",  focusHistoryID: 1, mapped: false },
            { address: "",    class: "kitty", title: "no addr", focusHistoryID: 3, mapped: true }
        ]
        const got = WindowList.entries(clients, apps, names => "image://icon/" + names[0])
        compare(got.length, 2)
        compare(got[0].address, "0xa")
        compare(got[1].address, "0xb")
        compare(got[0].appName, "kitty")
        compare(got[0].title, "current")
        compare(got[0].iconSource, "image://icon/kitty")
    }

    function test_entries_unknown_app_falls_back_to_class() {
        const got = WindowList.entries(
            [{ address: "0x1", class: "Weird.Tool", title: "t", focusHistoryID: 0, mapped: true }],
            apps, () => "")
        compare(got[0].appName, "Weird.Tool")
        compare(got[0].iconSource, "")
    }

    function test_entries_ties_filters_case_and_empty_class() {
        const clients = [
            { address: "0xa1", class: "kitty",         focusHistoryID: 2,  mapped: true },
            { address: "0xa2", class: "kitty",         focusHistoryID: -1, mapped: false },
            { address: "",     class: "kitty",         focusHistoryID: 0,  mapped: true },
            { address: "0xa3", class: "Brave-browser", focusHistoryID: 3,  mapped: true },
            { address: "0xb1", class: "",              focusHistoryID: 1,  mapped: true },
            { address: "0xb2", class: "x",             focusHistoryID: 1,  mapped: true }
        ]
        const got = WindowList.entries(clients,
            [{ id: "brave-browser", name: "Brave Web Browser", icon: "brave-browser", startupClass: "" }], () => "")
        compare(got.map(w => w.address), ["0xb1", "0xb2", "0xa1", "0xa3"])
        compare(got[3].appName, "Brave Web Browser")
        compare(got[0].appName, "")
    }
}
