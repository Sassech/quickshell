#!/usr/bin/env bash
# animations.sh — Hyprland animation presets (hypr/animations/<id>.lua).
#
#   list         one "id<TAB>name<TAB>description" line per preset
#   current      the saved preset id ("default" when none or unreadable)
#   set <id>     load the preset into the running Hyprland and save it (while game
#                mode is on it is only saved; gamemode.sh off loads it)
#   apply        load the saved preset again
#
# The choice is saved in config/animation-preset; ~/.config/hypr/config/animations.lua
# reads it at startup. Presets go through `hyprctl eval`, never `hyprctl reload`, which
# would drop the theme's border colors and rounding (applied at runtime).
# Exit 1 = Hyprland rejected the preset (choice unchanged), 2 = usage error.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRESETS_DIR="$ROOT/hypr/animations"
STATE_FILE="${ANIMATION_STATE:-$ROOT/config/animation-preset}"

usage() { echo "usage: animations.sh list | current | set <preset> | apply" >&2; exit 2; }

valid_id() { [[ "$1" =~ ^[a-z0-9-]+$ && -f "$PRESETS_DIR/$1.lua" ]]; }

current() {
    local id=""
    [[ -f "$STATE_FILE" ]] && read -r id < "$STATE_FILE"
    if valid_id "$id"; then echo "$id"; else echo default; fi
}

header() { sed -n "s/^-- $2: //p" "$1" | head -n1; }

load() {
    local out
    # Lua long brackets keep the path literal (no quote can end the string early).
    if ! out=$(hyprctl eval "dofile([==[$PRESETS_DIR/$1.lua]==])" 2>&1) || [[ "$out" != ok* ]]; then
        echo "animations: Hyprland rejected $1: $out" >&2
        return 1
    fi
}

case "${1:-}" in
    list)
        for file in "$PRESETS_DIR"/*.lua; do
            printf '%s\t%s\t%s\n' "$(basename "$file" .lua)" "$(header "$file" name)" "$(header "$file" description)"
        done
        ;;
    current) current ;;
    set)
        [[ $# -eq 2 ]] && valid_id "$2" || usage
        if [[ "$(bash "$ROOT/scripts/gamemode.sh" status)" != on ]]; then load "$2" || exit 1; fi
        mkdir -p "$(dirname "$STATE_FILE")"
        printf '%s\n' "$2" > "$STATE_FILE"
        ;;
    apply) load "$(current)" || exit 1 ;;
    *) usage ;;
esac
