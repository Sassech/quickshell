import QtQuick
import QtTest
import "../../Components/recorder-settings.js" as RecorderSettings

// Pure helpers behind config/recorder.json and the capture modal's recording panel; the
// defaults and fallbacks must match scripts/screenrecord.sh. Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "RecorderSettings"

    readonly property var defaults: ({
        monitor: "focused", codec: "hevc", fps: 60, cfr: true, container: "mkv",
        audio: { system: false, mic: false, apps: [] }
    })

    function test_missing_or_broken_settings_are_the_defaults() {
        compare(RecorderSettings.normalize(undefined), defaults)
        compare(RecorderSettings.normalize(null), defaults)
        compare(RecorderSettings.normalize("not an object"), defaults)
        compare(RecorderSettings.normalize({}), defaults)
    }

    function test_valid_values_are_kept() {
        compare(RecorderSettings.normalize({
            monitor: "DP-1", codec: "h264", fps: 120, cfr: false, container: "mp4",
            audio: { system: true, mic: true, apps: ["Brave", "mpd"] }
        }), {
            monitor: "DP-1", codec: "h264", fps: 120, cfr: false, container: "mp4",
            audio: { system: true, mic: true, apps: ["Brave", "mpd"] }
        })
    }

    function test_unknown_values_fall_back_one_by_one() {
        const s = RecorderSettings.normalize({ monitor: "", codec: "vp9", fps: 45, cfr: "yes", container: "avi",
                                               audio: { system: 1, mic: "true", apps: ["Brave", 3, "", "Brave"] } })
        compare(s.monitor, "focused")
        compare(s.codec, "hevc")
        compare(s.fps, 60)
        compare(s.cfr, true)
        compare(s.container, "mkv")
        compare(s.audio, { system: false, mic: false, apps: ["Brave"] })
    }

    function test_parse_reads_json_text() {
        compare(RecorderSettings.parse('{"codec":"h264"}').codec, "h264")
        compare(RecorderSettings.parse("not json"), defaults)
        compare(RecorderSettings.parse(""), defaults)
    }

    function test_has_audio_and_records_mic() {
        verify(!RecorderSettings.hasAudio(defaults))
        verify(RecorderSettings.hasAudio(RecorderSettings.normalize({ audio: { apps: ["Brave"] } })))
        verify(RecorderSettings.hasAudio(RecorderSettings.normalize({ audio: { system: true } })))
    }

    function test_toggle_app_adds_and_removes_without_touching_the_input() {
        const apps = ["Brave"]
        compare(RecorderSettings.toggleApp(apps, "mpd"), ["Brave", "mpd"])
        compare(RecorderSettings.toggleApp(apps, "Brave"), [])
        compare(apps, ["Brave"])
    }

    function test_app_choices_list_playing_apps_then_saved_ones_once() {
        compare(RecorderSettings.appChoices(["Brave", "mpd", "Brave"], ["Discord", "mpd"]),
                ["Brave", "mpd", "Discord"])
        compare(RecorderSettings.appChoices([], []), [])
    }

    function test_monitor_choices_start_with_focused() {
        compare(RecorderSettings.monitorChoices(["eDP-1", "DP-1"]), ["focused", "eDP-1", "DP-1"])
    }
}
