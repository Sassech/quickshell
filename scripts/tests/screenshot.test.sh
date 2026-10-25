#!/usr/bin/env bash
# Tests for scripts/screenshot.sh annotate/ocr modes with stubbed grimblast, satty, tesseract, wl-copy, notify-send.
# Run: bash scripts/tests/screenshot.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/screenshot.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
# grimblast writes a fake PNG to the last argument; $GRIM_CANCEL=1 simulates an aborted selection.
cat > "$BIN/grimblast" <<'EOF'
#!/usr/bin/env bash
echo "grimblast $*" >> "$CALL_LOG"
[[ "${GRIM_CANCEL:-0}" == 1 ]] && exit 1
echo png > "${!#}"
EOF
# satty "saves" the annotated image to --output-filename.
cat > "$BIN/satty" <<'EOF'
#!/usr/bin/env bash
echo "satty $*" >> "$CALL_LOG"
while [[ $# -gt 0 ]]; do [[ "$1" == --output-filename ]] && echo annotated > "$2"; shift; done
EOF
cat > "$BIN/tesseract" <<'EOF'
#!/usr/bin/env bash
echo "tesseract $*" >> "$CALL_LOG"
[[ "${TESS_FAIL:-0}" == 1 ]] && { echo "Error opening data file" >&2; exit 1; }
printf '%s' "${OCR_TEXT-}"
EOF
cat > "$BIN/wl-copy" <<'EOF'
#!/usr/bin/env bash
echo "wl-copy $*" >> "$CALL_LOG"
[[ "${COPY_FAIL:-0}" == 1 ]] && exit 1
cat > "$CLIP"
EOF
cat > "$BIN/notify-send" <<'EOF'
#!/usr/bin/env bash
echo "notify-send $*" >> "$CALL_LOG"
EOF
chmod +x "$BIN"/*
SYS="$WORK/sys"; mkdir -p "$SYS"
for tool in bash cat mkdir date basename rm mktemp grep sed tr find wc; do ln -s "$(command -v "$tool")" "$SYS/$tool"; done
export PATH="$BIN:$SYS" CALL_LOG="$LOG" CLIP="$WORK/clip" XDG_PICTURES_DIR="$WORK/pics"

run() { : > "$LOG"; rm -f "$CLIP"; bash "$SCRIPT" "$@"; }
shots() { find "$XDG_PICTURES_DIR/Screenshots" -type f 2>/dev/null | wc -l; }

echo "screenshot.sh annotate"

run annotate; rc=$?
check "annotate exits 0" test "$rc" -eq 0
check "annotate captures a frozen area without copying it" grep -q '^grimblast --freeze save area ' "$LOG"
check "annotate opens satty on the capture, saving into Screenshots" grep -q "^satty --filename .* --output-filename $XDG_PICTURES_DIR/Screenshots/screenshot_.*\.png" "$LOG"
check "annotate lets satty copy with wl-copy" grep -q -- '--copy-command wl-copy' "$LOG"
check "annotate leaves exactly the annotated file in Screenshots" test "$(shots)" -eq 1

GRIM_CANCEL=1 run annotate; rc=$?
check "annotate with a cancelled selection exits non-zero" test "$rc" -ne 0
check "annotate with a cancelled selection never opens satty" bash -c '! grep -q "^satty" "$1"' _ "$LOG"

rm "$BIN/satty"
run annotate; rc=$?
check "annotate without satty exits non-zero" test "$rc" -ne 0
check "annotate without satty says so" grep -q '^notify-send .*satty' "$LOG"

echo "screenshot.sh ocr"

before="$(shots)"
OCR_TEXT=$'hola mundo\n' run ocr; rc=$?
check "ocr exits 0" test "$rc" -eq 0
check "ocr reads the area with English and Spanish" grep -q '^tesseract .* - -l eng+spa' "$LOG"
check "ocr copies the recognized text" test "$(cat "$CLIP")" = "hola mundo"
check "ocr notifies with the text" grep -q '^notify-send .*Text copied.*hola mundo' "$LOG"
check "ocr keeps no screenshot" test "$(shots)" -eq "$before"

OCR_TEXT=$'  \n' run ocr; rc=$?
check "ocr with no text exits non-zero" test "$rc" -ne 0
check "ocr with no text leaves the clipboard alone" test ! -e "$CLIP"
check "ocr with no text says so" grep -q '^notify-send .*No text found' "$LOG"

OCR_TEXT='-dash text' run ocr
check "ocr text starting with a dash is passed after --" grep -q '^notify-send .* -- Text copied -dash text' "$LOG"

OCR_TEXT=hola TESS_FAIL=1 run ocr; rc=$?
check "ocr with a failing tesseract exits non-zero" test "$rc" -ne 0
check "ocr with a failing tesseract reports the failure, not missing text" grep -q '^notify-send .*OCR failed' "$LOG"
check "ocr with a failing tesseract leaves the clipboard alone" test ! -e "$CLIP"

OCR_TEXT=hola COPY_FAIL=1 run ocr; rc=$?
check "ocr with a failing wl-copy exits non-zero" test "$rc" -ne 0
check "ocr with a failing wl-copy says so" grep -q '^notify-send .*Could not copy' "$LOG"

rm "$BIN/tesseract"
run ocr; rc=$?
check "ocr without tesseract exits non-zero" test "$rc" -ne 0
check "ocr without tesseract says so" grep -q '^notify-send .*tesseract' "$LOG"

echo "screenshot.sh region (unchanged)"
run region; rc=$?
check "region still copies and saves the area" grep -q '^grimblast --freeze copysave area ' "$LOG"

[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
