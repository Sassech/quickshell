#!/usr/bin/env bash
# Tests for scripts/kb-layout.sh with a stubbed hyprctl (never changes the real keyboard).
# Run: bash scripts/tests/kb-layout.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/kb-layout.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# hyprctl stub: kb_layout/kb_variant come from $KB_LAYOUT/$KB_VARIANT; every call is logged.
BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
echo "hyprctl $*" >> "$CALL_LOG"
case "$1 $2" in
    "getoption input:kb_layout")  printf '{"option": "input:kb_layout", "str": "%s", "set": true}\n' "$KB_LAYOUT" ;;
    "getoption input:kb_variant") printf '{"option": "input:kb_variant", "str": "%s", "set": true}\n' "$KB_VARIANT" ;;
esac
EOF
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG"

echo "kb-layout.sh"

: > "$LOG"
KB_LAYOUT="us,latam" KB_VARIANT="" bash "$SCRIPT" set latam
check "a configured layout exits 0" test $? -eq 0
check "a configured layout is switched to by index" grep -qx "hyprctl switchxkblayout all 1" "$LOG"
check "a configured layout keeps the list" bash -c '! grep -q "eval" "$1"' _ "$LOG"

: > "$LOG"
KB_LAYOUT="us,latam" KB_VARIANT=",deadtilde" bash "$SCRIPT" set de
check "a new layout is added first, keeping the others" grep -qF 'kb_layout = "de,us,latam"' "$LOG"
check "the variants stay aligned" grep -qF 'kb_variant = ",,deadtilde"' "$LOG"

: > "$LOG"
KB_LAYOUT="latam" KB_VARIANT="" bash "$SCRIPT" set us
check "a single layout grows into a list" grep -qF 'kb_layout = "us,latam"' "$LOG"
check "an empty variant list stays empty" grep -qF 'kb_variant = ""' "$LOG"

: > "$LOG"
bash "$SCRIPT" set 'us" } }) os.exit(1) --' > /dev/null 2>&1
check "a code outside [A-Za-z0-9_+-] exits 2" test $? -eq 2
check "an invalid code never reaches hyprctl eval" bash -c '! grep -q "eval" "$1"' _ "$LOG"

: > "$LOG"
KB_LAYOUT="us,latam" KB_VARIANT="" bash "$SCRIPT" next
check "next exits 0" test $? -eq 0
check "next switches every keyboard to the following layout" grep -qx "hyprctl switchxkblayout all next" "$LOG"
check "next never rewrites the layout list" bash -c '! grep -q "eval" "$1"' _ "$LOG"

: > "$LOG"
KB_LAYOUT="latam" KB_VARIANT="" bash "$SCRIPT" next
check "next with a single layout exits 0" test $? -eq 0
check "next with a single layout switches nothing" bash -c '! grep -q "switchxkblayout" "$1"' _ "$LOG"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
