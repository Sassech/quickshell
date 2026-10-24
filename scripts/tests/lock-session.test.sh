#!/usr/bin/env bash
# Tests for scripts/lock-session.sh with stubbed qs/pgrep/setsid/notify-send (never locks anything).
# Run: bash scripts/tests/lock-session.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lock-session.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# qs stub: `ipc --pid N call lock lock|isLocked`; LOCK_ACCEPTS=1 makes isLocked answer true.
BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
cat > "$BIN/qs" <<'EOF'
#!/usr/bin/env bash
echo "qs $*" >> "$CALL_LOG"
if [[ "$1" == ipc && "${6:-}" == isLocked ]]; then
    [[ "${LOCK_ACCEPTS:-0}" == 1 ]] && echo true || echo false
fi
exit 0
EOF
printf '#!/usr/bin/env bash\n[[ "$*" == "-x quickshell" ]] && echo 4242\nexit 0\n' > "$BIN/pgrep"
printf '#!/usr/bin/env bash\necho "setsid $*" >> "$CALL_LOG"\n' > "$BIN/setsid"
printf '#!/usr/bin/env bash\necho "notify-send $*" >> "$CALL_LOG"\n' > "$BIN/notify-send"
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG"
PAM="$WORK/quickshell-lock"
printf 'auth include login\n' > "$PAM"
export PAM_SERVICE_FILE="$PAM"

echo "lock-session.sh"

: > "$LOG"
LOCK_ACCEPTS=1 bash "$SCRIPT" > /dev/null 2>&1
check "locks through a running locker (exit 0)" test $? -eq 0
check "asks the locker to lock" grep -q "call lock lock" "$LOG"
check "no notification on success" bash -c '! grep -q notify-send "$1"' _ "$LOG"

: > "$LOG"
PAM_SERVICE_FILE="$WORK/missing" LOCK_ACCEPTS=1 bash "$SCRIPT" > /dev/null 2>&1
check "missing PAM service exits 1" test $? -eq 1
check "missing PAM service never locks" bash -c '! grep -q "call lock lock" "$1"' _ "$LOG"
check "missing PAM service is notified" grep -q "notify-send.*missing .*run install.sh" "$LOG"

: > "$LOG"
LOCK_ACCEPTS=0 bash "$SCRIPT" > /dev/null 2>&1
check "a locker that never locks exits 1" test $? -eq 1
check "the failure is notified" grep -q "notify-send" "$LOG"

# A notification server that never answers (e.g. quickshell itself is down) must not stall the failure.
mkdir -p "$WORK/hang"
printf '#!/usr/bin/env bash\nexec sleep 30\n' > "$WORK/hang/notify-send"
chmod +x "$WORK/hang/notify-send"
start=$SECONDS
err="$(PATH="$WORK/hang:$PATH" PAM_SERVICE_FILE="$WORK/missing" bash "$SCRIPT" 2>&1 >/dev/null)"
code=$?
check "a hanging notify-send still exits 1" test "$code" -eq 1
check "a hanging notify-send is cut short" test $((SECONDS - start)) -lt 10
check "the failure still reaches stderr" grep -q "session not locked" <<< "$err"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
