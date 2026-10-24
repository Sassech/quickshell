#!/usr/bin/env bash
# gamemode.sh on | off | toggle | status — Hyprland game/battery mode.
#
# On: no gaps, 1 px borders, no rounding, shadows, blur or animations (HyDE's
# efficiency workflow). The values in use are saved first and `off` puts them back,
# then reloads the chosen animation preset. Nothing goes through `hyprctl reload`,
# which would drop the theme's runtime border colors and rounding.
# State lives in $XDG_RUNTIME_DIR, so a reboot always starts with game mode off.
# Exit 1 = Hyprland could not be read or rejected the change (state unchanged), 2 = usage.

set -uo pipefail

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${GAMEMODE_STATE:-${XDG_RUNTIME_DIR:-/tmp}/quickshell/gamemode}"

ON_LUA='{ general = { gaps_in = 0, gaps_out = 0, border_size = 1 }, decoration = { rounding = 0, shadow = { enabled = false }, blur = { enabled = false } }, animations = { enabled = false } }'

usage() { echo "usage: gamemode.sh on | off | toggle | status" >&2; exit 2; }

hypr_eval() {
    local out
    if ! out=$(hyprctl eval "hl.config($1)" 2>&1) || [[ "$out" != ok* ]]; then
        echo "gamemode: Hyprland rejected the change: $out" >&2
        return 1
    fi
}

# option <name> <int|bool|gap>: the current value as a Lua literal, or failure.
option() {
    local line
    line=$(hyprctl getoption "$1" 2>/dev/null | head -n1)
    case "$2" in
        int)  [[ "$line" =~ ^int:\ (-?[0-9]+)$ ]] && echo "${BASH_REMATCH[1]}" ;;
        bool) [[ "$line" =~ ^bool:\ (true|false)$ ]] && echo "${BASH_REMATCH[1]}" ;;
        gap)  [[ "$line" =~ ^css\ gap\ data:\ ([0-9]+)\ ([0-9]+)\ ([0-9]+)\ ([0-9]+)$ ]] &&
                  echo "{ top = ${BASH_REMATCH[1]}, right = ${BASH_REMATCH[2]}, bottom = ${BASH_REMATCH[3]}, left = ${BASH_REMATCH[4]} }" ;;
    esac
}

snapshot() {
    local gi go bs ro sh bl an
    gi=$(option general:gaps_in gap) && go=$(option general:gaps_out gap) &&
        bs=$(option general:border_size int) && ro=$(option decoration:rounding int) &&
        sh=$(option decoration:shadow:enabled bool) && bl=$(option decoration:blur:enabled bool) &&
        an=$(option animations:enabled bool) || return 1
    echo "{ general = { gaps_in = $gi, gaps_out = $go, border_size = $bs }, decoration = { rounding = $ro, shadow = { enabled = $sh }, blur = { enabled = $bl } }, animations = { enabled = $an } }"
}

turn_on() {
    [[ -f "$STATE_FILE" ]] && return 0
    local restore
    restore=$(snapshot) || { echo "gamemode: could not read the current Hyprland options" >&2; return 1; }
    hypr_eval "$ON_LUA" || return 1
    mkdir -p "$(dirname "$STATE_FILE")"
    printf '%s\n' "$restore" > "$STATE_FILE"
}

turn_off() {
    [[ -f "$STATE_FILE" ]] || return 0
    hypr_eval "$(cat "$STATE_FILE")" || return 1
    rm -f "$STATE_FILE"
    bash "$SCRIPTS_DIR/animations.sh" apply
}

case "${1:-}" in
    on)     turn_on ;;
    off)    turn_off ;;
    toggle) if [[ -f "$STATE_FILE" ]]; then turn_off; else turn_on; fi ;;
    status) if [[ -f "$STATE_FILE" ]]; then echo on; else echo off; fi ;;
    *)      usage ;;
esac
