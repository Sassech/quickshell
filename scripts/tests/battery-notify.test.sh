#!/usr/bin/env bash
# Tests for scripts/battery-notify.sh with stubbed notify-send, systemctl and systemd-run.
# Run: bash scripts/tests/battery-notify.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/battery-notify.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
printf '#!/usr/bin/env bash\necho "notify-send $*" >> "$CALL_LOG"\n' > "$BIN/notify-send"
printf '#!/usr/bin/env bash\necho "systemd-run $*" >> "$CALL_LOG"\n' > "$BIN/systemd-run"
# `systemctl --user is-active` answers from $TIMER_ACTIVE (1 = the critical timer is armed).
cat > "$BIN/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$CALL_LOG"
if [[ "$*" == *is-active* ]]; then [[ "${TIMER_ACTIVE:-0}" == 1 ]]; exit; fi
exit 0
EOF
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG" BATTERY_NOTIFY_STATE="$WORK/state"

run() { : > "$LOG"; bash "$SCRIPT" "$@"; }
notified() { grep -q "^notify-send .*$1" "$LOG"; }
no_notify() { ! grep -q '^notify-send' "$LOG"; }

echo "battery-notify.sh"

run Full 100
check "a battery already full at login is not announced" no_notify
rm -f "$BATTERY_NOTIFY_STATE"

run Discharging 50
check "discharging at 50% stays quiet" no_notify

run Discharging 20
check "crossing 20% warns that the battery is low" notified "Battery low"
check "the low warning names the percentage" notified "Battery at 20%"

run Discharging 19
check "1% later it does not repeat the warning" no_notify

run Discharging 15
check "5% lower it warns again" notified "Battery low"

run Discharging 5
check "at 5% it warns that the battery is critical" notified "Battery critical"
check "the critical warning is urgent" grep -q '^notify-send .*-u critical' "$LOG"
check "the critical warning does not also send a low warning" test "$(grep -c '^notify-send' "$LOG")" -eq 1
check "at 5% it arms a 120 s suspend timer" grep -q '^systemd-run --user --unit=qs-battery-critical --on-active=120 .*idle-suspend.sh' "$LOG"

TIMER_ACTIVE=1 run Discharging 4
check "with the timer armed it does not arm a second one" bash -c '! grep -q "^systemd-run" "$1"' _ "$LOG"

TIMER_ACTIVE=0 run Discharging 3
check "after a resume (timer gone) it arms the suspend again" grep -q '^systemd-run' "$LOG"

run Charging 6
check "plugging in cancels the suspend timer" grep -q '^systemctl --user stop qs-battery-critical.timer' "$LOG"
check "plugging in at 6% stays quiet" no_notify

run Charging 79
check "charging at 79% stays quiet" no_notify

run Charging 80
check "reaching 80% while charging suggests unplugging" notified "Unplug the charger"

run Charging 82
check "2% later it does not repeat the suggestion" no_notify

run Charging 85
check "5% higher it suggests unplugging again" notified "Unplug the charger"

run Full 100
check "a full battery is announced" notified "Battery full"

run Full 100
check "a full battery is announced only once" no_notify

run Discharging 99
run Discharging 20
check "a new discharge warns at 20% again" notified "Battery low"

run Discharging abc; rc=$?
check "a non-numeric percentage is a usage error (exit 2)" test "$rc" -eq 2
run Discharging 101; rc=$?
check "a percentage above 100 is a usage error (exit 2)" test "$rc" -eq 2
run; rc=$?
check "missing arguments are a usage error (exit 2)" test "$rc" -eq 2

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
