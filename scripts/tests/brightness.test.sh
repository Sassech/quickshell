#!/usr/bin/env bash
# Tests for scripts/brightness.sh with a stubbed brightnessctl (never touches the real backlight).
# Run: bash scripts/tests/brightness.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/brightness.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# brightnessctl stub over a raw value in $WORK/raw (max 1000); logs every call.
BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN" "$WORK/sys/acpi_video0" "$WORK/sys/intel_backlight"
cat > "$BIN/brightnessctl" <<'EOF'
#!/usr/bin/env bash
echo "brightnessctl $*" >> "$CALL_LOG"
case "${@: -1}" in
    get) cat "$RAW" ;;
    max) echo 1000 ;;
    *%)  v="${@: -1}"; echo $(( ${v%\%} * 10 )) > "$RAW" ;;
esac
EOF
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG" RAW="$WORK/raw" BACKLIGHT_DIR="$WORK/sys"

run() { printf '%s' "$1" > "$RAW"; : > "$LOG"; bash "$SCRIPT" "${@:2}"; }

echo "brightness.sh"

out=$(run 500 up 5)
check "up 5 from 50% prints 55" test "$out" = "55"
check "the backlight is set to 55%" test "$(cat "$RAW")" = "550"
check "every call names the same device" bash -c '! grep -v -- "-d acpi_video0" "$1" | grep -q .' _ "$LOG"

out=$(run 10 down 5)
check "down never goes below 1%" test "$out" = "1"
check "down never sets 0" test "$(cat "$RAW")" = "10"

out=$(run 80 down 5)
check "below 10% the step is 1%" test "$out" = "7"

out=$(run 990 up 5)
check "up never goes above 100%" test "$out" = "100"

bash "$SCRIPT" sideways 5 > /dev/null 2>&1
check "an unknown direction exits 2" test $? -eq 2
bash "$SCRIPT" up 'x;rm' > /dev/null 2>&1
check "a non-numeric step exits 2" test $? -eq 2

# Desktop without a panel backlight: nothing printed (no OSD) and brightnessctl never runs.
: > "$LOG"
out=$(BACKLIGHT_DIR="$WORK/empty" bash "$SCRIPT" up 2>/dev/null); rc=$?
check "without a backlight it exits 1" test "$rc" -eq 1
check "without a backlight it prints nothing for the OSD" test -z "$out"
check "without a backlight brightnessctl is never called" test ! -s "$LOG"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
