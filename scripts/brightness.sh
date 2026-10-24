#!/usr/bin/env bash
# brightness.sh — step the laptop backlight for the brightness keys/IPC and print the new %.
#
# Usage: brightness.sh up|down [step%]   (default step 5)
#
# Never goes below 1% (brightnessctl itself would set 0, a black panel), uses a
# 1% step under 10% like HyDE, and always targets the same device the Control
# Center reads (first entry of /sys/class/backlight).

set -uo pipefail

BACKLIGHT_DIR="${BACKLIGHT_DIR:-/sys/class/backlight}"

dir="${1:-}" step="${2:-5}"
[[ "$dir" == up || "$dir" == down ]] || { echo "Usage: brightness.sh up|down [step%]" >&2; exit 2; }
[[ "$step" =~ ^[0-9]+$ ]] || { echo "brightness.sh: step must be a number" >&2; exit 2; }

dev=$(find "$BACKLIGHT_DIR" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null | sort | head -1)
[[ -n "$dev" ]] || { echo "brightness.sh: no backlight device" >&2; exit 1; }

cur=$(brightnessctl -d "$dev" get) max=$(brightnessctl -d "$dev" max)
[[ "$cur" =~ ^[0-9]+$ && "$max" =~ ^[0-9]+$ && "$max" -gt 0 ]] || exit 1
pct=$(( (cur * 100 + max / 2) / max ))

if [[ "$dir" == up ]]; then
    (( pct < 10 )) && step=1
    new=$(( pct + step ))
else
    (( pct <= 10 )) && step=1
    new=$(( pct - step ))
fi
(( new < 1 )) && new=1
(( new > 100 )) && new=100

brightnessctl -d "$dev" set "$new%" > /dev/null 2>&1
echo "$new"
