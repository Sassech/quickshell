import QtQuick
import QtTest
import "../../Components/audio-devices.js" as AudioDevices

// Pure audio-device helpers behind the volume OSD, the Control Center audio list, the
// per-app mixer and the SUPER+ALT+A output cycle. Run: bash scripts/tests/qml.test.sh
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

    // Per-app mixer. Property maps copied from real PipeWire streams (mpd, cava, pw-play).
    readonly property var mpd: ({
        "media.class": "Stream/Output/Audio", "application.name": "Music Player Daemon",
        "application.icon-name": "mpd", "media.artist": "BAND-MAID", "media.title": "Black Hole",
        "media.name": "BAND-MAID - Black Hole" })
    readonly property var cava: ({
        "media.class": "Stream/Input/Audio", "application.name": "cava",
        "application.process.binary": "cava", "media.name": "audio for cava" })
    readonly property var pwPlay: ({
        "media.class": "Stream/Output/Audio", "application.name": "pw-play",
        "media.name": "/home/user/Music/song.wav" })

    function test_only_playback_streams_are_apps() {
        verify(AudioDevices.isPlaybackStream(mpd))
        verify(AudioDevices.isPlaybackStream(pwPlay))
        verify(!AudioDevices.isPlaybackStream(cava))
        verify(!AudioDevices.isPlaybackStream({}))
        verify(!AudioDevices.isPlaybackStream(undefined))
    }

    function test_app_name_prefers_application_name() {
        compare(AudioDevices.appName(mpd, "mpd.PipeWire Sound Server"), "Music Player Daemon")
        compare(AudioDevices.appName({ "application.process.binary": "brave" }, "node"), "brave")
        compare(AudioDevices.appName({}, "Brave"), "Brave")
        compare(AudioDevices.appName(undefined, ""), "Unknown app")
    }

    function test_app_detail_is_what_is_playing() {
        compare(AudioDevices.appDetail(mpd), "BAND-MAID — Black Hole")
        compare(AudioDevices.appDetail({ "media.title": "Lo-fi beats" }), "Lo-fi beats")
        compare(AudioDevices.appDetail({ "application.name": "Brave", "media.name": "YouTube" }), "YouTube")
        compare(AudioDevices.appDetail(pwPlay), "song.wav")
        compare(AudioDevices.appDetail({ "application.name": "Firefox", "media.name": "Firefox" }), "")
        compare(AudioDevices.appDetail({ "media.name": "Playback" }), "")
        compare(AudioDevices.appDetail(undefined), "")
    }

    function test_app_icon_name() {
        compare(AudioDevices.appIconName(mpd), "mpd")
        compare(AudioDevices.appIconName({ "application.process.binary": "spotify" }), "spotify")
        compare(AudioDevices.appIconName({ "application.name": "Spotify" }), "spotify")
        compare(AudioDevices.appIconName({ "application.name": "Google Chrome" }), "google-chrome")
        compare(AudioDevices.appIconName({}), "")
    }
}
