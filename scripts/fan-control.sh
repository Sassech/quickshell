#!/bin/bash
set -euo pipefail
IFS=$'\n\t'

# Detectar hwmon dinámicamente — el número cambia entre boots.
# Los directorios se pueden sobreescribir para tests (scripts/tests/fan-control.test.sh).
# Como root (regla sudoers de install.sh) nunca se aceptan rutas desde el entorno.
if [[ $EUID -eq 0 ]]; then
    unset FAN_HWMON_DIR FAN_PROFILE_CLASS_DIR FAN_ACPI_PROFILE
fi
HWMON_DIR="${FAN_HWMON_DIR:-/sys/class/hwmon}"
PROFILE_CLASS_DIR="${FAN_PROFILE_CLASS_DIR:-/sys/class/platform-profile}"
# Perfil agregado: lee/escribe todos los handlers a la vez (Dell tiene alienware-wmi y dell-pc).
ACPI_PROFILE="${FAN_ACPI_PROFILE:-/sys/firmware/acpi/platform_profile}"
HWMON_SMM=""
HWMON_AWCC=""
for _h in "$HWMON_DIR"/hwmon*/; do
    [ -r "${_h}name" ] || continue
    _nm=$(< "${_h}name")
    case "$_nm" in
        dell_smm)           HWMON_SMM="${_h%/}" ;;
        awcc|alienware_wmi) HWMON_AWCC="${_h%/}" ;;
    esac
done

_get_smm() {
    local key=$1
    [ -r "$HWMON_SMM/$key" ] && cat "$HWMON_SMM/$key" 2>/dev/null || echo ""
}

_get_awcc() {
    local key=$1
    [ -r "$HWMON_AWCC/$key" ] && cat "$HWMON_AWCC/$key" 2>/dev/null || echo ""
}

_get_profile() {
    [ -r "$ACPI_PROFILE" ] && cat "$ACPI_PROFILE" 2>/dev/null || echo ""
}

# Perfiles que acepta el perfil agregado, uno por línea.
_list_profiles() {
    [ -r "${ACPI_PROFILE}_choices" ] || return 0
    tr ' ' '\n' < "${ACPI_PROFILE}_choices" | grep -v '^$' || true
}

# "custom" no está en el agregado: solo lo soporta un handler concreto (alienware-wmi).
_custom_profile_handler() {
    local d
    for d in "$PROFILE_CLASS_DIR"/*/; do
        [ -r "${d}choices" ] || continue
        if tr ' ' '\n' < "${d}choices" | grep -qx custom; then
            echo "${d}profile"
            return 0
        fi
    done
}

_set_profile() {
    local profile=$1
    # Normalizar "auto" → "balanced"
    [[ "$profile" == "auto" ]] && profile="balanced"
    if [[ "$profile" == "custom" ]]; then
        local handler
        handler=$(_custom_profile_handler)
        [ -n "$handler" ] && { echo custom > "$handler" 2>/dev/null || true; }
        return 0
    fi
    # Solo valores que el hardware anuncia — rechaza cualquier otro. Comparación literal
    # (-F): el argumento llega de un usuario sin privilegios vía sudoers.
    if [[ ! "$profile" =~ ^[a-z-]+$ ]] || ! _list_profiles | grep -qxF -- "$profile"; then
        echo "Error: perfil inválido: '$profile'. Valores válidos: $(_list_profiles | tr '\n' ' ')custom, auto" >&2
        exit 1
    fi
    echo "$profile" > "$ACPI_PROFILE" 2>/dev/null || true
}

_set_pwm() {
    local pwm=$1
    # Validar el formato antes de cualquier comparación aritmética: [[ -lt ]] evalúa
    # su operando como expresión y ejecutaría sustituciones como VAR[$(cmd)].
    if [[ ! "$pwm" =~ ^[0-9]{1,3}$ ]] || (( 10#$pwm > 255 )); then
        echo "Error: PWM must be 0-255" >&2
        exit 1
    fi
    if [[ -z "$HWMON_AWCC" ]]; then
        echo "Error: no alienware_wmi hwmon (manual PWM unsupported)" >&2
        exit 1
    fi
    # Set custom profile first for manual control
    _set_profile custom
    # Write boost value via alienware_wmi
    echo "$pwm" > "$HWMON_AWCC/fan1_boost" 2>/dev/null || {
        echo "Error: Cannot write PWM" >&2
        exit 1
    }
}

case "${1:-}" in
    get_rpm)
        rpm1=$(_get_smm "fan1_input")
        rpm2=$(_get_smm "fan2_input")
        echo "${rpm1:-0},${rpm2:-0}"
        ;;
    get_max_rpm)
        max1=$(_get_smm "fan1_max")
        max2=$(_get_smm "fan2_max")
        echo "${max1:-3700},${max2:-4000}"
        ;;
    get_percent)
        rpm1=$(_get_smm "fan1_input")
        rpm2=$(_get_smm "fan2_input")
        max1=$(_get_smm "fan1_max")
        max2=$(_get_smm "fan2_max")
        p1=0; p2=0
        [[ -n "$rpm1" && -n "$max1" && "$max1" -gt 0 ]] && p1=$((rpm1 * 100 / max1))
        [[ -n "$rpm2" && -n "$max2" && "$max2" -gt 0 ]] && p2=$((rpm2 * 100 / max2))
        echo "$p1,$p2"
        ;;
    get_temp)
        temp1=$(_get_awcc "temp1_input")
        temp2=$(_get_awcc "temp2_input")
        t1c=""; t2c=""
        [[ -n "$temp1" ]] && t1c=$((temp1 / 1000))
        [[ -n "$temp2" ]] && t2c=$((temp2 / 1000))
        echo "${t1c:-0},${t2c:-0}"
        ;;
    get_pwm)
        pwm=$(_get_awcc "fan1_boost")
        echo "${pwm:-0}"
        ;;
    set_pwm)
        _set_pwm "${2:-128}"
        ;;
    get_profile)
        _get_profile
        ;;
    set_profile)
        _set_profile "${2:-balanced}"
        ;;
    list_profiles)
        # Print available profile ids — one per line
        _list_profiles
        ;;
    set_auto)
        _set_profile "balanced"
        ;;
    set_manual)
        _set_profile "custom"
        ;;
    *)
        echo "Usage: $0 {get_rpm|get_max_rpm|get_percent|get_temp|get_pwm|set_pwm <0-255>|get_profile|set_profile <name>|list_profiles|set_auto|set_manual}" >&2
        exit 1
        ;;
esac
