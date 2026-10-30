#!/usr/bin/env bash
# Integration test for scripts/audio-route.sh: routes a synthetic pw-play stream
# to another sink, then exercises pin / pins / unpin. pins and unpin run against
# a throwaway WirePlumber state file (AUDIO_ROUTE_STATE); pin runs against the
# real state because that is what WirePlumber itself writes, and pin only reads
# it. Needs a running PipeWire session plus pactl, jq, pw-play and python3;
# otherwise it is skipped. It never restarts wireplumber and never writes the
# real state file.
# Run: bash scripts/tests/audio-route.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/audio-route.sh"
WORK="$(mktemp -d)"
SEED="$WORK/stream-properties"
SEED_APP="qs-route-seed"
REAL_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/wireplumber/stream-properties"
TAG="qs-route-test"
PLAYER=""
STREAM_IDX=""
ORIG_SINK_NAME=""

cleanup() {
    # Put the test stream back on the sink it started on before killing it.
    if [[ -n "$STREAM_IDX" && -n "$ORIG_SINK_NAME" ]]; then
        pactl move-sink-input "$STREAM_IDX" "$ORIG_SINK_NAME" 2>/dev/null || true
    fi
    [[ -n "$PLAYER" ]] && kill "$PLAYER" 2>/dev/null
    rm -rf "$WORK"
}
trap cleanup EXIT

for tool in pactl jq pw-play python3; do
    command -v "$tool" > /dev/null || { echo "skipped: $tool not installed"; exit 0; }
done
pactl info > /dev/null 2>&1 || { echo "skipped: no PipeWire/Pulse session"; exit 0; }
[[ -f "$SCRIPT" ]] || { echo "FAIL missing $SCRIPT"; echo "1 failed"; exit 1; }

export AUDIO_ROUTE_NO_RELOAD=1

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

json() { pactl --format=json "$@" 2>/dev/null; }

# index<TAB>sink-name for every sink, one per line.
sink_table() {
    json list sinks | jq -r '.[] | "\(.index)\t\(.name)"'
}

# index<TAB>sink-index of the test stream, empty while it does not exist yet.
stream_info() {
    json list sink-inputs | jq -r --arg tag "$TAG" '
        [ .[] | select((.properties["media.name"] // "") == $tag
                       or (.properties["application.name"] // "") == $tag) ]
        | .[0] // empty
        | "\(.index)\t\(.sink)"'
}

stream_sink() {
    json list sink-inputs | jq -r --argjson idx "$STREAM_IDX" '
        .[] | select(.index == $idx) | .sink'
}

# JSON of the seeded entry, empty once the entry is gone.
seed_json() {
    sed -n "s|^Output/Audio:application.name:${SEED_APP}=||p" "$SEED"
}

seed_has_no_target() {
    seed_json | jq -e 'has("target") | not' > /dev/null
}

seed_keeps_fields() {
    seed_json | jq -e '.volume == 0.75 and .mute == false' > /dev/null
}

# 20 s of silence; the unique media/application name marks the test's own stream.
python3 -I - "$WORK/silence.wav" <<'PY'
import sys, wave
w = wave.open(sys.argv[1], "wb")
w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000)
w.writeframes(b"\0" * 48000 * 4 * 20); w.close()
PY

pw-play --volume 1.0 --media-role Music \
    -P '{ application.name = "qs-route-test", media.name = "qs-route-test" }' \
    "$WORK/silence.wav" &
PLAYER=$!

info=""
for _ in {1..100}; do
    info="$(stream_info)"
    [[ -n "$info" ]] && break
    sleep 0.1
done

echo "audio route"

# Case 2: the stream is visible to pactl.
check "the test stream appears in sink-inputs" test -n "$info"
if [[ -z "$info" ]]; then
    echo "1 failed"
    exit 1
fi
STREAM_IDX="${info%%$'\t'*}"
ORIG_SINK_IDX="${info##*$'\t'}"
ORIG_SINK_NAME="$(sink_table | awk -F'\t' -v i="$ORIG_SINK_IDX" '$1 == i { print $2 }')"

# Case 1: list works and mentions the playing app.
bash "$SCRIPT" list > "$WORK/list.out" 2> "$WORK/list.err"
list_rc=$?
check "list exits 0" test "$list_rc" -eq 0
check "list mentions the test app" grep -qF "$TAG" "$WORK/list.out"

# Case 3: move the stream to another real sink.
TARGET_IDX=""
TARGET_NAME=""
while IFS=$'\t' read -r s_idx s_name; do
    [[ "$s_idx" == "$ORIG_SINK_IDX" ]] && continue
    [[ -z "$s_name" ]] && continue
    TARGET_IDX="$s_idx"
    TARGET_NAME="$s_name"
    break
done <<< "$(sink_table)"

if [[ -z "$TARGET_NAME" ]]; then
    echo "skipped: need at least two sinks to test a move"
    exit 0
fi

bash "$SCRIPT" move "$TAG" "$TARGET_NAME" > "$WORK/move.out" 2> "$WORK/move.err"
move_rc=$?
sleep 0.5
check "move to another sink exits 0" test "$move_rc" -eq 0
check "the stream is now on the requested sink" test "$(stream_sink)" = "$TARGET_IDX"

# Case 3b: state reports the stream with its object id, current sink and selector.
bash "$SCRIPT" state > "$WORK/state.out" 2> "$WORK/state.err"
state_rc=$?
check "state exits 0" test "$state_rc" -eq 0
check "state is valid JSON with default and streams" \
    test "$(jq -r 'has("default") and (.streams | type == "array")' "$WORK/state.out" 2>/dev/null)" = true
state_stream() {
    jq -c --argjson idx "$STREAM_IDX" '.streams[] | select(.index == $idx)' "$WORK/state.out"
}
check "state lists the test stream on its current sink" \
    test "$(state_stream | jq -r '.sink')" = "$TARGET_NAME"
check "state gives the stream's PipeWire object id" \
    test "$(state_stream | jq -r '.id | type')" = number
check "state gives a selector that matches the app" \
    test "$(state_stream | jq -r '.selector')" = "$TAG"
check "state gives the WirePlumber key" \
    test "$(state_stream | jq -r '.key')" = "Output/Audio:application.name:$TAG"

# Case 3c: state reads persisted targets from the state file.
printf '%s\n' '[stream-properties]' \
    "Output/Audio:application.name:${TAG}={\"target\":\"${TARGET_NAME}\"}" > "$WORK/state-seed"
AUDIO_ROUTE_STATE="$WORK/state-seed" bash "$SCRIPT" state > "$WORK/state.out" 2>/dev/null
check "state reports the persisted target" \
    test "$(state_stream | jq -r '.target')" = "$TARGET_NAME"

# Case 4: an unknown sink selector is an error.
bash "$SCRIPT" move "$TAG" zzz-does-not-exist > /dev/null 2>&1
check "move to an unknown sink fails" test $? -ne 0

# Case 5: pins reads a seeded state file and shows app + target.
printf '%s\n' '[stream-properties]' \
    "Output/Audio:application.name:${SEED_APP}={\"mute\":false, \"target\":\"${TARGET_NAME}\", \"volume\":0.750000}" \
    'Output/Audio:application.name:qs-route-keep={"mute":true, "volume":0.500000}' \
    > "$SEED"

AUDIO_ROUTE_STATE="$SEED" bash "$SCRIPT" pins > "$WORK/pins.out" 2> "$WORK/pins.err"
pins_rc=$?
check "pins exits 0" test "$pins_rc" -eq 0
check "pins lists the seeded app" grep -qF "$SEED_APP" "$WORK/pins.out"
check "pins lists the seeded target" grep -qF "$TARGET_NAME" "$WORK/pins.out"

# Case 6: unpin drops target but keeps volume and mute.
AUDIO_ROUTE_STATE="$SEED" bash "$SCRIPT" unpin "$SEED_APP" --no-reload \
    > "$WORK/unpin.out" 2> "$WORK/unpin.err"
unpin_rc=$?
check "unpin exits 0" test "$unpin_rc" -eq 0
check "unpin removes the target" seed_has_no_target
check "unpin keeps volume and mute" seed_keeps_fields

# Case 6b: unpin matches app names with spaces (WirePlumber stores them as \s).
printf '%s\n' '[stream-properties]' \
    "Output/Audio:application.name:qs\\sroute\\sspaced={\"mute\":false, \"target\":\"${TARGET_NAME}\", \"volume\":0.750000}" \
    > "$WORK/spaced"
AUDIO_ROUTE_STATE="$WORK/spaced" bash "$SCRIPT" unpin "qs route spaced" --no-reload > /dev/null 2>&1
check "unpin of an app name with spaces exits 0" test $? -eq 0
check "unpin removes the target of the spaced name" \
    test "$(sed -n 's/^Output[^=]*=//p' "$WORK/spaced" | jq -r 'has("target")' 2>/dev/null)" = false

# Case 7: unpinning an unknown app fails.
AUDIO_ROUTE_STATE="$SEED" bash "$SCRIPT" unpin qs-route-unknown --no-reload \
    > /dev/null 2>&1
check "unpin of an unknown app fails" test $? -ne 0

# Case 8: pin against the real WirePlumber state (pin only reads that file).
# WirePlumber clears the persisted target when a stream sits on the default
# sink, so the pinned sink must differ from both the current and default sink.
CUR_SINK_IDX="$(stream_sink)"
DEFAULT_SINK="$(pactl get-default-sink 2>/dev/null || true)"
PIN_TARGET_NAME=""
while IFS=$'\t' read -r s_idx s_name; do
    [[ "$s_idx" == "$CUR_SINK_IDX" ]] && continue
    [[ "$s_name" == "$DEFAULT_SINK" ]] && continue
    [[ -z "$s_name" ]] && continue
    PIN_TARGET_NAME="$s_name"
    break
done <<< "$(sink_table)"

if [[ -z "$PIN_TARGET_NAME" ]]; then
    echo "skipped: need a non-default sink to test pin"
    exit 0
fi

env -u AUDIO_ROUTE_STATE bash "$SCRIPT" pin "$TAG" "$PIN_TARGET_NAME" \
    > "$WORK/pin.out" 2> "$WORK/pin.err"
pin_rc=$?
check "pin exits 0" test "$pin_rc" -eq 0
check "pin prints a persisted key" grep -qE '\(key: [^)]+\)' "$WORK/pin.out"

PIN_KEY="$(sed -n 's/.*(key: \(.*\))$/\1/p' "$WORK/pin.out")"
check "pin printed a non-empty key" test -n "$PIN_KEY"
check "the key is present in WirePlumber's state file" grep -qF "$PIN_KEY=" "$REAL_STATE"
PIN_TARGET="$(grep -F "$PIN_KEY=" "$REAL_STATE" | tail -1 | sed 's/^[^=]*=//' | jq -r '.target // ""' 2>/dev/null)"
check "the state entry carries the pinned target" test "$PIN_TARGET" = "$PIN_TARGET_NAME"

if [[ $fails -gt 0 ]]; then
    [[ -s "$WORK/pin.err" ]] && sed -n '1,5p' "$WORK/pin.err"
    [[ -s "$WORK/unpin.err" ]] && sed -n '1,5p' "$WORK/unpin.err"
    [[ -s "$WORK/move.err" ]] && sed -n '1,5p' "$WORK/move.err"
    echo "$fails failed"
    exit 1
fi
echo "all passed"
echo "$fails failed"
