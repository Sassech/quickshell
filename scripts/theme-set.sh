#!/usr/bin/env bash
# theme-set.sh — choose where the shell palette comes from and regenerate Theme.qml + the lockscreen palette.
# The choice is persisted in config/theme-source (`matugen` or `hyde:<theme>`) and honored by
# wallpaper-set.sh, so a wallpaper change keeps a HyDE palette. See docs/HYDE-PORT.md §3.
# A HyDE theme is also applied to kitty, Hyprland borders and GTK/icons (desktop-theme.sh);
# going back to matugen restores those settings. That step never undoes the palette change.
#
# Usage: theme-set.sh matugen | hyde <theme> | current
#   <theme> is the hyde-themes branch name, e.g. Catppuccin-Mocha; it is fetched when missing.
#   Exit 2 = usage error.
set -euo pipefail

QS_DIR="$HOME/.config/quickshell"
SOURCE_FILE="$QS_DIR/config/theme-source"
HYDE_SCRIPT="$QS_DIR/scripts/hyde-theme.sh"
WALLPAPER_SCRIPT="$QS_DIR/scripts/wallpaper-set.sh"
DESKTOP_SCRIPT="$QS_DIR/scripts/desktop-theme.sh"

usage() {
    echo "Usage: $0 matugen | hyde <theme> | current" >&2
}

# Same rule as hyde-theme.sh: branch names only.
valid_name() {
    [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && "$1" != *..* ]]
}

current_source() {
    local src=""
    [[ -f "$SOURCE_FILE" ]] && src=$(tr -d '\n' < "$SOURCE_FILE")
    printf '%s\n' "${src:-matugen}"
}

write_source() {
    local tmp
    mkdir -p "$(dirname "$SOURCE_FILE")"
    tmp="$(mktemp "$SOURCE_FILE.XXXXXX")"
    printf '%s\n' "$1" > "$tmp"
    mv "$tmp" "$SOURCE_FILE"
}

# Persists the new source and regenerates through wallpaper-set.sh (it owns the paths and
# the video-frame handling for matugen). A failed regeneration restores the previous source.
apply_source() {
    local new="$1" had_file=0 previous=""
    if [[ -f "$SOURCE_FILE" ]]; then had_file=1; previous=$(current_source); fi
    write_source "$new"
    if ! bash "$WALLPAPER_SCRIPT" --theme-only; then
        if [[ $had_file -eq 1 ]]; then write_source "$previous"; else rm -f "$SOURCE_FILE"; fi
        echo "❌ Could not apply theme source '$new'; kept '${previous:-matugen}'" >&2
        return 1
    fi
    echo "✅ Theme source: $new"
    sync_desktop "$new"
}

sync_desktop() {
    local src="$1" dir
    if [[ "$src" != hyde:* ]]; then
        bash "$DESKTOP_SCRIPT" restore || echo "⚠️  Desktop settings not fully restored" >&2
    elif dir=$(bash "$HYDE_SCRIPT" path "${src#hyde:}" 2> /dev/null); then
        bash "$DESKTOP_SCRIPT" apply "$dir" || echo "⚠️  Desktop theme not fully applied" >&2
    else
        # Never fall back to restore here: it would drop the settings saved before HyDE.
        echo "⚠️  HyDE theme '${src#hyde:}' not found; desktop settings left as they are" >&2
    fi
}

cmd_hyde() {
    local name="$1"
    if ! bash "$HYDE_SCRIPT" path "$name" > /dev/null 2>&1; then
        bash "$HYDE_SCRIPT" fetch "$name"
    fi
    apply_source "hyde:$name"
}

case "${1:-}" in
    matugen) [[ $# -eq 1 ]] || { usage; exit 2; }; apply_source matugen ;;
    current) [[ $# -eq 1 ]] || { usage; exit 2; }; current_source ;;
    hyde)
        if [[ $# -ne 2 ]] || ! valid_name "$2"; then usage; exit 2; fi
        cmd_hyde "$2"
        ;;
    -h|--help) usage; exit 0 ;;
    *)         usage; exit 2 ;;
esac
