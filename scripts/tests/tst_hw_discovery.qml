import QtQuick
import QtTest
import "../../Components/hw-discovery.js" as Hw

// Hardware discovery selection logic. Fixtures are real sysfs readings from the
// Dell G15 5511 and the ASUS laptop (see PORTABILITY.md §0).
// Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "HwDiscovery"

    function test_cpu_model_drops_field_name_and_noise() {
        compare(Hw.cleanCpuModel("model name\t: 11th Gen Intel(R) Core(TM) i7-11800H @ 2.30GHz"),
                "Intel Core i7-11800H")
        compare(Hw.cleanCpuModel("model name\t: 11th Gen Intel(R) Core(TM) i3-1115G4 @ 3.00GHz"),
                "Intel Core i3-1115G4")
    }

    function test_cpu_model_any_intel_generation() {
        compare(Hw.cleanCpuModel("model name\t: 12th Gen Intel(R) Core(TM) i5-1240P"), "Intel Core i5-1240P")
        compare(Hw.cleanCpuModel("model name\t: 13th Gen Intel(R) Core(TM) i9-13900H"), "Intel Core i9-13900H")
        compare(Hw.cleanCpuModel("model name\t: Intel(R) Core(TM) i7-8550U CPU @ 1.80GHz"), "Intel Core i7-8550U")
    }

    function test_cpu_model_keeps_other_vendors() {
        compare(Hw.cleanCpuModel("model name\t: AMD Ryzen 7 5800H with Radeon Graphics"),
                "AMD Ryzen 7 5800H with Radeon Graphics")
    }

    // Battery discovery lines: "<dir>|<type>|<power_now>|<current_now>|<voltage_now>" (1 = file exists).
    readonly property string dellSupplies:
        "/sys/class/power_supply/AC/|Mains|0|0|0\n" +
        "/sys/class/power_supply/BAT0/|Battery|0|1|1\n" +
        "/sys/class/power_supply/ucsi-source-psy-USBC000:001/|USB|0|1|1\n"
    readonly property string asusSupplies:
        "/sys/class/power_supply/AC0/|Mains|0|0|0\n" +
        "/sys/class/power_supply/BAT0/|Battery|1|0|1\n"

    function test_battery_dell_uses_voltage_times_current() {
        compare(Hw.pickBattery(dellSupplies), { path: "/sys/class/power_supply/BAT0/", source: "vi" })
    }

    function test_battery_asus_uses_power_now() {
        compare(Hw.pickBattery(asusSupplies), { path: "/sys/class/power_supply/BAT0/", source: "power" })
    }

    function test_battery_ignores_usb_supply_listed_first() {
        const usbFirst = "/sys/class/power_supply/ucsi-source-psy-USBC000:001/|USB|0|1|1\n" +
                         "/sys/class/power_supply/CMB0/|Battery|1|1|1\n"
        compare(Hw.pickBattery(usbFirst), { path: "/sys/class/power_supply/CMB0/", source: "power" })
    }

    function test_battery_without_power_source() {
        compare(Hw.pickBattery("/sys/class/power_supply/BAT1/|Battery|0|0|1\n"),
                { path: "/sys/class/power_supply/BAT1/", source: "" })
    }

    function test_battery_desktop_has_none() {
        compare(Hw.pickBattery("/sys/class/power_supply/AC/|Mains|0|0|0\n"), { path: "", source: "" })
        compare(Hw.pickBattery(""), { path: "", source: "" })
    }

    function test_cpu_model_empty_input() {
        compare(Hw.cleanCpuModel(""), "")
        compare(Hw.cleanCpuModel(undefined), "")
    }
}
