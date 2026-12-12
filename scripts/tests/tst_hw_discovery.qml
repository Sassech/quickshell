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

    // Fan discovery lines: "<hwmon name>|<dir>|<fan indices with _input>|<fan indices with _max>".
    readonly property string dellFans:
        "AC|/sys/class/hwmon/hwmon0/||\n" +
        "alienware_wmi|/sys/class/hwmon/hwmon4/|1,2|1,2\n" +
        "dell_smm|/sys/class/hwmon/hwmon5/|1,2|1,2\n" +
        "coretemp|/sys/class/hwmon/hwmon6/||\n"
    readonly property string asusFans:
        "asus|/sys/class/hwmon/hwmon3/|1|\n" +
        "coretemp|/sys/class/hwmon/hwmon4/||\n"

    function test_fans_dell_uses_one_source_not_both() {
        compare(Hw.pickFanSource(dellFans), {
            path: "/sys/class/hwmon/hwmon5/",
            fans: [{ index: 1, hasMax: true }, { index: 2, hasMax: true }]
        })
    }

    function test_fans_asus_single_fan_without_max() {
        compare(Hw.pickFanSource(asusFans), {
            path: "/sys/class/hwmon/hwmon3/",
            fans: [{ index: 1, hasMax: false }]
        })
    }

    function test_fans_desktop_superio_ignores_gpu_fan() {
        const desktop = "amdgpu|/sys/class/hwmon/hwmon1/|1|1\n" +
                        "nct6775|/sys/class/hwmon/hwmon2/|1,2,3|\n"
        compare(Hw.pickFanSource(desktop), {
            path: "/sys/class/hwmon/hwmon2/",
            fans: [{ index: 1, hasMax: false }, { index: 2, hasMax: false }]
        })
    }

    function test_fans_only_gpu_or_none() {
        compare(Hw.pickFanSource("amdgpu|/sys/class/hwmon/hwmon1/|1|1\n"), { path: "", fans: [] })
        compare(Hw.pickFanSource(""), { path: "", fans: [] })
    }

    function test_fan_percent_needs_max() {
        compare(Hw.fanPercent(1850, 3700), 50)
        compare(Hw.fanPercent(2800, 0), -1)
        compare(Hw.fanPercent(0, 3700), 0)
    }

    // GPU discovery lines: "<card dir>|<vendor>|<driver>|<boot_vga>|<gpu_busy_percent>" (1 = present).
    function test_gpu_dell_nouveau_and_i915_expose_no_metrics() {
        const dell = "/sys/class/drm/card0/|0x10de|nouveau|0|0\n" +
                     "/sys/class/drm/card1/|0x8086|i915|1|0\n"
        compare(Hw.pickGpu(dell), { path: "", backend: "" })
    }

    function test_gpu_nvidia_driver_uses_nvidia_smi() {
        const prime = "/sys/class/drm/card0/|0x8086|i915|1|0\n" +
                      "/sys/class/drm/card1/|0x10de|nvidia|0|0\n"
        compare(Hw.pickGpu(prime), { path: "/sys/class/drm/card1/", backend: "smi" })
    }

    function test_gpu_prefers_discrete_card_with_metrics() {
        const hybrid = "/sys/class/drm/card0/|0x1002|amdgpu|1|1\n" +
                       "/sys/class/drm/card1/|0x1002|amdgpu|0|1\n"
        compare(Hw.pickGpu(hybrid), { path: "/sys/class/drm/card1/", backend: "sysfs" })
    }

    function test_gpu_integrated_amd_alone() {
        compare(Hw.pickGpu("/sys/class/drm/card0/|0x1002|amdgpu|1|1\n"),
                { path: "/sys/class/drm/card0/", backend: "sysfs" })
        compare(Hw.pickGpu(""), { path: "", backend: "" })
    }

    // Disk discovery line: "<block dev>|<model>|<firmware>|<temp1_input path>" of the device holding /.
    function test_disk_nvme_root() {
        compare(Hw.parseDisk("nvme0n1|OM3PDP3-AD NVMe KDI 512GB               |10100002|/sys/block/nvme0n1/device/hwmon2/temp1_input\n"),
                { model: "OM3PDP3-AD NVMe KDI 512GB", firmware: "10100002",
                  tempPath: "/sys/block/nvme0n1/device/hwmon2/temp1_input" })
    }

    function test_disk_sata_without_drivetemp() {
        compare(Hw.parseDisk("sda|545050A7E680    |1.02|\n"),
                { model: "545050A7E680", firmware: "1.02", tempPath: "" })
    }

    function test_disk_unknown_attributes_fall_back() {
        compare(Hw.parseDisk("nvme1n1|||\n"), { model: "NVMe SSD", firmware: "N/A", tempPath: "" })
        compare(Hw.parseDisk("mmcblk0|||\n"), { model: "Disk", firmware: "N/A", tempPath: "" })
        compare(Hw.parseDisk(""), { model: "", firmware: "", tempPath: "" })
    }

    function test_cpu_model_empty_input() {
        compare(Hw.cleanCpuModel(""), "")
        compare(Hw.cleanCpuModel(undefined), "")
    }

    // GPU sysfs poll: raw file contents keep their trailing newline (sysfs always adds one).
    function test_gpu_sysfs_amd_values() {
        const g = Hw.parseGpuSysfs("0x1002\n", "37\n", "1073741824\n", "8589934592\n")
        compare(g.name, "AMD")
        compare(g.percent, 37)
        compare(g.vramUsedMb, 1024)
        compare(g.vramTotalMb, 8192)
    }

    function test_gpu_sysfs_missing_files() {
        const g = Hw.parseGpuSysfs("0x8086\n", "", "", "")
        compare(g.name, "Intel")
        compare(g.percent, -1)
        compare(g.vramUsedMb, 0)
        compare(g.vramTotalMb, 0)
        compare(Hw.parseGpuSysfs("0x10de\n", "", "", "").name, "NVIDIA")
        compare(Hw.parseGpuSysfs(undefined, undefined, undefined, undefined).name, "GPU")
    }

    // A missing file must not shift the others (the old `cat; echo` text did).
    function test_gpu_sysfs_missing_used_vram_keeps_fields() {
        const g = Hw.parseGpuSysfs("0x1002\n", " 37 \n", "", "8589934592\n")
        compare(g.percent, 37)
        compare(g.vramUsedMb, 0)
        compare(g.vramTotalMb, 8192)
    }

    // Discovery bundle (scripts/hw-discovery.sh): "@@<name>" lines delimit sections.
    function test_split_sections_keeps_each_body() {
        const s = Hw.splitSections("@@hwmon\ncoretemp:/h0/\nacpitz:/h1/\n@@rootdev\nnvme0n1\n@@ppd\n")
        compare(s.hwmon, "coretemp:/h0/\nacpitz:/h1/")
        compare(s.rootdev, "nvme0n1")
        compare(s.ppd, "")
    }

    function test_split_sections_absent_and_empty_input() {
        const s = Hw.splitSections("@@rapl\n@@raplvalues\n")
        compare(s.rapl, "")
        compare(s.raplvalues, "")
        compare(s.gpu, undefined)
        compare(Object.keys(Hw.splitSections("")).length, 0)
        compare(Object.keys(Hw.splitSections(undefined)).length, 0)
    }

    function test_split_sections_ignores_text_before_first_header() {
        const s = Hw.splitSections("noise\n@@cpufreq\n/c0\n/c1\n")
        compare(Object.keys(s).length, 1)
        compare(s.cpufreq, "/c0\n/c1")
    }
}
