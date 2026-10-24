#!/usr/bin/env bash
# wifi.sh — Wi-Fi actions for the Control Center that need nmcli.
#
# Usage:
#   wifi.sh connect <ssid>   new network; password on stdin (empty line = open network)
#   wifi.sh psk <ssid>       print the saved password
#   wifi.sh copy <ssid>      copy the saved password to the clipboard
#
# The SSID is always passed as an argument and the password only travels
# through stdin/pipes, so neither is parsed by a shell nor visible in argv.
# Messages for the UI go to stdout (the panel shows the first line); exit 1 on failure.

set -uo pipefail

fail() { echo "$1"; exit 1; }

# Security of the first AP announcing <ssid> (empty if open or not in the scan).
# SECURITY goes first: with escaping off, the SSID may itself contain ':'.
security_of() {
    local line
    while IFS= read -r line; do
        if [[ "${line#*:}" == "$1" ]]; then printf '%s\n' "${line%%:*}"; return; fi
    done < <(nmcli -t -e no -f SECURITY,SSID dev wifi list 2>/dev/null)
}

wifi_device() {
    nmcli -t -f DEVICE,TYPE dev 2>/dev/null | awk -F: '$2 == "wifi" { print $1; exit }'
}

saved_psk() {
    nmcli -s -g 802-11-wireless-security.psk connection show id "$1" 2>/dev/null
}

connect() {
    local ssid="$1" pass="" sec km iface
    IFS= read -r pass || true
    sec=$(security_of "$ssid")
    [[ "$sec" == "--" ]] && sec=""
    [[ "$sec" == *802.1X* ]] && fail "Enterprise (802.1X) networks need nm-connection-editor"
    if [[ -z "$sec" ]]; then
        # Not announced or open: a typed password still means WPA (hidden networks).
        if [[ -n "$pass" ]]; then km=wpa-psk; else km=""; fi
    elif [[ "$sec" == *WPA3* && "$sec" != *WPA2* && "$sec" != *WPA1* ]]; then
        km=sae
    else
        km=wpa-psk
    fi
    [[ -n "$km" && -z "$pass" ]] && fail "A password is required for $ssid"
    iface=$(wifi_device)
    [[ -n "$iface" ]] || fail "No Wi-Fi device found"

    nmcli connection delete id "$ssid" > /dev/null 2>&1 || true
    local args=(connection add type wifi con-name "$ssid" ssid "$ssid" ifname "$iface")
    [[ -n "$km" ]] && args+=(wifi-sec.key-mgmt "$km")
    nmcli "${args[@]}" > /dev/null 2>&1 || fail "Could not create the connection for $ssid"
    if [[ -n "$km" ]]; then
        printf 'set wifi-sec.psk %s\nsave\nquit\n' "$pass" | nmcli connection edit id "$ssid" > /dev/null 2>&1 \
            || fail "Could not save the password for $ssid"
    fi
    nmcli connection up id "$ssid" ifname "$iface" 2>&1
}

case "${1:-}" in
    connect) [[ -n "${2:-}" ]] || fail "Usage: wifi.sh connect <ssid>"; connect "$2" ;;
    psk)     [[ -n "${2:-}" ]] || fail "Usage: wifi.sh psk <ssid>"; saved_psk "$2" ;;
    copy)
        [[ -n "${2:-}" ]] || fail "Usage: wifi.sh copy <ssid>"
        pass=$(saved_psk "$2")
        # Same texts the panel showed before (its UI is Spanish).
        [[ -n "$pass" ]] || fail "No se encontró la contraseña"
        printf '%s' "$pass" | wl-copy || fail "wl-copy error $?"
        ;;
    *) echo "Usage: wifi.sh connect|psk|copy <ssid>" >&2; exit 2 ;;
esac
