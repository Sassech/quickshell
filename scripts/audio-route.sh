#!/usr/bin/env bash
# Route one application's audio streams to a specific PipeWire sink, on the fly
# (pactl move-sink-input) and persistently (WirePlumber's built-in per-stream
# state, which node.stream.restore-target already applies on the next launch).
#
#   audio-route.sh list | sinks | apps | pins | state
#   audio-route.sh move <app> <sink>
#   audio-route.sh pin <app> <sink>
#   audio-route.sh unpin <app> [--no-reload]
#
# Depends on bash, pactl and jq. See `audio-route.sh --help`.
set -euo pipefail

PROG="${0##*/}"
STATE="${AUDIO_ROUTE_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/wireplumber/stream-properties}"

declare -a SINK_ROWS=()
declare -a APP_ROWS=()
declare -a MATCH_INDICES=()
declare -a MATCH_SINKS=()
declare -a MATCH_LABELS=()

SINK_LABEL=""
SINK_NAME=""

die() {
    printf '%s: %s\n' "$PROG" "$*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Usage: audio-route.sh <command> [args]

Route an application's audio streams to a specific PipeWire sink.

Commands:
  list                       Show the sink table and the active app table
  sinks                      Show only the sink table
  apps                       Show only the app table
  move <app> <sink>          Move every matching active stream to <sink>
  pin <app> <sink>           Move the app now and let WirePlumber persist the target
  unpin <app> [--no-reload]  Forget the persisted target and reload
  pins                       Show the persisted app -> sink routes
  state                      Print default sink and active streams as JSON
  -h, --help                 Show this help

Selectors are case-insensitive substrings. <sink> matches the sink name and its
friendly label (node.nick, description, or a label derived from the name).
<app> matches application.name, application.process.binary, node.name and
media.name of the active playback streams.

Environment:
  AUDIO_ROUTE_STATE          WirePlumber stream state file to read/edit
                             (default: $XDG_STATE_HOME/wireplumber/stream-properties)
  AUDIO_ROUTE_NO_RELOAD      When set, never restart wireplumber
EOF
}

usage_error() {
    printf 'error: %s\n' "$*" >&2
    usage >&2
    exit 2
}

require_deps() {
    local missing=() cmd
    for cmd in pactl jq; do
        command -v "$cmd" > /dev/null 2>&1 || missing+=("$cmd")
    done
    if (( ${#missing[@]} > 0 )); then
        die "missing required command(s): ${missing[*]} (install them and retry)"
    fi
}

# --- sinks -----------------------------------------------------------------

# Strip the ALSA prefix, the trailing profile suffix and punctuation, then
# title-case the result. Only used when neither node.nick nor description is
# available, e.g. "alsa_output.pci-0000_01_00.1.hdmi-stereo" -> "Pci 0000 01 00 1 Hdmi".
derive_label() {
    local raw="$1" out="" word
    raw="${raw#alsa_output.}"
    raw="${raw#alsa_input.}"
    raw="${raw%-*}"
    raw="$(printf '%s' "$raw" | sed -E 's/[-_.]+/ /g')"
    for word in $raw; do
        out+="${word^} "
    done
    printf '%s\n' "${out% }"
}

# Prints the label for a raw label/name pair, deriving one when both are empty.
sink_label() {
    local raw="$1" name="$2"
    if [[ -z "$raw" ]]; then
        derive_label "$name"
    else
        printf '%s\n' "$raw"
    fi
}

# stdin: pactl JSON sink array -> SINK_ROWS.
fill_sink_rows() {
    mapfile -t SINK_ROWS < <(
        jq -r '
            .[]
            | (.index | tostring) as $i
            | (.properties["node.nick"]? // ""
               | if type == "string" then . else "" end) as $nick
            | (.description? // ""
               | if type == "string" then . else "" end) as $desc
            | [ $i,
                (if $nick != "" and $nick != "(null)" then $nick
                 elif $desc != "" and $desc != "(null)" then $desc
                 else "" end),
                (.name // ""),
                (.state // "?") ]
            | join("\u001f")'
    )
}

load_sinks() {
    SINK_ROWS=()
    local json
    if ! json="$(pactl --format=json list sinks 2>/dev/null)"; then
        die "pactl could not query the sinks (is PipeWire running?)"
    fi
    fill_sink_rows <<< "$json"
    if (( ${#SINK_ROWS[@]} == 0 )); then
        die "no audio sinks found"
    fi
}

sink_label_by_index() {
    local want="$1" row idx raw name state
    for row in "${SINK_ROWS[@]}"; do
        IFS=$'\x1f' read -r idx raw name state <<< "$row"
        if [[ "$idx" == "$want" ]]; then
            sink_label "$raw" "$name"
            return 0
        fi
    done
    printf 'sink %s\n' "$want"
}

# Prints the friendly label of the sink whose node.name is <want>; fails when
# that sink is not present right now (a persisted target may point anywhere).
sink_label_by_name() {
    local want="$1" row idx raw name state
    for row in "${SINK_ROWS[@]}"; do
        IFS=$'\x1f' read -r idx raw name state <<< "$row"
        if [[ "$name" == "$want" ]]; then
            sink_label "$raw" "$name"
            return 0
        fi
    done
    return 1
}

resolve_sink() {
    local selector="$1" needle row idx raw name state candidate
    local -a candidates=()
    SINK_LABEL=""
    SINK_NAME=""

    [[ -n "$selector" ]] || die "empty sink selector"
    needle="${selector,,}"

    for row in "${SINK_ROWS[@]}"; do
        IFS=$'\x1f' read -r idx raw name state <<< "$row"
        raw="$(sink_label "$raw" "$name")"
        if [[ "${name,,}" == *"$needle"* || "${raw,,}" == *"$needle"* ]]; then
            candidates+=("$idx"$'\x1f'"$raw"$'\x1f'"$name"$'\x1f'"$state")
        fi
    done

    if (( ${#candidates[@]} == 0 )); then
        printf 'error: no sink matches "%s"\n' "$selector" >&2
        return 1
    fi
    if (( ${#candidates[@]} > 1 )); then
        printf 'error: "%s" matches %d sinks, be more specific:\n' \
            "$selector" "${#candidates[@]}" >&2
        for candidate in "${candidates[@]}"; do
            IFS=$'\x1f' read -r idx raw name state <<< "$candidate"
            printf '  %s  %s  (%s)\n' "$raw" "$name" "$state" >&2
        done
        return 1
    fi

    IFS=$'\x1f' read -r idx raw SINK_NAME state <<< "${candidates[0]}"
    SINK_LABEL="$raw"
}

# --- app streams -----------------------------------------------------------

load_apps() {
    APP_ROWS=()
    local json
    if ! json="$(pactl --format=json list sink-inputs 2>/dev/null)"; then
        die "pactl could not query the active streams (is PipeWire running?)"
    fi
    mapfile -t APP_ROWS < <(
        printf '%s\n' "$json" | jq -r '
            def s: if type == "string" then . else "" end;
            .[]
            | (.index | tostring) as $i
            | ((.sink // -1) | tostring) as $sink
            | (.properties["application.name"]? // "" | s) as $app
            | (.properties["application.process.binary"]? // "" | s) as $bin
            | (.properties["node.name"]? // "" | s) as $node
            | (.properties["media.name"]? // "" | s) as $media
            | [ $i,
                $sink,
                (if $app != "" and $app != "(null)" then $app
                 elif $bin != "" and $bin != "(null)" then $bin
                 elif $media != "" and $media != "(null)" then $media
                 elif $node != "" and $node != "(null)" then $node
                 else "(unknown)" end),
                $app, $bin, $node, $media ]
            | join("\u001f")'
    )
}

# Fills MATCH_* with every active stream whose properties contain <selector>.
# Second argument non-zero suppresses the error message (used by pin).
resolve_streams() {
    local selector="$1" quiet="${2:-0}" needle row i sink label app bin node media
    MATCH_INDICES=()
    MATCH_SINKS=()
    MATCH_LABELS=()

    [[ -n "$selector" ]] || die "empty app selector"
    needle="${selector,,}"

    for row in "${APP_ROWS[@]}"; do
        IFS=$'\x1f' read -r i sink label app bin node media <<< "$row"
        if [[ "${app,,}" == *"$needle"* || "${bin,,}" == *"$needle"* ||
              "${node,,}" == *"$needle"* || "${media,,}" == *"$needle"* ]]; then
            MATCH_INDICES+=("$i")
            MATCH_SINKS+=("$sink")
            MATCH_LABELS+=("$label")
        fi
    done

    if (( ${#MATCH_INDICES[@]} == 0 )); then
        if (( quiet == 0 )); then
            printf 'error: no active audio stream matches "%s"\n' "$selector" >&2
        fi
        return 1
    fi
}

# Moves every stream collected by resolve_streams to SINK_NAME.
do_move() {
    local i idx label
    for i in "${!MATCH_INDICES[@]}"; do
        idx="${MATCH_INDICES[$i]}"
        label="${MATCH_LABELS[$i]}"
        if pactl move-sink-input "$idx" "$SINK_NAME" 2>/dev/null; then
            printf 'moved %s (stream %s) -> %s [%s]\n' \
                "$label" "$idx" "$SINK_LABEL" "$SINK_NAME"
        else
            printf 'error: failed to move stream %s to %s\n' \
                "$idx" "$SINK_NAME" >&2
            return 1
        fi
    done
}

# --- WirePlumber stream state ----------------------------------------------
#
# WirePlumber keeps per-stream state in $STATE, one "key=<json>" line per
# stream, where key is "<class>:<field>:<value>" (see formKey() in
# state-stream.lua). The only thing this tool edits is the JSON "target" field;
# WirePlumber itself records it whenever a stream's target changes.

# Escapes a value exactly like WirePlumber's state backend when forming a key:
# space -> \s, "[" -> \o, "]" -> \c, "\" -> \\, plus control characters.
state_escape() {
    local s="$1" out="" ch i
    for (( i = 0; i < ${#s}; i++ )); do
        ch="${s:i:1}"
        case "$ch" in
            "\\")  out+="\\\\" ;;
            " ")   out+="\\s" ;;
            "[")   out+="\\o" ;;
            "]")   out+="\\c" ;;
            $'\n') out+="\\n" ;;
            $'\r') out+="\\r" ;;
            $'\t') out+="\\t" ;;
            *)     out+="$ch" ;;
        esac
    done
    printf '%s\n' "$out"
}

# jq filter: one sink-input -> "<class>\x1f<field>\x1f<value>", the parts of the
# state key WirePlumber derives for it (first present of application.id,
# application.name, media.name, node.name). Empty when no field is present.
# shellcheck disable=SC2016  # jq program, not shell expansions
KEY_PARTS_JQ='
    def s: if type == "string" then . else "" end;
    def key_parts:
        ((.properties["media.class"]? // "" | s) | sub("^Stream/"; "")) as $class
        | (if (.properties["application.id"]? // "" | s) != "" then
             "application.id\u001f\(.properties["application.id"])"
           elif (.properties["application.name"]? // "" | s) != "" then
             "application.name\u001f\(.properties["application.name"])"
           elif (.properties["media.name"]? // "" | s) != "" then
             "media.name\u001f\(.properties["media.name"])"
           elif (.properties["node.name"]? // "" | s) != "" then
             "node.name\u001f\(.properties["node.name"])"
           else empty end) as $kv
        | "\($class)\u001f\($kv)";'

# Prints "<class>:<field>:<escaped value>" for the key parts read from stdin.
format_key() {
    local class field value
    IFS=$'\x1f' read -r class field value || true
    [[ -n "${class:-}" && -n "${field:-}" ]] || return 1
    printf '%s:%s:%s\n' "$class" "$field" "$(state_escape "$value")"
}

# Prints the state key WirePlumber would use for sink-input <idx>, rebuilt from
# the live stream properties.
stream_key() {
    local idx="$1" json
    if ! json="$(pactl --format=json list sink-inputs 2>/dev/null)"; then
        return 1
    fi
    printf '%s\n' "$json" \
        | jq -r --argjson idx "$idx" "$KEY_PARTS_JQ"' .[] | select(.index == $idx) | key_parts' \
        | format_key
}

# Prints "key<TAB>target" for every persisted target in $STATE.
read_targets() {
    local line key target
    [[ -r "$STATE" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"
        target="$(printf '%s' "${line#*=}" | jq -r '.target // ""' 2>/dev/null || true)"
        [[ -n "$target" ]] && printf '%s\t%s\n' "$key" "$target"
    done < "$STATE"
}

# Polls $STATE for up to ~3 s until <key> carries target == <target>.
# WirePlumber batches state writes, so the target can take a couple of seconds.
wait_for_target() {
    local key="$1" target="$2" i line json t
    for i in {1..30}; do
        if [[ -r "$STATE" ]]; then
            while IFS= read -r line || [[ -n "$line" ]]; do
                [[ "$line" == "$key="* ]] || continue
                json="${line#*=}"
                t="$(printf '%s' "$json" | jq -r '.target // ""' 2>/dev/null || true)"
                [[ "$t" == "$target" ]] && return 0
                break
            done < "$STATE"
        fi
        sleep 0.1
    done
    return 1
}

reload_enabled() {
    [[ -z "${AUDIO_ROUTE_NO_RELOAD:-}" ]]
}

# Restarts wireplumber and rolls the state file back from <state>.bak when the
# service does not come back.
reload_wireplumber() {
    local backup="$STATE.bak" i
    systemctl --user restart wireplumber 2>/dev/null || true
    for i in {1..50}; do
        if systemctl --user is-active --quiet wireplumber; then
            printf 'wireplumber reloaded\n'
            return 0
        fi
        sleep 0.1
    done
    if [[ -f "$backup" ]]; then
        mv -f -- "$backup" "$STATE" || true
    fi
    systemctl --user restart wireplumber 2>/dev/null || true
    printf 'error: wireplumber did not come back after the reload; restored the previous state file\n' >&2
    return 1
}

# --- commands --------------------------------------------------------------

cmd_sinks() {
    local row idx raw name state
    printf 'INDEX\tLABEL\tSTATE\tNAME\n'
    for row in "${SINK_ROWS[@]}"; do
        IFS=$'\x1f' read -r idx raw name state <<< "$row"
        printf '%s\t%s\t%s\t%s\n' "$idx" "$(sink_label "$raw" "$name")" "$state" "$name"
    done
}

cmd_apps() {
    local row i sink label app bin node media key stream
    local -a order=()
    local -A groups=()

    printf 'APP\tSINK\tSTREAMS\n'
    for row in "${APP_ROWS[@]}"; do
        IFS=$'\x1f' read -r i sink label app bin node media <<< "$row"
        key="$label"$'\t'"$sink"
        if [[ -z "${groups[$key]:-}" ]]; then
            groups[$key]=1
            order+=("$key")
        else
            groups[$key]=$(( groups[$key] + 1 ))
        fi
    done
    if (( ${#order[@]} == 0 )); then
        printf '(none)\t-\t0\n'
        return 0
    fi
    for key in "${order[@]}"; do
        IFS=$'\t' read -r label stream <<< "$key"
        printf '%s\t%s\t%s\n' "$label" "$(sink_label_by_index "$stream")" "${groups[$key]}"
    done
}

cmd_list() {
    cmd_sinks
    printf '\n'
    cmd_apps
}

cmd_pins() {
    local line key json target app label json_sinks row found=0
    local -a rows=()

    # Sink labels are cosmetic: a target may point at a device that is gone.
    SINK_ROWS=()
    if json_sinks="$(pactl --format=json list sinks 2>/dev/null)"; then
        fill_sink_rows <<< "$json_sinks"
    fi

    if [[ -r "$STATE" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            [[ "$line" == *=* ]] || continue
            key="${line%%=*}"
            json="${line#*=}"
            target="$(printf '%s' "$json" | jq -r '.target // ""' 2>/dev/null || true)"
            [[ -n "$target" ]] || continue
            app="${key#*:*:}"
            label="$(sink_label_by_name "$target" || printf '%s' '-')"
            rows+=("$app"$'\t'"$target"$'\t'"$label")
            found=1
        done < "$STATE"
    fi

    if (( found == 0 )); then
        printf 'no pinned apps\n'
        return 0
    fi
    printf 'APP\tTARGET\tLABEL\n'
    for row in "${rows[@]}"; do
        IFS=$'\t' read -r app target label <<< "$row"
        printf '%s\t%s\t%s\n' "$app" "$target" "$label"
    done
}

# Machine-readable snapshot for the Quickshell mixer: the default sink and every
# active playback stream with its PipeWire object id, current sink, the selector
# to pass to move/pin/unpin, its WirePlumber state key and persisted target.
cmd_state() {
    local sinks_json inputs_json default_sink row idx id sink selector parts key
    local -A targets=()
    local -a objects=()

    sinks_json="$(pactl --format=json list sinks 2>/dev/null)" \
        || die "pactl could not query the sinks (is PipeWire running?)"
    inputs_json="$(pactl --format=json list sink-inputs 2>/dev/null)" \
        || die "pactl could not query the active streams (is PipeWire running?)"
    default_sink="$(pactl get-default-sink 2>/dev/null || true)"

    while IFS=$'\t' read -r key sink; do
        [[ -n "$key" ]] && targets["$key"]="$sink"
    done < <(read_targets)

    while IFS= read -r row; do
        [[ -n "$row" ]] || continue
        IFS=$'\x1e' read -r idx id sink selector parts <<< "$row"
        key="$(format_key <<< "$parts" || true)"
        objects+=("$(jq -cn --argjson index "$idx" --argjson id "$id" \
            --arg sink "$sink" --arg selector "$selector" --arg key "$key" \
            --arg target "${targets[$key]:-}" \
            '{index: $index, id: $id, sink: $sink, selector: $selector,
              key: $key, target: $target}')")
    done < <(
        printf '%s\n' "$inputs_json" | jq -r --argjson sinks "$sinks_json" "$KEY_PARTS_JQ"'
            ($sinks | map({ key: (.index | tostring), value: .name }) | from_entries) as $names
            | .[]
            | (.properties["application.name"]? // "" | s) as $app
            | (.properties["application.process.binary"]? // "" | s) as $bin
            | (.properties["media.name"]? // "" | s) as $media
            | (.properties["node.name"]? // "" | s) as $node
            | [ (.index | tostring),
                (.properties["object.id"]? // "-1" | tostring),
                ($names[(.sink // -1) | tostring] // ""),
                ([$app, $bin, $media, $node]
                 | map(select(. != "" and . != "(null)")) | .[0] // ""),
                ([key_parts] | .[0] // "") ]
            | join("\u001e")'
    )

    printf '%s\n' "${objects[@]}" | jq -cs --arg default "$default_sink" \
        '{default: $default, streams: map(select(. != null))}'
}

cmd_move() {
    local app="${1:-}" sink_sel="${2:-}"
    if [[ -z "$app" || -z "$sink_sel" ]]; then
        usage_error "move needs <app> and <sink>"
    fi
    load_sinks
    load_apps
    resolve_sink "$sink_sel" || exit 1
    resolve_streams "$app" || exit 1
    do_move
}

cmd_pin() {
    local arg app sink_sel i key
    local -a args=()
    local -a keys=()
    for arg in "$@"; do
        case "$arg" in
            --no-reload) : ;;  # accepted for compatibility; pin never reloads
            *) args+=("$arg") ;;
        esac
    done
    if (( ${#args[@]} != 2 )); then
        usage_error "pin needs <app> and <sink>"
    fi
    app="${args[0]}"
    sink_sel="${args[1]}"

    load_sinks
    resolve_sink "$sink_sel" || exit 1

    load_apps
    if ! resolve_streams "$app" 1; then
        printf 'error: no active audio stream matches "%s"; play some audio from the app and run pin again\n' \
            "$app" >&2
        exit 1
    fi

    # The key is derived from live properties, never assumed from <app>.
    for i in "${MATCH_INDICES[@]}"; do
        if key="$(stream_key "$i")" && [[ -n "$key" ]]; then
            keys+=("$key")
        fi
    done
    if (( ${#keys[@]} == 0 )); then
        printf 'error: could not derive a WirePlumber state key for "%s"\n' "$app" >&2
        exit 1
    fi

    do_move || exit 1

    for key in "${keys[@]}"; do
        if ! wait_for_target "$key" "$SINK_NAME"; then
            printf 'error: WirePlumber did not record target "%s" for "%s" (key: %s)\n' \
                "$SINK_NAME" "$app" "$key" >&2
            exit 1
        fi
    done

    printf 'pinned "%s" -> %s [%s] (key: %s)\n' \
        "$app" "$SINK_LABEL" "$SINK_NAME" "${keys[0]}"
}

cmd_unpin() {
    local arg no_reload=0 reload=0 app needle line key json target derived
    local -a args=()
    local -a match_keys=()
    local -A matched=()
    local -A match_targets=()
    for arg in "$@"; do
        case "$arg" in
            --no-reload) no_reload=1 ;;
            *) args+=("$arg") ;;
        esac
    done
    if (( ${#args[@]} != 1 )); then
        usage_error "unpin needs <app>, optional --no-reload"
    fi
    app="${args[0]}"
    # Keys hold the value escaped by WirePlumber ("Music Player" -> "Music\sPlayer").
    needle="$(state_escape "$app")"
    needle="${needle,,}"

    if [[ -r "$STATE" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            [[ "$line" == *=* ]] || continue
            key="${line%%=*}"
            json="${line#*=}"
            [[ "${key,,}" == *":${needle}"* ]] || continue
            target="$(printf '%s' "$json" | jq -r '.target // ""' 2>/dev/null || true)"
            [[ -n "$target" ]] || continue
            matched["$key"]=1
            match_targets["$key"]="$target"
            match_keys+=("$key")
        done < "$STATE"
    fi

    if (( ${#match_keys[@]} == 0 )); then
        printf 'error: "%s" is not pinned\n' "$app" >&2
        exit 1
    fi

    # 1. Move the app's live streams to the default sink so the change is heard.
    if pactl --format=json list sink-inputs > /dev/null 2>&1; then
        load_sinks
        load_apps
        if resolve_streams "$app" 1; then
            local default_sink
            default_sink="$(pactl get-default-sink 2>/dev/null || true)"
            if [[ -n "$default_sink" ]] && resolve_sink "$default_sink" 2>/dev/null; then
                do_move || printf 'warning: could not move every stream to the default sink\n' >&2
            fi
        fi
    fi

    # 2. Back up, then rewrite only the matched lines, atomically.
    cp -f -- "$STATE" "$STATE.bak" || die "cannot back up $STATE"

    local dir tmp newjson write_ok=1
    dir="$(dirname -- "$STATE")"
    tmp="$(mktemp "$dir/.audio-route-state.XXXXXX")" || die "cannot create a temp file in $dir"
    {
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" == *=* ]]; then
                key="${line%%=*}"
                if [[ -n "${matched[$key]:-}" ]]; then
                    if ! newjson="$(printf '%s' "${line#*=}" | jq -c 'del(.target)')"; then
                        write_ok=0
                        break
                    fi
                    printf '%s=%s\n' "$key" "$newjson"
                    continue
                fi
            fi
            printf '%s\n' "$line"
        done < "$STATE"
    } > "$tmp"
    if (( write_ok == 0 )); then
        rm -f -- "$tmp"
        die "cannot rewrite the state file at $STATE"
    fi
    chmod --reference="$STATE" -- "$tmp" 2>/dev/null || true
    mv -f -- "$tmp" "$STATE" || { rm -f -- "$tmp"; die "cannot replace $STATE"; }

    for key in "${match_keys[@]}"; do
        derived="${key#*:*:}"
        printf 'unpinned "%s" -> %s\n' "$derived" "${match_targets[$key]}"
    done

    # 3./4. Reload, poll for the service, roll back when it does not return.
    if (( no_reload == 0 )) && reload_enabled; then
        reload=1
    fi
    if (( reload == 1 )); then
        reload_wireplumber || exit 1
    else
        printf 'note: wireplumber not restarted; run "systemctl --user restart wireplumber" to activate\n'
    fi

    # 5. Only a successful (or skipped) reload drops the backup.
    rm -f -- "$STATE.bak"
}

main() {
    require_deps
    local cmd="${1:-}"
    case "$cmd" in
        ""|-h|--help|help) usage; exit 0 ;;
        list)  shift; load_sinks; load_apps; cmd_list ;;
        sinks) shift; load_sinks; cmd_sinks ;;
        apps)  shift; load_sinks; load_apps; cmd_apps ;;
        move)  shift; cmd_move "$@" ;;
        pin)   shift; cmd_pin "$@" ;;
        unpin) shift; cmd_unpin "$@" ;;
        pins)  shift; cmd_pins ;;
        state) shift; cmd_state ;;
        *) usage_error "unknown command: $cmd" ;;
    esac
}

main "$@"
