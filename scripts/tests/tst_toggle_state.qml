import QtQuick
import QtTest
import "../../Components/toggle-state.js" as ToggleState

// State files read by the CC toggles (Modals/cc/CcScriptToggleController.qml).
// Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "ToggleState"

    // scripts/gamemode.sh stores the Lua restore snapshot; the file existing means "on".
    function test_presence_file_is_on_whatever_it_holds() {
        verify(ToggleState.isOn(true, "{ general = { gaps_in = 6 } }", true))
        verify(ToggleState.isOn(true, "", true))
    }

    function test_missing_file_is_off() {
        verify(!ToggleState.isOn(false, "", true))
        verify(!ToggleState.isOn(false, "on", false))
    }

    // scripts/nightlight.sh stores "on"/"off".
    function test_value_file_is_on_only_for_on() {
        verify(ToggleState.isOn(true, "on\n", false))
        verify(!ToggleState.isOn(true, "off\n", false))
        verify(!ToggleState.isOn(true, "", false))
    }

    // Same rule as `nightlight.sh temperature`: out of range or garbage -> default.
    function test_saved_temperature_in_range() {
        compare(ToggleState.savedTemperature("3200\n", 2500, 6000, 4000), 3200)
        compare(ToggleState.savedTemperature("2500", 2500, 6000, 4000), 2500)
        compare(ToggleState.savedTemperature("6000", 2500, 6000, 4000), 6000)
    }

    function test_saved_temperature_falls_back() {
        compare(ToggleState.savedTemperature("9000", 2500, 6000, 4000), 4000)
        compare(ToggleState.savedTemperature("100", 2500, 6000, 4000), 4000)
        compare(ToggleState.savedTemperature("abc", 2500, 6000, 4000), 4000)
        compare(ToggleState.savedTemperature("3200K", 2500, 6000, 4000), 4000)
        compare(ToggleState.savedTemperature("", 2500, 6000, 4000), 4000)
        compare(ToggleState.savedTemperature(undefined, 2500, 6000, 4000), 4000)
    }
}
