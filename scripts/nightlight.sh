#!/usr/bin/env bash
# nightlight.sh on | off | toggle | status | restore — warm screen with hyprsunset.
#
# hyprsunset runs at 4000 K in its own transient user unit (qs-nightlight.service), so
# turning it off is a plain stop and its exit puts the normal colors back. The choice is
# saved in config/nightlight; Quickshell runs `restore` at startup to bring it back.
# Exit 1 = hyprsunset missing or failed to start (choice unchanged), 2 = usage error.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_FILE="${NIGHTLIGHT_STATE:-$ROOT/config/nightlight}"
UNIT=qs-nightlight
TEMPERATURE=4000

usage() { echo "usage: nightlight.sh on | off | toggle | status | restore" >&2; exit 2; }

running() { systemctl --user is-active --quiet "$UNIT.service" 2>/dev/null; }

save() { mkdir -p "$(dirname "$STATE_FILE")"; printf '%s\n' "$1" > "$STATE_FILE"; }

start() {
    running && return 0
    command -v hyprsunset > /dev/null || { echo "nightlight: hyprsunset is not installed" >&2; return 1; }
    # A failed earlier run would make systemd-run refuse the unit name.
    systemctl --user reset-failed "$UNIT.service" 2>/dev/null
    systemd-run --user --unit="$UNIT" --collect --quiet hyprsunset -t "$TEMPERATURE" > /dev/null || {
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
    *)       usage ;;
esac
