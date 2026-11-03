#!/usr/bin/env bash
# hyde-theme.sh — download HyDE themes (HyDE-Project/hyde-themes) for the palette generator.
# Each upstream theme is a git branch; only its theme folder and Source/ archives are kept.
# See docs/HYDE-PORT.md §2 for the theme layout.
#
# Usage: hyde-theme.sh list | installed | previews | fetch <theme> | path <theme>
#   <theme> is the upstream branch name, e.g. Catppuccin-Mocha. Exit 2 = usage error.
#   previews  `<theme>\t<image>` per installed theme: the first image of its wallpapers/
#             (case-insensitive name order). Themes without images are left out.
set -euo pipefail

REPO="${HYDE_THEMES_REPO:-https://github.com/HyDE-Project/hyde-themes.git}"
THEMES_DIR="${HYDE_THEMES_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/quickshell/hyde-themes}"

usage() {
    echo "Usage: $0 list | installed | previews | fetch <theme> | path <theme>" >&2
}

# Branch names only: blocks path traversal and option injection into git.
valid_name() {
    [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && "$1" != *..* ]]
}

# Remote theme branches (needs network for the default repo).
cmd_list() {
    local heads
    heads="$(git ls-remote --heads "$REPO")"
    # grep exits 1 on no match; an empty theme list is not an error.
    sed 's#.*refs/heads/##' <<< "$heads" | { grep -vx -e main -e master -e '' || true; } | sort
}

# Fetched themes; `.name` marks a complete install.
cmd_installed() {
    local dir
    [[ -d "$THEMES_DIR" ]] || return 0
    for dir in "$THEMES_DIR"/*/; do
        [[ -f "$dir.name" ]] && basename "$dir"
    done
    return 0
}

cmd_previews() {
    local theme img
    while IFS= read -r theme; do
        # sed, not head: an early-closed pipe would fail the assignment under pipefail and set -e.
        img="$( { find "$THEMES_DIR/$theme/wallpapers" -maxdepth 1 -type f \
            \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \) \
            -printf '%f\n' 2> /dev/null || true; } | LC_ALL=C sort -f | sed -n 1p)"
        [[ -n "$img" ]] && printf '%s\t%s\n' "$theme" "$THEMES_DIR/$theme/wallpapers/$img"
    done < <(cmd_installed)
    return 0
}

FETCH_TMP=""
# `if`, not `&&`: under set -e a false test in the EXIT trap would replace the exit code.
cleanup() { if [[ -n "$FETCH_TMP" ]]; then rm -rf "$FETCH_TMP"; fi; }
trap cleanup EXIT

# Not every theme uses wallpapers/ (Nordic-Blue ships walls/). Like HyDE's theme.patch.sh, every
# image outside logo/ is a wallpaper: move them all into wallpapers/ and drop the emptied folders.
gather_wallpapers() {
    local dir="$1"
    mkdir -p "$dir/wallpapers"
    find "$dir" -mindepth 2 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \) \
        ! -path "$dir/logo/*" ! -path "$dir/wallpapers/*" -exec mv -f -t "$dir/wallpapers" {} +
    find "$dir" -mindepth 1 -type d -empty -delete
}

# Shallow-clones one branch into a staging dir, then swaps it into place.
cmd_fetch() {
    local branch="$1" name
    local -a src
    mkdir -p "$THEMES_DIR"
    FETCH_TMP="$(mktemp -d "$THEMES_DIR/.fetch.XXXXXX")"

    # git's own stderr stays visible: a typo, an outage and a full disk need different fixes.
    if ! git clone -q --depth 1 --single-branch -b "$branch" "$REPO" "$FETCH_TMP/repo"; then
        echo "❌ Could not fetch theme '$branch' from $REPO (see git error above)" >&2
        return 1
    fi

    shopt -s nullglob
    src=("$FETCH_TMP/repo/Configs/.config/hyde/themes"/*/)
    shopt -u nullglob
    if [[ ${#src[@]} -ne 1 ]]; then
        echo "❌ Unexpected layout in $branch: expected one theme folder" >&2
        return 1
    fi

    name="$(basename "${src[0]}")"
    mv "${src[0]}" "$FETCH_TMP/theme"
    gather_wallpapers "$FETCH_TMP/theme"
    [[ -d "$FETCH_TMP/repo/Source" ]] && mv "$FETCH_TMP/repo/Source" "$FETCH_TMP/theme/Source"
    printf '%s\n' "$name" > "$FETCH_TMP/theme/.name"

    # Park the previous copy and put it back if the swap fails (the EXIT trap wipes FETCH_TMP).
    if [[ -e "$THEMES_DIR/$branch" ]]; then
        mv "$THEMES_DIR/$branch" "$FETCH_TMP/old"
    fi
    if ! mv "$FETCH_TMP/theme" "$THEMES_DIR/$branch"; then
        if [[ -e "$FETCH_TMP/old" ]]; then mv "$FETCH_TMP/old" "$THEMES_DIR/$branch"; fi
        echo "❌ Could not install theme '$branch'; previous copy restored" >&2
        return 1
    fi
    echo "✅ $name → $THEMES_DIR/$branch"
}

cmd_path() {
    local dir="$THEMES_DIR/$1"
    if [[ ! -f "$dir/.name" ]]; then
        echo "❌ Theme not installed: $1" >&2
        return 1
    fi
    printf '%s\n' "$dir"
}

case "${1:-}" in
    list)      [[ $# -eq 1 ]] || { usage; exit 2; }; cmd_list ;;
    installed) [[ $# -eq 1 ]] || { usage; exit 2; }; cmd_installed ;;
    previews)  [[ $# -eq 1 ]] || { usage; exit 2; }; cmd_previews ;;
    fetch|path)
        if [[ $# -ne 2 ]] || ! valid_name "$2"; then usage; exit 2; fi
        "cmd_$1" "$2"
        ;;
    -h|--help) usage; exit 0 ;;
    *)         usage; exit 2 ;;
esac
