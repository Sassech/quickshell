#!/usr/bin/env bash
# Tests for scripts/nightlight.sh with stubbed hyprsunset, systemd-run and systemctl.
# Run: bash scripts/tests/nightlight.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/nightlight.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log" ACTIVE="$WORK/unit-active"
mkdir -p "$BIN"
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/hyprsunset"
# The transient unit is "running" while $ACTIVE exists; $RUN_FAIL=1 makes systemd-run fail.
cat > "$BIN/systemd-run" <<'EOF'
#!/usr/bin/env bash
echo "systemd-run $*" >> "$CALL_LOG"
[[ "${RUN_FAIL:-0}" == 1 ]] && { echo "Failed to start transient service unit" >&2; exit 1; }
touch "$UNIT_ACTIVE"
EOF
cat > "$BIN/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$CALL_LOG"
case "$*" in
    *is-active*) [[ -e "$UNIT_ACTIVE" ]] ;;
    *stop*) rm -f "$UNIT_ACTIVE" ;;
esac
EOF
# hyprctl reaches hyprsunset's IPC unless $IPC_FAIL=1.
cat > "$BIN/hyprctl" <<'EOF2'
#!/usr/bin/env bash
echo "hyprctl $*" >> "$CALL_LOG"
[[ "${IPC_FAIL:-0}" != 1 ]]
EOF2
chmod +x "$BIN"/*
# Only the tools the script and these checks need, so a real /usr/bin/hyprsunset never leaks in.
SYS="$WORK/sys"; mkdir -p "$SYS"
for tool in bash cat mkdir dirname rm touch grep; do ln -s "$(command -v "$tool")" "$SYS/$tool"; done
export PATH="$BIN:$SYS" CALL_LOG="$LOG" UNIT_ACTIVE="$ACTIVE" NIGHTLIGHT_STATE="$WORK/state/nightlight" \
    NIGHTLIGHT_TEMP_STATE="$WORK/state/nightlight-temperature"

run() { : > "$LOG"; bash "$SCRIPT" "$@"; }
saved() { [[ "$(cat "$NIGHTLIGHT_STATE" 2>/dev/null)" == "$1" ]]; }

echo "nightlight.sh"

check "status is off before turning it on" test "$(bash "$SCRIPT" status)" = off

run on; rc=$?
check "on exits 0" test "$rc" -eq 0
check "on starts hyprsunset at 4000 K in its own user unit" grep -q '^systemd-run --user --unit=qs-nightlight .*hyprsunset -t 4000' "$LOG"
check "on reports status on" test "$(bash "$SCRIPT" status)" = on
check "on saves the choice" saved on

run on
check "on while running starts nothing new" bash -c '! grep -q "^systemd-run" "$1"' _ "$LOG"

run off; rc=$?
check "off exits 0" test "$rc" -eq 0
check "off stops the unit" grep -q '^systemctl --user stop qs-nightlight.service' "$LOG"
check "off reports status off" test "$(bash "$SCRIPT" status)" = off
check "off saves the choice" saved off

bash "$SCRIPT" toggle
check "toggle from off turns it on" test "$(bash "$SCRIPT" status)" = on
bash "$SCRIPT" toggle
check "toggle from on turns it off" test "$(bash "$SCRIPT" status)" = off

run restore
check "restore with the choice off starts nothing" bash -c '! grep -q "^systemd-run" "$1"' _ "$LOG"
printf 'on\n' > "$NIGHTLIGHT_STATE"
run restore
check "restore with the choice on starts hyprsunset (new session)" grep -q '^systemd-run' "$LOG"
bash "$SCRIPT" off

err="$(RUN_FAIL=1 bash "$SCRIPT" on 2>&1)"; rc=$?
check "when the unit cannot start, on exits 1" test "$rc" -eq 1
check "when the unit cannot start, the error is shown" grep -q "transient service" <<< "$err"
check "when the unit cannot start, the choice stays off" saved off

echo "temperature"
check "temperature defaults to 4000 K" test "$(bash "$SCRIPT" temperature)" = 4000
run temperature 3200; rc=$?
check "setting a temperature while off exits 0" test "$rc" -eq 0
check "setting a temperature saves it" test "$(bash "$SCRIPT" temperature)" = 3200
check "setting a temperature while off neither starts nor signals hyprsunset" bash -c '! grep -qE "^(systemd-run|hyprctl)" "$1"' _ "$LOG"
run on
check "on starts hyprsunset at the saved temperature" grep -q 'hyprsunset -t 3200' "$LOG"
run temperature 5000
check "setting a temperature while on applies it over IPC" grep -q '^hyprctl hyprsunset temperature 5000' "$LOG"
check "setting a temperature over IPC does not restart the unit" bash -c '! grep -q "^systemd-run" "$1"' _ "$LOG"
: > "$LOG"; IPC_FAIL=1 bash "$SCRIPT" temperature 4500
check "without IPC, the unit restarts at the new temperature" grep -q 'hyprsunset -t 4500' "$LOG"
check "without IPC, the night light stays on" test "$(bash "$SCRIPT" status)" = on
bash "$SCRIPT" off
for bad in 999 6501 abc 08; do
    bash "$SCRIPT" temperature "$bad" 2>/dev/null; rc=$?
    check "temperature '$bad' is rejected (exit 2)" test "$rc" -eq 2
done
check "a rejected temperature keeps the saved one" test "$(bash "$SCRIPT" temperature)" = 4500
printf 'junk\n' > "$NIGHTLIGHT_TEMP_STATE"
check "a garbage temperature file falls back to 4000 K" test "$(bash "$SCRIPT" temperature)" = 4000
rm -f "$NIGHTLIGHT_TEMP_STATE"

rm "$BIN/hyprsunset"
err="$(bash "$SCRIPT" on 2>&1)"; rc=$?
check "without hyprsunset installed, on exits 1" test "$rc" -eq 1
check "without hyprsunset installed, it says so" grep -q "hyprsunset is not installed" <<< "$err"
check "without hyprsunset installed, the choice stays off" saved off

bash "$SCRIPT" bogus 2>/dev/null; rc=$?
check "an unknown command is a usage error (exit 2)" test "$rc" -eq 2

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
