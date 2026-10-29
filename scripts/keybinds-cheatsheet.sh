#!/usr/bin/env bash
# keybinds-cheatsheet.sh — cheatsheet de atajos generada desde `hyprctl binds -j`
# Uso: keybinds-cheatsheet.sh [--json] [--from <binds.json>]
#   --json: [{group, binds: [{keys, action}]}] para el KeybindsModal de la shell.
#   Agrupa por el prefijo de la descripción ("Grupo: acción", como el bindd de HyDE);
#   los binds sin descripción o sin grupo van a "Other" (con dispatcher + arg).
#   Las teclas que comparten acción salen en una sola línea.

set -euo pipefail

format=text
if [[ "${1:-}" == --json ]]; then
    format=json
    shift
fi

if [[ "${1:-}" == --from ]]; then
    json="$(cat "${2:?missing file}")"
else
    json="$(hyprctl binds -j)"
fi

jq -r --arg format "$format" '
  def mods:
    [ [64, "SUPER"], [1, "SHIFT"], [4, "CTRL"], [8, "ALT"] ] as $names
    | . as $m | [ $names[] | select(($m / .[0] | floor) % 2 == 1) | .[1] ];
  def keyname: if .key != "" then .key else "code:\(.keycode)" end;
  def combo: ((.modmask | mods) + [keyname]) | join(" + ");
  def entry:
    (.description // "") as $d
    | if ($d | test("^[^:]+: ")) then
        { group: ($d | sub(": .*$"; "")), action: ($d | sub("^[^:]+: "; "")) }
      elif $d != "" then { group: "Other", action: $d }
      else { group: "Other", action: "\(.dispatcher) \(.arg)" }
      end
    + { combo: combo };
  [ .[] | entry ] as $all
  # Group order = first appearance, but "Other" always last.
  | ([ $all[].group ] | reduce .[] as $g ([]; if index([$g]) then . else . + [$g] end)
     | (map(select(. != "Other")) + map(select(. == "Other")))) as $groups
  | [ $groups[] as $g
      | ([ $all[] | select(.group == $g) ]) as $rows
      | ([ $rows[].action ] | reduce .[] as $a ([]; if index([$a]) then . else . + [$a] end)) as $actions
      | { group: $g,
          binds: [ $actions[] as $a
                   | { keys: ([ $rows[] | select(.action == $a) | .combo ] | join(" / ")), action: $a } ] } ]
  | if $format == "json" then tojson
    else .[]
      | "## \(.group)",
        ( .binds[] | "  \(.keys)\(" " * ([2, 34 - (.keys | length)] | max))\(.action)" ),
        ""
    end
' <<<"$json"
