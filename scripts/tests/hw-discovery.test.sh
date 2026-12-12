#!/usr/bin/env bash
# Tests for scripts/hw-discovery.sh with fake /sys and /proc trees.
# Run: bash scripts/tests/hw-discovery.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/hw-discovery.sh"
# The fake root sits under a hyphenated directory on purpose: the DRM connector
# filter (card0-eDP-1) must look at the entry name, not the whole path.
BASE="$(mktemp -d)"
WORK="$BASE/fake-root"
mkdir -p "$WORK"
trap 'rm -rf "$BASE"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

BIN="$WORK/bin"
mkdir -p "$BIN"
cat > "$BIN/df" <<'EOF'
#!/usr/bin/env bash
echo "Filesystem"
echo "/dev/nvme0n1p2"
EOF
cat > "$BIN/busctl" <<'EOF'
#!/usr/bin/env bash
[[ "${PPD_PRESENT:-0}" == 1 ]] || exit 1
echo "net.hadess.PowerProfiles - -"
EOF
chmod +x "$BIN"/*

# f <path> <value>: create a fake sysfs/proc file.
f() { mkdir -p "$(dirname "$1")"; printf '%s' "$2" > "$1"; }

run() { # root ppd
    HW_DISCOVERY_ROOT="$1" PATH="$BIN:$PATH" PPD_PRESENT="${2:-0}" bash "$SCRIPT" > "$WORK/out"
    echo $? > "$WORK/status"
}

expect_out() { # desc expected-file
    if diff -u "$2" "$WORK/out" > "$WORK/diff"; then
        echo "  ok   $1"
    else
        echo "  FAIL $1"; cat "$WORK/diff"; fails=$((fails + 1))
    fi
}

check "script parses" bash -n "$SCRIPT"

# --- Dell (Intel coretemp, dell_smm fans, battery, RAPL package + psys) ---
R="$WORK/dell"
f "$R/sys/class/hwmon/hwmon0/name" coretemp
f "$R/sys/class/hwmon/hwmon0/temp1_label" "Package id 0"
f "$R/sys/class/hwmon/hwmon0/temp1_input" 41000
f "$R/sys/class/hwmon/hwmon1/name" dell_smm
f "$R/sys/class/hwmon/hwmon1/fan1_input" 3100
f "$R/sys/class/hwmon/hwmon1/fan1_max" 5000
f "$R/sys/class/hwmon/hwmon1/fan2_input" 2900
f "$R/sys/class/hwmon/hwmon1/fan2_max" 5000
f "$R/sys/class/hwmon/hwmon2/name" acpitz
f "$R/sys/class/power_supply/BAT1/type" Battery
f "$R/sys/class/power_supply/BAT1/power_now" 12000000
f "$R/sys/class/power_supply/AC/type" Mains
f "$R/sys/block/nvme0n1/device/model" "Samsung SSD"
f "$R/sys/block/nvme0n1/device/firmware_rev" 3B2QEXM7
f "$R/sys/block/nvme0n1/device/hwmon/hwmon3/temp1_input" 38000
f "$R/proc/cpuinfo" "model name : Intel(R) Core(TM) i7-10750H CPU @ 2.60GHz
processor : 0
processor : 1
"
f "$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq" 2600000
f "$R/sys/devices/system/cpu/cpu1/cpufreq/scaling_cur_freq" 2600000
f "$R/sys/class/powercap/intel-rapl:0/name" package-0
f "$R/sys/class/powercap/intel-rapl:0/energy_uj" 123456
f "$R/sys/class/powercap/intel-rapl:0/max_energy_range_uj" 262143328850
f "$R/sys/class/powercap/intel-rapl:0/constraint_0_max_power_uw" 15000000
f "$R/sys/class/powercap/intel-rapl-mmio:0/name" package-0
f "$R/sys/class/powercap/intel-rapl-mmio:0/energy_uj" 999
f "$R/sys/class/powercap/intel-rapl:1/name" psys
f "$R/sys/class/powercap/intel-rapl:1/energy_uj" 777
f "$R/sys/class/powercap/intel-rapl:1/max_energy_range_uj" 1000
cat > "$WORK/dell.expected" <<EOF
@@hwmon
coretemp:$R/sys/class/hwmon/hwmon0/
dell_smm:$R/sys/class/hwmon/hwmon1/
acpitz:$R/sys/class/hwmon/hwmon2/
@@coretemp
Package id 0:$R/sys/class/hwmon/hwmon0/temp1_input
@@rootdev
nvme0n1
@@disk
nvme0n1|Samsung SSD|3B2QEXM7|$R/sys/block/nvme0n1/device/hwmon/hwmon3/temp1_input
@@cpuinfo
model name : Intel(R) Core(TM) i7-10750H CPU @ 2.60GHz
2
@@battery
$R/sys/class/power_supply/AC/|Mains|0|0|0
$R/sys/class/power_supply/BAT1/|Battery|1|0|0
@@fan
coretemp|$R/sys/class/hwmon/hwmon0/||
dell_smm|$R/sys/class/hwmon/hwmon1/|1,2|1,2
acpitz|$R/sys/class/hwmon/hwmon2/||
@@gpu
@@gpupower
@@ppd
@@rapl
$R/sys/class/powercap/intel-rapl:0/energy_uj
@@raplvalues
123456
262143328850
15000000
@@psys
$R/sys/class/powercap/intel-rapl:1/energy_uj
@@psysvalues
777
1000
@@cpufreq
$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq
$R/sys/devices/system/cpu/cpu1/cpufreq/scaling_cur_freq
EOF
run "$R" 0
check "Dell exits 0" test "$(cat "$WORK/status")" = 0
expect_out "Dell bundle" "$WORK/dell.expected"

# --- ASUS (AMD k10temp, asus fans, NVIDIA dGPU wins over amdgpu, psys, PPD) ---
R="$WORK/asus"
f "$R/sys/class/hwmon/hwmon0/name" k10temp
f "$R/sys/class/hwmon/hwmon0/temp1_label" Tccd1
f "$R/sys/class/hwmon/hwmon0/temp1_input" 50000
f "$R/sys/class/hwmon/hwmon1/name" asus
f "$R/sys/class/hwmon/hwmon1/fan1_input" 900
f "$R/sys/class/hwmon/hwmon2/name" amdgpu
f "$R/sys/class/hwmon/hwmon2/fan1_input" 1200
f "$R/sys/class/hwmon/hwmon3/name" nvidia
f "$R/sys/class/power_supply/BAT0/type" Battery
f "$R/sys/class/power_supply/BAT0/current_now" 1000000
f "$R/sys/class/power_supply/BAT0/voltage_now" 12000000
f "$R/sys/block/nvme0n1/device/model" "WD Black"
f "$R/sys/block/nvme0n1/device/firmware_rev" 2B2QEXM7
f "$R/sys/block/nvme0n1/device/hwmon/hwmon3/temp1_input" 36000
mkdir -p "$R/drivers/amdgpu" "$R/drivers/nvidia" "$R/sys/class/drm/card0/device" "$R/sys/class/drm/card1/device"
ln -s "$R/drivers/amdgpu" "$R/sys/class/drm/card0/device/driver"
f "$R/sys/class/drm/card0/device/vendor" 0x1002
f "$R/sys/class/drm/card0/device/boot_vga" 1
f "$R/sys/class/drm/card0/device/gpu_busy_percent" 7
ln -s "$R/drivers/nvidia" "$R/sys/class/drm/card1/device/driver"
f "$R/sys/class/drm/card1/device/vendor" 0x10de
f "$R/sys/class/drm/card1/device/boot_vga" 0
f "$R/sys/class/drm/card1/device/hwmon/hwmon4/power1_average" 15000000
f "$R/proc/cpuinfo" "model name : AMD Ryzen 9 5900HX with Radeon Graphics
processor : 0
"
f "$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq" 3200000
f "$R/sys/class/powercap/intel-rapl:0/name" package-0
f "$R/sys/class/powercap/intel-rapl:0/energy_uj" 200
f "$R/sys/class/powercap/intel-rapl:0/max_energy_range_uj" 300
f "$R/sys/class/powercap/intel-rapl:0/constraint_0_max_power_uw" 400
f "$R/sys/class/powercap/intel-rapl:1/name" psys
f "$R/sys/class/powercap/intel-rapl:1/energy_uj" 500
f "$R/sys/class/powercap/intel-rapl:1/max_energy_range_uj" 600
cat > "$WORK/asus.expected" <<EOF
@@hwmon
k10temp:$R/sys/class/hwmon/hwmon0/
asus:$R/sys/class/hwmon/hwmon1/
amdgpu:$R/sys/class/hwmon/hwmon2/
nvidia:$R/sys/class/hwmon/hwmon3/
@@coretemp
Tccd1:$R/sys/class/hwmon/hwmon0/temp1_input
@@rootdev
nvme0n1
@@disk
nvme0n1|WD Black|2B2QEXM7|$R/sys/block/nvme0n1/device/hwmon/hwmon3/temp1_input
@@cpuinfo
model name : AMD Ryzen 9 5900HX with Radeon Graphics
1
@@battery
$R/sys/class/power_supply/BAT0/|Battery|0|1|1
@@fan
k10temp|$R/sys/class/hwmon/hwmon0/||
asus|$R/sys/class/hwmon/hwmon1/|1|
amdgpu|$R/sys/class/hwmon/hwmon2/|1|
nvidia|$R/sys/class/hwmon/hwmon3/||
@@gpu
$R/sys/class/drm/card0/|0x1002|amdgpu|1|1
$R/sys/class/drm/card1/|0x10de|nvidia|0|0
@@gpupower
$R/sys/class/drm/card1/device/hwmon/hwmon4/power1_average
@@ppd
1
@@rapl
$R/sys/class/powercap/intel-rapl:0/energy_uj
@@raplvalues
200
300
400
@@psys
$R/sys/class/powercap/intel-rapl:1/energy_uj
@@psysvalues
500
600
@@cpufreq
$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq
EOF
run "$R" 1
check "ASUS exits 0" test "$(cat "$WORK/status")" = 0
expect_out "ASUS bundle" "$WORK/asus.expected"

# --- Desktop (amdgpu only, no battery/fan/coretemp/RAPL, power1_input fallback) ---
R="$WORK/desktop"
f "$R/sys/class/hwmon/hwmon0/name" amdgpu
f "$R/sys/class/hwmon/hwmon0/fan1_input" 800
mkdir -p "$R/drivers/amdgpu" "$R/sys/class/drm/card0/device"
ln -s "$R/drivers/amdgpu" "$R/sys/class/drm/card0/device/driver"
f "$R/sys/class/drm/card0/device/vendor" 0x1002
f "$R/sys/class/drm/card0/device/boot_vga" 1
f "$R/sys/class/drm/card0/device/gpu_busy_percent" 3
f "$R/sys/class/drm/card0/device/hwmon/hwmon1/power1_input" 9000000
f "$R/proc/cpuinfo" "model name : AMD Ryzen 7 5800X3D 8-Core Processor
processor : 0
"
f "$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq" 3400000
cat > "$WORK/desktop.expected" <<EOF
@@hwmon
amdgpu:$R/sys/class/hwmon/hwmon0/
@@coretemp
@@rootdev
nvme0n1
@@disk
nvme0n1|||
@@cpuinfo
model name : AMD Ryzen 7 5800X3D 8-Core Processor
1
@@battery
@@fan
amdgpu|$R/sys/class/hwmon/hwmon0/|1|
@@gpu
$R/sys/class/drm/card0/|0x1002|amdgpu|1|1
@@gpupower
$R/sys/class/drm/card0/device/hwmon/hwmon1/power1_input
@@ppd
@@rapl
@@raplvalues
@@psys
@@psysvalues
@@cpufreq
$R/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq
EOF
run "$R" 0
check "desktop exits 0" test "$(cat "$WORK/status")" = 0
expect_out "desktop bundle" "$WORK/desktop.expected"

# --- No sensors (empty tree; every section still present and exit 0) ---
R="$WORK/none"
mkdir -p "$R"
cat > "$WORK/none.expected" <<EOF
@@hwmon
@@coretemp
@@rootdev
nvme0n1
@@disk
nvme0n1|||
@@cpuinfo
@@battery
@@fan
@@gpu
@@gpupower
@@ppd
@@rapl
@@raplvalues
@@psys
@@psysvalues
@@cpufreq
EOF
run "$R" 0
check "no-sensors exits 0" test "$(cat "$WORK/status")" = 0
expect_out "no-sensors bundle" "$WORK/none.expected"

if [ "$fails" -eq 0 ]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
