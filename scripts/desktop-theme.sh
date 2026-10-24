#!/usr/bin/env bash
# desktop-theme.sh — carry a HyDE theme beyond the shell, the way HyDE's theme switch does:
# kitty colors, Hyprland borders/rounding, GTK/icon/cursor themes from the theme's Source/,
# and its Kvantum (Qt) theme when Kvantum is installed (`install.sh --with theming`).
# Called by theme-set.sh; see docs/HYDE-PORT.md §1.
#
# Usage: desktop-theme.sh apply <theme-dir> | restore
#   apply    Saves the current desktop settings once, then applies the theme. Idempotent.
#   restore  Puts back the settings saved by the first apply (used when returning to matugen).
#   Exit 2 = usage error. A missing tool (gsettings, hyprctl, kitty) only skips that part.
set -euo pipefail
# Byte-wise matching: in UTF-8 locales [0-9a-f] also matches non-ASCII digits and letters,
# and these patterns gate what is evaluated as Lua or read as kitty config.
export LC_ALL=C

QS_DIR="$HOME/.config/quickshell"
ORIG_FILE="$QS_DIR/config/desktop-theme.orig"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}"
KITTY_DIR="$HOME/.config/kitty"
KITTY_THEME="$KITTY_DIR/qs-theme.conf"
KITTY_MARK="# quickshell theme (managed by desktop-theme.sh)"
GS_SCHEMA="org.gnome.desktop.interface"
KV_CONFIG="$HOME/.config/Kvantum/kvantum.kvconfig"

usage() {
    echo "Usage: $0 apply <theme-dir> | restore" >&2
}

have() { command -v "$1" > /dev/null 2>&1; }

warn() { echo "⚠️  $*" >&2; }

# A failing setting is reported and skipped; it never stops the remaining steps.
gs_set() {
    gsettings set "$GS_SCHEMA" "$1" "$2" 2> /dev/null && return 0
    warn "gsettings could not set $1 to $2"
    return 1
}

# join SEP ITEM... (IFS only joins on one character)
join() {
    local sep="$1" out="$2"; shift 2
    for item in "$@"; do out+="$sep$item"; done
    printf '%s' "$out"
}

# `$NAME = value` variables at the top of hypr.theme.
# Trailing `# comments` are dropped; a theme without hypr.theme yields nothing.
hypr_var() {
    [[ -f "$1/hypr.theme" ]] || return 0
    sed -E 's/[[:space:]]+#.*$//' "$1/hypr.theme" \
        | sed -nE "s/^\\\$$2[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*\$/\\1/p" | head -n1
}

# First `col.<name> = ...` value (general block; group uses col.border_* names).
hypr_border() {
    [[ -f "$1/hypr.theme" ]] || return 0
    sed -nE "s/^[[:space:]]*col\\.$2[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*\$/\\1/p" "$1/hypr.theme" | head -n1
}

# `rounding` set directly in the decoration block (nested blocks have their own).
hypr_rounding() {
    [[ -f "$1/hypr.theme" ]] || return 0
    awk '
        { sub(/#.*/, "") }
        /\{[[:space:]]*$/ { name = $0; sub(/[[:space:]]*\{[[:space:]]*$/, "", name); gsub(/^[[:space:]]+/, "", name); stack[++depth] = name; next }
        /^[[:space:]]*\}/ { if (depth) depth--; next }
        depth == 1 && stack[1] == "decoration" && match($0, /^[[:space:]]*rounding[[:space:]]*=[[:space:]]*[0-9]+/) {
            sub(/.*=[[:space:]]*/, ""); print $1 + 0; exit
        }
    ' "$1/hypr.theme"
}

# hyprlang gradient ("rgba(..) rgba(..) 45deg") → Lua value for hl.config.
# The theme is downloaded data and the result is evaluated as Lua: only strict hex colors
# and integer angles pass; anything else is dropped.
border_to_lua() {
    local colors=() angle="" tok
    for tok in $1; do
        if [[ "$tok" =~ ^(rgba\([0-9a-fA-F]{8}\)|rgb\([0-9a-fA-F]{6}\))$ ]]; then colors+=("\"$tok\"")
        elif [[ "$tok" =~ ^([0-9]{1,3})deg$ ]]; then angle="${BASH_REMATCH[1]}"; fi
    done
    if [[ ${#colors[@]} -eq 0 ]]; then return 1; fi
    if [[ ${#colors[@]} -eq 1 && -z "$angle" ]]; then
        printf '%s' "${colors[0]}"
    else
        printf '{ colors = { %s }, angle = %s }' "$(join ", " "${colors[@]}")" "${angle:-0}"
    fi
}

# `hyprctl getoption` gradient ("gradient data: ff89b4fa 0deg") → Lua value.
current_border_lua() {
    local data colors=() tok angle=0
    data=$(hyprctl getoption "general:col.$1" 2>/dev/null | sed -n 's/^gradient data: //p' | head -n1)
    for tok in $data; do
        if [[ "$tok" =~ ^[0-9a-fA-F]{8}$ ]]; then colors+=("\"rgba(${tok:2:6}${tok:0:2})\"")
        elif [[ "$tok" =~ ^([0-9]{1,3})deg$ ]]; then angle="${BASH_REMATCH[1]}"; fi
    done
    if [[ ${#colors[@]} -eq 0 ]]; then return 1; fi
    printf '{ colors = { %s }, angle = %s }' "$(join ", " "${colors[@]}")" "$angle"
}

hypr_eval() {
    have hyprctl || return 0
    local out
    out=$(hyprctl eval "hl.config($1)" 2>&1) || true
    if [[ "$out" != ok* ]]; then warn "Hyprland: $out"; return 1; fi
}

save_orig() {
    [[ -f "$ORIG_FILE" ]] && return 0
    local tmp line
    mkdir -p "$(dirname "$ORIG_FILE")"
    tmp="$(mktemp "$ORIG_FILE.XXXXXX")"
    {
        # kv:absent = no kvantum.kvconfig yet, so restore removes the one apply creates.
        if have kvantummanager; then
            if [[ -f "$KV_CONFIG" ]]; then
                printf 'kv:theme=%s\n' "$(sed -n 's/^theme=//p' "$KV_CONFIG" | head -n1)"
            else
                printf 'kv:absent=\n'
            fi
        fi
        if have gsettings; then
            for key in gtk-theme icon-theme cursor-theme color-scheme; do
                printf 'gs:%s=%s\n' "$key" "$(gsettings get "$GS_SCHEMA" "$key" 2>/dev/null || true)"
            done
        fi
        if have hyprctl; then
            line=$(current_border_lua active_border) && printf 'hypr:active_border=%s\n' "$line"
            line=$(current_border_lua inactive_border) && printf 'hypr:inactive_border=%s\n' "$line"
            line=$(hyprctl getoption decoration:rounding 2>/dev/null | sed -n 's/^int: //p' | head -n1)
            if [[ "$line" =~ ^[0-9]{1,3}$ ]]; then printf 'hypr:rounding=%s\n' "$line"; fi
        fi
        true
    } > "$tmp"
    mv "$tmp" "$ORIG_FILE"
}

# Archives are downloaded data: refuse absolute paths and `..` before extracting.
# The listing is read whole first: piping tar into `grep -q`/`head` would let tar die
# of SIGPIPE on large archives, and under pipefail that hides an unsafe entry.
extract_archive() {
    local archive="$1" dest="$2" listing top
    if ! listing=$(tar -tzf "$archive"); then
        echo "⚠️  Skipping unreadable archive: $(basename "$archive")" >&2
        return 0
    fi
    if grep -qE '(^/|(^|/)\.\.(/|$))' <<< "$listing"; then
        echo "⚠️  Skipping unsafe archive: $(basename "$archive")" >&2
        return 0
    fi
    top=$(sed -n '1s#/.*##p' <<< "$listing")
    if [[ -n "$top" && -d "$dest/$top" ]]; then return 0; fi
    mkdir -p "$dest"
    tar -xzf "$archive" -C "$dest" --no-same-owner 2> /dev/null \
        || warn "Could not extract $(basename "$archive")"
}

# A theme name is only applied when it is installed (user or system dir); a
# skipped or failed archive must not leave GTK pointing at a missing theme.
installed_in() {
    local sub="$1" name="$2"
    [[ -n "$name" && ( -d "$DATA_DIR/$sub/$name" || -d "/usr/share/$sub/$name" ) ]]
}

# True when the theme carries a Source/<kind>_*.tar.gz archive. A cursor it does
# not ship (system-wide or absent) cannot be extracted, so it must not force a re-read.
ships() {
    compgen -G "$1/Source/$2_*.tar.gz" > /dev/null
}

apply_gtk() {
    local dir="$1" archive gtk icon cursor scheme
    gtk=$(hypr_var "$dir" GTK_THEME); icon=$(hypr_var "$dir" ICON_THEME)
    cursor=$(hypr_var "$dir" CURSOR_THEME); scheme=$(hypr_var "$dir" COLOR_SCHEME)
    # Re-applied at every login: skip reading the archives once the named themes exist.
    if ! { installed_in themes "$gtk" && { [[ -z "$icon" ]] || installed_in icons "$icon"; } \
           && { [[ -z "$cursor" ]] || installed_in icons "$cursor" || ! ships "$dir" Cursor; }; }; then
        extract_sources "$dir"
    fi
    have gsettings || return 0
    # gs_set already warns; a failed key never stops the next ones.
    if installed_in themes "$gtk"; then gs_set gtk-theme "$gtk" || true; fi
    if installed_in icons "$icon"; then gs_set icon-theme "$icon" || true; fi
    if installed_in icons "$cursor"; then gs_set cursor-theme "$cursor" || true; fi
    if [[ -n "$scheme" ]]; then gs_set color-scheme "$scheme" || true; fi
    return 0
}

extract_sources() {
    local dir="$1" archive
    shopt -s nullglob
    for archive in "$dir"/Source/Gtk_*.tar.gz; do extract_archive "$archive" "$DATA_DIR/themes"; done
    for archive in "$dir"/Source/Icon_*.tar.gz "$dir"/Source/Cursor_*.tar.gz; do
        extract_archive "$archive" "$DATA_DIR/icons"
    done
    shopt -u nullglob
}

apply_hypr() {
    local dir="$1" value parts=()
    if value=$(border_to_lua "$(hypr_border "$dir" active_border)"); then parts+=("active_border = $value"); fi
    if value=$(border_to_lua "$(hypr_border "$dir" inactive_border)"); then parts+=("inactive_border = $value"); fi
    if [[ ${#parts[@]} -gt 0 ]]; then
        hypr_eval "{ general = { col = { $(join ", " "${parts[@]}") } } }" || true
    fi
    value=$(hypr_rounding "$dir")
    if [[ -n "$value" ]]; then hypr_eval "{ decoration = { rounding = $value } }" || true; fi
    return 0
}

# HyDE ships the Kvantum theme as kvantum/kvantum.theme (svg) + kvconfig.theme, each with a
# one-line target header. Installed as "qs-<theme>" so it never clashes with a system theme.
apply_kvantum() {
    local dir="$1" name kv_dir
    [[ -f "$dir/kvantum/kvantum.theme" && -f "$dir/kvantum/kvconfig.theme" ]] || return 0
    have kvantummanager || { echo "ℹ️  Kvantum not installed; Qt theme skipped" >&2; return 0; }
    name="qs-$(basename "$dir")"
    kv_dir="$HOME/.config/Kvantum/$name"
    mkdir -p "$kv_dir"
    sed '1{/^\$HOME\//d}' "$dir/kvantum/kvantum.theme" > "$kv_dir/$name.svg"
    sed '1{/^\$HOME\//d}' "$dir/kvantum/kvconfig.theme" > "$kv_dir/$name.kvconfig"
    kvantummanager --set "$name" > /dev/null 2>&1 || warn "kvantummanager could not select $name"
}

kitty_reload() { if have pkill; then pkill -USR1 -x kitty || true; fi; }

# The theme lives in its own include, so kitty.conf only gains one include line.
apply_kitty() {
    local dir="$1"
    [[ -f "$dir/kitty.theme" && -f "$KITTY_DIR/kitty.conf" ]] || return 0
    # Only color options with a `#hex`/`none` value: kitty.theme is downloaded data and the
    # include is read as kitty config, so options like `shell` or `include` must never get through.
    local names='color[0-9]{1,3}|cursor|[a-z0-9_]*(foreground|background|_color)'
    tr -d '\r' < "$dir/kitty.theme" \
        | grep -E "^[[:space:]]*($names)[[:space:]]+(#[0-9a-fA-F]{3,8}|none)[[:space:]]*\$" \
        | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' > "$KITTY_THEME.tmp" || true
    mv "$KITTY_THEME.tmp" "$KITTY_THEME"
    if ! grep -qxF "include qs-theme.conf" "$KITTY_DIR/kitty.conf"; then
        printf '\n%s\ninclude qs-theme.conf\n' "$KITTY_MARK" >> "$KITTY_DIR/kitty.conf" \
            || warn "Could not add the theme include to kitty.conf"
    fi
    kitty_reload
}

cmd_apply() {
    local dir="$1"
    if [[ ! -f "$dir/hypr.theme" && ! -f "$dir/kitty.theme" ]]; then
        echo "❌ Not a HyDE theme directory: $dir" >&2
        return 1
    fi
    save_orig
    apply_gtk "$dir"
    apply_hypr "$dir"
    apply_kitty "$dir"
    apply_kvantum "$dir"
    echo "✅ Desktop theme applied: $(basename "$dir")"
}

cmd_restore() {
    if [[ -f "$KITTY_THEME" ]]; then
        printf '%s\n' "# empty: no HyDE theme active (kitty.conf colors apply)" > "$KITTY_THEME"
        kitty_reload
    fi
    # Nothing was applied before (matugen users who never picked a HyDE theme): stay quiet.
    [[ -f "$ORIG_FILE" ]] || return 0
    local key value failed=0
    while IFS='=' read -r key value; do
        case "$key" in
            gs:*)    if have gsettings && [[ -n "$value" ]]; then
                         # gsettings get quotes strings ('Name'); set takes the bare value.
                         value="${value#\'}"; gs_set "${key#gs:}" "${value%\'}" || failed=1
                     fi ;;
            kv:absent) rm -f "$KV_CONFIG" ;;
            kv:theme) if [[ -n "$value" ]] && have kvantummanager; then
                          kvantummanager --set "$value" > /dev/null 2>&1 \
                              || { warn "kvantummanager could not select $value"; failed=1; }
                      fi ;;
            hypr:rounding) hypr_eval "{ decoration = { rounding = $value } }" || failed=1 ;;
            hypr:*)  hypr_eval "{ general = { col = { ${key#hypr:} = $value } } }" || failed=1 ;;
        esac
    done < "$ORIG_FILE"
    # Keep the saved settings when a step failed, so a later restore can retry it.
    if [[ $failed -ne 0 ]]; then
        warn "Some settings were not restored; run desktop-theme.sh restore again"
        return 0
    fi
    rm -f "$ORIG_FILE"
    echo "✅ Desktop settings restored"
}

case "${1:-}" in
    apply)   [[ $# -eq 2 ]] || { usage; exit 2; }; cmd_apply "$2" ;;
    restore) [[ $# -eq 1 ]] || { usage; exit 2; }; cmd_restore ;;
    -h|--help) usage; exit 0 ;;
    *)       usage; exit 2 ;;
esac
