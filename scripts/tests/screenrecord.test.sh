#!/usr/bin/env bash
# Tests for scripts/screenrecord.sh with stubbed wf-recorder, slurp, hyprctl and notify-send.
# Run: bash scripts/tests/screenrecord.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/screenrecord.sh"
WORK="$(mktemp -d)"
PKILL="$(command -v pkill)"
trap '"$PKILL" -f "$WORK/bin/wf-recorder" 2>/dev/null; rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
# wf-recorder records until SIGINT, then writes the file named by -f (like the real one finalizing the mp4).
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
echo '[{"name":"DP-1","focused":false},{"name":"eDP-1","focused":true}]'
EOF
cat > "$BIN/notify-send" <<'EOF'
#!/usr/bin/env bash
echo "notify-send $*" >> "$CALL_LOG"
EOF
chmod +x "$BIN"/*
SYS="$WORK/sys"; mkdir -p "$SYS"
for tool in bash python3 cat mkdir date basename rm grep sleep kill jq find wc setsid head sed seq; do ln -s "$(command -v "$tool")" "$SYS/$tool"; done
export PATH="$BIN:$SYS" CALL_LOG="$LOG" XDG_VIDEOS_DIR="$WORK/videos" XDG_RUNTIME_DIR="$WORK/run"
mkdir -p "$XDG_RUNTIME_DIR"
STATE="$XDG_RUNTIME_DIR/qs-screenrecord"

run() { : > "$LOG"; bash "$SCRIPT" "$@"; }
# The recorder starts in the background; give it a moment to log its arguments.
logged() { for _ in $(seq 40); do grep -q "$1" "$LOG" && return 0; sleep 0.05; done; return 1; }
videos() { find "$XDG_VIDEOS_DIR/Recordings" -type f 2>/dev/null | wc -l; }

echo "screenrecord.sh"

check "status is off before recording" test "$(bash "$SCRIPT" status)" = off

run start region; rc=$?
check "start region exits 0" test "$rc" -eq 0
check "start region records the slurp geometry" logged '^wf-recorder -g 10,20 300x200 -f .*/Recordings/recording_.*\.mp4' "$LOG"
check "start region reports status on" test "$(bash "$SCRIPT" status)" = on
check "start writes the state file the bar watches" test -s "$STATE"

run start region; rc=$?
check "start while recording exits non-zero" test "$rc" -ne 0
check "start while recording launches nothing new" bash -c '! grep -q "^wf-recorder" "$1"' _ "$LOG"

run stop; rc=$?
check "stop exits 0" test "$rc" -eq 0
check "stop lets wf-recorder finish the file" test "$(videos)" -eq 1
check "stop clears the state file" test ! -e "$STATE"
check "stop reports status off" test "$(bash "$SCRIPT" status)" = off
check "stop notifies with the saved file" grep -q '^notify-send .*Recording saved.*recording_' "$LOG"

run stop; rc=$?
check "stop when idle exits 0 and does nothing" bash -c '[[ $0 -eq 0 ]] && ! grep -q "^notify-send" "$1"' "$rc" "$LOG"

run start fullscreen; rc=$?
check "start fullscreen records the focused output" logged '^wf-recorder -o eDP-1 -f ' "$LOG"
run toggle
check "toggle while recording stops it" test "$(bash "$SCRIPT" status)" = off

: > "$LOG"; SLURP_CANCEL=1 bash "$SCRIPT" toggle; rc=$?
check "toggle when idle starts a region pick; cancelling exits non-zero" test "$rc" -ne 0
check "a cancelled pick starts no recorder" bash -c '! grep -q "^wf-recorder" "$1"' _ "$LOG"
check "a cancelled pick leaves status off" test "$(bash "$SCRIPT" status)" = off

echo 999999 > "$STATE"
check "a stale state file (dead pid) reads as off" test "$(bash "$SCRIPT" status)" = off

rm "$BIN/wf-recorder"
run start region; rc=$?
check "start without wf-recorder exits non-zero" test "$rc" -ne 0
check "start without wf-recorder says so" grep -q '^notify-send .*wf-recorder' "$LOG"

run bogus; rc=$?
check "unknown command exits 2" test "$rc" -eq 2

[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
