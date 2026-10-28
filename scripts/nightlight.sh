#!/usr/bin/env bash
# nightlight.sh on | off | toggle | status | restore | temperature [K] — warm screen with hyprsunset.
#
# hyprsunset runs in its own transient user unit (qs-nightlight.service), so turning it off
# is a plain stop and its exit puts the normal colors back. The choice is saved in
# config/nightlight; Quickshell runs `restore` at startup to bring it back.
# `temperature` prints the saved temperature (default 4000 K); `temperature K` saves a new
# one (1000-6500) and applies it live when the night light is on.
# Exit 1 = hyprsunset missing or failed to start (choice unchanged), 2 = usage error.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_FILE="${NIGHTLIGHT_STATE:-$ROOT/config/nightlight}"
UNIT=qs-nightlight
TEMP_FILE="${NIGHTLIGHT_TEMP_STATE:-$ROOT/config/nightlight-temperature}"
DEFAULT_TEMPERATURE=4000
MIN_TEMPERATURE=1000
MAX_TEMPERATURE=6500

usage() { echo "usage: nightlight.sh on | off | toggle | status | restore | temperature [K]" >&2; exit 2; }

running() { systemctl --user is-active --quiet "$UNIT.service" 2>/dev/null; }

save() { mkdir -p "$(dirname "$STATE_FILE")"; printf '%s\n' "$1" > "$STATE_FILE"; }

# Saved temperature, or the default when the file is missing or holds garbage.
temperature() {
    local t
    t="$(cat "$TEMP_FILE" 2>/dev/null)"
    if [[ "$t" =~ ^[1-9][0-9]*$ ]] && (( t >= MIN_TEMPERATURE && t <= MAX_TEMPERATURE )); then
        echo "$t"
    else
        echo "$DEFAULT_TEMPERATURE"
    fi
}

set_temperature() {
    local t="$1"
    [[ "$t" =~ ^[1-9][0-9]*$ ]] && (( t >= MIN_TEMPERATURE && t <= MAX_TEMPERATURE )) || {
        echo "nightlight: temperature must be $MIN_TEMPERATURE-$MAX_TEMPERATURE K" >&2
        exit 2
    }
    mkdir -p "$(dirname "$TEMP_FILE")"
    printf '%s\n' "$t" > "$TEMP_FILE"
    running || return 0
    # Live change over hyprsunset's IPC; restart the unit if that is not reachable.
    hyprctl hyprsunset temperature "$t" > /dev/null 2>&1 && return 0
    systemctl --user stop "$UNIT.service" 2>/dev/null
    start
}

start() {
    running && return 0
    command -v hyprsunset > /dev/null || { echo "nightlight: hyprsunset is not installed" >&2; return 1; }
    # A failed earlier run would make systemd-run refuse the unit name.
    systemctl --user reset-failed "$UNIT.service" 2>/dev/null
    systemd-run --user --unit="$UNIT" --collect --quiet hyprsunset -t "$(temperature)" > /dev/null || {
        echo "nightlight: could not start hyprsunset" >&2
        return 1
    }
}

turn_on() { start && save on; }

turn_off() {
    systemctl --user stop "$UNIT.service" 2>/dev/null
    save off
}

case "${1:-}" in
    on)      turn_on ;;
    off)     turn_off ;;
    toggle)  if running; then turn_off; else turn_on; fi ;;
    status)  if running; then echo on; else echo off; fi ;;
    restore) if [[ "$(cat "$STATE_FILE" 2>/dev/null)" == on ]]; then start; fi ;;
    temperature)
        if [[ $# -gt 2 ]]; then usage; elif [[ -n "${2:-}" ]]; then set_temperature "$2"; else temperature; fi ;;
    *)       usage ;;
esac
