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
    local branch="$1" name="$2"
    git -C "$REPO" switch -q --orphan "$branch"
    local dir="$REPO/Configs/.config/hyde/themes/$name"
    mkdir -p "$dir/wallpapers" "$REPO/Source"
    printf 'background #1E1E2E\n' > "$dir/kitty.theme"
    printf 'wall' > "$dir/wallpapers/one.png"
    printf 'tar' > "$REPO/Source/Icon_Test.tar.gz"
    git -C "$REPO" add -A && git -C "$REPO" commit -q -m "$name"
}
make_theme "Catppuccin-Mocha" "Catppuccin Mocha"
make_theme "Tokyo-Night" "Tokyo Night"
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

bash "$SCRIPT" bogus > /dev/null 2>&1
check "unknown command exits 2" test $? -eq 2

echo ""
if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
