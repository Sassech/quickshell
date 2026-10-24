#!/usr/bin/env bash
# battery-notify.sh <status> <percent> — battery warnings, called by shell.qml on every
# UPower change (status is SysData.batStatus: Charging, Discharging, Full, ...).
#
#   Discharging ≤ 20%  "Battery low", repeated every 5% lower.
#   Discharging ≤ 5%   "Battery critical" and a 120 s user timer that runs idle-suspend.sh,
#                      which suspends only if the battery is still discharging.
#   Charging    ≥ 80%  "Unplug the charger", repeated every 5% higher.
#   Full               "Battery full", once per charge (not when already full at login).
# Leaving Discharging cancels the suspend timer. State lives in $XDG_RUNTIME_DIR, so a
# reboot starts fresh. Exit 2 = usage error.

set -uo pipefail

LOW=20 CRITICAL=5 UNPLUG=80 STEP=5 SUSPEND_DELAY=120
TIMER=qs-battery-critical
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${BATTERY_NOTIFY_STATE:-${XDG_RUNTIME_DIR:-/tmp}/quickshell/battery-notify}"

usage() { echo "usage: battery-notify.sh <status> <percent 0-100>" >&2; exit 2; }
[[ $# -eq 2 ]] || usage
status="$1" percent="$2"
[[ "$percent" =~ ^[0-9]{1,3}$ ]] && (( 10#$percent <= 100 )) || usage
percent=$((10#$percent))

# State: previous status, last percentage warned about, full already announced (0/1).
prev_status="" last=-1 full_done=0
[[ -f "$STATE_FILE" ]] && read -r prev_status last full_done < "$STATE_FILE"
[[ "$last" =~ ^-?[0-9]+$ ]] || last=-1
[[ "$full_done" == 1 ]] || full_done=0
# First reading of the session (login, Quickshell restart): a battery already full is not news.
[[ -z "$prev_status" && "$status" == Full ]] && full_done=1

notify() { notify-send -a Battery -u "$1" -i "$2" "$3" "$4" 2>/dev/null || true; }

if [[ "$status" != "$prev_status" ]]; then
    if [[ "$status" == Discharging ]]; then
        last=$((100 + STEP)) full_done=0
    else
        last=-1
        [[ "$prev_status" == Discharging ]] && systemctl --user stop "$TIMER.timer" 2>/dev/null
    fi
fi

if [[ "$status" == Discharging ]]; then
    if (( percent <= CRITICAL )); then
        if ! systemctl --user is-active --quiet "$TIMER.timer" 2>/dev/null; then
            systemd-run --user --unit="$TIMER" --on-active="$SUSPEND_DELAY" "$SCRIPTS_DIR/idle-suspend.sh" > /dev/null 2>&1
            notify critical battery-caution "Battery critical" \
                "Battery at $percent%. Suspending in 2 minutes unless you connect the charger."
            last=$percent
        fi
    elif (( percent <= LOW && last - percent >= STEP )); then
        notify normal battery-low "Battery low" "Battery at $percent%. Connect the charger."
        last=$percent
    fi
elif [[ "$status" == Full ]]; then
    if (( ! full_done )); then
        notify normal battery-full-charged "Battery full" "You can unplug the charger."
        full_done=1
    fi
elif [[ "$status" == Charging ]] && (( percent >= UNPLUG && percent - last >= STEP )); then
    notify normal battery-good-charging "Unplug the charger" "Battery at $percent%. You can unplug the charger."
    last=$percent
fi

mkdir -p "$(dirname "$STATE_FILE")"
printf '%s %s %s\n' "$status" "$last" "$full_done" > "$STATE_FILE"
