#!/usr/bin/env bash
# Tests for scripts/theme-default.sh in a throwaway HOME, against a local git fixture (no network).
# Run: bash scripts/tests/theme-default.test.sh
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# ── Fixture: Catppuccin-Mocha branch laid out like HyDE-Project/hyde-themes ──
REPO="$WORK/hyde-themes"
git init -q -b main "$REPO"
git -C "$REPO" commit -q --allow-empty -m init
git -C "$REPO" switch -q --orphan Catppuccin-Mocha
theme="$REPO/Configs/.config/hyde/themes/Catppuccin Mocha"
mkdir -p "$theme/wallpapers" "$theme/logo"
printf 'background #1E1E2E\n' > "$theme/kitty.theme"
for w in a.png b.jpg c.gif; do printf '%s' "$w" > "$theme/wallpapers/$w"; done
printf 'logo' > "$theme/logo/mark.png"
git -C "$REPO" add -A && git -C "$REPO" commit -q -m mocha
git -C "$REPO" switch -q main

# Fresh HOME with the scripts under test; wallpaper-set.sh is a stub that logs its arguments.
new_home() {
    export HOME="$WORK/home-$1"
    QS="$HOME/.config/quickshell"
    mkdir -p "$QS/scripts" "$QS/Components" "$QS/config"
    cp "$SRC/theme-default.sh" "$SRC/hyde-theme.sh" "$QS/scripts/"
    printf '// default palette\n' > "$QS/Components/Theme.default.qml"
    cat > "$QS/scripts/wallpaper-set.sh" << 'EOF'
#!/usr/bin/env bash
echo "$*" >> "$HOME/wallpaper-set.calls"
EOF
    export HYDE_THEMES_REPO="file://$REPO"
    export HYDE_THEMES_DIR="$HOME/.local/share/quickshell/hyde-themes"
}

echo "theme-default.sh"

# ── First install: Mocha, a random wallpaper of it, the palette regenerated ──
new_home fresh
bash "$QS/scripts/theme-default.sh" > /dev/null 2>&1
check "first install exits 0" test $? -eq 0
check "theme source is Catppuccin-Mocha" test "$(cat "$QS/config/theme-source")" = "hyde:Catppuccin-Mocha"
check "theme is installed" test -f "$HYDE_THEMES_DIR/Catppuccin-Mocha/kitty.theme"
wall="$(cat "$QS/config/current-wallpaper")"
check "wallpaper is one of the theme's wallpapers" \
    grep -qx -e "$HYDE_THEMES_DIR/Catppuccin-Mocha/wallpapers/a.png" \
             -e "$HYDE_THEMES_DIR/Catppuccin-Mocha/wallpapers/b.jpg" \
             -e "$HYDE_THEMES_DIR/Catppuccin-Mocha/wallpapers/c.gif" <<< "$wall"
check "monitor map starts empty (restore falls back to current-wallpaper)" \
    test "$(cat "$QS/config/wallpaper-monitors.json")" = "{}"
check "palette regenerated without touching the wallpaper" grep -qx -- "--theme-only" "$HOME/wallpaper-set.calls"
check "default Theme.qml copied" grep -q "default palette" "$QS/Components/Theme.qml"

# The pick is random: many runs must not always land on the same file.
picks=""
for _ in $(seq 1 30); do
    rm -f "$QS/config/theme-source"
    bash "$QS/scripts/theme-default.sh" > /dev/null 2>&1
    picks+="$(cat "$QS/config/current-wallpaper")"$'\n'
done
check "wallpaper is picked at random" test "$(sort -u <<< "$picks" | grep -c .)" -gt 1

# ── A theme already chosen is never overridden ──
new_home chosen
printf 'hyde:Tokyo-Night\n' > "$QS/config/theme-source"
printf '/some/wall.png\n' > "$QS/config/current-wallpaper"
printf '{"DP-1":"/x.png"}' > "$QS/config/wallpaper-monitors.json"
printf '// user palette\n' > "$QS/Components/Theme.qml"
bash "$QS/scripts/theme-default.sh" > /dev/null 2>&1
check "existing choice exits 0" test $? -eq 0
check "existing theme source kept" test "$(cat "$QS/config/theme-source")" = "hyde:Tokyo-Night"
check "existing wallpaper kept" test "$(cat "$QS/config/current-wallpaper")" = "/some/wall.png"
check "existing monitor map kept" test "$(cat "$QS/config/wallpaper-monitors.json")" = '{"DP-1":"/x.png"}'
check "existing Theme.qml kept" grep -q "user palette" "$QS/Components/Theme.qml"
check "nothing fetched" test ! -e "$HYDE_THEMES_DIR/Catppuccin-Mocha"
check "palette not regenerated" test ! -e "$HOME/wallpaper-set.calls"

# ── Offline install: stays on matugen, the shell still gets a palette ──
new_home offline
export HYDE_THEMES_REPO="file://$WORK/missing-repo"
err="$(bash "$QS/scripts/theme-default.sh" 2>&1 > /dev/null)"
check "failed fetch exits 0" test $? -eq 0
check "failed fetch explains itself" grep -qi "matugen" <<< "$err"
check "failed fetch leaves no theme source" test ! -e "$QS/config/theme-source"
check "failed fetch still copies the default Theme.qml" grep -q "default palette" "$QS/Components/Theme.qml"

new_home args
bash "$QS/scripts/theme-default.sh" extra > /dev/null 2>&1
check "rejects arguments" test $? -eq 2

echo ""
if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
