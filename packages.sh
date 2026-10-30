#!/usr/bin/env bash
# packages.sh — Install necessary packages for quickshell (Fedora/dnf only)
set -uo pipefail
# Note: set -e intentionally omitted — we collect failures and report at the end
# instead of aborting mid-run. The caller (install.sh) checks exit code.
#
# Usage: packages.sh [--with <group>[,<group>...]] [--all] [--list-groups]
# Without flags only the base packages are installed. Exit 2 = usage error.

# ── Optional groups — opt-in, checked by rpm package name ─────────────────────
# Mirrors HyDE's package lists (incl. its commented-out extras); see docs/HYDE-PORT.md §5.
# `code` needs the Microsoft repo; `steam` needs RPM Fusion nonfree.
# udiskie - optional
declare -A OPTIONAL_GROUPS=(
  ["theming"]="kvantum qt5ct qt6ct nwg-look hyprpicker hyprsunset jetbrains-mono-fonts google-noto-emoji-fonts google-noto-sans-cjk-fonts"
  ["shell"]="fastfetch fzf bat eza duf zsh-autosuggestions zsh-syntax-highlighting"
  ["dev"]="code"
  ["media"]="wf-recorder wl-screenrec satty"
  ["gaming"]="steam gamemode mangohud lutris"
  ["utils"]="nwg-displays"
)

usage() {
    echo "Usage: $0 [--with <group>[,<group>...]] [--all] [--list-groups]"
}

# Sorted so --all installs in a stable order (associative arrays are unordered).
group_names() {
    printf '%s\n' "${!OPTIONAL_GROUPS[@]}" | sort
}

list_groups() {
    local group
    for group in $(group_names); do
        printf '  %-8s %s\n' "$group" "${OPTIONAL_GROUPS[$group]}"
    done
}

selected_groups=()
add_groups() {
    local group
    IFS=, read -ra _groups <<< "$1"
    for group in "${_groups[@]}"; do
        [[ -z "$group" ]] && continue
        if [[ -z "${OPTIONAL_GROUPS[$group]+x}" ]]; then
            {
                echo "❌ Unknown group: $group"
                echo "   Available groups:"
                list_groups
            } >&2
            exit 2
        fi
        [[ " ${selected_groups[*]} " == *" $group "* ]] || selected_groups+=("$group")
    done
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --with)        [[ $# -ge 2 ]] || { usage >&2; exit 2; }; add_groups "$2"; shift ;;
        --with=*)      add_groups "${1#--with=}" ;;
        --all)         add_groups "$(group_names | paste -sd,)" ;;
        --list-groups) list_groups; exit 0 ;;
        -h|--help)     usage; exit 0 ;;
        *)             { echo "❌ Unknown option: $1"; usage; } >&2; exit 2 ;;
    esac
    shift
done

# Require root for package installation
if [[ "$EUID" -ne 0 ]]; then
    echo "⚠️  This script needs root to install packages."
    echo "   Run: sudo $0"
    exit 1
fi

LOG_FILE="${LOG_FILE:-/tmp/quickshell-install.log}"

# ── Packages where binary name == dnf package name ────────────────────────────
# awww=wallpaper daemon (Fedora 44 name of swww), matugen=Material You colors, cava=audio visualizer,
# grim/slurp=screenshot, brightnessctl=backlight, hypridle=idle lock/suspend chain,
# hyprsunset=night light (scripts/nightlight.sh),
# curl=HTTP client, kitty=terminal, jq=JSON parsing in helper scripts
SIMPLE_PKGS=(
  awww
  mpvpaper
  matugen
  cava
  grimblast
  grim
  slurp
  brightnessctl
  hypridle
  hyprsunset
  curl
  jq
  kitty
)

# ── Packages where binary != dnf package name ─────────────────────────────────
# Format: ["binary_to_check"]="dnf_package_name"
declare -A MAPPED_PKGS=(
  ["bluetoothctl"]="bluez"       # Quickshell.Bluetooth native QML
  ["wl-copy"]="wl-clipboard"     # clipboard (wl-copy / wl-paste)
  ["cliphist"]="cliphist"        # clipboard history
  ["wl-clip-persist"]="wl-clip-persist" # keep clipboard after source app closes (COPR sassech/packages)
  ["magick"]="ImageMagick"       # image processing (v7)
  ["lspci"]="pciutils"           # gpu-detail.sh
  ["notify-send"]="libnotify"    # screenshot.sh notifications
  ["nmcli"]="NetworkManager"     # WiFi/Ethernet backend
  ["xdg-open"]="xdg-utils"      # qs-helper spotlight file open
  ["pactl"]="pipewire-pulse"     # audio: CC card profiles + bt-codec.sh
  ["wpctl"]="wireplumber"        # audio: volume fallback (OSD/Cava/fifo)
  ["pw-link"]="pipewire-utils"   # screenrecord.sh: per-source audio routing (pw-link, pw-dump)
  ["jq"]="jq"                    # audio-route.sh: parsea pactl --format=json
)

# ── Packages with no binary — checked via systemd service ─────────────────────
# Format: ["systemd_service_name"]="dnf_package_name"
declare -A SERVICE_PKGS=(
  ["geoclue"]="geoclue2"         # location service for weather
  ["mpDris2"]="mpDris2"          # MPD → MPRIS2 bridge (Python app, service-based)
)

# ── Packages not in standard Fedora repos — manual install required ────────────
# These are skipped by dnf but flagged with instructions at the end.
# (dgop removed — system metrics are now read natively via QML FileView + /proc/sys)
declare -A MANUAL_PKGS=()

# ── Fallbacks: package names that differ on older Fedora releases ────────────
# awww replaced swww in Fedora 44; wallpaper-set.sh works with either.
declare -A FALLBACK_PKGS=(
  ["awww"]="swww"
)

# ── dnf options — quiet + timeout prevents hanging on slow/dead mirrors ────────
# Full output goes to LOG_FILE; only ✅/❌/⚠️ lines shown on terminal.
DNF_OPTS=(-y -q --setopt=timeout=30 --setopt=minrate=1000)

# ──────────────────────────────────────────────────────────────────────────────

failed=0
total=0
skipped_manual=()

# Helper: safe increment — avoids set -e footgun with (( var++ )) when var=0
inc() { eval "$1=$(( ${!1} + 1 ))"; }

# Helper: run dnf silently on terminal, full output to log
dnf_install() {
    local pkg="$1"
    dnf install "${DNF_OPTS[@]}" "$pkg" >> "$LOG_FILE" 2>&1
}

echo "Verifying and installing packages..."
echo "   (full dnf output → $LOG_FILE)"
echo ""

for pkg in "${SIMPLE_PKGS[@]}"; do
    inc total
    if command -v "$pkg" &>/dev/null; then
        echo "   ✅ $pkg"
    else
        echo "   ⬇  $pkg — installing..."
        if dnf_install "$pkg"; then
            echo "   ✅ $pkg installed"
        elif [[ -n "${FALLBACK_PKGS[$pkg]:-}" ]] && dnf_install "${FALLBACK_PKGS[$pkg]}"; then
            echo "   ✅ ${FALLBACK_PKGS[$pkg]} installed (fallback for $pkg)"
        else
            inc failed
            echo "   ❌ $pkg — install failed (see $LOG_FILE)"
        fi
    fi
done

for cmd in "${!MAPPED_PKGS[@]}"; do
    inc total
    pkg="${MAPPED_PKGS[$cmd]}"
    if command -v "$cmd" &>/dev/null; then
        echo "   ✅ $cmd"
    else
        echo "   ⬇  $cmd ($pkg) — installing..."
        if dnf_install "$pkg"; then
            echo "   ✅ $cmd installed"
        else
            inc failed
            echo "   ❌ $cmd ($pkg) — install failed (see $LOG_FILE)"
        fi
    fi
done

for svc in "${!SERVICE_PKGS[@]}"; do
    inc total
    pkg="${SERVICE_PKGS[$svc]}"
    if systemctl list-unit-files "${svc}.service" 2>/dev/null | grep -q "$svc"; then
        echo "   ✅ $svc (service)"
    else
        echo "   ⬇  $svc ($pkg) — installing..."
        if dnf_install "$pkg"; then
            echo "   ✅ $svc installed"
        else
            inc failed
            echo "   ❌ $svc ($pkg) — install failed (see $LOG_FILE)"
        fi
    fi
done

# Power profiles (Quickshell PowerProfiles, CC power panel): power-profiles-daemon and
# tuned-ppd both provide the D-Bus service as "ppd-service" and conflict, so keep whichever is installed.
inc total
if rpm -q --whatprovides ppd-service &>/dev/null; then
    echo "   ✅ ppd-service ($(rpm -q --whatprovides ppd-service --qf '%{NAME}'))"
else
    echo "   ⬇  ppd-service (power-profiles-daemon) — installing..."
    if dnf_install power-profiles-daemon; then
        echo "   ✅ power-profiles-daemon installed"
    else
        inc failed
        echo "   ❌ power-profiles-daemon — install failed (see $LOG_FILE)"
    fi
fi

for tool in "${!MANUAL_PKGS[@]}"; do
    inc total
    if command -v "$tool" &>/dev/null; then
        echo "   ✅ $tool"
    else
        skipped_manual+=("$tool — ${MANUAL_PKGS[$tool]}")
        echo "   ⚠️  $tool — not in Fedora repos, manual install needed (see summary)"
    fi
done

for group in "${selected_groups[@]}"; do
    echo ""
    echo "   ── optional group: $group"
    for pkg in ${OPTIONAL_GROUPS[$group]}; do
        inc total
        if rpm -q "$pkg" &>/dev/null; then
            echo "   ✅ $pkg"
        else
            echo "   ⬇  $pkg — installing..."
            if dnf_install "$pkg"; then
                echo "   ✅ $pkg installed"
            else
                inc failed
                echo "   ❌ $pkg — install failed (see $LOG_FILE)"
            fi
        fi
    done
done

echo ""
echo "════════════════════════════════════════"
echo "  Packages: $total total, $failed failed"
if [[ ${#skipped_manual[@]} -gt 0 ]]; then
    echo "  Manual installs needed:"
    for entry in "${skipped_manual[@]}"; do
        echo "    • $entry"
    done
fi
echo "════════════════════════════════════════"

# Exit 0 always — install.sh must not abort due to optional package failures.
# Failed count is shown in the summary above for the user to act on.
exit 0
