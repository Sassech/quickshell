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
    set) [[ "$3" == "${GS_FAIL:-}" ]] && exit 1
         printf '%s' "$4" > "$GS_DIR/$3"; echo "gsettings set $3 $4" >> "$CALL_LOG" ;;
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
# Like the real tool, --set creates/updates kvantum.kvconfig.
cat > "$BIN/kvantummanager" <<'EOF'
#!/usr/bin/env bash
echo "kvantummanager $*" >> "$CALL_LOG"
mkdir -p "$HOME/.config/Kvantum" && printf '[General]\ntheme=%s\n' "$2" > "$HOME/.config/Kvantum/kvantum.kvconfig"
EOF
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
$COLOR_SCHEME = prefer-dark # trailing comment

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

out="$(bash "$SCRIPT" restore 2>&1)"
check "restore without saved settings exits 0" test $? -eq 0
check "restore without saved settings prints nothing" test -z "$out"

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

# ── Kvantum never configured before the first apply ───────────────────────────
export HOME="$WORK/home2"
mkdir -p "$HOME/.config/kitty"
printf 'include ./kitty-themes/Rose.conf\n' > "$HOME/.config/kitty/kitty.conf"
bash "$SCRIPT" apply "$THEME" > /dev/null 2>&1
check "apply records that no Kvantum config existed" grep -qx "kv:absent=" "$HOME/.config/quickshell/config/desktop-theme.orig"
bash "$SCRIPT" restore > /dev/null 2>&1
check "restore removes the Kvantum config apply created" test ! -e "$HOME/.config/Kvantum/kvantum.kvconfig"

# ── One failing step does not stop the others ────────────────────────────────
export HOME="$WORK/home3"
mkdir -p "$HOME/.config/kitty"
printf 'include ./kitty-themes/Rose.conf\n' > "$HOME/.config/kitty/kitty.conf"
: > "$LOG"
out="$(GS_FAIL=color-scheme bash "$SCRIPT" apply "$THEME" 2>&1)"
check "a failing gsettings key still exits 0" test $? -eq 0
check "a failing gsettings key is reported" grep -q "could not set color-scheme" <<< "$out"
check "later steps still run after a failing key" grep -qx "background #1E1E2E" "$HOME/.config/kitty/qs-theme.conf"

# ── A theme with kitty.theme but no hypr.theme ───────────────────────────────
KONLY="$WORK/KittyOnly"
mkdir -p "$KONLY"
cp "$THEME/kitty.theme" "$KONLY/"
rm -f "$HOME/.config/kitty/qs-theme.conf"
bash "$SCRIPT" apply "$KONLY" > /dev/null 2>&1
check "a theme without hypr.theme exits 0" test $? -eq 0
check "a theme without hypr.theme still themes kitty" grep -qx "background #1E1E2E" "$HOME/.config/kitty/qs-theme.conf"

# ── Downloaded theme values never reach Lua or kitty as code ─────────────────
export HOME="$WORK/home4"
mkdir -p "$HOME/.config/kitty"
printf 'include ./kitty-themes/Rose.conf\n' > "$HOME/.config/kitty/kitty.conf"
BAD="$WORK/Bad"
mkdir -p "$BAD"
cat > "$BAD/hypr.theme" <<'EOF'
general {
    col.active_border = rgba(")..os.execute("touch_pwned")..(") 45deg
    col.inactive_border = rgba(11223344) 1);os.exit(0--deg
}
EOF
printf 'background #101010\nshell /bin/evil\ninclude /tmp/evil.conf\ncolor1 #ff0000\n' > "$BAD/kitty.theme"
: > "$LOG"
bash "$SCRIPT" apply "$BAD" > /dev/null 2>&1
check "a non-hex border color is never evaluated" bash -c '! grep -q "os\." "$1"' _ "$LOG"
check "a non-numeric angle is never evaluated" bash -c '! grep -q "exit" "$1"' _ "$LOG"
check "kitty keeps color lines" grep -qx "color1 #ff0000" "$HOME/.config/kitty/qs-theme.conf"
check "kitty drops non-color options" bash -c '! grep -qE "^(shell|include)" "$1"' _ "$HOME/.config/kitty/qs-theme.conf"

# ── restore keeps the saved settings when a step fails ────────────────────────
export HOME="$WORK/home5"
mkdir -p "$HOME/.config/kitty" "$HOME/.config/Kvantum"
printf 'include ./kitty-themes/Rose.conf\n' > "$HOME/.config/kitty/kitty.conf"
printf '[General]\n# no theme line yet\n' > "$HOME/.config/Kvantum/kvantum.kvconfig"
bash "$SCRIPT" apply "$THEME" > /dev/null 2>&1
printf '[General]\n# no theme line yet\n' > "$HOME/.config/Kvantum/kvantum.kvconfig"
out="$(GS_FAIL=gtk-theme bash "$SCRIPT" restore 2>&1)"
check "a failed restore step is reported" grep -q "could not set gtk-theme" <<< "$out"
check "a failed restore keeps the saved settings" test -f "$HOME/.config/quickshell/config/desktop-theme.orig"
bash "$SCRIPT" restore > /dev/null 2>&1
check "a Kvantum config that existed before apply is kept" test -f "$HOME/.config/Kvantum/kvantum.kvconfig"

# ── Installed themes skip re-reading the archives (login re-apply) ────────────
CORRUPT="$WORK/Corrupt"
mkdir -p "$CORRUPT/Source"
cp "$THEME/hypr.theme" "$CORRUPT/"
printf 'not a tarball' > "$CORRUPT/Source/Gtk_Broken.tar.gz"
out="$(bash "$SCRIPT" apply "$CORRUPT" 2>&1)"
check "archives are not read when the named themes are installed" bash -c '! grep -qiE "unreadable|extract" <<< "$1"' _ "$out"

# ── theme-set.sh: a HyDE source whose path lookup fails restores nothing ──────
export HOME="$WORK/home6"
QS="$HOME/.config/quickshell/scripts"
mkdir -p "$QS"
cp "$(dirname "$SCRIPT")/theme-set.sh" "$QS/"
printf '#!/usr/bin/env bash\nexit 0\n' > "$QS/wallpaper-set.sh"
printf '#!/usr/bin/env bash\n[[ "$1" == path ]] && exit 1\nexit 0\n' > "$QS/hyde-theme.sh"
printf '#!/usr/bin/env bash\necho "desktop $*" >> "$CALL_LOG"\n' > "$QS/desktop-theme.sh"
: > "$LOG"
bash "$QS/theme-set.sh" hyde Gone > /dev/null 2>&1
check "a failed path lookup does not restore the desktop" bash -c '! grep -q "desktop restore" "$1"' _ "$LOG"
bash "$QS/theme-set.sh" matugen > /dev/null 2>&1
check "matugen still restores the desktop" grep -qx "desktop restore" "$LOG"

# ── Non-ASCII digits and non-color kitty options (verifier findings) ──────────
export HOME="$WORK/home7"
mkdir -p "$HOME/.config/kitty"
printf 'include ./kitty-themes/Rose.conf\n' > "$HOME/.config/kitty/kitty.conf"
UNI="$WORK/Uni"
mkdir -p "$UNI"
printf 'general {\n    col.active_border = rgba(٠١٢٣٤٥٦٧) ٤٥deg\n    col.inactive_border = rgba(11223344) 45deg\n}\n' > "$UNI/hypr.theme"
printf 'include #fff\n  shell none\nglobinclude #123\r\nlisten_on none\ncolor4 #00ff00\r\nselection_background #222222\ntab_bar_background none\n' > "$UNI/kitty.theme"
: > "$LOG"
LC_ALL=es_MX.UTF-8 bash "$SCRIPT" apply "$UNI" > /dev/null 2>&1
check "non-ASCII digits never reach the evaluated Lua" bash -c '! LC_ALL=C grep -qP "[^\x00-\x7F]" "$1"' _ "$LOG"
check "a valid border next to them still applies" grep -qF 'inactive_border = { colors = { "rgba(11223344)" }, angle = 45 }' "$LOG"
check "kitty keeps color options" grep -qx "color4 #00ff00" "$HOME/.config/kitty/qs-theme.conf"
check "kitty keeps *_background options" grep -qx "selection_background #222222" "$HOME/.config/kitty/qs-theme.conf"
check "kitty keeps none for color options" grep -qx "tab_bar_background none" "$HOME/.config/kitty/qs-theme.conf"
check "kitty drops include/shell/globinclude/listen_on" bash -c '! grep -qE "^(include|shell|globinclude|listen_on)" "$1"' _ "$HOME/.config/kitty/qs-theme.conf"

# ── Cursor themes in the login skip guard ─────────────────────────────────────
# A named cursor the theme does not ship can never be extracted: no re-read at every login.
NOCUR="$WORK/NoCursorArchive"
mkdir -p "$NOCUR/Source"
{ cat "$THEME/hypr.theme"; echo '$CURSOR_THEME = System-Cursor'; } > "$NOCUR/hypr.theme"
printf 'not a tarball' > "$NOCUR/Source/Gtk_Broken.tar.gz"
out="$(bash "$SCRIPT" apply "$NOCUR" 2>&1)"
check "a cursor without an archive does not re-read the archives" bash -c '! grep -qiE "unreadable|extract" <<< "$1"' _ "$out"

# A missing cursor that the theme ships is extracted and selected.
WITHCUR="$WORK/WithCursor"
mkdir -p "$WITHCUR/Source" "$WORK/src/Shipped-Cursor/cursors"
{ cat "$THEME/hypr.theme"; echo '$CURSOR_THEME = Shipped-Cursor'; } > "$WITHCUR/hypr.theme"
tar -czf "$WITHCUR/Source/Cursor_Shipped.tar.gz" -C "$WORK/src" Shipped-Cursor
: > "$LOG"
bash "$SCRIPT" apply "$WITHCUR" > /dev/null 2>&1
check "a missing shipped cursor is extracted" test -d "$XDG_DATA_HOME/icons/Shipped-Cursor/cursors"
check "a missing shipped cursor is selected" grep -qx "gsettings set cursor-theme Shipped-Cursor" "$LOG"

# Once installed, the shipped cursor no longer triggers a re-read.
printf 'not a tarball' > "$WITHCUR/Source/Gtk_Broken.tar.gz"
out="$(bash "$SCRIPT" apply "$WITHCUR" 2>&1)"
check "an installed cursor does not re-read the archives" bash -c '! grep -qiE "unreadable|extract" <<< "$1"' _ "$out"

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
