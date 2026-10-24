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

# State: previous status, last percentage warned about, full already announced (0/1),
# epoch when the suspend timer was armed (0 = not armed). systemd keeps an elapsed
# transient timer "active", so the arm time, not the unit state, says whether it fired.
prev_status="" last=-1 full_done=0 armed_at=0
[[ -f "$STATE_FILE" ]] && read -r prev_status last full_done armed_at < "$STATE_FILE"
[[ "$last" =~ ^-?[0-9]+$ ]] || last=-1
[[ "$full_done" == 1 ]] || full_done=0
[[ "$armed_at" =~ ^[0-9]+$ ]] || armed_at=0
now=$(date +%s)
# First reading of the session (login, Quickshell restart): a battery already full is not news.
[[ -z "$prev_status" && "$status" == Full ]] && full_done=1

notify() { notify-send -a Battery -u "$1" -i "$2" "$3" "$4" 2>/dev/null || true; }

if [[ "$status" != "$prev_status" ]]; then
    if [[ "$status" == Discharging ]]; then
        last=$((100 + STEP)) full_done=0
    else
        last=-1 armed_at=0
        [[ "$prev_status" == Discharging ]] && systemctl --user stop "$TIMER.timer" 2>/dev/null
    fi
fi

if [[ "$status" == Discharging ]]; then
    if (( percent <= CRITICAL )); then
        if (( now - armed_at > SUSPEND_DELAY )); then
            # An elapsed or leftover unit would make systemd-run refuse the name.
            systemctl --user stop "$TIMER.timer" 2>/dev/null
            systemctl --user reset-failed "$TIMER.service" "$TIMER.timer" 2>/dev/null
            if err=$(systemd-run --user --unit="$TIMER" --on-active="$SUSPEND_DELAY" "$SCRIPTS_DIR/idle-suspend.sh" 2>&1); then
                armed_at=$now
                notify critical battery-caution "Battery critical" \
                    "Battery at $percent%. Suspending in 2 minutes unless you connect the charger."
            else
                echo "battery-notify: systemd-run could not arm the suspend timer: $err" >&2
                notify critical battery-caution "Battery critical" \
                    "Battery at $percent%. Connect the charger now: automatic suspend could not be scheduled."
            fi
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
printf '%s %s %s %s\n' "$status" "$last" "$full_done" "$armed_at" > "$STATE_FILE"
