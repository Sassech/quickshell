#!/usr/bin/env bash
# Tests for scripts/fan-control.sh over a fake sysfs (never touches the real hardware).
# Layout mirrors the Dell G15 5511 (see PORTABILITY.md §0), with the platform profile
# handlers registered in the opposite order so nothing passes by index luck.
# Run: bash scripts/tests/fan-control.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/fan-control.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; fails=$((fails + 1)); fi
}

HW="$WORK/hwmon" PP="$WORK/platform-profile" ACPI="$WORK/acpi"
mkdir -p "$HW/hwmon4" "$HW/hwmon5" "$PP/platform-profile-0" "$PP/platform-profile-1" "$ACPI"
echo alienware_wmi > "$HW/hwmon4/name"
echo 2100 > "$HW/hwmon4/fan1_input"; echo 4400 > "$HW/hwmon4/fan1_max"
echo 55000 > "$HW/hwmon4/temp1_input"; echo 61000 > "$HW/hwmon4/temp2_input"
echo 0 > "$HW/hwmon4/fan1_boost"
echo dell_smm > "$HW/hwmon5/name"
echo 1850 > "$HW/hwmon5/fan1_input"; echo 2000 > "$HW/hwmon5/fan2_input"
echo 3700 > "$HW/hwmon5/fan1_max"; echo 4000 > "$HW/hwmon5/fan2_max"
echo dell-pc > "$PP/platform-profile-0/name"
echo "cool quiet balanced performance" > "$PP/platform-profile-0/choices"
echo balanced > "$PP/platform-profile-0/profile"
echo alienware-wmi > "$PP/platform-profile-1/name"
echo "cool quiet balanced balanced-performance performance custom" > "$PP/platform-profile-1/choices"
echo balanced > "$PP/platform-profile-1/profile"
echo "cool quiet balanced performance" > "$ACPI/platform_profile_choices"
echo balanced > "$ACPI/platform_profile"
export FAN_HWMON_DIR="$HW" FAN_PROFILE_CLASS_DIR="$PP" FAN_ACPI_PROFILE="$ACPI/platform_profile"

run() { bash "$SCRIPT" "$@"; }

echo "fan-control.sh"

check "get_profile reads the aggregated ACPI profile" test "$(run get_profile)" = "balanced"

run set_profile performance
check "set_profile writes the aggregated ACPI profile" test "$(cat "$ACPI/platform_profile")" = "performance"

check "list_profiles prints the real choices" \
    test "$(run list_profiles | tr '\n' ' ')" = "cool quiet balanced performance "

run set_profile cool
check "set_profile accepts a real choice outside the old whitelist" test "$(cat "$ACPI/platform_profile")" = "cool"

run set_manual
check "set_manual writes custom to the handler that supports it" \
    test "$(cat "$PP/platform-profile-1/profile")" = "custom"
check "set_manual leaves the handler without custom alone" \
    test "$(cat "$PP/platform-profile-0/profile")" = "balanced"

check "get_temp reads the alienware_wmi sensors" test "$(run get_temp)" = "55,61"

run set_pwm 128
check "set_pwm writes fan1_boost on alienware_wmi" test "$(cat "$HW/hwmon4/fan1_boost")" = "128"

# Previous behavior that must hold.
check "get_rpm still reads dell_smm" test "$(run get_rpm)" = "1850,2000"
check "get_percent still uses dell_smm maxima" test "$(run get_percent)" = "50,50"
err=$(run set_profile turbo 2>&1); rc=$?
check "set_profile rejects an unknown profile (exit 1)" test "$rc" = 1
check "set_profile names the valid profiles" bash -c '[[ "$1" == *"perfil inválido"* && "$1" == *"balanced"* ]]' _ "$err"
run set_profile auto
check "set_profile auto still maps to balanced" test "$(cat "$ACPI/platform_profile")" = "balanced"

# Input validation: the script runs as root through the sudoers rule.
echo balanced > "$ACPI/platform_profile"
for bad in '.*' 'bal.*' $'balanced\n.*' 'ATTACKER\|.*'; do
    run set_profile "$bad" 2>/dev/null; rc=$?
    check "set_profile rejects pattern-like input $(printf %q "$bad")" test "$rc" = 1
done
check "rejected profiles never reach the file" test "$(cat "$ACPI/platform_profile")" = "balanced"
echo 0 > "$HW/hwmon4/fan1_boost"
for bad in '12abc' '1+1' 'HWMON_SMM[$(touch '"$WORK"'/pwned)]' 'abc'; do
    run set_pwm "$bad" 2>/dev/null; rc=$?
    check "set_pwm rejects non-numeric $(printf %q "$bad")" test "$rc" = 1
done
check "set_pwm never evaluates its argument" test ! -e "$WORK/pwned"
check "rejected pwm values never reach fan1_boost" test "$(cat "$HW/hwmon4/fan1_boost")" = "0"

# Machine without platform profile support (desktop): nothing to read or list.
rm -rf "$PP"/* "$ACPI"/*
check "get_profile is empty without platform profile" test -z "$(run get_profile)"
check "list_profiles is empty without platform profile" test -z "$(run list_profiles)"

[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
