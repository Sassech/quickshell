#!/usr/bin/env bash
# Tests for scripts/idle-suspend.sh with a fake power_supply tree and a stubbed systemctl.
# Run: bash scripts/tests/idle-suspend.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/idle-suspend.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
printf '#!/usr/bin/env bash\necho "systemctl $*" >> "$CALL_LOG"\n' > "$BIN/systemctl"
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG"

# supply <dir> <name> <type> [status]
supply() {
    mkdir -p "$1/$2"; printf '%s\n' "$3" > "$1/$2/type"
    [[ -n "${4:-}" ]] && printf '%s\n' "$4" > "$1/$2/status"
}

echo "idle-suspend.sh"

PS="$WORK/on-ac"; supply "$PS" ADP1 Mains; supply "$PS" BAT0 Battery Full
: > "$LOG"; POWER_SUPPLY_DIR="$PS" bash "$SCRIPT"
check "on AC it exits 0" test $? -eq 0
check "on AC it never suspends" test ! -s "$LOG"

PS="$WORK/on-bat"; supply "$PS" AC Mains; supply "$PS" BAT0 Battery Discharging; supply "$PS" ucsi-source-psy-USBC000:001 USB Discharging
: > "$LOG"; POWER_SUPPLY_DIR="$PS" bash "$SCRIPT"
check "on battery it suspends" grep -qx "systemctl suspend" "$LOG"

# Charging over USB-C: the battery is the source of truth, not the adapter name.
PS="$WORK/usb-c"; supply "$PS" BAT0 Battery Charging
: > "$LOG"; POWER_SUPPLY_DIR="$PS" bash "$SCRIPT"
check "while charging over USB-C it never suspends" test ! -s "$LOG"

PS="$WORK/desktop"; mkdir -p "$PS"
: > "$LOG"; POWER_SUPPLY_DIR="$PS" bash "$SCRIPT"
check "without any battery (desktop) it never suspends" test ! -s "$LOG"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
