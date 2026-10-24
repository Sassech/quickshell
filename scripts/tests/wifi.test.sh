#!/usr/bin/env bash
# Tests for scripts/wifi.sh with a stubbed nmcli/wl-copy (never touches the real network).
# Run: bash scripts/tests/wifi.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wifi.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

# nmcli stub: logs argv (one call per line) and stdin of `con edit`; SECURITY comes from $NM_SECURITY.
BIN="$WORK/bin" LOG="$WORK/calls.log"
mkdir -p "$BIN"
cat > "$BIN/nmcli" <<'EOF'
#!/usr/bin/env bash
echo "nmcli $*" >> "$CALL_LOG"
case "$*" in
    *"dev wifi list"*) printf '%s:%s\n' "${NM_SECURITY-WPA2}" "$NM_SSID" ;;
    *"-f DEVICE,TYPE dev"*) printf 'p2p-dev-wlo1:wifi-p2p\nwlo1:wifi\n' ;;
    *"connection edit"*) sed 's/^/edit< /' >> "$CALL_LOG" ;;
    *"802-11-wireless-security.psk"*) echo "s3cret" ;;
esac
exit 0
EOF
printf '#!/usr/bin/env bash\necho "wl-copy $*" >> "$CALL_LOG"; sed "s/^/clip< /" >> "$CALL_LOG"\n' > "$BIN/wl-copy"
mkdir -p "$WORK/nopsk" "$WORK/badclip"
printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/nopsk/nmcli"
printf '#!/usr/bin/env bash\ncat > /dev/null; exit 3\n' > "$WORK/badclip/wl-copy"
chmod +x "$BIN"/* "$WORK/nopsk/nmcli" "$WORK/badclip/wl-copy"
export PATH="$BIN:$PATH" CALL_LOG="$LOG"

echo "wifi.sh"

# The SSID is data, never shell code.
EVIL='x$(touch '"$WORK"'/pwned)`touch '"$WORK"'/pwned2`'
export NM_SSID="$EVIL"
: > "$LOG"
printf 'hunter22\n' | bash "$SCRIPT" connect "$EVIL" > /dev/null 2>&1
check "connect exits 0" test $? -eq 0
check "a hostile SSID never runs code" test ! -e "$WORK/pwned" -a ! -e "$WORK/pwned2"
check "the password never reaches argv" bash -c '! grep "^nmcli" "$1" | grep -q hunter22' _ "$LOG"
check "the password is set through nmcli's stdin" grep -qx "edit< set wifi-sec.psk hunter22" "$LOG"
check "WPA2 uses wpa-psk" grep -q "wifi-sec.key-mgmt wpa-psk" "$LOG"
check "connects on the wifi device, not p2p" grep -q "ifname wlo1" "$LOG"

export NM_SSID="Home"
: > "$LOG"
printf 'hunter22\n' | NM_SECURITY=WPA3 bash "$SCRIPT" connect Home > /dev/null 2>&1
check "WPA3-only uses sae" grep -q "wifi-sec.key-mgmt sae" "$LOG"

: > "$LOG"
printf '\n' | NM_SECURITY="" bash "$SCRIPT" connect Home > /dev/null 2>&1
check "an open network connects" test $? -eq 0
check "an open network sets no security" bash -c '! grep -q "key-mgmt" "$1"' _ "$LOG"

: > "$LOG"
out="$(printf '\n' | NM_SECURITY=WPA2 bash "$SCRIPT" connect Home 2>&1)"
check "a secured network without password exits 1" test $? -eq 1
check "a missing password is explained" grep -qi "password" <<< "$out"

out="$(printf 'x\n' | NM_SECURITY="WPA2 802.1X" bash "$SCRIPT" connect Home 2>&1)"
check "an enterprise network exits 1" test $? -eq 1
check "an enterprise network is explained" grep -q "802.1X" <<< "$out"

: > "$LOG"
bash "$SCRIPT" copy "$EVIL" > /dev/null 2>&1
check "copy exits 0" test $? -eq 0
check "copy pipes the password into wl-copy" grep -qx "clip< s3cret" "$LOG"
check "copy keeps the password out of argv" bash -c '! grep "^wl-copy" "$1" | grep -q s3cret' _ "$LOG"

# The panel shows the first stdout line: keep the baseline Spanish text and report wl-copy failures as such.
out="$(PATH="$WORK/nopsk:$PATH" bash "$SCRIPT" copy Home)"
check "a missing saved password keeps the baseline message" test "$out" = "No se encontró la contraseña"
out="$(PATH="$WORK/badclip:$PATH" bash "$SCRIPT" copy Home)"
check "a failing wl-copy is reported as a clipboard error" test "$out" = "wl-copy error 3"

out="$(bash "$SCRIPT" psk Home)"
check "psk prints the saved password" test "$out" = "s3cret"

bash "$SCRIPT" bogus > /dev/null 2>&1
check "an unknown command exits 2" test $? -eq 2

if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
