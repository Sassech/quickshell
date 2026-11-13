#!/usr/bin/env bash
# Tests for scripts/screenrecord.sh with stubbed wf-recorder, slurp, hyprctl, notify-send,
# ffmpeg, pactl, pw-dump and pw-link.
# Run: bash scripts/tests/screenrecord.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/screenrecord.sh"
WORK="$(mktemp -d)"
PKILL="$(command -v pkill)"
trap '"$PKILL" -f "$WORK/" 2>/dev/null; rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
# wf-recorder records until SIGINT, then writes the file named by -f (like the real one finalizing the file).
# Python, like the real C program, can install a SIGINT handler even though bash ignores SIGINT in background jobs.
cat > "$BIN/wf-recorder" <<'EOF'
#!/usr/bin/env python3
import os, signal, sys, time
args = sys.argv[1:]
with open(os.environ["CALL_LOG"], "a") as log:
    log.write("wf-recorder " + " ".join(args) + "\n")
out = args[args.index("-f") + 1]
def done(*_):
    open(out, "w").write("video")
    sys.exit(0)
signal.signal(signal.SIGINT, done)
while True:
    time.sleep(0.05)
EOF
cat > "$BIN/slurp" <<'EOF'
#!/usr/bin/env bash
echo "slurp $*" >> "$CALL_LOG"
[[ "${SLURP_CANCEL:-0}" == 1 ]] && exit 1
echo "10,20 300x200"
EOF
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    monitors)     echo '[{"name":"DP-1","focused":false},{"name":"eDP-1","focused":true}]' ;;
    activewindow) [[ "${NO_WINDOW:-0}" == 1 ]] && echo '{}' || echo '{"at":[10,44],"size":[942,992]}' ;;
esac
EOF
cat > "$BIN/notify-send" <<'EOF'
#!/usr/bin/env bash
echo "notify-send $*" >> "$CALL_LOG"
EOF
# ffmpeg remux: writes the last argument (the output file).
cat > "$BIN/ffmpeg" <<'EOF'
#!/usr/bin/env bash
echo "ffmpeg $*" >> "$CALL_LOG"
echo remuxed > "${@: -1}"
EOF
cat > "$BIN/pactl" <<'EOF'
#!/usr/bin/env bash
echo "pactl $*" >> "$CALL_LOG"
[[ "$1" == load-module ]] && echo 42
exit 0
EOF
cat > "$BIN/pw-dump" <<'EOF'
#!/usr/bin/env bash
cat "$PW_DUMP"
EOF
cat > "$BIN/pw-link" <<'EOF'
#!/usr/bin/env bash
echo "pw-link $*" >> "$CALL_LOG"
EOF
chmod +x "$BIN"/*
SYS="$WORK/sys"; mkdir -p "$SYS"
for tool in bash python3 cat mkdir date basename dirname rm mv grep sleep kill jq find wc setsid head sed seq tr; do ln -s "$(command -v "$tool")" "$SYS/$tool"; done
export PATH="$BIN:$SYS" CALL_LOG="$LOG" XDG_VIDEOS_DIR="$WORK/videos" XDG_RUNTIME_DIR="$WORK/run"
export QS_RECORDER_CONFIG="$WORK/recorder.json" QS_RECORDER_INTERVAL=0.1 PW_DUMP="$WORK/pw.json"
# NVIDIA proprietary driver marker: absent by default, so most cases exercise the VAAPI fallback.
export QS_RECORDER_NVIDIA="$WORK/nvidia-version"
mkdir -p "$XDG_RUNTIME_DIR"
STATE="$XDG_RUNTIME_DIR/qs-screenrecord"

# PipeWire graph: default sink "spk" (monitor ports 11/12), default mic "mic0" (mono port 21),
# Brave stream (31/32), MPD stream (41/42) and the recording source qs-rec (inputs 51/52).
# MPD is already linked into qs-rec (41 -> 51).
graph() {
    cat > "$PW_DUMP" <<EOF
[
 {"id":1,"type":"PipeWire:Interface:Metadata","props":{"metadata.name":"default"},
  "metadata":[{"key":"default.audio.sink","value":{"name":"spk"}},{"key":"default.audio.source","value":{"name":"mic0"}}]},
 {"id":10,"type":"PipeWire:Interface:Node","info":{"props":{"node.name":"spk","media.class":"Audio/Sink"}}},
 {"id":11,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":10,"port.direction":"out","audio.channel":"FL"}}},
 {"id":12,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":10,"port.direction":"out","audio.channel":"FR"}}},
 {"id":13,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":10,"port.direction":"in","audio.channel":"FL"}}},
 {"id":20,"type":"PipeWire:Interface:Node","info":{"props":{"node.name":"mic0","media.class":"Audio/Source"}}},
 {"id":21,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":20,"port.direction":"out","audio.channel":"MONO"}}},
 {"id":30,"type":"PipeWire:Interface:Node","info":{"props":{"node.name":"Brave","application.name":"Brave","media.class":"Stream/Output/Audio"}}},
 {"id":31,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":30,"port.direction":"out","audio.channel":"FL"}}},
 {"id":32,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":30,"port.direction":"out","audio.channel":"FR"}}},
 {"id":40,"type":"PipeWire:Interface:Node","info":{"props":{"node.name":"mpd","application.name":"","application.process.binary":"mpd","media.class":"Stream/Output/Audio"}}},
 {"id":41,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":40,"port.direction":"out","audio.channel":"FL"}}},
 {"id":42,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":40,"port.direction":"out","audio.channel":"FR"}}},
 {"id":50,"type":"PipeWire:Interface:Node","info":{"props":{"node.name":"qs-rec","media.class":"Audio/Source/Virtual"}}},
 {"id":51,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":50,"port.direction":"in","audio.channel":"FL"}}},
 {"id":52,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":50,"port.direction":"in","audio.channel":"FR"}}},
 {"id":53,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":50,"port.direction":"out","audio.channel":"FL"}}},
 {"id":60,"type":"PipeWire:Interface:Link","info":{"output-port-id":41,"input-port-id":51}}
 $1
]
EOF
}
graph ""

run() { : > "$LOG"; bash "$SCRIPT" "$@"; }
# The recorder starts in the background; give it a moment to log its arguments.
logged() { for _ in $(seq 40); do grep -q -- "$1" "$LOG" && return 0; sleep 0.05; done; return 1; }
videos() { find "$XDG_VIDEOS_DIR/Recordings" -type f -name "$1" 2>/dev/null | wc -l; }
config() { echo "$1" > "$QS_RECORDER_CONFIG"; }
reset() { bash "$SCRIPT" stop >/dev/null 2>&1; rm -rf "$XDG_VIDEOS_DIR"; : > "$LOG"; }

echo "screenrecord.sh"

# ── defaults (no config file) ────────────────────────────────────────────────
check "status is off before recording" test "$(bash "$SCRIPT" status)" = off

run start region; rc=$?
check "start region exits 0" test "$rc" -eq 0
check "default settings without NVIDIA: HEVC on the iGPU, 60 fps CFR, region geometry, mkv" \
    logged '^wf-recorder -c hevc_vaapi -d /dev/dri/renderD128 -r 60 -g 10,20 300x200 -f .*/Recordings/recording_.*\.mkv$'
check "no audio source by default: no --audio and no virtual source" \
    bash -c '! grep -q -e "--audio" -e "^pactl" "$1"' _ "$LOG"
check "start region reports status on" test "$(bash "$SCRIPT" status)" = on
check "start writes the state file the bar watches" test -s "$STATE"
check "no mic state when the mic is not recorded" test ! -e "$STATE.mic"

run start region; rc=$?
check "start while recording exits non-zero" test "$rc" -ne 0
check "start while recording launches nothing new" bash -c '! grep -q "^wf-recorder" "$1"' _ "$LOG"

run stop; rc=$?
check "stop exits 0" test "$rc" -eq 0
check "stop lets wf-recorder finish the mkv" test "$(videos '*.mkv')" -eq 1
check "stop clears the state file" test ! -e "$STATE"
check "stop reports status off" test "$(bash "$SCRIPT" status)" = off
check "stop notifies with the saved file" grep -q '^notify-send .*Recording saved.*recording_.*\.mkv' "$LOG"
check "mkv is not remuxed" bash -c '! grep -q "^ffmpeg" "$1"' _ "$LOG"

run stop; rc=$?
check "stop when idle exits 0 and does nothing" bash -c '[[ $0 -eq 0 ]] && ! grep -q "^notify-send" "$1"' "$rc" "$LOG"

# ── modes ────────────────────────────────────────────────────────────────────
reset; run start fullscreen
check "fullscreen with monitor 'focused' records the focused output" logged ' -o eDP-1 -f '
reset; config '{"monitor":"DP-1"}'; run start fullscreen
check "fullscreen records the saved monitor" logged ' -o DP-1 -f '
reset; config '{"monitor":"HDMI-9"}'; run start fullscreen
check "a saved monitor that is not connected falls back to the focused one" logged ' -o eDP-1 -f '
reset; config '{"monitor":"DP-1"}'; run start region
check "the saved monitor does not apply to a region" logged ' -g 10,20 300x200 -f '
reset; run start active; rc=$?
check "active window records the window rectangle" logged ' -g 10,44 942x992 -f '
reset; NO_WINDOW=1 bash "$SCRIPT" start active; rc=$?
check "active with no focused window exits non-zero" test "$rc" -ne 0
check "active with no focused window starts no recorder" bash -c '! grep -q "^wf-recorder" "$1"' _ "$LOG"
check "active with no focused window says so" grep -q '^notify-send .*No active window' "$LOG"
reset; run start bogus; rc=$?
check "unknown mode exits 2" test "$rc" -eq 2

# ── saved settings ───────────────────────────────────────────────────────────
reset; config '{"codec":"h264","fps":30,"cfr":true}'; run start region
check "H.264 at 30 fps CFR" logged '^wf-recorder -c h264_vaapi -d /dev/dri/renderD128 -r 30 -g '
reset; config '{"fps":120,"cfr":false}'; run start region
check "CFR off passes no -r" logged '^wf-recorder -c hevc_vaapi -d /dev/dri/renderD128 -g '
reset; config '{"codec":"vp9","fps":45,"container":"avi"}'; run start region
check "invalid saved values fall back to the defaults" logged '^wf-recorder -c hevc_vaapi -d /dev/dri/renderD128 -r 60 -g .* -f .*\.mkv$'
reset; config 'not json'; run start region
check "an unreadable config records with the defaults" logged '^wf-recorder -c hevc_vaapi -d /dev/dri/renderD128 -r 60 -g '

reset; config '{"container":"mp4"}'; run start region
check "mp4 still records to mkv" logged ' -f .*/Recordings/recording_.*\.mkv$'
run stop
check "mp4: stop remuxes without re-encoding" grep -q '^ffmpeg .*-i .*recording_.*\.mkv -c copy .*recording_.*\.mp4$' "$LOG"
check "mp4: only the mp4 is kept" bash -c '[[ $(find "$0" -name "*.mp4" | wc -l) -eq 1 && $(find "$0" -name "*.mkv" | wc -l) -eq 0 ]]' "$XDG_VIDEOS_DIR/Recordings"
check "mp4: notifies with the mp4" grep -q '^notify-send .*Recording saved.*\.mp4' "$LOG"

# ── keybinds: toggle uses the saved settings ─────────────────────────────────
reset; config '{"codec":"h264","fps":30}'; run toggle fullscreen
check "toggle starts with the saved settings" logged '^wf-recorder -c h264_vaapi -d /dev/dri/renderD128 -r 30 -o eDP-1 -f '
run toggle
check "toggle while recording stops it" test "$(bash "$SCRIPT" status)" = off

reset; config '{}'; SLURP_CANCEL=1 bash "$SCRIPT" toggle; rc=$?
check "toggle when idle starts a region pick; cancelling exits non-zero" test "$rc" -ne 0
check "a cancelled pick starts no recorder" bash -c '! grep -q "^wf-recorder" "$1"' _ "$LOG"
check "a cancelled pick leaves status off" test "$(bash "$SCRIPT" status)" = off

# ── audio ────────────────────────────────────────────────────────────────────
reset; config '{"audio":{"system":true,"mic":true,"apps":["Brave"]}}'; graph ""; run start region
check "audio: a virtual source is created" logged '^pactl load-module module-null-sink media.class=Audio/Source/Virtual sink_name=qs-rec'
check "audio: the recorder records the virtual source" logged ' --audio=qs-rec '
check "audio: system sound (default sink monitor) is linked" bash -c 'logged() { for _ in $(seq 40); do grep -q -- "$1" "$2" && return 0; sleep 0.05; done; return 1; }; logged "^pw-link 11 51$" "$1" && logged "^pw-link 12 52$" "$1"' _ "$LOG"
check "audio: the mono mic is linked to both channels" bash -c 'grep -q "^pw-link 21 51$" "$1" && grep -q "^pw-link 21 52$" "$1"' _ "$LOG"
check "audio: the selected app is linked" bash -c 'grep -q "^pw-link 31 51$" "$1" && grep -q "^pw-link 32 52$" "$1"' _ "$LOG"
check "audio: an app that was not selected is unlinked" grep -q '^pw-link -d 41 51$' "$LOG"
check "audio: the sink's own input port is never linked" bash -c '! grep -q "^pw-link 13 " "$1"' _ "$LOG"
check "mic state is live when the mic is recorded" test "$(cat "$STATE.mic" 2>/dev/null)" = live

# A new Brave stream opens mid-recording: it is followed.
graph ',{"id":70,"type":"PipeWire:Interface:Node","info":{"props":{"node.name":"Brave","application.name":"Brave","media.class":"Stream/Output/Audio"}}},
 {"id":71,"type":"PipeWire:Interface:Port","info":{"props":{"node.id":70,"port.direction":"out","audio.channel":"FL"}}}'
check "audio: a new stream of a selected app is linked while recording" logged '^pw-link 71 51$'

# Mic mute: the mic link is removed from the recording only.
graph ',{"id":80,"type":"PipeWire:Interface:Link","info":{"output-port-id":21,"input-port-id":51}},
 {"id":81,"type":"PipeWire:Interface:Link","info":{"output-port-id":21,"input-port-id":52}}'
: > "$LOG"; bash "$SCRIPT" mic toggle
check "mic toggle mutes" test "$(bash "$SCRIPT" mic status)" = muted
check "muting unlinks the mic from the recording" bash -c 'logged() { for _ in $(seq 40); do grep -q -- "$1" "$2" && return 0; sleep 0.05; done; return 1; }; logged "^pw-link -d 21 51$" "$1" && logged "^pw-link -d 21 52$" "$1"' _ "$LOG"
check "muting never touches the system mic" bash -c '! grep -q -e "set-source-mute" -e "wpctl" "$1"' _ "$LOG"
graph ""; : > "$LOG"; bash "$SCRIPT" mic toggle
check "mic toggle again unmutes" test "$(bash "$SCRIPT" mic status)" = live
check "unmuting links the mic again" logged '^pw-link 21 51$'

run stop
check "audio: stop removes the virtual source" grep -q '^pactl unload-module 42$' "$LOG"
check "audio: stop clears the mic state" test ! -e "$STATE.mic"
check "mic status is none when not recording" test "$(bash "$SCRIPT" mic status)" = none
: > "$LOG"; bash "$SCRIPT" mic toggle; rc=$?
check "mic toggle when not recording exits non-zero" test "$rc" -ne 0

reset; config '{"audio":{"apps":["mpd"]}}'; graph ""; run start region
check "app name falls back to the process binary" bash -c 'logged() { for _ in $(seq 40); do grep -q -- "$1" "$2" && return 0; sleep 0.05; done; return 1; }; logged "^pw-link 42 52$" "$1"' _ "$LOG"
check "the mic is not linked when not selected" bash -c '! grep -q "^pw-link 21 " "$1"' _ "$LOG"
check "no mic state when only apps are recorded" test ! -e "$STATE.mic"
run stop

# ── robustness ───────────────────────────────────────────────────────────────
reset; config '{"audio":"yes","codec":"h264"}'; run start region
check "a wrongly shaped audio field keeps the other saved settings" logged '^wf-recorder -c h264_vaapi -d /dev/dri/renderD128 -r 60 -g .* -f .*\.mkv$'
check "a wrongly shaped audio field records without audio" bash -c '! grep -q -e "--audio" -e "^pactl" "$1"' _ "$LOG"
reset; config '{"audio":{"apps":"Brave","system":true}}'; graph ""; run start region
check "a wrongly shaped apps field keeps the other audio sources" logged '^pw-link 11 51$'
run stop
reset; config '{"audio":{"apps":["Say \"hi\" \\ app","Brave"]}}'; graph ""; run start region
check "app names with quotes or backslashes do not break the other apps" logged '^pw-link 31 51$'
run stop

# ── NVIDIA proprietary driver: encode with NVENC on the dGPU ────────────────
: > "$QS_RECORDER_NVIDIA"
reset; config "{}"; run start region
check "with the NVIDIA driver: HEVC on NVENC, no VAAPI device" \
    logged '^wf-recorder -c hevc_nvenc -r 60 -g 10,20 300x200 -f .*/Recordings/recording_.*\.mkv$'
run stop
reset; config '{"codec":"h264","fps":30,"cfr":false}'; run start region
check "with the NVIDIA driver: H.264 on NVENC honours the saved settings" logged '^wf-recorder -c h264_nvenc -g '
run stop
rm -f "$QS_RECORDER_NVIDIA"
reset

# wf-recorder fails right away (e.g. no VAAPI): the virtual source must not be left behind.
mv "$BIN/wf-recorder" "$BIN/wf-recorder.real"
printf '#!/usr/bin/env bash\necho "wf-recorder $*" >> "$CALL_LOG"\nexit 1\n' > "$BIN/wf-recorder"; chmod +x "$BIN/wf-recorder"
reset; config '{"audio":{"system":true}}'; graph ""; run start region
check "a recorder that dies at once unloads the virtual source" logged '^pactl unload-module 42$'
check "a recorder that dies at once says the recording failed" logged '^notify-send .*Screen recording.*could not start'
check "a recorder that dies at once reads as off" test "$(bash "$SCRIPT" status)" = off
check "a recorder that dies at once leaves no audio state" bash -c 'for _ in $(seq 40); do [[ ! -e "$1" ]] && exit 0; sleep 0.05; done; exit 1' _ "$STATE.audio"
echo 42 > "$STATE.audio"; : > "$LOG"; bash "$SCRIPT" start region
check "a leftover virtual source is unloaded before loading a new one" bash -c '[[ "$(grep -n "^pactl" "$1" | head -1)" == *"unload-module 42"* ]]' _ "$LOG"
mv "$BIN/wf-recorder.real" "$BIN/wf-recorder"
reset

echo 999999 > "$STATE"
check "a stale state file (dead pid) reads as off" test "$(bash "$SCRIPT" status)" = off
rm -f "$STATE"

# Missing tools: name the one that is missing, like the screenshot OCR does, and record nothing.
missing() {  # missing TOOL CONFIG MODE
    mv "$BIN/$1" "$BIN/$1.off"
    reset; config "$2"; run start "$3"; rc=$?
    check "start without $1 exits non-zero" test "$rc" -ne 0
    check "start without $1 says it is not installed" grep -q "^notify-send .*$1 is not installed" "$LOG"
    check "start without $1 launches no recorder" bash -c '! grep -q "^wf-recorder" "$1"' _ "$LOG"
    mv "$BIN/$1.off" "$BIN/$1"
}
missing slurp '{}' region
missing pactl '{"audio":{"mic":true}}' fullscreen
missing pw-link '{"audio":{"system":true}}' fullscreen
missing ffmpeg '{"container":"mp4"}' fullscreen
reset; config '{}'; mv "$BIN/pactl" "$BIN/pactl.off"; run start fullscreen
check "audio tools are not required when no audio is recorded" logged '^wf-recorder '
mv "$BIN/pactl.off" "$BIN/pactl"; reset

rm "$BIN/wf-recorder"
reset; run start region; rc=$?
check "start without wf-recorder exits non-zero" test "$rc" -ne 0
check "start without wf-recorder says so" grep -q '^notify-send .*wf-recorder' "$LOG"

run bogus; rc=$?
check "unknown command exits 2" test "$rc" -eq 2

[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
