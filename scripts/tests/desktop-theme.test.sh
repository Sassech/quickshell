#!/usr/bin/env bash
# Tests for scripts/desktop-theme.sh with a fake HOME and stubbed gsettings/hyprctl/pkill.
# Run: bash scripts/tests/desktop-theme.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/desktop-theme.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# ── Stubs: record calls in $LOG; gsettings keeps state in $WORK/gs ─────────────
BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN" "$WORK/gs"
cat > "$BIN/gsettings" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    get) f="$GS_DIR/$3"; if [[ -f "$f" ]]; then printf "'%s'\n" "$(cat "$f")"; else echo "''"; fi ;;
    set) printf '%s' "$4" > "$GS_DIR/$3"; echo "gsettings set $3 $4" >> "$CALL_LOG" ;;
esac
EOF
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    getoption)
        case "$2" in
            general:col.active_border)   echo "gradient data: ff89b4fa 0deg" ;;
            general:col.inactive_border) echo "gradient data: ff585b70 0deg" ;;
            decoration:rounding)         echo "int: 10" ;;
        esac
        echo "set: true" ;;
    eval) echo "hyprctl eval $2" >> "$CALL_LOG"; echo ok ;;
esac
EOF
printf '#!/usr/bin/env bash\necho "pkill $*" >> "$CALL_LOG"\n' > "$BIN/pkill"
printf '#!/usr/bin/env bash\necho "kvantummanager $*" >> "$CALL_LOG"\n' > "$BIN/kvantummanager"
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" CALL_LOG="$LOG" GS_DIR="$WORK/gs"
printf 'Flat-Remix-GTK-Blue-Dark' > "$WORK/gs/gtk-theme"
printf 'Bibata-Modern-Ice' > "$WORK/gs/cursor-theme"

export HOME="$WORK/home" XDG_DATA_HOME="$WORK/home/.local/share"
mkdir -p "$HOME/.config/kitty" "$HOME/.config/quickshell/config"
printf 'include ./kitty-themes/Rose.conf\n' > "$HOME/.config/kitty/kitty.conf"
mkdir -p "$HOME/.config/Kvantum"
printf '[General]\ntheme=KvArc\n' > "$HOME/.config/Kvantum/kvantum.kvconfig"

# ── Fixture theme, laid out like an installed hyde-themes branch ──────────────
THEME="$WORK/Decay-Green"
mkdir -p "$THEME/Source" "$WORK/src/Decay-Green/gtk-3.0" "$WORK/src/Tela-circle-green"
cat > "$THEME/hypr.theme" <<'EOF'
$HOME/.config/hypr/themes/theme.conf|> $HOME/.config/hypr/themes/colors.conf
$GTK_THEME = Decay-Green
$ICON_THEME = Tela-circle-green
$COLOR_SCHEME = prefer-dark

general {
    col.active_border = rgba(90ceaaff) rgba(ecd3a0ff) 45deg
    col.inactive_border = rgba(86aaeccc)
}
group {
    groupbar {
        rounding = 2
    }
}
decoration {
    rounding = 12
}
EOF
printf '$HOME/.config/kitty/theme.conf|killall -SIGUSR1 kitty\n# comment\nbackground #1E1E2E\ncolor0 #45475A\n' > "$THEME/kitty.theme"
mkdir -p "$THEME/kvantum"
printf '$HOME/.config/Kvantum/wallbash/wallbash.svg\n<svg/>\n' > "$THEME/kvantum/kvantum.theme"
printf '$HOME/.config/Kvantum/wallbash/wallbash.kvconfig\n[%%General]\n' > "$THEME/kvantum/kvconfig.theme"
tar -czf "$THEME/Source/Gtk_DecayGreen.tar.gz" -C "$WORK/src" Decay-Green
tar -czf "$THEME/Source/Icon_TelaGreen.tar.gz" -C "$WORK/src" Tela-circle-green

echo "desktop-theme.sh"

bash "$SCRIPT" apply "$THEME" > /dev/null 2>&1
check "apply exits 0" test $? -eq 0
check "apply extracts the GTK theme" test -d "$XDG_DATA_HOME/themes/Decay-Green/gtk-3.0"
check "apply extracts the icon theme" test -d "$XDG_DATA_HOME/icons/Tela-circle-green"
check "apply sets gtk-theme" grep -qx "gsettings set gtk-theme Decay-Green" "$LOG"
check "apply sets icon-theme" grep -qx "gsettings set icon-theme Tela-circle-green" "$LOG"
check "apply sets color-scheme" grep -qx "gsettings set color-scheme prefer-dark" "$LOG"
check "apply leaves cursor alone when the theme has none" bash -c '! grep -q "set cursor-theme" "$1"' _ "$LOG"
check "apply sets the border gradient" grep -qF 'active_border = { colors = { "rgba(90ceaaff)", "rgba(ecd3a0ff)" }, angle = 45 }' "$LOG"
check "apply sets a single-color border" grep -qF 'inactive_border = "rgba(86aaeccc)"' "$LOG"
check "apply takes rounding from decoration only" grep -qF "decoration = { rounding = 12 }" "$LOG"
check "apply writes kitty colors" grep -qx "background #1E1E2E" "$HOME/.config/kitty/qs-theme.conf"
check "kitty colors skip header and comments" bash -c '! grep -qE "\||^#" "$1"' _ "$HOME/.config/kitty/qs-theme.conf"
check "kitty.conf keeps its include" grep -qx "include ./kitty-themes/Rose.conf" "$HOME/.config/kitty/kitty.conf"
check "kitty.conf includes the theme last" test "$(tail -n1 "$HOME/.config/kitty/kitty.conf")" = "include qs-theme.conf"
check "apply reloads kitty" grep -qx "pkill -USR1 -x kitty" "$LOG"
orig="$HOME/.config/quickshell/config/desktop-theme.orig"
kv="$HOME/.config/Kvantum/qs-Decay-Green"
check "apply installs the Kvantum svg without header" test "$(cat "$kv/qs-Decay-Green.svg")" = "<svg/>"
check "apply installs the Kvantum config" grep -qx "\[%General\]" "$kv/qs-Decay-Green.kvconfig"
check "apply selects the Kvantum theme" grep -qx "kvantummanager --set qs-Decay-Green" "$LOG"
check "apply saves the previous Kvantum theme" grep -qx "kv:theme=KvArc" "$HOME/.config/quickshell/config/desktop-theme.orig"
check "apply saves the previous gtk-theme" grep -qx "gs:gtk-theme='Flat-Remix-GTK-Blue-Dark'" "$orig"
check "apply saves the previous border" grep -qF 'hypr:active_border={ colors = { "rgba(89b4faff)" }, angle = 0 }' "$orig"

: > "$LOG"
bash "$SCRIPT" apply "$THEME" > /dev/null 2>&1
check "re-apply exits 0" test $? -eq 0
check "re-apply keeps one include line" test "$(grep -cx "include qs-theme.conf" "$HOME/.config/kitty/kitty.conf")" -eq 1
check "re-apply keeps the first saved settings" grep -qx "gs:gtk-theme='Flat-Remix-GTK-Blue-Dark'" "$orig"

: > "$LOG"
bash "$SCRIPT" restore > /dev/null 2>&1
check "restore exits 0" test $? -eq 0
check "restore puts gtk-theme back" grep -qx "gsettings set gtk-theme Flat-Remix-GTK-Blue-Dark" "$LOG"
check "restore puts cursor-theme back" grep -qx "gsettings set cursor-theme Bibata-Modern-Ice" "$LOG"
check "restore puts the border back" grep -qF 'active_border = { colors = { "rgba(89b4faff)" }, angle = 0 }' "$LOG"
check "restore puts the Kvantum theme back" grep -qx "kvantummanager --set KvArc" "$LOG"
check "restore puts rounding back" grep -qF "decoration = { rounding = 10 }" "$LOG"
check "restore empties the kitty theme" bash -c '! grep -q background "$1"' _ "$HOME/.config/kitty/qs-theme.conf"
check "restore drops the saved settings" test ! -e "$orig"

bash "$SCRIPT" restore > /dev/null 2>&1
check "restore without saved settings exits 0" test $? -eq 0

# ── Unsafe archive: path traversal is refused, nothing written outside ────────
EVIL="$WORK/Evil"
mkdir -p "$EVIL/Source" "$WORK/evil/a"
printf '$GTK_THEME = Evil\n' > "$EVIL/hypr.theme"
printf 'x' > "$WORK/evil/pwned"
# -P keeps the leading ../ (GNU tar strips it by default).
tar -czPf "$EVIL/Source/Gtk_Evil.tar.gz" -C "$WORK/evil/a" ../pwned
out="$(bash "$SCRIPT" apply "$EVIL" 2>&1)"
check "unsafe archive is skipped with a warning" grep -q "unsafe archive" <<< "$out"
check "unsafe archive writes nothing outside themes/" test ! -e "$XDG_DATA_HOME/pwned"

# A large archive (listing far beyond a pipe buffer) with the bad entry last.
BIG="$WORK/Big"
mkdir -p "$BIG/Source" "$WORK/big/a/Big"
printf 'x' > "$WORK/big/pwned"
for i in $(seq 1 3000); do : > "$WORK/big/a/Big/file-with-a-long-name-to-fill-the-listing-$i"; done
printf '$GTK_THEME = Big\n' > "$BIG/hypr.theme"
tar -czPf "$BIG/Source/Gtk_Big.tar.gz" -C "$WORK/big/a" Big ../pwned
out="$(bash "$SCRIPT" apply "$BIG" 2>&1)"
check "large unsafe archive is still refused" grep -q "unsafe archive" <<< "$out"
check "large unsafe archive is not extracted" test ! -e "$XDG_DATA_HOME/themes/Big"
check "a theme that was not installed is not selected" bash -c '! grep -qE "set gtk-theme (Big|Evil)" "$1"' _ "$LOG"

bash "$SCRIPT" apply "$WORK/missing" > /dev/null 2>&1
check "apply on a non-theme dir exits 1" test $? -eq 1
bash "$SCRIPT" > /dev/null 2>&1
check "no command exits 2" test $? -eq 2
bash "$SCRIPT" apply > /dev/null 2>&1
check "apply without dir exits 2" test $? -eq 2

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
