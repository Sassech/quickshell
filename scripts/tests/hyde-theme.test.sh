#!/usr/bin/env bash
# Tests for scripts/hyde-theme.sh against a local git fixture (no network).
# Run: bash scripts/tests/hyde-theme.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/hyde-theme.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# ── Fixture: one branch per theme, laid out like HyDE-Project/hyde-themes ─────
REPO="$WORK/hyde-themes"
git init -q -b main "$REPO"
git -C "$REPO" commit -q --allow-empty -m init
make_theme() {
    local branch="$1" name="$2" walls="${3:-wallpapers}"
    git -C "$REPO" switch -q --orphan "$branch"
    local dir="$REPO/Configs/.config/hyde/themes/$name"
    mkdir -p "$dir/$walls" "$REPO/Source"
    printf 'background #1E1E2E\n' > "$dir/kitty.theme"
    printf 'wall' > "$dir/$walls/one.png"
    printf 'tar' > "$REPO/Source/Icon_Test.tar.gz"
    git -C "$REPO" add -A && git -C "$REPO" commit -q -m "$name"
}
make_theme "Catppuccin-Mocha" "Catppuccin Mocha"
make_theme "Tokyo-Night" "Tokyo Night"
# Nordic-Blue upstream ships walls/ plus a logo/ (logos are not wallpapers, as in HyDE's theme.patch.sh).
make_theme "Nordic-Blue" "Nordic Blue" walls
mkdir -p "$REPO/Configs/.config/hyde/themes/Nordic Blue/logo"
printf 'logo' > "$REPO/Configs/.config/hyde/themes/Nordic Blue/logo/mark.png"
git -C "$REPO" add -A && git -C "$REPO" commit -q -m "Nordic logo"
git -C "$REPO" switch -q main

export HYDE_THEMES_REPO="file://$REPO"
export HYDE_THEMES_DIR="$WORK/installed"

echo "hyde-theme.sh"

out="$(bash "$SCRIPT" list 2>&1)"
check "list shows theme branches" grep -qx "Catppuccin-Mocha" <<< "$out"
check "list skips main branch" bash -c '! grep -qx main <<< "$1"' _ "$out"

bash "$SCRIPT" fetch Catppuccin-Mocha > /dev/null 2>&1
check "fetch exits 0" test $? -eq 0
dest="$HYDE_THEMES_DIR/Catppuccin-Mocha"
check "fetch installs theme files" test -f "$dest/kitty.theme"
check "fetch installs wallpapers" test -f "$dest/wallpapers/one.png"
check "fetch keeps Source archives" test -f "$dest/Source/Icon_Test.tar.gz"
check "fetch records display name" grep -qx "Catppuccin Mocha" "$dest/.name"
check "fetch leaves no .git" test ! -e "$dest/.git"

bash "$SCRIPT" fetch Nordic-Blue > /dev/null 2>&1
nordic="$HYDE_THEMES_DIR/Nordic-Blue"
check "fetch gathers stray images into wallpapers/" test -f "$nordic/wallpapers/one.png"
check "fetch drops the emptied walls/" test ! -e "$nordic/walls"
check "fetch keeps logos out of wallpapers/" test -f "$nordic/logo/mark.png" -a ! -e "$nordic/wallpapers/mark.png"
rm -rf "$nordic"

out="$(bash "$SCRIPT" installed 2>&1)"
check "installed lists fetched theme" grep -qx "Catppuccin-Mocha" <<< "$out"

check "path prints install dir" test "$(bash "$SCRIPT" path Catppuccin-Mocha)" = "$dest"

bash "$SCRIPT" fetch Catppuccin-Mocha > /dev/null 2>&1
check "re-fetch exits 0" test $? -eq 0
check "re-fetch is idempotent" test -f "$dest/kitty.theme"

err="$(HYDE_THEMES_REPO="file://$WORK/missing-repo" bash "$SCRIPT" fetch Catppuccin-Mocha 2>&1 > /dev/null)"
check "clone failure surfaces git's error" grep -qi "repository" <<< "$err"
check "clone failure keeps existing install" test -f "$dest/kitty.theme"

EMPTY="$WORK/empty"
git init -q -b main "$EMPTY" && git -C "$EMPTY" commit -q --allow-empty -m init
HYDE_THEMES_REPO="file://$EMPTY" bash "$SCRIPT" list > /dev/null 2>&1
check "list with no themes exits 0" test $? -eq 0

bash "$SCRIPT" fetch Does-Not-Exist > /dev/null 2>&1
rc=$?
check "unknown theme fails" test "$rc" -ne 0
check "unknown theme leaves nothing" test ! -e "$HYDE_THEMES_DIR/Does-Not-Exist"

bash "$SCRIPT" fetch "../evil" > /dev/null 2>&1
check "rejects path-like names" test $? -eq 2

bash "$SCRIPT" path Tokyo-Night > /dev/null 2>&1
check "path of missing theme fails" test $? -ne 0

# previews: first image (case-insensitive name order) of each installed theme; videos skipped.
walls="$dest/wallpapers"
printf 'v' > "$walls/0 clip.mp4"
printf 'w' > "$walls/Alpha.JPG"
out="$(bash "$SCRIPT" previews 2>&1)"
check "previews exits 0" test $? -eq 0
check "previews prints branch, tab and first image" \
    test "$out" = "$(printf 'Catppuccin-Mocha\t%s' "$walls/Alpha.JPG")"
rm -f "$walls"/*
out="$(bash "$SCRIPT" previews 2>&1)"
check "previews skips a theme without images" test -z "$out"
# A theme with no wallpapers/ at all, listed before one that has images (Nordic-Blue upstream).
rmdir "$walls"
bash "$SCRIPT" fetch Tokyo-Night > /dev/null 2>&1
out="$(bash "$SCRIPT" previews 2>&1)"
check "previews survives a theme without wallpapers/" test $? -eq 0
check "previews still lists the themes after it" \
    test "$out" = "$(printf 'Tokyo-Night\t%s' "$HYDE_THEMES_DIR/Tokyo-Night/wallpapers/one.png")"
rm -rf "$HYDE_THEMES_DIR/Tokyo-Night"
HYDE_THEMES_DIR="$WORK/nothing" bash "$SCRIPT" previews > /dev/null 2>&1
check "previews with no install dir exits 0" test $? -eq 0
bash "$SCRIPT" previews extra > /dev/null 2>&1
check "previews rejects arguments" test $? -eq 2

bash "$SCRIPT" bogus > /dev/null 2>&1
check "unknown command exits 2" test $? -eq 2

echo ""
if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
