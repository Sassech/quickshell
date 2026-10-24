#!/usr/bin/env bash
# wifi.sh — Wi-Fi actions for the Control Center that need nmcli.
#
# Usage:
#   wifi.sh connect <ssid>   new network; password on stdin (empty line = open network)
#   wifi.sh psk <ssid>       print the saved password
#   wifi.sh copy <ssid>      copy the saved password to the clipboard
#
# Neither the SSID nor the password is ever parsed by a shell: the SSID is an
# argument and the password travels through stdin and pipes, so it stays out
# of argv (one exception, see set_psk). Messages for the Spanish UI go to
# stdout (the panel shows them); exit 1 on failure.

set -uo pipefail

fail() { echo "$1"; exit 1; }

# Security of the first AP announcing <ssid> (empty if open or not in the scan).
# SECURITY goes first: with escaping off, the SSID may itself contain ':'.
security_of() {
    local line
    while IFS= read -r line; do
        if [[ "${line#*:}" == "$1" ]]; then printf '%s\n' "${line%%:*}"; return; fi
    done < <(nmcli -t -e no -f SECURITY,SSID dev wifi list --rescan no 2>/dev/null)
}

wifi_device() {
    nmcli -t -f DEVICE,TYPE dev 2>/dev/null | awk -F: '$2 == "wifi" { print $1; exit }'
}

saved_psk() {
    nmcli -s -g 802-11-wireless-security.psk connection show id "$1" 2>/dev/null
}

# Stores the PSK and checks NetworkManager kept it (it rejects e.g. < 8 chars).
# The editor trims surrounding spaces, so only such a passphrase goes through argv.
set_psk() {
    local ssid="$1" pass="$2"
    if [[ "$pass" =~ ^[[:space:]]|[[:space:]]$ ]]; then
        nmcli connection modify id "$ssid" wifi-sec.psk "$pass" > /dev/null 2>&1
    else
        printf 'set wifi-sec.psk %s\nsave\nquit\n' "$pass" | nmcli connection edit id "$ssid" > /dev/null 2>&1
    fi
    [[ "$(saved_psk "$ssid")" == "$pass" ]]
}

connect() {
    local ssid="$1" pass="" sec km iface out
    IFS= read -r pass || true
    sec=$(security_of "$ssid")
    [[ "$sec" == "--" ]] && sec=""
    [[ "$sec" == *802.1X* ]] && fail "Las redes empresariales (802.1X) requieren nm-connection-editor"
    if [[ -z "$sec" ]]; then
        # Not announced or open: a typed password still means WPA (hidden networks).
        if [[ -n "$pass" ]]; then km=wpa-psk; else km=""; fi
    elif [[ "$sec" == *WPA3* && "$sec" != *WPA2* && "$sec" != *WPA1* ]]; then
        km=sae
    else
        km=wpa-psk
    fi
    [[ -n "$km" && -z "$pass" ]] && fail "Se requiere contraseña para $ssid"
    iface=$(wifi_device)
    [[ -n "$iface" ]] || fail "No se encontró un dispositivo Wi-Fi"

    nmcli connection delete id "$ssid" > /dev/null 2>&1 || true
    # autoconnect stays off until the PSK is stored: NM never tries a half-built profile.
    local args=(connection add type wifi con-name "$ssid" ssid "$ssid" ifname "$iface" autoconnect no)
    [[ -n "$km" ]] && args+=(wifi-sec.key-mgmt "$km")
    out=$(nmcli "${args[@]}" 2>&1) || fail "${out:-No se pudo crear la conexión}"
    if [[ -n "$km" ]] && ! set_psk "$ssid" "$pass"; then
        # Like the old single `con add`: a rejected password leaves no profile behind.
        nmcli connection delete id "$ssid" > /dev/null 2>&1 || true
        fail "Contraseña no válida para $ssid"
    fi
    nmcli connection modify id "$ssid" connection.autoconnect yes > /dev/null 2>&1 || true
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
