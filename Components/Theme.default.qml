pragma Singleton
import QtQuick

// ─────────────────────────────────────────────────────────────────────────────
// Theme.default — Catppuccin Mocha palette, copied to Theme.qml by theme-default.sh when it is missing.
// Theme.qml itself is generated per machine by wallpaper-set.sh and not versioned.
// HyDE theme: Catppuccin-Mocha
// ─────────────────────────────────────────────────────────────────────────────
QtObject {

    // ── HyDE theme palette ─────────────────────────────────────────────
    readonly property color _bg:          "#11111B"   // base color — internal use only
    readonly property color surface1:     "#171722"
    readonly property color surface2:     "#1C1D28"
    readonly property color surface3:     "#22232F"
    readonly property color surface4:     "#282935"
    readonly property color overlay:      "#2B2D39"
    readonly property color muted3:       "#585B70"
    readonly property color muted2:       "#737890"
    readonly property color muted1:       "#A1A8C9"
    readonly property color text:         "#CDD6F4"
    readonly property color accent:       "#CBA6F7"
    readonly property color accentDim:    "#A6ADC8"
    readonly property color accent2:      "#F2D5CF"

    // ── Semantic (theme terminal colors) ──────────────────────────────
    readonly property color error:        "#F38BA8"
    readonly property color warning:      "#F9E2AF"
    readonly property color yellow:       "#F9E2AF"
    readonly property color success:      "#A6E3A1"
    readonly property color sky:          "#94E2D5"
    readonly property color blue:         "#87B0F9"
    readonly property color purple:       "#F5C2E7"

    // ── Computed alpha variants (auto-update from above) ──────────────────
    readonly property color dim:            Qt.rgba(_bg.r, _bg.g, _bg.b, 0.80)
    readonly property color cardBg:         Qt.rgba(_bg.r, _bg.g, _bg.b, 0.91)
    readonly property color cardBg2:        Qt.rgba(_bg.r, _bg.g, _bg.b, 0.60)
    readonly property color cardBg3:        Qt.rgba(_bg.r, _bg.g, _bg.b, 0.97)
    readonly property color scrim:          Qt.rgba(0, 0, 0, 0.55)
    readonly property color accentSurface:  Qt.tint(surface2, Qt.rgba(accent.r,  accent.g,  accent.b,  0.22))
    readonly property color successSurface: Qt.tint(surface2, Qt.rgba(success.r, success.g, success.b, 0.22))
    readonly property color hover:          Qt.rgba(1, 1, 1, 0.08)
    readonly property color hover2:         Qt.rgba(1, 1, 1, 0.20)
    readonly property color surfaceHover:   Qt.rgba(1, 1, 1, 0.08)   // alias for hover — used by TrayIcon hover state
    readonly property color borderSubtle:   Qt.rgba(1, 1, 1, 0.12)   // subtle border — used by TrayIcon tooltip
    readonly property color chipHover:      Qt.rgba(text.r, text.g, text.b, 0.10)   // bar module hover; modules are transparent on their island (HyDE)

    // ── Design tokens (radius, type, spacing) ─────────────────────────────
    readonly property int    radiusSmall:    5
    readonly property int    radius:         10   // Hyprland decoration:rounding
    readonly property int    radiusLarge:    14
    readonly property string fontFamily:     "JetBrainsMono Nerd Font"
    readonly property int    fontSizeXs:     9
    readonly property int    fontSizeSmall:  10
    readonly property int    fontSize:       11
    readonly property int    fontSizeMedium: 12
    readonly property int    fontSizeLarge:  14
    readonly property int    fontSizeXl:     18
    readonly property int    spacingXs:      2
    readonly property int    spacingSmall:   4
    readonly property int    spacing:        8
    readonly property int    spacingLarge:   12
}
