#!/usr/bin/env bash
# Tests for scripts/keybinds-cheatsheet.sh against a fixed `hyprctl binds -j` fixture.
# Run: bash scripts/tests/keybinds-cheatsheet.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/keybinds-cheatsheet.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

cat > "$WORK/binds.json" <<'EOF'
[
 {"modmask":64,"key":"T","keycode":0,"description":"Apps: Terminal (kitty)","dispatcher":"__lua","arg":"6"},
 {"modmask":64,"key":"left","keycode":0,"description":"Focus: Left","dispatcher":"__lua","arg":"7"},
 {"modmask":64,"key":"H","keycode":0,"description":"Focus: Left","dispatcher":"__lua","arg":"8"},
 {"modmask":65,"key":"E","keycode":0,"description":"Session: Log out (asks first)","dispatcher":"__lua","arg":"9"},
 {"modmask":0,"key":"Print","keycode":0,"description":"Capture: Region","dispatcher":"__lua","arg":"10"},
 {"modmask":76,"key":"R","keycode":0,"description":"Capture: Record screen","dispatcher":"__lua","arg":"11"},
 {"modmask":64,"key":"","keycode":20,"description":"Window: Narrower","dispatcher":"__lua","arg":"12"},
 {"modmask":64,"key":"B","keycode":0,"description":"","dispatcher":"exec","arg":"brave-browser"},
 {"modmask":64,"key":"Z","keycode":0,"description":"No group here","dispatcher":"__lua","arg":"13"}
]
EOF

out="$(bash "$SCRIPT" --from "$WORK/binds.json")"; rc=$?
has() { grep -qF -- "$1" <<<"$out"; }

echo "keybinds-cheatsheet.sh"
check "exits 0" test "$rc" -eq 0
check "groups by the text before ':' as a heading" has "## Apps"
check "lists the action without its group prefix" bash -c 'grep -qE "^  SUPER \+ T +Terminal \(kitty\)$" <<<"$1"' _ "$out"
check "joins keys that share an action on one line" has "SUPER + left / SUPER + H"
check "decodes SHIFT and SUPER from the modmask" has "SUPER + SHIFT + E"
check "decodes CTRL and ALT too" has "SUPER + CTRL + ALT + R"
check "a bind without modifiers shows just the key" bash -c 'grep -qE "^  Print +Region$" <<<"$1"' _ "$out"
check "a keycode bind without a key name shows code:N" has "SUPER + code:20"
check "an undescribed bind falls back to dispatcher and arg under Other" bash -c 'grep -A3 "^## Other" <<<"$1" | grep -qE "SUPER \+ B +exec brave-browser"' _ "$out"
check "a description without a group goes under Other" bash -c 'grep -A3 "^## Other" <<<"$1" | grep -q "No group here"' _ "$out"
check "groups keep their first-seen order" bash -c 'grep "^## " <<<"$1" | tr "\n" " " | grep -q "^## Apps ## Focus ## Session ## Capture ## Window ## Other"' _ "$out"

json="$(bash "$SCRIPT" --json --from "$WORK/binds.json")"; rc=$?
check "--json exits 0" test "$rc" -eq 0
check "--json emits groups in first-seen order with Other last" bash -c '[[ "$(jq -c "[.[].group]" <<<"$1")" == "[\"Apps\",\"Focus\",\"Session\",\"Capture\",\"Window\",\"Other\"]" ]]' _ "$json"
check "--json joins shared keys and strips the group prefix" bash -c '[[ "$(jq -c ".[1].binds" <<<"$1")" == "[{\"keys\":\"SUPER + left / SUPER + H\",\"action\":\"Left\"}]" ]]' _ "$json"
check "--json keeps the dispatcher fallback under Other" bash -c 'jq -e ".[-1].binds | any(.keys == \"SUPER + B\" and .action == \"exec brave-browser\")" <<<"$1" >/dev/null' _ "$json"
check "text output stays the default without --json" has "## Apps"

printf 'not json' > "$WORK/bad.json"
bash "$SCRIPT" --from "$WORK/bad.json" >/dev/null 2>&1; rc=$?
check "invalid input exits non-zero" test "$rc" -ne 0

[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
