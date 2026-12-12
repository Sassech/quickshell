import QtQuick
import QtTest
import "../../Components/window-address.js" as WindowAddress

// Matches alt-tab entries (lastIpcObject addresses, "0x…") to Hyprland IPC toplevels for the
// alt-tab previews. Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "WindowAddress"

    function test_prefix_does_not_matter() {
        verify(WindowAddress.sameAddress("0x564c92c965c0", "564c92c965c0"))
        verify(WindowAddress.sameAddress("564c92c965c0", "0x564c92c965c0"))
        verify(WindowAddress.sameAddress("0x564c92c965c0", "0x564c92c965c0"))
    }

    function test_case_does_not_matter() {
        verify(WindowAddress.sameAddress("0x564C92C965C0", "564c92c965c0"))
    }

    function test_different_windows_do_not_match() {
        verify(!WindowAddress.sameAddress("0x564c92c965c0", "564c92d36d20"))
    }

    function test_empty_addresses_never_match() {
        verify(!WindowAddress.sameAddress("", ""))
        verify(!WindowAddress.sameAddress("0x", "0x"))
        verify(!WindowAddress.sameAddress(undefined, null))
        verify(!WindowAddress.sameAddress("0x564c92c965c0", ""))
    }
}
