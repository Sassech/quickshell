#!/usr/bin/env bash
# screenrecord.sh — grabación de pantalla con wf-recorder (+ slurp para región)
# Uso: screenrecord.sh start [region|fullscreen] | stop | toggle | status
#   El estado (pid y archivo) vive en $XDG_RUNTIME_DIR/qs-screenrecord; la barra
#   lo observa para mostrar el indicador. stop manda SIGINT para que wf-recorder
#   cierre el mp4 correctamente.

set -uo pipefail

STATE="${XDG_RUNTIME_DIR:-/tmp}/qs-screenrecord"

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

start() {
    local mode="${1:-region}" target file pid
    if recording_pid >/dev/null; then
        echo "already recording" >&2
        return 1
    fi
    if ! command -v wf-recorder >/dev/null; then
        notify-send --urgency=normal -- "Screen recording" "wf-recorder is not installed"
        return 1
    fi
    case "$mode" in
        fullscreen|full)
            local output
            output="$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name' | head -n1)"
            [[ -n "$output" ]] || return 1
            target=(-o "$output")
            ;;
        region)
            local geom
            geom="$(slurp 2>/dev/null)" || return 1
            [[ -n "$geom" ]] || return 1
            target=(-g "$geom")
            ;;
        *)
            echo "unknown mode: $mode" >&2
            return 2
            ;;
    esac
    mkdir -p "$SAVE_DIR"
    file="$SAVE_DIR/recording_$(date +"%Y-%m-%d_%H-%M-%S").mp4"
    setsid wf-recorder "${target[@]}" -f "$file" >/dev/null 2>&1 < /dev/null &
    pid=$!
    printf '%s\n%s\n' "$pid" "$file" > "$STATE"
}

stop() {
    local pid file
    pid="$(recording_pid)" || { rm -f "$STATE"; return 0; }
    file="$(sed -n 2p "$STATE")"
    kill -INT "$pid" 2>/dev/null
    for _ in $(seq 50); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    rm -f "$STATE"
    if [[ -f "$file" ]]; then
        notify-send --urgency=normal --expire-time=4000 -- "Recording saved" "$(basename "$file")"
    else
        notify-send --urgency=normal -- "Screen recording" "The recording could not be saved"
        return 1
    fi
}

case "${1:-}" in
    start)  start "${2:-region}" ;;
    stop)   stop ;;
    toggle) if [[ "$(status)" == on ]]; then stop; else start "${2:-region}"; fi ;;
    status) status ;;
    *)      echo "Usage: $0 start [region|fullscreen] | stop | toggle | status" >&2; exit 2 ;;
esac
