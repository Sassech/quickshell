#!/usr/bin/env bash
# Tests for scripts/animations.sh and hypr/animations/*.lua with a stubbed hyprctl.
# Run: bash scripts/tests/animations.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/animations.sh"
PRESETS="$ROOT/hypr/animations"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
# hyprctl answers "ok", or fails like Hyprland does when $HYPR_FAIL=1.
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
printf 'hyprctl' >> "$CALL_LOG"; printf ' [%s]' "$@" >> "$CALL_LOG"; echo >> "$CALL_LOG"
if [[ "${HYPR_FAIL:-0}" == 1 ]]; then echo 'error: hl.animation: no such animation leaf "x"'; exit 7; fi
echo ok
EOF
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG" ANIMATION_STATE="$WORK/state/animation-preset" GAMEMODE_STATE="$WORK/state/gamemode"

leaves() { grep -o 'leaf = "[A-Za-z]*"' "$1" | sort; }

echo "hypr/animations presets"

for preset in default end4 macos fast disabled; do
    check "preset $preset exists" test -f "$PRESETS/$preset.lua"
done
for file in "$PRESETS"/*.lua; do
    name="$(basename "$file")"
    check "$name sets the same leaves as default.lua" diff <(leaves "$file") <(leaves "$PRESETS/default.lua")
    check "$name never loops the border angle" bash -c '! grep -q "\"loop\"" "$1"' _ "$file"
    check "$name has a name and a description" bash -c 'grep -q "^-- name: ." "$1" && grep -q "^-- description: ." "$1"' _ "$file"
done
for leaf in layersIn layersOut fadeLayersIn fadeLayersOut specialWorkspaceIn specialWorkspaceOut; do
    check "default.lua animates $leaf" grep -q "leaf = \"$leaf\"" "$PRESETS/default.lua"
done

echo "animations.sh"

out="$(bash "$SCRIPT" list)"
check "list prints one id<TAB>name<TAB>description line per preset" test "$(grep -c $'^[a-z0-9-]*\t.*\t.' <<< "$out")" -eq "$(ls "$PRESETS"/*.lua | wc -l)"
check "list includes end4 with its name" grep -q $'^end4\tPopin Soft\t' <<< "$out"

check "current is default before any choice" test "$(bash "$SCRIPT" current)" = default

: > "$LOG"; bash "$SCRIPT" set end4; rc=$?
check "set end4 exits 0" test "$rc" -eq 0
check "set end4 loads the preset through hyprctl eval" grep -qF "hyprctl [eval] [dofile([==[$PRESETS/end4.lua]==])]" "$LOG"
check "set end4 saves the choice" test "$(bash "$SCRIPT" current)" = end4

: > "$LOG"; bash "$SCRIPT" apply
check "apply reloads the saved preset" grep -qF "$PRESETS/end4.lua" "$LOG"

: > "$LOG"; bash "$SCRIPT" set nope 2>/dev/null; rc=$?
check "an unknown preset is a usage error (exit 2)" test "$rc" -eq 2
check "an unknown preset never calls hyprctl" test ! -s "$LOG"
check "an unknown preset keeps the saved choice" test "$(bash "$SCRIPT" current)" = end4

: > "$LOG"; bash "$SCRIPT" set ../scripts/animations 2>/dev/null; rc=$?
check "a path outside the presets is a usage error (exit 2)" test "$rc" -eq 2
check "a path outside the presets never calls hyprctl" test ! -s "$LOG"

err="$(HYPR_FAIL=1 bash "$SCRIPT" set fast 2>&1)"; rc=$?
check "a preset Hyprland rejects exits 1" test "$rc" -eq 1
check "the Hyprland error is shown" grep -q "no such animation leaf" <<< "$err"
check "a rejected preset keeps the saved choice" test "$(bash "$SCRIPT" current)" = end4

printf 'bad id\n' > "$ANIMATION_STATE"
check "a corrupt saved choice reads as default" test "$(bash "$SCRIPT" current)" = default

bash "$SCRIPT" 2>/dev/null; rc=$?
check "no command is a usage error (exit 2)" test "$rc" -eq 2

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
