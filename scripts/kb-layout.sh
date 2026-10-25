#!/usr/bin/env bash
# kb-layout.sh — pick a keyboard layout from the Control Center without losing the configured list.
#
# Usage: kb-layout.sh set <code> | next
#
# next switches every keyboard to the following configured layout (no-op with one).
# A layout that is already in input:kb_layout is switched to (all keyboards).
# A new one is put first and the others are kept, with kb_variant shifted to
# stay aligned. Values reach Lua inside the compositor, so only
# [A-Za-z0-9_+-] codes are accepted.

set -uo pipefail

option() { hyprctl getoption "input:$1" -j 2>/dev/null | jq -r '.str // ""'; }

if [[ "${1:-}" == next ]]; then
    [[ "$(option kb_layout)" == *,* ]] || exit 0
    exec hyprctl switchxkblayout all next
fi

[[ "${1:-}" == set && "${2:-}" =~ ^[A-Za-z0-9_+-]+$ ]] \
    || { echo "Usage: kb-layout.sh set <code> | next  (code: [A-Za-z0-9_+-])" >&2; exit 2; }
code="$2"

IFS=, read -r -a layouts <<< "$(option kb_layout)"
for i in "${!layouts[@]}"; do
    if [[ "${layouts[$i]}" == "$code" ]]; then
        exec hyprctl switchxkblayout all "$i"
    fi
done

variants=$(option kb_variant)
[[ "$variants" =~ ^[A-Za-z0-9_+,-]*$ ]] || variants=""
new_layouts="$code"
for l in "${layouts[@]}"; do
    [[ "$l" =~ ^[A-Za-z0-9_+-]+$ ]] && new_layouts+=",$l"
done
[[ -n "$variants" ]] && variants=",$variants"
hyprctl eval "hl.config({ input = { kb_layout = \"$new_layouts\", kb_variant = \"$variants\" } })"
