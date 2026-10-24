pragma Singleton
import QtQuick

// Paths — resolved once, shared by all widgets and modals.
// Eliminates 17 duplicate Qt.resolvedUrl() calls across the codebase.
QtObject {
    readonly property string scripts: Qt.resolvedUrl("../scripts").toString().replace("file://", "")
    readonly property string config:  Qt.resolvedUrl("../config").toString().replace("file://", "")

    // theme-set.sh argv for a theme name: `matugen` or a hyde-themes branch
    // (shared by the theme picker and the `theme` IPC command).
    function themeSetCommand(name) {
        return name === "matugen"
            ? ["bash", scripts + "/theme-set.sh", "matugen"]
            : ["bash", scripts + "/theme-set.sh", "hyde", name]
    }
}
