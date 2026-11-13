#!/usr/bin/env bash
# screenrecord.sh — grabación de pantalla con wf-recorder (+ slurp para región)
# Uso: screenrecord.sh start [region|fullscreen|active] | stop | toggle [modo] | status
#      screenrecord.sh mic toggle|status
#   Encoder: NVENC on the NVIDIA dGPU when the proprietary driver is loaded;
#   otherwise VAAPI on the iGPU render node (QS_RECORDER_DRI).
#   Los ajustes (codec, fps/CFR, monitor, contenedor, fuentes de audio) salen de
#   config/recorder.json; el modal los edita y los atajos graban con lo guardado.
#   El estado (pid y archivo) vive en $XDG_RUNTIME_DIR/qs-screenrecord; la barra
#   lo observa para mostrar el indicador. stop manda SIGINT para que wf-recorder
#   cierre el archivo correctamente.
#   Audio: un source virtual "qs-rec" recibe solo las fuentes elegidas (monitor del
#   sink por defecto, micrófono por defecto, apps por nombre); un bucle re-enlaza
#   cada QS_RECORDER_INTERVAL segundos para seguir los streams nuevos de esas apps.
#   "mic toggle" desconecta el micro de la grabación sin silenciarlo en el sistema.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${QS_RECORDER_CONFIG:-$ROOT/config/recorder.json}"
DRI_DEVICE="${QS_RECORDER_DRI:-/dev/dri/renderD128}"
NVIDIA_MARKER="${QS_RECORDER_NVIDIA:-/proc/driver/nvidia/version}"
INTERVAL="${QS_RECORDER_INTERVAL:-1}"
STATE="${XDG_RUNTIME_DIR:-/tmp}/qs-screenrecord"
AUDIO_STATE="$STATE.audio"   # module id, router pid, audio settings
MIC_STATE="$STATE.mic"       # live | muted (only when the mic is recorded)
REC_SOURCE="qs-rec"

VIDEOS="${XDG_VIDEOS_DIR:-}"
[[ -z "$VIDEOS" && -d "$HOME/Vídeos" ]] && VIDEOS="$HOME/Vídeos"
[[ -z "$VIDEOS" ]] && VIDEOS="$HOME/Videos"
SAVE_DIR="$VIDEOS/Recordings"

recording_pid() {
    local pid
    pid="$(head -n1 "$STATE" 2>/dev/null)" || return 1
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null && echo "$pid"
}

status() {
    if recording_pid >/dev/null; then echo on; else echo off; fi
}

# Saved settings as tab-separated fields; unknown or missing values become the defaults.
read_settings() {
    local json
    json="$(jq -c 'if type == "object" then . else {} end' "$CONFIG" 2>/dev/null)" || json='{}'
    [[ -n "$json" ]] || json='{}'
    jq -r '((.audio | objects) // {}) as $audio | [
        (if .codec == "h264" then "h264" else "hevc" end),
        (if (.fps == 30 or .fps == 60 or .fps == 120) then .fps else 60 end | tostring),
        (if .cfr == false then "false" else "true" end),
        (if .container == "mp4" then "mp4" else "mkv" end),
        (if (.monitor | type) == "string" and .monitor != "" then .monitor else "focused" end),
        ($audio.system == true | tostring),
        ($audio.mic == true | tostring)
    ] | @tsv' <<< "$json"
}

# Saved app names as a compact JSON array (kept out of the @tsv line: it escapes backslashes).
read_apps() {
    jq -c '[(.audio | objects | .apps | arrays // [])[] | strings | select(. != "")]' "$CONFIG" 2>/dev/null || echo '[]'
}

# Links to create/remove so that qs-rec receives exactly the selected sources.
# Input: pw-dump JSON. Output lines: "link OUT IN" / "unlink OUT IN" (port ids).
plan_links() {
    local system="$1" mic="$2" apps="$3"
    jq -r --argjson system "$system" --argjson mic "$mic" --argjson apps "$apps" --arg rec "$REC_SOURCE" '
        def nz: if . == "" then null else . end;
        def appname: .info.props as $p
            | ($p["application.name"] | nz) // ($p["application.process.binary"] | nz) // ($p["node.name"] | nz) // "Unknown app";
        ([.[] | select(.type == "PipeWire:Interface:Metadata" and .props["metadata.name"] == "default") | .metadata[]?]) as $md
        | ([$md[] | select(.key == "default.audio.sink") | .value.name][0] // "") as $sink
        | ([$md[] | select(.key == "default.audio.source") | .value.name][0] // "") as $source
        | [.[] | select(.type == "PipeWire:Interface:Node")] as $nodes
        | [.[] | select(.type == "PipeWire:Interface:Port")] as $ports
        | ([$nodes[] | select(.info.props["node.name"] == $rec) | .id][0]) as $recId
        | if $recId == null then empty else
            ([$ports[] | select(.info.props["node.id"] == $recId and .info.props["port.direction"] == "in")
                | {key: .info.props["audio.channel"], value: .id}] | from_entries) as $inputs
            | ([$nodes[] | select(
                    ($system and .info.props["node.name"] == $sink)
                    or ($mic and .info.props["node.name"] == $source)
                    or (.info.props["media.class"] == "Stream/Output/Audio" and (appname as $a | $apps | index($a)) != null)
                ) | .id]) as $sources
            | ([$ports[] | select((.info.props["node.id"] as $n | $sources | index($n)) != null and .info.props["port.direction"] == "out")
                | .id as $out | .info.props["audio.channel"] as $ch
                | (if $ch == "MONO" then ["FL", "FR"] else [$ch] end)[]
                | $inputs[.] // empty | "\($out) \(.)"]) as $want
            | ([$inputs[]]) as $inIds
            | ([.[] | select(.type == "PipeWire:Interface:Link") | .info
                | select((.["input-port-id"] as $i | $inIds | index($i)) != null)
                | "\(.["output-port-id"]) \(.["input-port-id"])"]) as $have
            | (($want - $have) | unique[] | "link \(.)"),
              (($have - $want) | unique[] | "unlink \(.)")
          end'
}

reconcile() {
    local system="$1" mic="$2" apps="$3" action out in
    [[ "$mic" == true && "$(cat "$MIC_STATE" 2>/dev/null)" == muted ]] && mic=false
    while read -r action out in; do
        case "$action" in
            link)   pw-link "$out" "$in" >/dev/null 2>&1 ;;
            unlink) pw-link -d "$out" "$in" >/dev/null 2>&1 ;;
        esac
    done < <(pw-dump 2>/dev/null | plan_links "$system" "$mic" "$apps")
}

# Background loop: keeps the links in step with the graph while the recorder runs.
# If the recorder dies on its own (no stop), it removes the virtual source itself.
route() {
    local pid="$1" module="$2"; shift 2
    [[ "$(sed -n 1p "$AUDIO_STATE" 2>/dev/null)" == "$module" ]] && sed -i "2s/.*/$$/" "$AUDIO_STATE"
    while kill -0 "$pid" 2>/dev/null; do
        reconcile "$@"
        sleep "$INTERVAL"
    done
    [[ "$(sed -n 1p "$AUDIO_STATE" 2>/dev/null)" == "$module" ]] && stop_audio
}

# Like the screenshot OCR: tell the user which tool is missing instead of failing silently.
need() {
    local tool
    for tool in "$@"; do
        command -v "$tool" >/dev/null && continue
        notify-send --urgency=normal -- "Screen recording" "$tool is not installed"
        return 1
    done
}

focused_output() {
    hyprctl monitors -j | jq -r '.[] | select(.focused) | .name' | head -n1
}

start() {
    local mode="${1:-region}" target file record pid
    local codec fps cfr container monitor system mic apps
    if recording_pid >/dev/null; then
        echo "already recording" >&2
        return 1
    fi
    case "$mode" in
        fullscreen|full|active|region) ;;
        *) echo "unknown mode: $mode" >&2; return 2 ;;
    esac
    need wf-recorder jq || return 1
    # A recorder that died without stop leaves its virtual source behind.
    [[ -f "$AUDIO_STATE" ]] && stop_audio
    IFS=$'\t' read -r codec fps cfr container monitor system mic < <(read_settings)
    apps="$(read_apps)"
    [[ -n "$apps" ]] || apps='[]'
    [[ "$mode" == region ]] && { need slurp || return 1; }
    [[ "$container" == mp4 ]] && { need ffmpeg || return 1; }
    if [[ "$system" == true || "$mic" == true || "$apps" != "[]" ]]; then
        need pactl pw-dump pw-link || return 1
    fi
    case "$mode" in
        fullscreen|full)
            local output="" monitors
            monitors="$(hyprctl monitors -j)"
            if [[ "$monitor" != focused ]] && jq -e --arg m "$monitor" 'any(.[]; .name == $m)' <<< "$monitors" >/dev/null; then
                output="$monitor"
            else
                output="$(jq -r '.[] | select(.focused) | .name' <<< "$monitors" | head -n1)"
            fi
            [[ -n "$output" ]] || return 1
            target=(-o "$output")
            ;;
        active)
            local geom
            geom="$(hyprctl activewindow -j | jq -r 'select(.at and .size) | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"')"
            if [[ -z "$geom" ]]; then
                notify-send --urgency=normal -- "Screen recording" "No active window to record"
                return 1
            fi
            target=(-g "$geom")
            ;;
        region)
            local geom
            geom="$(slurp 2>/dev/null)" || return 1
            [[ -n "$geom" ]] || return 1
            target=(-g "$geom")
            ;;
    esac

    local args
    if [[ -e "$NVIDIA_MARKER" ]]; then
        args=(-c "${codec}_nvenc")
    else
        args=(-c "${codec}_vaapi" -d "$DRI_DEVICE")
    fi
    [[ "$cfr" == true ]] && args+=(-r "$fps")
    args+=("${target[@]}")

    local module="" with_audio=false
    if [[ "$system" == true || "$mic" == true || "$apps" != "[]" ]]; then
        module="$(pactl load-module module-null-sink media.class=Audio/Source/Virtual \
            sink_name="$REC_SOURCE" channel_map=front-left,front-right 2>/dev/null)"
        if [[ -n "$module" ]]; then
            with_audio=true
            args+=(--audio="$REC_SOURCE")
            [[ "$mic" == true ]] && echo live > "$MIC_STATE"
            # The virtual source's ports show up asynchronously; link before recording.
            for _ in $(seq 20); do
                pw-dump 2>/dev/null | jq -e --arg rec "$REC_SOURCE" \
                    'any(.[]; .type == "PipeWire:Interface:Node" and .info.props["node.name"] == $rec)' >/dev/null && break
                sleep 0.1
            done
            reconcile "$system" "$mic" "$apps"
        else
            notify-send --urgency=normal -- "Screen recording" "Could not set up audio; recording without it"
        fi
    fi

    mkdir -p "$SAVE_DIR"
    file="$SAVE_DIR/recording_$(date +"%Y-%m-%d_%H-%M-%S").$container"
    record="${file%.*}.mkv"
    setsid wf-recorder "${args[@]}" -f "$record" >/dev/null 2>&1 < /dev/null &
    pid=$!
    printf '%s\n%s\n%s\n' "$pid" "$file" "$record" > "$STATE"
    if [[ "$with_audio" == true ]]; then
        # Written before the router starts so it can tell the state is its own; it fills in its pid.
        printf '%s\n\n%s\t%s\t%s\n' "$module" "$system" "$mic" "$apps" > "$AUDIO_STATE"
        setsid bash "${BASH_SOURCE[0]}" _route "$pid" "$module" "$system" "$mic" "$apps" >/dev/null 2>&1 < /dev/null &
    fi
    # An encoder that cannot open dies within a moment; say so instead of failing silently.
    for _ in $(seq 8); do
        sleep 0.1
        kill -0 "$pid" 2>/dev/null && continue
        stop_audio
        rm -f "$STATE" "$record"
        notify-send --urgency=critical -- "Screen recording" "The recorder could not start (encoder error)"
        return 1
    done
}

stop_audio() {
    local module router
    [[ -f "$AUDIO_STATE" ]] || { rm -f "$MIC_STATE"; return 0; }
    module="$(sed -n 1p "$AUDIO_STATE")"
    router="$(sed -n 2p "$AUDIO_STATE")"
    [[ "$router" =~ ^[0-9]+$ && "$router" != "$$" ]] && kill "$router" 2>/dev/null
    [[ -n "$module" ]] && pactl unload-module "$module" >/dev/null 2>&1
    rm -f "$AUDIO_STATE" "$MIC_STATE"
}

stop() {
    local pid file record
    pid="$(recording_pid)" || { stop_audio; rm -f "$STATE"; return 0; }
    file="$(sed -n 2p "$STATE")"
    record="$(sed -n 3p "$STATE")"
    [[ -n "$record" ]] || record="$file"
    kill -INT "$pid" 2>/dev/null
    for _ in $(seq 50); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    stop_audio
    rm -f "$STATE"
    if [[ "$record" != "$file" && -f "$record" ]]; then
        if ffmpeg -nostdin -v error -y -i "$record" -c copy "$file" && [[ -f "$file" ]]; then
            rm -f "$record"
        else
            file="$record"
        fi
    fi
    if [[ -f "$file" ]]; then
        notify-send --urgency=normal --expire-time=4000 -- "Recording saved" "$(basename "$file")"
    else
        notify-send --urgency=normal -- "Screen recording" "The recording could not be saved"
        return 1
    fi
}

mic() {
    local state
    state="$(cat "$MIC_STATE" 2>/dev/null)"
    recording_pid >/dev/null || state=""
    case "${1:-status}" in
        status) echo "${state:-none}" ;;
        toggle)
            [[ -n "$state" ]] || return 1
            if [[ "$state" == muted ]]; then echo live > "$MIC_STATE"; else echo muted > "$MIC_STATE"; fi
            # Apply now instead of waiting for the router's next pass.
            local system mic apps
            IFS=$'\t' read -r system mic apps < <(sed -n 3p "$AUDIO_STATE" 2>/dev/null)
            [[ -n "${apps:-}" ]] && reconcile "$system" "$mic" "$apps"
            return 0
            ;;
        *) echo "Usage: $0 mic toggle|status" >&2; return 2 ;;
    esac
}

case "${1:-}" in
    start)  start "${2:-region}" ;;
    stop)   stop ;;
    toggle) if [[ "$(status)" == on ]]; then stop; else start "${2:-region}"; fi ;;
    status) status ;;
    mic)    mic "${2:-status}" ;;
    _route) shift; route "$@" ;;
    *)      echo "Usage: $0 start [region|fullscreen|active] | stop | toggle [mode] | status | mic toggle|status" >&2; exit 2 ;;
esac
