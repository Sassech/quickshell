#!/usr/bin/env bash
# Integration test for the Control Center per-app mixer (Modals/cc/CcAudioController.qml):
# plays a silent stream with pw-play, runs the real controller in a throwaway Quickshell
# config and checks the listing, then a volume/mute change through pactl.
# Needs a running PipeWire session plus qs, pw-play and pactl; otherwise it is skipped.
# Only the test's own stream is changed. Run: bash scripts/tests/audio-mixer.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d)"
PLAYER=""
cleanup() { [[ -n "$PLAYER" ]] && kill "$PLAYER" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT

for tool in qs pw-play pactl jq python3; do
    command -v "$tool" > /dev/null || { echo "skipped: $tool not installed"; exit 0; }
done
pactl info > /dev/null 2>&1 || { echo "skipped: no PipeWire/Pulse session"; exit 0; }

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# 20 s of silence; a unique media name tells the test's stream apart from real apps.
python3 -I - "$WORK/silence.wav" <<'PY'
import sys, wave
w = wave.open(sys.argv[1], "wb")
w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000)
w.writeframes(b"\0" * 48000 * 4 * 20); w.close()
PY
TAG="qs-mixer-test-$$"
pw-play --volume 1.0 --media-role Music -P "{ media.name = \"$TAG\" }" "$WORK/silence.wav" &
PLAYER=$!

mkdir -p "$WORK/config"
cat > "$WORK/config/shell.qml" <<QML
import QtQuick
import Quickshell
import "file://$ROOT/Modals/cc"
import "file://$ROOT/Components"
ShellRoot {
    CcAudioController { id: ctrl; panelVisible: true; panelActive: true }
    function mine() { return ctrl.appStreams.find(n => n.properties["media.name"] === "$TAG") }
    Timer {
        interval: 3000; running: true
        onTriggered: {
            const n = mine()
            console.warn("RESULT listed=" + (n !== undefined)
                + " name=" + (n ? AudioSettings.appName(n.properties, n.name) : "")
                + " detail=" + (n ? AudioSettings.appDetail(n.properties) : "")
                + " capture=" + ctrl.appStreams.some(s => s.properties["media.class"] !== "Stream/Output/Audio")
                + " route=" + (n ? (ctrl.appRoutes[n.id]?.selector ?? "") + "@" + (ctrl.appRoutes[n.id]?.sink ?? "") : ""))
            if (n) ctrl.setAppVolume(n, 0.4)
            muteStep.start()
        }
    }
    // WirePlumber restores each app's last volume/mute, so report the starting mute state
    // and check that the toggle flipped it.
    Timer {
        id: muteStep; interval: 500
        onTriggered: {
            const n = mine()
            if (n) { console.warn("START muted=" + n.audio.muted); ctrl.toggleAppMute(n) }
            done.start()
        }
    }
    Timer { id: done; interval: 800; onTriggered: Qt.quit() }
}
QML

timeout 15 qs -p "$WORK/config" > "$WORK/qs.log" 2>&1
result="$(grep -o 'RESULT .*' "$WORK/qs.log" | sed 's/\x1b\[[0-9;]*m//g')"
started_muted="$(grep -o 'START muted=[a-z]*' "$WORK/qs.log" | cut -d= -f2)"
[[ "$started_muted" == true ]] && want_mute=no || want_mute=yes
# The test's sink input as pactl sees it: volume %, mute and index.
input="$(LANG=C pactl list sink-inputs | awk -v tag="$TAG" '
    /^Sink Input/ { idx = substr($3, 2); vol = ""; mute = "" }
    /^\tMute:/    { mute = $2 }
    /^\tVolume:/  { vol = $5 }
    index($0, "media.name = \"" tag "\"") { print vol, mute, idx }')"
# Leave pw-play at 100% and unmuted in WirePlumber's restore state.
idx="${input##* }"
if [[ -n "$idx" ]]; then
    pactl set-sink-input-mute "$idx" 0 2>/dev/null
    pactl set-sink-input-volume "$idx" 100% 2>/dev/null
    sleep 0.3
fi

echo "audio mixer"
check "the controller lists the playing stream" grep -q 'listed=true' <<< "$result"
check "it is named after the app (pw-play)" grep -q 'name=pw-play' <<< "$result"
check "its detail is what is playing" grep -q "detail=$TAG" <<< "$result"
check "capture streams (cava, recorders) are left out" grep -q 'capture=false' <<< "$result"
check "setAppVolume sets the stream volume (40%)" grep -q '^40% ' <<< "$input"
check "toggleAppMute flips the stream's mute" grep -q " $want_mute $idx\$" <<< "$input"
# appRoutes (audio-route.sh state) knows the stream's selector and current sink.
sink_name="$(jq -rn --argjson i "${idx:-0}" \
    --argjson inputs "$(pactl --format=json list sink-inputs 2>/dev/null)" \
    --argjson sinks "$(pactl --format=json list sinks 2>/dev/null)" '
    ($inputs[] | select(.index == $i) | .sink) as $s | $sinks[] | select(.index == $s) | .name')"
check "appRoutes gives the app selector and its current sink" grep -q "route=pw-play@$sink_name\$" <<< "$result"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; [[ -n "$result" ]] || tail -5 "$WORK/qs.log"; exit 1; fi
