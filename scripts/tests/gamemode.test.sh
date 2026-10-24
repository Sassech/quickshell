#!/usr/bin/env bash
# Tests for scripts/gamemode.sh with a stubbed hyprctl.
# Run: bash scripts/tests/gamemode.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/gamemode.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
# getoption answers like Hyprland 0.56; $GETOPT_FAIL=1 makes it fail, $EVAL_FAIL=1 rejects eval.
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
printf 'hyprctl' >> "$CALL_LOG"; printf ' [%s]' "$@" >> "$CALL_LOG"; echo >> "$CALL_LOG"
case "$1" in
    getoption)
        [[ "${GETOPT_FAIL:-0}" == 1 ]] && { echo "no such option"; exit 1; }
        case "$2" in
            general:gaps_in) echo "css gap data: 6 6 6 6" ;;
            general:gaps_out) echo "css gap data: 8 10 8 10" ;;
            general:border_size) echo "int: 2" ;;
            decoration:rounding) echo "int: 12" ;;
            decoration:shadow:enabled|decoration:blur:enabled|animations:enabled) echo "bool: true" ;;
        esac
        echo "set: true" ;;
    eval)
        [[ "${EVAL_FAIL:-0}" == 1 ]] && { echo "error: rejected"; exit 7; }
        echo ok ;;
esac
EOF
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG" GAMEMODE_STATE="$WORK/gamemode" ANIMATION_STATE="$WORK/animation-preset"

evals() { grep '^hyprctl \[eval\]' "$LOG"; }

echo "gamemode.sh"

check "status is off before turning it on" test "$(bash "$SCRIPT" status)" = off

: > "$LOG"; bash "$SCRIPT" on; rc=$?
check "on exits 0" test "$rc" -eq 0
check "on reports status on" test "$(bash "$SCRIPT" status)" = on
check "on removes gaps" bash -c 'grep "^hyprctl \[eval\]" "$1" | grep -q "gaps_in = 0, gaps_out = 0"' _ "$LOG"
check "on turns off blur and shadows" bash -c 'grep "^hyprctl \[eval\]" "$1" | grep -q "shadow = { enabled = false }, blur = { enabled = false }"' _ "$LOG"
check "on sets rounding to 0" bash -c 'grep "^hyprctl \[eval\]" "$1" | grep -q "rounding = 0"' _ "$LOG"
check "on turns off animations" bash -c 'grep "^hyprctl \[eval\]" "$1" | grep -q "animations = { enabled = false }"' _ "$LOG"
check "on never reloads the config" bash -c '! grep -q "reload" "$1"' _ "$LOG"

: > "$LOG"; bash "$SCRIPT" on
check "on while already on changes nothing" bash -c '! grep -q "\[eval\]" "$1"' _ "$LOG"

: > "$LOG"; bash "$SCRIPT" off; rc=$?
check "off exits 0" test "$rc" -eq 0
check "off reports status off" test "$(bash "$SCRIPT" status)" = off
check "off restores the gaps it saved" bash -c 'grep "^hyprctl \[eval\]" "$1" | grep -q "gaps_out = { top = 8, right = 10, bottom = 8, left = 10 }"' _ "$LOG"
check "off restores the rounding it saved" bash -c 'grep "^hyprctl \[eval\]" "$1" | grep -q "rounding = 12"' _ "$LOG"
check "off restores border, blur and shadows" bash -c 'grep "^hyprctl \[eval\]" "$1" | grep -q "border_size = 2" && grep "^hyprctl \[eval\]" "$1" | grep -q "blur = { enabled = true }"' _ "$LOG"
check "off reloads the chosen animation preset" grep -q 'dofile(\[==\[.*/hypr/animations/default.lua\]==\])' "$LOG"

: > "$LOG"; bash "$SCRIPT" off
check "off while already off changes nothing" test ! -s "$LOG"

bash "$SCRIPT" toggle
check "toggle from off turns it on" test "$(bash "$SCRIPT" status)" = on
bash "$SCRIPT" toggle
check "toggle from on turns it off" test "$(bash "$SCRIPT" status)" = off

: > "$LOG"; GETOPT_FAIL=1 bash "$SCRIPT" on 2>/dev/null; rc=$?
check "when the current values cannot be read, on exits 1" test "$rc" -eq 1
check "when the current values cannot be read, nothing changes" bash -c '! grep -q "\[eval\]" "$1"' _ "$LOG"
check "when the current values cannot be read, status stays off" test "$(bash "$SCRIPT" status)" = off

err="$(EVAL_FAIL=1 bash "$SCRIPT" on 2>&1)"; rc=$?
check "when Hyprland rejects game mode, on exits 1" test "$rc" -eq 1
check "the Hyprland error is shown" grep -q "rejected" <<< "$err"
check "when Hyprland rejects game mode, status stays off" test "$(bash "$SCRIPT" status)" = off

bash "$SCRIPT" on
EVAL_FAIL=1 bash "$SCRIPT" off 2>/dev/null; rc=$?
check "when the restore is rejected, off exits 1" test "$rc" -eq 1
check "when the restore is rejected, status stays on so off can be retried" test "$(bash "$SCRIPT" status)" = on
bash "$SCRIPT" off

bash "$SCRIPT" bogus 2>/dev/null; rc=$?
check "an unknown command is a usage error (exit 2)" test "$rc" -eq 2

echo "animations.sh while game mode is on"

bash "$SCRIPT" on
: > "$LOG"; bash "$ROOT/scripts/animations.sh" set fast; rc=$?
check "set exits 0" test "$rc" -eq 0
check "set saves the choice" test "$(bash "$ROOT/scripts/animations.sh" current)" = fast
check "set does not turn animations back on" bash -c '! grep -q "dofile" "$1"' _ "$LOG"
: > "$LOG"; bash "$SCRIPT" off
check "turning game mode off loads the preset chosen meanwhile" grep -q 'hypr/animations/fast.lua' "$LOG"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
