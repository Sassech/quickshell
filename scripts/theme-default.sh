#!/usr/bin/env bash
# theme-default.sh — first-install theme: Catppuccin Mocha with a random wallpaper of its own.
# Called by install.sh as the real user; it needs no graphical session.
#
# Usage: theme-default.sh   (no arguments; exit 2 = usage error)
#   - Copies Components/Theme.default.qml to Theme.qml when it is missing: the shell cannot start
#     without a palette, and Theme.qml is generated per machine (not versioned).
#   - Only when no theme was chosen yet (no config/theme-source): fetches the theme, picks one of its
#     wallpapers at random and regenerates the palette (wallpaper-set.sh --theme-only).
#     The wallpaper is painted, and GTK/icons/kitty applied, by `wallpaper-set.sh --restore`
#     on the first Hyprland start. Doing that here would save desktop-theme.orig without a session.
#   An offline install keeps matugen (no theme-source) and still exits 0.
set -euo pipefail

QS_DIR="$HOME/.config/quickshell"
CONFIG_DIR="$QS_DIR/config"
THEME_FILE="$QS_DIR/Components/Theme.qml"
DEFAULT_THEME_FILE="$QS_DIR/Components/Theme.default.qml"
HYDE_SCRIPT="$QS_DIR/scripts/hyde-theme.sh"
WALLPAPER_SCRIPT="$QS_DIR/scripts/wallpaper-set.sh"
THEME="Catppuccin-Mocha"

usage() {
    echo "Usage: $0" >&2
}

# Atomic write: a half-written file would be read by the shell or the next login.
write_file() {
    local tmp
    tmp="$(mktemp "$1.XXXXXX")"
    printf '%s\n' "$2" > "$tmp"
    mv "$tmp" "$1"
}

[[ $# -eq 0 ]] || { usage; exit 2; }

mkdir -p "$CONFIG_DIR"
if [[ ! -f "$THEME_FILE" ]]; then
    cp "$DEFAULT_THEME_FILE" "$THEME_FILE"
fi

if [[ -f "$CONFIG_DIR/theme-source" ]]; then
    echo "Theme already chosen ($(tr -d '\n' < "$CONFIG_DIR/theme-source")); left as is"
    exit 0
fi

if ! dir=$(bash "$HYDE_SCRIPT" path "$THEME" 2> /dev/null); then
    if ! bash "$HYDE_SCRIPT" fetch "$THEME" > /dev/null; then
        echo "⚠️  Could not fetch $THEME; the palette will come from the wallpaper (matugen)" >&2
        exit 0
    fi
    dir=$(bash "$HYDE_SCRIPT" path "$THEME")
fi

# The pipeline is wrapped so an empty folder (find/shuf closing early) cannot trip pipefail.
wall="$( { find "$dir/wallpapers" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \) \
    2> /dev/null || true; } | shuf -n 1)"
if [[ -z "$wall" ]]; then
    echo "⚠️  $THEME has no wallpapers; the palette will come from the wallpaper (matugen)" >&2
    exit 0
fi

write_file "$CONFIG_DIR/theme-source" "hyde:$THEME"
write_file "$CONFIG_DIR/current-wallpaper" "$wall"
# Empty map: --restore gives every monitor current-wallpaper.
[[ -f "$CONFIG_DIR/wallpaper-monitors.json" ]] || write_file "$CONFIG_DIR/wallpaper-monitors.json" "{}"

if ! bash "$WALLPAPER_SCRIPT" --theme-only; then
    echo "⚠️  Palette not regenerated; the next login (wallpaper-set.sh --restore) retries it" >&2
fi
echo "✅ Default theme: $THEME, wallpaper $(basename "$wall")"
