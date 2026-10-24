#!/usr/bin/env bash
# idle-suspend.sh — hypridle's last idle step: suspend only while running on battery.
# On AC (or on a desktop without a battery) an idle session stays awake, so
# downloads, builds and remote sessions keep running; the screens are already off.
# A battery that is not "Discharging" (charging, full, or fed over USB-C) means external power.

set -uo pipefail

POWER_SUPPLY_DIR="${POWER_SUPPLY_DIR:-/sys/class/power_supply}"

for supply in "$POWER_SUPPLY_DIR"/*; do
    [[ "$(cat "$supply/type" 2>/dev/null)" == Battery ]] || continue
    if [[ "$(cat "$supply/status" 2>/dev/null)" == Discharging ]]; then
        exec systemctl suspend
    fi
done
exit 0
