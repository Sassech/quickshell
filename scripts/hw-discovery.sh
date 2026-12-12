#!/usr/bin/env bash
# Hardware discovery bundle: one process, one output, parsed by
# SysData.parseDiscoveryBundle (Components/SysData.qml). Sections are delimited by
# "@@<name>" lines and carry exactly what the old per-stage shell commands printed,
# so the existing parsers stay unchanged.
#
# Section order is the dependency order: hwmon -> coretemp, rootdev -> disk,
# gpu -> gpupower, rapl -> raplvalues, psys -> psysvalues.
#
# HW_DISCOVERY_ROOT prefixes sysfs/proc paths so the test fixtures can fake a machine
# (empty = real /sys and /proc). df/busctl are not prefixed; tests stub them in PATH.
set -uo pipefail

SYS="${HW_DISCOVERY_ROOT:-}"

sec() { printf '@@%s\n' "$1"; }

# 1. hwmon names (last coretemp/k10temp wins, like parseHwmonDiscovery).
sec hwmon
CPU_HWMON=""
for d in "$SYS"/sys/class/hwmon/hwmon*/; do
    [ -r "${d}name" ] || continue
    name=$(cat "${d}name")
    printf '%s:%s\n' "$name" "$d"
    case "$name" in
        coretemp|k10temp) CPU_HWMON="$d" ;;
    esac
done

# 2. Core temp labels of the selected CPU hwmon (skipped when it does not exist).
sec coretemp
if [ -n "$CPU_HWMON" ]; then
    for f in "${CPU_HWMON}"temp*_label; do
        [ -r "$f" ] && printf '%s:%s\n' "$(cat "$f")" "${f%_label}_input"
    done
fi

# 3. Root block device (sed in two steps to avoid double-stripping nvme0n1p6).
sec rootdev
# timeout: one hung call would hold back every section of the bundle.
ROOTDEV=$(timeout 2 df --output=source / 2>/dev/null | tail -1 | sed -E 's|^/dev/||' | sed -E 's/p[0-9]+$//; t; s/[0-9]+$//')
printf '%s\n' "$ROOTDEV"

# 4. Root disk model/firmware/temp sensor.
sec disk
if [ -n "$ROOTDEV" ]; then
    d="$SYS/sys/block/$ROOTDEV/device"
    fw=$(cat "$d/firmware_rev" 2>/dev/null || cat "$d/rev" 2>/dev/null)
    temp=''
    for h in "$d"/hwmon*/ "$d"/hwmon/hwmon*/; do
        [ -r "${h}temp1_input" ] && temp="${h}temp1_input" && break
    done
    printf '%s|%s|%s|%s\n' "$ROOTDEV" "$(cat "$d/model" 2>/dev/null)" "$fw" "$temp"
fi

# 5. CPU model + core count.
sec cpuinfo
grep -m1 '^model name' "$SYS/proc/cpuinfo" 2>/dev/null
grep -c '^processor' "$SYS/proc/cpuinfo" 2>/dev/null || true

# 6. power_supply entries (type decides Battery vs Mains/USB-C).
sec battery
for d in "$SYS"/sys/class/power_supply/*/; do
    [ -d "$d" ] || continue
    t=$(cat "${d}type" 2>/dev/null)
    e() { [ -r "$d$1" ] && echo 1 || echo 0; }
    printf '%s|%s|%s|%s|%s\n' "$d" "$t" "$(e power_now)" "$(e current_now)" "$(e voltage_now)"
done

# 7. Fan inputs per hwmon (selection happens in Hw.pickFanSource).
sec fan
for d in "$SYS"/sys/class/hwmon/hwmon*/; do
    [ -r "${d}name" ] || continue
    i=''; m=''
    for f in "$d"fan*_input; do
        [ -r "$f" ] || continue
        n=${f##*/fan}; n=${n%_input}
        i="$i${i:+,}$n"
        [ -r "${d}fan${n}_max" ] && m="$m${m:+,}$n"
    done
    printf '%s|%s|%s|%s\n' "$(cat "${d}name")" "$d" "$i" "$m"
done

# 8. GPU cards (same ranking as Hw.pickGpu: nvidia smi < amdgpu sysfs, boot_vga
#    breaks ties) and the power sensor of the winning card (prefer power1_average).
sec gpu
GPU_BEST=""
GPU_RANK=99
for d in "$SYS"/sys/class/drm/card*/; do
    # Skip connectors (card0-eDP-1) by entry name; HW_DISCOVERY_ROOT may hold hyphens.
    entry="${d%/}"; entry="${entry##*/}"
    case "$entry" in *-*) continue ;; esac
    [ -r "${d}device/vendor" ] || continue
    drv=''
    [ -e "${d}device/driver" ] && drv=$(basename "$(readlink -f "${d}device/driver")")
    boot=$(cat "${d}device/boot_vga" 2>/dev/null)
    busy=0
    [ -r "${d}device/gpu_busy_percent" ] && busy=1
    printf '%s|%s|%s|%s|%s\n' "$d" "$(cat "${d}device/vendor")" "$drv" "$boot" "$busy"
    rank=""
    if [ "$drv" = "nvidia" ]; then
        rank=$([ "$boot" = "1" ] && echo 1 || echo 0)
    elif [ "$busy" = "1" ]; then
        rank=$([ "$boot" = "1" ] && echo 3 || echo 2)
    fi
    if [ -n "$rank" ] && [ "$rank" -lt "$GPU_RANK" ]; then
        GPU_RANK="$rank"
        GPU_BEST="$d"
    fi
done

sec gpupower
if [ -n "$GPU_BEST" ]; then
    for h in "${GPU_BEST}device/hwmon/hwmon"*/; do
        if [ -r "${h}power1_average" ]; then printf '%s\n' "${h}power1_average"; break; fi
        if [ -r "${h}power1_input" ]; then printf '%s\n' "${h}power1_input"; break; fi
    done
fi

# 9. power-profiles-daemon / tuned-ppd D-Bus service (running or activatable).
sec ppd
if timeout 2 busctl --system --no-legend list 2>/dev/null | grep -qE '^(net\.hadess|org\.freedesktop\.UPower)\.PowerProfiles '; then
    printf '1\n'
fi

# 10. RAPL package counter (by name, skipping mmio) + its values.
sec rapl
RAPL_PATH=""
for d in "$SYS"/sys/class/powercap/*/; do
    [ -r "${d}name" ] || continue
    case "$d" in *mmio*) continue ;; esac
    n=$(cat "${d}name" 2>/dev/null)
    case "$n" in package*) RAPL_PATH="${d}energy_uj"; break ;; esac
done
[ -n "$RAPL_PATH" ] && printf '%s\n' "$RAPL_PATH"

sec raplvalues
if [ -n "$RAPL_PATH" ]; then
    printf '%s\n' "$(cat "$RAPL_PATH" 2>/dev/null)"
    printf '%s\n' "$(cat "${RAPL_PATH%/*}/max_energy_range_uj" 2>/dev/null)"
    printf '%s\n' "$(cat "${RAPL_PATH%/*}/constraint_0_max_power_uw" 2>/dev/null)"
fi

# 11. psys platform counter (by name, skipping mmio) + its values.
sec psys
PSYS_PATH=""
for d in "$SYS"/sys/class/powercap/*/; do
    [ -r "${d}name" ] || continue
    case "$d" in *mmio*) continue ;; esac
    n=$(cat "${d}name" 2>/dev/null)
    case "$n" in psys) PSYS_PATH="${d}energy_uj"; break ;; esac
done
[ -n "$PSYS_PATH" ] && printf '%s\n' "$PSYS_PATH"

sec psysvalues
if [ -n "$PSYS_PATH" ]; then
    printf '%s\n' "$(cat "$PSYS_PATH" 2>/dev/null)"
    printf '%s\n' "$(cat "${PSYS_PATH%/*}/max_energy_range_uj" 2>/dev/null)"
fi

# 12. scaling_cur_freq paths (one per core).
sec cpufreq
for f in "$SYS"/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq; do
    [ -f "$f" ] && echo "$f"
done

exit 0
