import QtQuick
import QtTest
import "../../Components/audio-devices.js" as AudioDevices

// Pure audio-device helpers behind the volume OSD, the Control Center audio list and the
// SUPER+ALT+A output cycle. Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "AudioDevices"

    function hdmi(av) { return { name: "hdmi", ports: [{ type: "HDMI", availability: av }] } }

    function test_label_prefers_the_nick() {
        compare(AudioDevices.deviceLabel("LG ULTRAGEAR",
            "500 Series Chipset Family HD Audio HDMI / DisplayPort 1 Output (Stereo)",
            "alsa_output.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__HDMI1__sink"),
            "LG ULTRAGEAR")
    }

    function test_label_falls_back_to_the_description() {
        compare(AudioDevices.deviceLabel("", "USB-C Audio Analog Stereo", "alsa_output.usb-x"), "USB-C Audio Analog Stereo")
        compare(AudioDevices.deviceLabel("(null)", "USB-C Audio Analog Stereo", "alsa_output.usb-x"), "USB-C Audio Analog Stereo")
        compare(AudioDevices.deviceLabel(undefined, "USB-C Audio Analog Stereo", "alsa_output.usb-x"), "USB-C Audio Analog Stereo")
    }

    function test_label_formats_the_node_name_last() {
        compare(AudioDevices.deviceLabel("", "", "alsa_output.usb-Generic_USB_Audio-00.analog-stereo"),
                "USB: Analog Stereo")
        compare(AudioDevices.deviceLabel("", "(null)", "bluez_output.AA_BB_CC_DD_EE_FF"), "Bluetooth")
        compare(AudioDevices.deviceLabel(undefined, undefined, undefined), "")
    }

    function test_unplugged_hdmi_is_unavailable() {
        verify(!AudioDevices.portsAvailable(hdmi("not available")))
        verify(!AudioDevices.portsAvailable({ ports: [{ type: "DisplayPort", availability: "not available" }] }))
    }

    function test_plugged_hdmi_and_cable_free_ports_are_available() {
        verify(AudioDevices.portsAvailable(hdmi("available")))
        verify(AudioDevices.portsAvailable({ ports: [{ type: "Speaker", availability: "availability unknown" }] }))
        verify(AudioDevices.portsAvailable({ ports: [{ type: "Headphones", availability: "not available" }] }))
        verify(AudioDevices.portsAvailable({ ports: [] }))
        verify(AudioDevices.portsAvailable({}))
    }

    function test_one_plugged_port_makes_the_sink_available() {
        verify(AudioDevices.portsAvailable({ ports: [
            { type: "HDMI", availability: "not available" },
            { type: "HDMI", availability: "available" }] }))
    }

    // Outputs stand in for PwNodes: only `name` is read.
    readonly property var speaker: ({ name: "alsa_output.speaker" })
    readonly property var lg:      ({ name: "alsa_output.hdmi1" })
    readonly property var emptyHdmi: ({ name: "alsa_output.hdmi2" })
    readonly property var usbc:    ({ name: "alsa_output.usb-c" })

    function test_next_skips_outputs_pactl_does_not_list_as_usable() {
        const outputs = [lg, emptyHdmi, speaker, usbc]
        const usable = [lg.name, speaker.name, usbc.name]
        compare(AudioDevices.nextOutput(outputs, lg, usable), speaker)
        compare(AudioDevices.nextOutput(outputs, speaker, usable), usbc)
        compare(AudioDevices.nextOutput(outputs, usbc, usable), lg)
    }

    function test_next_reaches_every_usable_output_and_returns() {
        const outputs = [lg, emptyHdmi, speaker, usbc]
        const usable = [lg.name, speaker.name, usbc.name]
        const seen = []
        let cur = lg
        for (let i = 0; i < 3; i++) { cur = AudioDevices.nextOutput(outputs, cur, usable); seen.push(cur.name) }
        compare(seen.sort(), usable.slice().sort())
        compare(cur, lg)
    }

    function test_next_from_an_unusable_default_starts_at_the_first_usable() {
        compare(AudioDevices.nextOutput([lg, emptyHdmi, speaker], emptyHdmi, [lg.name, speaker.name]), lg)
    }

    function test_next_is_null_with_fewer_than_two_usable_outputs() {
        compare(AudioDevices.nextOutput([emptyHdmi, speaker], speaker, [speaker.name]), null)
        compare(AudioDevices.nextOutput([], null, []), null)
    }
}
