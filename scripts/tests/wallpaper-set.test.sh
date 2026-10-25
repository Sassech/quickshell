#!/usr/bin/env bash
# Tests for scripts/wallpaper-set.sh with stubbed awww/hyprctl/parse-matugen (never touches the real desktop).
# Run: bash scripts/tests/wallpaper-set.test.sh
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wallpaper-set.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
# Fedora 44 ships the wallpaper daemon as awww (swww is obsoleted by it).
# `query` only succeeds once the daemon stub ran, so the script's readiness wait orders the log.
cat > "$BIN/awww" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == query ]] && { [[ -f "$CALL_LOG.daemon" ]]; exit; }
echo "awww $*" >> "$CALL_LOG"
EOF
printf '#!/usr/bin/env bash\necho "awww-daemon $*" >> "$CALL_LOG"; touch "$CALL_LOG.daemon"\n' > "$BIN/awww-daemon"
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN/pgrep"
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "monitors -j" ]] && echo '[{"name":"eDP-1"}]'
exit 0
EOF
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG" HOME="$WORK/home"

QS="$HOME/.config/quickshell"
mkdir -p "$QS/scripts" "$QS/config" "$QS/Components" "$QS/lockscreen"
cp "$SRC" "$QS/scripts/"
printf 'import sys\nopen(sys.argv[-2], "w").write("theme")\n' > "$QS/scripts/parse-matugen.py"
WP="$WORK/wall.png"
printf 'png' > "$WP"

echo "wallpaper-set.sh"

: > "$LOG"; rm -f "$LOG.daemon"
bash "$QS/scripts/wallpaper-set.sh" "$WP" eDP-1 > /dev/null 2>&1
check "setting an image exits 0" test $? -eq 0
check "starts the awww daemon" grep -q "^awww-daemon" "$LOG"
check "sends the image to awww" grep -q "^awww img $WP -o eDP-1" "$LOG"

: > "$LOG"; rm -f "$LOG.daemon"
bash "$QS/scripts/wallpaper-set.sh" --restore > /dev/null 2>&1
check "restore exits 0" test $? -eq 0
check "restore sends the saved image to awww" grep -q "^awww img $WP -o eDP-1 --transition-type none" "$LOG"

# An in-session swww -> awww upgrade keeps using the swww daemon that is already running.
OLD="$WORK/old"
mkdir -p "$OLD"
printf '#!/usr/bin/env bash\n[[ "$*" == "-x swww-daemon" ]]\n' > "$OLD/pgrep"
printf '#!/usr/bin/env bash\n[[ "$1" == query ]] && exit 0\necho "swww $*" >> "$CALL_LOG"\n' > "$OLD/swww"
chmod +x "$OLD"/*
: > "$LOG"
PATH="$OLD:$PATH" bash "$QS/scripts/wallpaper-set.sh" "$WP" eDP-1 > /dev/null 2>&1
check "a running swww daemon is reused" grep -q "^swww img $WP -o eDP-1" "$LOG"
check "no second wallpaper daemon is started" bash -c '! grep -q "daemon" "$1"' _ "$LOG"

# Every palette regeneration is carried to the other apps (app-theme.py), best-effort.
cat > "$QS/scripts/app-theme.py" <<'EOF'
import os, sys
with open(os.environ["CALL_LOG"], "a") as f:
    f.write("app-theme " + " ".join(sys.argv[1:]) + "\n")
sys.exit(int(os.environ.get("APP_THEME_EXIT", "0")))
EOF
: > "$LOG"
bash "$QS/scripts/wallpaper-set.sh" "$WP" eDP-1 > /dev/null 2>&1
check "setting an image themes the apps from palette.json" \
    grep -qx "app-theme apply $QS/lockscreen/palette.json" "$LOG"

: > "$LOG"
bash "$QS/scripts/wallpaper-set.sh" --restore > /dev/null 2>&1
check "restore themes the apps" grep -qx "app-theme apply $QS/lockscreen/palette.json" "$LOG"

: > "$LOG"
bash "$QS/scripts/wallpaper-set.sh" --theme-only > /dev/null 2>&1
check "--theme-only themes the apps" grep -qx "app-theme apply $QS/lockscreen/palette.json" "$LOG"

# A HyDE theme source themes the apps too.
printf '#!/usr/bin/env bash\n[[ "$1" == path ]] && echo "%s"\n' "$WORK/hyde" > "$QS/scripts/hyde-theme.sh"
mkdir -p "$WORK/hyde"
echo "hyde:Test" > "$QS/config/theme-source"
: > "$LOG"
bash "$QS/scripts/wallpaper-set.sh" --theme-only > /dev/null 2>&1
check "a HyDE theme source themes the apps" grep -qx "app-theme apply $QS/lockscreen/palette.json" "$LOG"
rm -f "$QS/config/theme-source"

: > "$LOG"
APP_THEME_EXIT=1 bash "$QS/scripts/wallpaper-set.sh" "$WP" eDP-1 > /dev/null 2> "$WORK/err"
check "a failing app does not fail the wallpaper change" test $? -eq 0
check "a failing app is reported" grep -q "app-theme" "$WORK/err"

# A failed palette leaves the apps alone.
printf 'import sys\nsys.exit(1)\n' > "$QS/scripts/parse-matugen.py"
: > "$LOG"
bash "$QS/scripts/wallpaper-set.sh" "$WP" eDP-1 > /dev/null 2>&1
check "a failed palette does not theme the apps" bash -c '! grep -q "^app-theme" "$1"' _ "$LOG"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
